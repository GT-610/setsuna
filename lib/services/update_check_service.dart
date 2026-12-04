import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/github_id.dart';
import '../generated/l10n/l10n.dart';
import '../models/settings.dart';
import '../utils/logging.dart';

final _logger = taggedLogger('UpdateCheckService');

/// GitHub repository slug releases are fetched from.
const String kUpdateCheckRepo = GithubIds.slug;

/// Result of comparing the local app version with a release tag.
enum UpdateCheckStatus { upToDate, updateAvailable, failed, selfBuild }

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.status,
    this.latestVersion,
    this.releaseUrl,
    this.releaseNotes,
  });

  final UpdateCheckStatus status;
  final String? latestVersion;
  final String? releaseUrl;
  final String? releaseNotes;

  bool get isUpdateAvailable => status == UpdateCheckStatus.updateAvailable;

  bool get isFailed => status == UpdateCheckStatus.failed;

  /// Version 0.0.0 marks a self-built binary; update checks stay disabled.
  bool get isSelfBuild => status == UpdateCheckStatus.selfBuild;
}

/// Compares semantic versions; returns true when [remote] is newer than
/// [local].
///
/// Build metadata (`+1`) is ignored, pre-release identifiers follow semver
/// precedence, and a stable release outranks a pre-release of the same
/// version. Short versions are padded with zeros, so `1.2` equals `1.2.0`.
bool isNewerVersion(String local, String remote) {
  final comparison = _ParsedVersion.compare(
    _ParsedVersion.parse(local),
    _ParsedVersion.parse(remote),
  );
  return comparison < 0;
}

/// The parts of a semantic version that affect ordering.
class _ParsedVersion {
  const _ParsedVersion(this.core, this.preRelease);

  /// Numeric `MAJOR.MINOR.PATCH` components.
  final List<int> core;

  /// Dot-separated pre-release identifiers; empty for a stable release.
  final List<String> preRelease;

  static _ParsedVersion parse(String value) {
    var text = value.trim();
    if (text.startsWith('v') || text.startsWith('V')) {
      text = text.substring(1);
    }
    final buildIndex = text.indexOf('+');
    if (buildIndex >= 0) {
      text = text.substring(0, buildIndex);
    }
    final preIndex = text.indexOf('-');
    final coreText = preIndex >= 0 ? text.substring(0, preIndex) : text;
    final preText = preIndex >= 0 ? text.substring(preIndex + 1) : '';
    final core = coreText
        .split('.')
        .map((part) => int.tryParse(part) ?? 0)
        .toList(growable: false);
    final preRelease = preText.isEmpty
        ? const <String>[]
        : preText
              .split('.')
              .where((part) => part.isNotEmpty)
              .toList(growable: false);
    return _ParsedVersion(core, preRelease);
  }

  static int compare(_ParsedVersion a, _ParsedVersion b) {
    final coreLength = a.core.length > b.core.length
        ? a.core.length
        : b.core.length;
    for (var i = 0; i < coreLength; i++) {
      final left = i < a.core.length ? a.core[i] : 0;
      final right = i < b.core.length ? b.core[i] : 0;
      if (left != right) {
        return left < right ? -1 : 1;
      }
    }
    if (a.preRelease.isEmpty && b.preRelease.isEmpty) {
      return 0;
    }
    if (a.preRelease.isEmpty) {
      return 1;
    }
    if (b.preRelease.isEmpty) {
      return -1;
    }
    final preLength = a.preRelease.length > b.preRelease.length
        ? a.preRelease.length
        : b.preRelease.length;
    for (var i = 0; i < preLength; i++) {
      if (i >= a.preRelease.length) {
        return -1;
      }
      if (i >= b.preRelease.length) {
        return 1;
      }
      final left = a.preRelease[i];
      final right = b.preRelease[i];
      final leftNumber = int.tryParse(left);
      final rightNumber = int.tryParse(right);
      if (leftNumber != null && rightNumber != null) {
        if (leftNumber != rightNumber) {
          return leftNumber < rightNumber ? -1 : 1;
        }
        continue;
      }
      // Numeric identifiers sort below alphanumeric ones.
      if (leftNumber != null) {
        return -1;
      }
      if (rightNumber != null) {
        return 1;
      }
      final result = left.compareTo(right);
      if (result != 0) {
        return result < 0 ? -1 : 1;
      }
    }
    return 0;
  }
}

/// Checks GitHub Releases for a newer version of Setsuna.
class UpdateCheckService with Loggable {
  UpdateCheckService({http.Client? httpClient})
    : _get = httpClient?.get ?? http.get;
  final Future<http.Response> Function(Uri, {Map<String, String>? headers})
  _get;

  static const Duration _requestTimeout = Duration(seconds: 10);
  static const Duration _autoCheckInterval = Duration(days: 1);
  static Future<UpdateCheckResult>? _inFlightCheck;

  Future<UpdateCheckResult> checkForUpdate() async {
    final existing = _inFlightCheck;
    if (existing != null) {
      return existing;
    }
    final check = _performCheck();
    _inFlightCheck = check;
    try {
      return await check;
    } finally {
      if (identical(_inFlightCheck, check)) {
        _inFlightCheck = null;
      }
    }
  }

  Future<UpdateCheckResult> _performCheck() async {
    try {
      final info = await PackageInfo.fromPlatform();
      // Self-built binaries (version 0.0.0) have no comparable version;
      // update checks are disabled for them.
      if (info.version == '0.0.0') {
        return const UpdateCheckResult(status: UpdateCheckStatus.selfBuild);
      }
      final response = await _get(
        Uri.parse(
          'https://api.github.com/repos/$kUpdateCheckRepo/releases/latest',
        ),
        headers: const {'Accept': 'application/vnd.github+json'},
      ).timeout(_requestTimeout);
      if (response.statusCode != 200) {
        return const UpdateCheckResult(status: UpdateCheckStatus.failed);
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const UpdateCheckResult(status: UpdateCheckStatus.failed);
      }
      final rawTag = decoded['tag_name'];
      if (rawTag is! String || rawTag.trim().isEmpty) {
        return const UpdateCheckResult(status: UpdateCheckStatus.failed);
      }
      final tag = rawTag.trim();
      final body = '${decoded['body'] ?? ''}';
      final htmlUrl = '${decoded['html_url'] ?? ''}';
      final available = tag.isNotEmpty && isNewerVersion(info.version, tag);

      return UpdateCheckResult(
        status: available
            ? UpdateCheckStatus.updateAvailable
            : UpdateCheckStatus.upToDate,
        latestVersion: tag.isEmpty ? null : tag.replaceFirst(RegExp(r'^v'), ''),
        releaseUrl: htmlUrl.isEmpty ? null : htmlUrl,
        releaseNotes: body.isEmpty ? null : body,
      );
    } catch (error, stackTrace) {
      _logger.w('Update check failed', error: error, stackTrace: stackTrace);
      return const UpdateCheckResult(status: UpdateCheckStatus.failed);
    }
  }

  /// Runs the daily background check; shows a dialog when an update exists.
  Future<void> autoCheckIfNeeded(
    Settings settings,
    BuildContext context,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = settings.lastUpdateCheckTimestamp;
    final due = last == 0 || now - last >= _autoCheckInterval.inMilliseconds;
    if (!due) {
      return;
    }
    final result = await checkForUpdate();
    if (result.isSelfBuild || result.isFailed) {
      // Never persist a timestamp for self-builds so the check stays
      // dormant, or for failures so the check can retry on next launch.
      return;
    }
    await settings.setLastUpdateCheckTimestamp(now);
    if (!context.mounted || !result.isUpdateAvailable) {
      return;
    }
    await showUpdateDialog(context, result);
  }

  Future<void> showUpdateDialog(
    BuildContext context,
    UpdateCheckResult result,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.updateAvailableTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.updateAvailableMessage('${result.latestVersion}')),
            if (result.releaseNotes?.isNotEmpty ?? false) ...[
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: SingleChildScrollView(child: Text(result.releaseNotes!)),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              final url = result.releaseUrl;
              if (url != null) {
                unawaited(
                  launchUrl(
                    Uri.parse(url),
                    mode: LaunchMode.externalApplication,
                  ),
                );
              }
              Navigator.of(dialogContext).pop();
            },
            child: Text(l10n.updateOpenReleasePage),
          ),
        ],
      ),
    );
  }
}
