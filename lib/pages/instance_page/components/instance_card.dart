import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../generated/l10n/l10n.dart';
import '../../../../models/aria2_instance.dart';
import '../../../../models/builtin_engine_availability.dart';
import '../../../../models/settings.dart';
import '../../../../services/instance_manager.dart';
import '../../../../services/settings_service.dart';
import '../../../../utils/builtin_engine_labels.dart';
import '../../builtin_instance_settings_page.dart';

/// One instance row.
///
/// A plain [ListTile]: status icon, name, connection detail, one primary
/// action and an overflow menu. Rare actions (settings, maintenance, edit,
/// delete) live in the menu instead of a row of seven icons.
class InstanceCard extends StatefulWidget {
  final Aria2Instance instance;
  final bool isChecking;
  final Function(Aria2Instance) onCheckStatus;
  final Function(Aria2Instance) onToggleConnection;
  final Function(Aria2Instance) onEdit;
  final Function(Aria2Instance) onDelete;
  final Function(Aria2Instance) onOpenRemoteSettings;
  final Function(Aria2Instance) onOpenRemoteStatus;

  const InstanceCard({
    super.key,
    required this.instance,
    required this.isChecking,
    required this.onCheckStatus,
    required this.onToggleConnection,
    required this.onEdit,
    required this.onDelete,
    required this.onOpenRemoteSettings,
    required this.onOpenRemoteStatus,
  });

  @override
  State<InstanceCard> createState() => _InstanceCardState();
}

enum _InstanceMenuAction { settings, maintenance, check, edit, delete }

class _InstanceCardState extends State<InstanceCard> {
  bool get _isBuiltin => widget.instance.type == InstanceType.builtin;

  void _openBuiltinSettings(BuildContext context) {
    final settings = Provider.of<Settings>(context, listen: false);
    final instanceManager = Provider.of<InstanceManager>(
      context,
      listen: false,
    );
    final settingsService = Provider.of<SettingsService>(
      context,
      listen: false,
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MultiProvider(
          providers: [
            ChangeNotifierProvider<Settings>.value(value: settings),
            ChangeNotifierProvider<InstanceManager>.value(
              value: instanceManager,
            ),
            ChangeNotifierProvider<SettingsService>.value(
              value: settingsService,
            ),
          ],
          child: const BuiltinInstanceSettingsPage(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final availability = _isBuiltin
        ? context.select<InstanceManager, BuiltinEngineAvailability>(
            (manager) => manager.builtinEngineAvailability,
          )
        : null;
    final status = availability == BuiltinEngineAvailability.unavailable
        ? ConnectionStatus.disconnected
        : widget.instance.status;
    final statusLabel = status == ConnectionStatus.reconnecting
        ? l10n.connecting
        : availability?.label(l10n) ?? _remoteStatusLabel(l10n, status);
    final isConnected = status == ConnectionStatus.connected;

    return ListTile(
      // Tapping a row opens the only thing that row can configure: the
      // engine settings for the built-in engine, the remote profile settings
      // for a connected remote instance.
      onTap: isConnected
          ? () => _isBuiltin
                ? _openBuiltinSettings(context)
                : widget.onOpenRemoteSettings(widget.instance)
          : null,
      leading: _buildStatusIcon(status, colorScheme),
      title: Row(
        children: [
          Flexible(
            child: Text(
              widget.instance.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _isBuiltin ? l10n.builtin : l10n.remote,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _subtitle(l10n, statusLabel),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: isConnected ? colorScheme.primary : null),
          ),
          if (widget.instance.errorMessage?.isNotEmpty == true)
            Text(
              widget.instance.errorMessage!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colorScheme.error),
            ),
          if (!_isBuiltin &&
              widget.instance.rpcRequestHeaders.trim().isNotEmpty)
            Text(
              l10n.rpcHeadersConfigured,
              style: TextStyle(color: colorScheme.tertiary),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildPrimaryAction(l10n, status),
          PopupMenuButton<_InstanceMenuAction>(
            tooltip: l10n.moreActions,
            onSelected: _handleMenuAction,
            itemBuilder: (context) => [
              if (_isBuiltin)
                PopupMenuItem(
                  value: _InstanceMenuAction.settings,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.settings_outlined),
                    title: Text(l10n.settings),
                  ),
                )
              else ...[
                PopupMenuItem(
                  value: _InstanceMenuAction.settings,
                  enabled: isConnected,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.tune),
                    title: Text(l10n.remoteAria2Settings),
                  ),
                ),
                PopupMenuItem(
                  value: _InstanceMenuAction.maintenance,
                  enabled: isConnected,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.monitor_heart_outlined),
                    title: Text(l10n.remoteStatusMaintenance),
                  ),
                ),
              ],
              PopupMenuItem(
                value: _InstanceMenuAction.check,
                enabled: !widget.isChecking,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.wifi_find_outlined),
                  title: Text(l10n.check),
                ),
              ),
              if (!_isBuiltin) ...[
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: _InstanceMenuAction.edit,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.edit_outlined),
                    title: Text(l10n.editConnectionProfile),
                  ),
                ),
                PopupMenuItem(
                  value: _InstanceMenuAction.delete,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.delete_outline,
                      color: colorScheme.error,
                    ),
                    title: Text(
                      l10n.delete,
                      style: TextStyle(color: colorScheme.error),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  void _handleMenuAction(_InstanceMenuAction action) {
    switch (action) {
      case _InstanceMenuAction.settings:
        if (_isBuiltin) {
          _openBuiltinSettings(context);
        } else {
          widget.onOpenRemoteSettings(widget.instance);
        }
      case _InstanceMenuAction.maintenance:
        widget.onOpenRemoteStatus(widget.instance);
      case _InstanceMenuAction.check:
        widget.onCheckStatus(widget.instance);
      case _InstanceMenuAction.edit:
        widget.onEdit(widget.instance);
      case _InstanceMenuAction.delete:
        widget.onDelete(widget.instance);
    }
  }

  String _remoteStatusLabel(AppLocalizations l10n, ConnectionStatus status) {
    return switch (status) {
      ConnectionStatus.disconnected => l10n.disconnected,
      ConnectionStatus.connecting ||
      ConnectionStatus.reconnecting => l10n.connecting,
      ConnectionStatus.connected => l10n.connected,
      ConnectionStatus.failed => l10n.failed,
    };
  }

  String _subtitle(AppLocalizations l10n, String statusLabel) {
    final version = widget.instance.version;
    final versionText = version == null || version.isEmpty
        ? null
        : l10n.aria2Version(version);
    final parts = <String>[
      statusLabel,
      if (!_isBuiltin) widget.instance.rpcUrl,
      ?versionText,
    ];
    return parts.join(' · ');
  }

  Widget _buildStatusIcon(ConnectionStatus status, ColorScheme colorScheme) {
    final (icon, color) = switch (status) {
      ConnectionStatus.disconnected => (
        Icons.link_off,
        colorScheme.onSurfaceVariant,
      ),
      ConnectionStatus.connecting ||
      ConnectionStatus.reconnecting => (Icons.sync, colorScheme.primary),
      ConnectionStatus.connected => (Icons.link, colorScheme.primary),
      ConnectionStatus.failed => (Icons.error_outline, colorScheme.error),
    };
    if (widget.isChecking ||
        status == ConnectionStatus.connecting ||
        status == ConnectionStatus.reconnecting) {
      return const SizedBox(
        width: 40,
        height: 40,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    return Icon(icon, color: color);
  }

  Widget _buildPrimaryAction(AppLocalizations l10n, ConnectionStatus status) {
    final (label, onPressed, busy) = switch (status) {
      ConnectionStatus.disconnected => (
        _isBuiltin ? l10n.builtinEngineStart : l10n.connect,
        true,
        false,
      ),
      ConnectionStatus.connecting || ConnectionStatus.reconnecting => (
        _isBuiltin ? l10n.builtinEngineStarting : l10n.connecting,
        false,
        true,
      ),
      ConnectionStatus.connected => (l10n.disconnect, true, false),
      ConnectionStatus.failed => (l10n.retry, true, false),
    };

    return TextButton(
      onPressed: onPressed
          ? () => widget.onToggleConnection(widget.instance)
          : null,
      child: busy
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 6),
                Text(label),
              ],
            )
          : Text(label),
    );
  }
}
