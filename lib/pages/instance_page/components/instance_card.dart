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
/// action, and the remaining actions as inline icon buttons with tooltips.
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
          const SizedBox(width: 2),
          ..._buildInlineActions(l10n, isConnected),
        ],
      ),
    );
  }

  List<Widget> _buildInlineActions(AppLocalizations l10n, bool isConnected) {
    final checkEnabled = !widget.isChecking;
    if (_isBuiltin) {
      // The built-in engine reports live availability, so a manual check
      // would only repeat what the row and status bar already show.
      return [
        _buildActionButton(
          icon: Icons.settings_outlined,
          tooltip: l10n.settings,
          onPressed: () => _openBuiltinSettings(context),
        ),
      ];
    }
    return [
      _buildActionButton(
        icon: Icons.tune,
        tooltip: l10n.remoteAria2Settings,
        onPressed: isConnected
            ? () => widget.onOpenRemoteSettings(widget.instance)
            : null,
      ),
      _buildActionButton(
        icon: Icons.monitor_heart_outlined,
        tooltip: l10n.remoteStatusMaintenance,
        onPressed: isConnected
            ? () => widget.onOpenRemoteStatus(widget.instance)
            : null,
      ),
      _buildActionButton(
        icon: Icons.wifi_find_outlined,
        tooltip: l10n.check,
        onPressed: checkEnabled
            ? () => widget.onCheckStatus(widget.instance)
            : null,
      ),
      SizedBox(
        height: 20,
        child: VerticalDivider(
          width: 9,
          thickness: 1,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      _buildActionButton(
        icon: Icons.edit_outlined,
        tooltip: l10n.editConnectionProfile,
        onPressed: () => widget.onEdit(widget.instance),
      ),
      _buildActionButton(
        icon: Icons.delete_outline,
        tooltip: l10n.delete,
        onPressed: () => widget.onDelete(widget.instance),
        color: Theme.of(context).colorScheme.error,
      ),
    ];
  }

  Widget _buildActionButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 18, color: color),
      style: _actionButtonStyle,
    );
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
    final (label, icon, onPressed, busy) = switch (status) {
      ConnectionStatus.disconnected => (
        _isBuiltin ? l10n.builtinEngineStart : l10n.connect,
        _isBuiltin ? Icons.play_arrow_rounded : Icons.link,
        true,
        false,
      ),
      ConnectionStatus.connecting || ConnectionStatus.reconnecting => (
        _isBuiltin ? l10n.builtinEngineStarting : l10n.connecting,
        Icons.sync,
        false,
        true,
      ),
      ConnectionStatus.connected => (
        l10n.disconnect,
        _isBuiltin ? Icons.power_settings_new : Icons.link_off,
        true,
        false,
      ),
      ConnectionStatus.failed => (l10n.retry, Icons.refresh, true, false),
    };

    return IconButton(
      tooltip: label,
      onPressed: onPressed
          ? () => widget.onToggleConnection(widget.instance)
          : null,
      icon: busy
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
      style: _actionButtonStyle,
    );
  }

  static final ButtonStyle _actionButtonStyle = IconButton.styleFrom(
    visualDensity: VisualDensity.compact,
    padding: EdgeInsets.zero,
    minimumSize: const Size(32, 32),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
}
