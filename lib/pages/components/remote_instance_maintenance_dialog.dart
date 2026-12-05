import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../generated/l10n/l10n.dart';
import '../../models/aria2_instance.dart';
import '../../services/aria2_rpc_client.dart';
import '../../services/download_data_service.dart';
import '../../services/instance_manager.dart';
import '../../utils/format_utils.dart';
import '../../widgets/sized_loading.dart';

/// Runtime summary and maintenance actions for a connected remote instance.
///
/// This replaces the former full-page "remote status" screen: the same
/// information fits in a dialog opened from the instance row, so there is one
/// less route and no duplicate app bar.
class RemoteInstanceMaintenanceDialog extends StatefulWidget {
  const RemoteInstanceMaintenanceDialog({super.key, required this.instance});

  final Aria2Instance instance;

  static Future<void> show(BuildContext context, Aria2Instance instance) {
    return showDialog<void>(
      context: context,
      builder: (_) => RemoteInstanceMaintenanceDialog(instance: instance),
    );
  }

  @override
  State<RemoteInstanceMaintenanceDialog> createState() =>
      _RemoteInstanceMaintenanceDialogState();
}

class _RemoteInstanceMaintenanceDialogState
    extends State<RemoteInstanceMaintenanceDialog> {
  bool _isLoading = true;
  int _loadGeneration = 0;
  bool _isSavingSession = false;
  bool _isPurgingResults = false;
  String? _loadError;
  _RemoteStatusSnapshot? _snapshot;

  bool get _isBusy => _isSavingSession || _isPurgingResults;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    final generation = ++_loadGeneration;
    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    final client = Aria2RpcClient(widget.instance);
    try {
      final versionInfo = await client.getVersionInfo();
      final globalStat = await client.getGlobalStat();
      // A load started before a purge must not overwrite the newer snapshot.
      if (!mounted || generation != _loadGeneration) {
        return;
      }
      setState(() {
        _snapshot = _RemoteStatusSnapshot.fromRpc(versionInfo, globalStat);
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted || generation != _loadGeneration) {
        return;
      }
      setState(() {
        _isLoading = false;
        _loadError = '$error';
      });
    } finally {
      await client.close();
    }
  }

  Future<void> _saveSession() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isSavingSession = true;
    });

    final client = Aria2RpcClient(widget.instance);
    try {
      final succeeded = await client.saveSession();
      if (!mounted) {
        return;
      }
      _showSnackBar(
        succeeded ? l10n.saveSessionSuccess : l10n.saveSessionFailed,
        backgroundColor: succeeded ? null : Theme.of(context).colorScheme.error,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showSnackBar(
        l10n.saveSessionFailedWithError('$error'),
        backgroundColor: Theme.of(context).colorScheme.error,
      );
    } finally {
      await client.close();
      if (mounted) {
        setState(() {
          _isSavingSession = false;
        });
      }
    }
  }

  Future<void> _purgeDownloadResults() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.purgeDownloadResults),
        content: Text(l10n.purgeDownloadResultsConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.purgeDownloadResults,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    setState(() {
      _isPurgingResults = true;
    });

    final client = Aria2RpcClient(widget.instance);
    try {
      final succeeded = await client.purgeDownloadResult();
      if (!mounted) {
        return;
      }
      if (succeeded) {
        final instanceManager = Provider.of<InstanceManager>(
          context,
          listen: false,
        );
        final downloadDataService = Provider.of<DownloadDataService>(
          context,
          listen: false,
        );
        await downloadDataService.refreshTasks(
          instanceManager.getConnectedInstances(),
        );
        if (!mounted) {
          return;
        }
        await _loadStatus();
        if (!mounted) {
          return;
        }
        _showSnackBar(l10n.purgeDownloadResultsSuccess);
      } else {
        _showSnackBar(
          l10n.purgeDownloadResultsFailed,
          backgroundColor: Theme.of(context).colorScheme.error,
        );
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      _showSnackBar(
        l10n.purgeDownloadResultsFailedWithError('$error'),
        backgroundColor: Theme.of(context).colorScheme.error,
      );
    } finally {
      await client.close();
      if (mounted) {
        setState(() {
          _isPurgingResults = false;
        });
      }
    }
  }

  void _showSnackBar(String message, {Color? backgroundColor}) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: backgroundColor),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return AlertDialog(
      title: Text(l10n.remoteStatusMaintenance),
      content: SizedBox(width: 420, child: _buildContent(l10n, theme)),
      // AlertDialog lays its actions out in an OverflowBar, which cannot host
      // a Spacer/Expanded; use the bar's own alignment instead.
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        IconButton(
          tooltip: l10n.refresh,
          onPressed: _isLoading || _isBusy ? null : _loadStatus,
          icon: _isLoading
              ? const SizedBox(width: 18, height: 18, child: SizedLoading.small)
              : const Icon(Icons.refresh),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.close),
        ),
      ],
    );
  }

  Widget _buildContent(AppLocalizations l10n, ThemeData theme) {
    if (_isLoading && _snapshot == null) {
      return const SizedBox(
        height: 120,
        child: Center(child: SizedLoading.medium),
      );
    }

    if (_loadError != null && _snapshot == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.remoteStatusMaintenanceLoadFailed),
          const SizedBox(height: 8),
          Text(
            _loadError!,
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _loadStatus,
            icon: const Icon(Icons.refresh),
            label: Text(l10n.retry),
          ),
        ],
      );
    }

    final snapshot = _snapshot;
    if (snapshot == null) {
      return const SizedBox.shrink();
    }

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_loadError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 16,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.remoteStatusMaintenanceLoadFailed,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ],
              ),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.dns_outlined),
            title: Text(widget.instance.name),
            subtitle: Text(widget.instance.rpcUrl),
            trailing: Text(l10n.aria2Version(snapshot.version)),
          ),
          if (snapshot.enabledFeatures.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final feature in snapshot.enabledFeatures)
                  Chip(
                    label: Text(feature),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          const Divider(height: 20),
          _metricRow(
            l10n.downloadSpeedLabel,
            formatSpeed(snapshot.downloadSpeedBytes),
          ),
          _metricRow(
            l10n.uploadSpeedLabel,
            formatSpeed(snapshot.uploadSpeedBytes),
          ),
          _metricRow(l10n.activeTaskCountLabel, '${snapshot.numActive}'),
          _metricRow(l10n.waitingTaskCountLabel, '${snapshot.numWaiting}'),
          _metricRow(l10n.stoppedTaskCountLabel, '${snapshot.numStopped}'),
          const Divider(height: 20),
          ListTile(
            contentPadding: EdgeInsets.zero,
            enabled: !_isBusy,
            leading: const Icon(Icons.save_outlined),
            title: Text(l10n.saveSession),
            subtitle: Text(l10n.saveSessionTip),
            trailing: _isSavingSession
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: SizedLoading.small,
                  )
                : const Icon(Icons.chevron_right),
            onTap: _isBusy ? null : _saveSession,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            enabled: !_isBusy,
            leading: Icon(
              Icons.delete_sweep_outlined,
              color: theme.colorScheme.error,
            ),
            title: Text(
              l10n.purgeDownloadResults,
              style: TextStyle(color: theme.colorScheme.error),
            ),
            subtitle: Text(l10n.purgeDownloadResultsTip),
            trailing: _isPurgingResults
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: SizedLoading.small,
                  )
                : Icon(Icons.chevron_right, color: theme.colorScheme.error),
            onTap: _isBusy ? null : _purgeDownloadResults,
          ),
        ],
      ),
    );
  }

  Widget _metricRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _RemoteStatusSnapshot {
  const _RemoteStatusSnapshot({
    required this.version,
    required this.enabledFeatures,
    required this.downloadSpeedBytes,
    required this.uploadSpeedBytes,
    required this.numActive,
    required this.numWaiting,
    required this.numStopped,
  });

  factory _RemoteStatusSnapshot.fromRpc(
    Map<String, dynamic> versionInfo,
    Map<String, dynamic> globalStat,
  ) {
    final features =
        (versionInfo['enabledFeatures'] as List<dynamic>? ?? const [])
            .map((feature) => feature.toString())
            .where((feature) => feature.trim().isNotEmpty)
            .toList();
    int stat(String key) =>
        int.tryParse(globalStat[key]?.toString() ?? '0') ?? 0;

    return _RemoteStatusSnapshot(
      version: versionInfo['version']?.toString() ?? '-',
      enabledFeatures: features,
      downloadSpeedBytes: stat('downloadSpeed'),
      uploadSpeedBytes: stat('uploadSpeed'),
      numActive: stat('numActive'),
      numWaiting: stat('numWaiting'),
      numStopped: stat('numStopped'),
    );
  }

  final String version;
  final List<String> enabledFeatures;
  final int downloadSpeedBytes;
  final int uploadSpeedBytes;
  final int numActive;
  final int numWaiting;
  final int numStopped;
}
