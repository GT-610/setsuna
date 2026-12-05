import 'package:flutter/material.dart';

import '../generated/l10n/l10n.dart';
import '../models/aria2_instance.dart';
import '../models/engine_options.dart';
import '../services/aria2_rpc_client.dart';
import '../widgets/sized_loading.dart';
import 'components/engine_options_editor.dart';

/// Edits the aria2 global options of a connected remote instance.
///
/// The fields, validation and layout come from [EngineOptionsEditor], the
/// same widget used by the built-in instance, so both engines expose one
/// definition per option.
class RemoteInstanceSettingsPage extends StatefulWidget {
  final Aria2Instance instance;

  const RemoteInstanceSettingsPage({super.key, required this.instance});

  @override
  State<RemoteInstanceSettingsPage> createState() =>
      _RemoteInstanceSettingsPageState();
}

class _RemoteInstanceSettingsPageState
    extends State<RemoteInstanceSettingsPage> {
  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasLoaded = false;
  String? _loadError;

  EngineOptions _options = const EngineOptions();
  EngineOptions _baseline = const EngineOptions();

  @override
  void initState() {
    super.initState();
    _loadRemoteOptions();
  }

  bool get _hasChanges => _options.diffFrom(_baseline).isNotEmpty;

  Future<void> _loadRemoteOptions() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    final client = Aria2RpcClient(widget.instance);
    try {
      final raw = await client.getGlobalOption();
      if (!mounted) {
        return;
      }
      final normalized = <String, String>{
        for (final entry in raw.entries)
          entry.key: entry.value?.toString() ?? '',
      };
      final options = EngineOptions.fromGlobalOptions(normalized);
      setState(() {
        _options = options;
        _baseline = options;
        _isLoading = false;
        _hasLoaded = true;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLoading = false;
        _hasLoaded = false;
        _loadError = '$error';
      });
    } finally {
      await client.close();
    }
  }

  Future<void> _saveRemoteSettings() async {
    final l10n = AppLocalizations.of(context)!;
    final validationError = _options.validate();
    if (validationError != null) {
      _showSnackBar(
        engineOptionValidationMessage(l10n, validationError),
        backgroundColor: Theme.of(context).colorScheme.error,
      );
      return;
    }

    final changedOptions = _options.diffFrom(_baseline);
    if (changedOptions.isEmpty) {
      _showSnackBar(l10n.remoteSettingsNoChanges);
      return;
    }

    setState(() {
      _isSaving = true;
    });

    final client = Aria2RpcClient(widget.instance);
    try {
      final result = await client.setGlobalOption(changedOptions);
      if (!mounted) {
        return;
      }
      if (!result) {
        _showSnackBar(
          l10n.remoteSettingsSaveFailed,
          backgroundColor: Theme.of(context).colorScheme.error,
        );
        return;
      }
      setState(() {
        _baseline = _options;
      });
      _showSnackBar(l10n.remoteSettingsSaved);
    } catch (error) {
      if (mounted) {
        _showSnackBar(
          l10n.remoteSettingsSaveFailedWithError('$error'),
          backgroundColor: Theme.of(context).colorScheme.error,
        );
      }
    } finally {
      await client.close();
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  void _showSnackBar(String message, {Color? backgroundColor}) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: backgroundColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final canSave = _hasLoaded && !_isLoading && !_isSaving && _hasChanges;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.remoteAria2Settings),
        actions: [
          TextButton(
            onPressed: canSave ? _saveRemoteSettings : null,
            child: _isSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: SizedLoading.small,
                  )
                : Text(l10n.save),
          ),
        ],
      ),
      body: _buildBody(l10n),
    );
  }

  Widget _buildBody(AppLocalizations l10n) {
    final theme = Theme.of(context);

    if (widget.instance.status != ConnectionStatus.connected) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.remoteSettingsRequiresConnectedInstance,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (_isLoading) {
      return const Center(child: SizedLoading.medium);
    }

    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 48,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.remoteSettingsLoadFailedWithError(_loadError!),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _loadRemoteOptions,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.retry),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  const Icon(Icons.dns_outlined, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${widget.instance.name} · ${widget.instance.rpcUrl}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: EngineOptionsEditor(
                options: _options,
                enabled: !_isSaving,
                onChanged: (value) => setState(() => _options = value),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
