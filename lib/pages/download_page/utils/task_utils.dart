import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../../../generated/l10n/l10n.dart';
import '../../../utils/format_utils.dart';
import '../../../utils/logging.dart';
import '../models/download_task.dart';

final _logger = taggedLogger('TaskUtils');

class TaskUtils {
  static String calculateRemainingTime(DownloadTask task) {
    return formatRemainingTime(
      totalBytes: task.totalLengthBytes,
      completedBytes: task.completedLengthBytes,
      downloadSpeedBytes: task.downloadSpeedBytes,
    );
  }

  /// Opens the downloaded file with the platform handler.
  ///
  /// Falls back to the first existing file path reported by aria2. Returns
  /// without opening anything when no file exists yet.
  static Future<void> openDownloadedFile(
    BuildContext context,
    DownloadTask task,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    if (!task.isLocal) {
      // A remote task's path lives on the remote host; opening it here would
      // open an unrelated local file that happens to share the path.
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.cannotOpenDownloadedFile)));
      }
      return;
    }
    final path = _resolveDownloadedFilePath(task);
    if (path == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.downloadedFileDoesNotExist)),
        );
      }
      return;
    }

    try {
      if (Platform.isWindows) {
        await Process.run('explorer.exe', [path]);
      } else {
        final uri = Uri.file(path);
        final launched =
            await canLaunchUrl(uri) &&
            await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (!launched && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.cannotOpenDownloadedFile)),
          );
        }
      }
    } catch (e, stackTrace) {
      _logger.e(
        'Failed to open downloaded file for task ${task.id}',
        error: e,
        stackTrace: stackTrace,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.cannotOpenDownloadedFile)));
      }
    }
  }

  static String? _resolveDownloadedFilePath(DownloadTask task) {
    final files = task.files;
    if (files != null) {
      for (final file in files) {
        final rawPath = file['path'];
        if (rawPath is String &&
            rawPath.isNotEmpty &&
            File(rawPath).existsSync()) {
          return rawPath;
        }
      }
    }

    final directory = task.dir;
    if (directory != null && directory.isNotEmpty && task.name.isNotEmpty) {
      final candidate = p.join(directory, task.name);
      if (File(candidate).existsSync()) {
        return candidate;
      }
    }
    return null;
  }

  // Open download directory
  static Future<void> openDownloadDirectory(
    BuildContext context,
    DownloadTask task,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      // Check if task has download directory information
      if (task.dir == null || task.dir!.isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.cannotGetDownloadDirectoryInformation)),
          );
        }
        return;
      }

      String directoryPath = task.dir!;

      // Ensure path exists
      if (!Directory(directoryPath).existsSync()) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.downloadDirectoryDoesNotExist)),
          );
        }
        return;
      }

      // Platform-specific handling
      if (Platform.isWindows) {
        // Windows platform special handling: use explorer command
        await Process.run('explorer.exe', [directoryPath]);
      } else {
        // Non-Windows platforms use file:// protocol
        Uri uri = Uri.file(directoryPath);

        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } else {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(l10n.cannotOpenDownloadDirectory)),
            );
          }
        }
      }
    } catch (e, stackTrace) {
      _logger.e(
        'Failed to open download directory for task ${task.id}',
        error: e,
        stackTrace: stackTrace,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.errorOpeningDirectory('$e'))),
        );
      }
    }
  }
}
