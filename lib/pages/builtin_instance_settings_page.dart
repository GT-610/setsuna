import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../generated/l10n/l10n.dart';
import '../models/aria2_instance.dart';
import '../models/engine_options.dart';
import '../models/settings.dart';
import '../services/builtin_instance_service.dart';
import '../services/instance_manager.dart';
import '../services/settings_service.dart';
import '../utils/logging.dart';
import '../widgets/sized_loading.dart';
import 'components/builtin_settings_apply_hint_card.dart';
import 'components/engine_options_editor.dart';

/// Settings for the built-in aria2 engine.
///
/// Engine fields come from the shared [EngineOptionsEditor]; this page only
/// adds the built-in-only connection, session, log and maintenance entries,
/// plus the save / save-and-apply flow.
class BuiltinInstanceSettingsPage extends StatefulWidget {
  const BuiltinInstanceSettingsPage({super.key});

  @override
  State<BuiltinInstanceSettingsPage> createState() =>
      _BuiltinInstanceSettingsPageState();
}

class _BuiltinInstanceSettingsPageState
    extends State<BuiltinInstanceSettingsPage> {
  static const Set<String> _restartOptionKeys = {
    'bt-load-saved-metadata',
    'listen-port',
    'dht-listen-port',
    'enable-dht6',
  };

  final _logger = taggedLogger('BuiltinInstanceSettingsPage');
  bool _isSaving = false;
  bool _isResettingSession = false;
  bool _didInitializeDraft = false;

  EngineOptions _options = const EngineOptions();
  int _rpcListenPort = 16800;
  String _rpcSecret = '';
  bool _enableUpnp = true;
  String _sessionPath = '';
  String _logPath = '';

  final TextEditingController _rpcPortController = TextEditingController();
  final TextEditingController _rpcSecretController = TextEditingController();
  final TextEditingController _sessionPathController = TextEditingController();
  final TextEditingController _logPathController = TextEditingController();

  bool get _isBusy => _isSaving || _isResettingSession;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInitializeDraft) {
      return;
    }
    _loadDraft(Provider.of<Settings>(context, listen: false));
    _didInitializeDraft = true;
  }

  void _loadDraft(Settings settings) {
    _options = EngineOptions.fromSettings(settings);
    _rpcListenPort = settings.rpcListenPort;
    _rpcSecret = settings.rpcSecret;
    _enableUpnp = settings.enableUpnp;
    _sessionPath = settings.sessionPath;
    _logPath = settings.logPath;
    _rpcPortController.text = _rpcListenPort.toString();
    _rpcSecretController.text = _rpcSecret;
    _sessionPathController.text = _sessionPath;
    _logPathController.text = _logPath;
  }

  @override
  void dispose() {
    _rpcPortController.dispose();
    _rpcSecretController.dispose();
    _sessionPathController.dispose();
    _logPathController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final settings = Provider.of<Settings>(context);

    return PopScope(
      canPop: !_isBusy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.instanceSettings),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _isBusy
                ? null
                : () => _showBackConfirmationDialog(context, settings),
          ),
          actions: [
            TextButton(
              onPressed: _hasChanges(settings) && !_isBusy
                  ? () => _saveSettings(settings)
                  : null,
              child: Text(l10n.save),
            ),
            TextButton(
              onPressed:
                  !_hasChanges(settings) &&
                      !_isBusy &&
                      _effectiveApplyMode(settings) !=
                          BuiltinInstanceApplyMode.none
                  ? () => _applySavedSettings(settings)
                  : null,
              child: Text(l10n.apply),
            ),
            TextButton(
              onPressed:
                  (_hasChanges(settings) ||
                          _effectiveApplyMode(settings) !=
                              BuiltinInstanceApplyMode.none) &&
                      !_isBusy
                  ? () => _saveAndApplySettings(settings)
                  : null,
              child: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: SizedLoading.small,
                    )
                  : Text(l10n.saveAndApply),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: _buildApplyHintCard(settings),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: EngineOptionsEditor(
                    options: _options,
                    enabled: !_isBusy,
                    onChanged: (value) => setState(() => _options = value),
                    onPickDirectory: _pickDownloadDirectory,
                    showSpeedLimits: false,
                    extraConnectionTiles: [
                      _buildRpcPortTile(l10n),
                      _buildRpcSecretTile(l10n),
                    ],
                    extraNetworkTiles: [_buildUpnpTile(l10n)],
                    extraFileTiles: [
                      _buildPathTile(
                        l10n.sessionFilePath,
                        _sessionPathController,
                        helperText: l10n.sessionFilePathTip,
                        onChanged: (value) => setState(() {
                          _sessionPath = value.trim();
                        }),
                      ),
                      _buildPathTile(
                        l10n.logFilePath,
                        _logPathController,
                        helperText: l10n.logFilePathTip,
                        onChanged: (value) => setState(() {
                          _logPath = value.trim();
                        }),
                      ),
                    ],
                    extraMaintenanceTiles: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.restart_alt,
                          color: Theme.of(context).colorScheme.error,
                        ),
                        title: Text(l10n.resetSessionRecord),
                        subtitle: Text(l10n.resetSessionRecordTip),
                        trailing: OutlinedButton(
                          onPressed: _isBusy ? null : _resetSessionRecord,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Theme.of(
                              context,
                            ).colorScheme.error,
                          ),
                          child: Text(l10n.reset),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRpcPortTile(AppLocalizations l10n) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(l10n.rpcListenPort),
      subtitle: Text(l10n.rpcPortDefault),
      trailing: SizedBox(
        width: 96,
        child: TextFormField(
          controller: _rpcPortController,
          enabled: !_isBusy,
          textAlign: TextAlign.end,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (raw) {
            final parsed = int.tryParse(raw.trim());
            if (parsed == null) {
              return;
            }
            setState(() {
              _rpcListenPort = parsed;
            });
          },
        ),
      ),
    );
  }

  Widget _buildRpcSecretTile(AppLocalizations l10n) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(l10n.rpcSecret),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: TextField(
          controller: _rpcSecretController,
          enabled: !_isBusy,
          obscureText: true,
          onChanged: (value) => setState(() => _rpcSecret = value),
          decoration: InputDecoration(
            helperText: l10n.leaveEmptyToDisableSecretAuth,
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: l10n.generateRpcSecret,
            icon: const Icon(Icons.casino_outlined),
            onPressed: _isBusy ? null : _generateRpcSecret,
          ),
          IconButton(
            tooltip: l10n.copyRpcSecret,
            icon: const Icon(Icons.copy_outlined),
            onPressed: _rpcSecret.isEmpty || _isBusy ? null : _copyRpcSecret,
          ),
        ],
      ),
    );
  }

  Widget _buildUpnpTile(AppLocalizations l10n) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(l10n.enableUpnp),
      subtitle: Text(l10n.enableUpnpTip),
      value: _enableUpnp,
      onChanged: _isBusy
          ? null
          : (value) => setState(() => _enableUpnp = value),
    );
  }

  Widget _buildPathTile(
    String title,
    TextEditingController controller, {
    required String helperText,
    required ValueChanged<String> onChanged,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: TextField(
          controller: controller,
          enabled: !_isBusy,
          onChanged: onChanged,
          decoration: InputDecoration(
            helperText: helperText,
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.zero,
          ),
          style: theme.textTheme.bodyMedium,
        ),
      ),
    );
  }

  void _generateRpcSecret() {
    final random = Random.secure();
    final secret = base64UrlEncode(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    setState(() {
      _rpcSecret = secret;
      _rpcSecretController.text = secret;
    });
  }

  Future<void> _copyRpcSecret() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await Clipboard.setData(ClipboardData(text: _rpcSecretController.text));
      _showSettingsSnackBar(l10n.rpcSecretCopied);
    } catch (error, stackTrace) {
      _logger.e('Failed to copy RPC secret', stackTrace: stackTrace);
      _showSettingsSnackBar(l10n.rpcSecretCopyFailed);
    }
  }

  Future<void> _pickDownloadDirectory() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final selected = await FilePicker.platform.getDirectoryPath(
        dialogTitle: l10n.chooseSaveLocation,
        initialDirectory: _options.downloadDir.trim().isEmpty
            ? null
            : _options.downloadDir.trim(),
      );
      if (selected == null || !mounted) {
        return;
      }
      setState(() {
        _options = _options.copyWith(downloadDir: selected);
      });
    } catch (error, stackTrace) {
      _logger.e(
        'Failed to pick the built-in download directory',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        _showSettingsSnackBar(l10n.directorySelectionFailed);
      }
    }
  }

  bool _hasChanges(Settings settings) =>
      _draftApplyMode(settings) != BuiltinInstanceApplyMode.none;

  BuiltinInstanceApplyMode _draftApplyMode(Settings settings) {
    final persisted = EngineOptions.fromSettings(settings);
    final diff = _options.diffFrom(persisted);
    final restartChanged =
        diff.keys.any(_restartOptionKeys.contains) ||
        _rpcListenPort != settings.rpcListenPort ||
        _rpcSecret != settings.rpcSecret ||
        _sessionPath != settings.sessionPath ||
        _logPath != settings.logPath;
    if (restartChanged) {
      return BuiltinInstanceApplyMode.restartRequired;
    }
    // The seeding trio can be stored differently while producing the same
    // runtime options (keepSeeding=true is seed-time 525600 with ratio 0), so
    // the persisted fields are compared separately from the runtime diff.
    final storedSeedChanged =
        _options.keepSeeding != settings.keepSeeding ||
        _options.seedTime != settings.seedTime ||
        EngineOptions.normalizeSeedRatio(_options.seedRatio) !=
            EngineOptions.formatSeedRatio(settings.seedRatio);
    if (diff.isNotEmpty ||
        storedSeedChanged ||
        _enableUpnp != settings.enableUpnp) {
      return BuiltinInstanceApplyMode.liveApply;
    }
    return BuiltinInstanceApplyMode.none;
  }

  BuiltinInstanceApplyMode _effectiveApplyMode(Settings settings) {
    final draftMode = _draftApplyMode(settings);
    final pendingMode = BuiltinInstanceService().pendingApplyMode;
    if (draftMode == BuiltinInstanceApplyMode.restartRequired ||
        pendingMode == BuiltinInstanceApplyMode.restartRequired) {
      return BuiltinInstanceApplyMode.restartRequired;
    }
    if (draftMode == BuiltinInstanceApplyMode.liveApply ||
        pendingMode == BuiltinInstanceApplyMode.liveApply) {
      return BuiltinInstanceApplyMode.liveApply;
    }
    return BuiltinInstanceApplyMode.none;
  }

  Widget _buildApplyHintCard(Settings settings) {
    final l10n = AppLocalizations.of(context)!;
    final applyMode = _effectiveApplyMode(settings);
    final applyMessage = switch (applyMode) {
      BuiltinInstanceApplyMode.liveApply => l10n.settingsApplyLiveHint,
      BuiltinInstanceApplyMode.restartRequired => l10n.settingsApplyRestartHint,
      BuiltinInstanceApplyMode.none => l10n.settingsApplyNoPendingHint,
    };

    return BuiltinSettingsApplyHintCard(
      title: l10n.settingsSaveOnlyHint,
      message: applyMessage,
      restartRequired: applyMode == BuiltinInstanceApplyMode.restartRequired,
    );
  }

  String? _validationMessage(AppLocalizations l10n) {
    final optionsError = _options.validate(allowDhtPortRange: false);
    if (optionsError != null) {
      return engineOptionValidationMessage(l10n, optionsError);
    }
    if (_rpcListenPort < 1024 || _rpcListenPort > 65535) {
      return l10n.engineSettingsRpcPortInvalid;
    }
    return null;
  }

  Future<void> _persistDraft(Settings settings) {
    final options = _options;
    return settings.updateBuiltinInstanceSettings(
      rpcListenPort: _rpcListenPort,
      rpcSecret: _rpcSecret,
      maxConcurrentDownloads: options.maxConcurrentDownloads,
      maxConnectionPerServer: options.maxConnectionPerServer,
      split: options.split,
      continueDownloads: options.continueDownloads,
      downloadDir: options.downloadDir.trim(),
      maxOverallDownloadLimit: options.maxOverallDownloadLimitKbps,
      maxOverallUploadLimit: options.maxOverallUploadLimitKbps,
      btSaveMetadata: options.btSaveMetadata,
      btForceEncryption: options.btRequireCrypto,
      btLoadSavedMetadata: options.btLoadSavedMetadata,
      keepSeeding: options.keepSeeding,
      seedRatio: EngineOptions.parseSeedRatio(options.seedRatio) ?? 1.0,
      seedTime: options.seedTime,
      btListenPort: options.btListenPort.trim(),
      btTracker: options.btTracker,
      btExcludeTracker: options.btExcludeTracker,
      proxyEnabled: options.proxyEnabled,
      allProxy: options.allProxy,
      noProxy: options.noProxy,
      dhtListenPort:
          int.tryParse(options.dhtListenPort.trim()) ?? settings.dhtListenPort,
      enableDht6: options.enableDht6,
      enableUpnp: _enableUpnp,
      sessionPath: _sessionPath,
      logPath: _logPath,
      autoFileRenaming: options.autoFileRenaming,
      allowOverwrite: options.allowOverwrite,
      userAgent: options.userAgent,
    );
  }

  Future<bool> _saveSettings(Settings settings) async {
    final l10n = AppLocalizations.of(context)!;
    final error = _validationMessage(l10n);
    if (error != null) {
      _showSettingsSnackBar(error, backgroundColor: Colors.red);
      return false;
    }

    final applyMode = _draftApplyMode(settings);
    setState(() {
      _isSaving = true;
    });

    try {
      await _persistDraft(settings);
      if (!mounted) {
        return true;
      }
      _syncDraftFromSettings(settings);
      await _refreshBuiltinInstanceSnapshot();
      if (applyMode != BuiltinInstanceApplyMode.none) {
        BuiltinInstanceService().markPendingApply(applyMode);
      }
      if (!mounted) {
        return true;
      }
      setState(() {
        _isSaving = false;
      });
      _showSettingsSnackBar(l10n.settingsSaved);
      return true;
    } catch (e, stackTrace) {
      _logger.e(
        'Failed to save built-in instance settings',
        error: e,
        stackTrace: stackTrace,
      );
      if (!mounted) {
        return false;
      }
      setState(() {
        _isSaving = false;
      });
      _showSettingsSnackBar(
        l10n.saveSettingsFailed,
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 3),
      );
      return false;
    }
  }

  Future<bool> _saveAndApplySettings(Settings settings) async {
    final l10n = AppLocalizations.of(context)!;
    final error = _validationMessage(l10n);
    if (error != null) {
      _showSettingsSnackBar(error, backgroundColor: Colors.red);
      return false;
    }

    final applyMode = _effectiveApplyMode(settings);
    setState(() {
      _isSaving = true;
    });

    if (_hasChanges(settings)) {
      try {
        await _persistDraft(settings);
        _syncDraftFromSettings(settings);
        await _refreshBuiltinInstanceSnapshot();
      } catch (e, stackTrace) {
        _logger.e(
          'Failed to persist built-in instance settings before applying',
          error: e,
          stackTrace: stackTrace,
        );
        if (!mounted) {
          return false;
        }
        setState(() {
          _isSaving = false;
        });
        _showSettingsSnackBar(
          l10n.saveSettingsFailed,
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        );
        return false;
      }
    }

    await _applyPersistedSettings(
      applyMode: applyMode,
      successMessage: l10n.settingsSavedAppliedSuccess,
    );
    return true;
  }

  Future<void> _applySavedSettings(Settings settings) async {
    final l10n = AppLocalizations.of(context)!;
    final applyMode = _effectiveApplyMode(settings);
    if (applyMode == BuiltinInstanceApplyMode.none) {
      return;
    }
    setState(() {
      _isSaving = true;
    });
    await _applyPersistedSettings(
      applyMode: applyMode,
      successMessage: l10n.settingsSavedAppliedSuccess,
    );
  }

  Future<void> _applyPersistedSettings({
    required BuiltinInstanceApplyMode applyMode,
    required String successMessage,
  }) async {
    final l10n = AppLocalizations.of(context)!;

    if (applyMode == BuiltinInstanceApplyMode.none) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isSaving = false;
      });
      _showSettingsSnackBar(successMessage);
      return;
    }

    if (applyMode == BuiltinInstanceApplyMode.liveApply) {
      final instanceManager = Provider.of<InstanceManager>(
        context,
        listen: false,
      );
      final builtinInstance = instanceManager.getBuiltinInstance();

      if (builtinInstance != null &&
          builtinInstance.status == ConnectionStatus.connected) {
        final settingsService = Provider.of<SettingsService>(
          context,
          listen: false,
        );
        final applied = await settingsService.applySettingsToBuiltin();
        unawaited(BuiltinInstanceService().syncUpnpStateForRunningInstance());
        if (!mounted) {
          return;
        }
        if (applied) {
          BuiltinInstanceService().clearPendingApply(appliedMode: applyMode);
        } else {
          BuiltinInstanceService().markPendingApply(applyMode);
        }
        setState(() {
          _isSaving = false;
        });
        _showSettingsSnackBar(
          applied ? successMessage : l10n.settingsSavedRpcApplyFailed,
          backgroundColor: applied ? null : Colors.orange,
        );
        return;
      }

      BuiltinInstanceService().markPendingApply(applyMode);
      setState(() {
        _isSaving = false;
      });
      _showSettingsSnackBar(
        l10n.settingsSavedApplyWhenConnected,
        backgroundColor: Colors.orange,
      );
      return;
    }

    if (!mounted) {
      return;
    }
    _showProgressDialog(l10n.restartingBuiltinInstance);

    try {
      final instanceManager = Provider.of<InstanceManager>(
        context,
        listen: false,
      );
      final builtinInstance = instanceManager.getBuiltinInstance();
      if (builtinInstance == null) {
        throw Exception(l10n.builtinInstanceMissing);
      }

      BuiltinInstanceService().markPendingApply(applyMode);
      await instanceManager.disconnectInstance(builtinInstance);
      await Future.delayed(const Duration(milliseconds: 500));
      final refreshedBuiltinInstance =
          instanceManager.getBuiltinInstance() ?? builtinInstance;
      final success = await instanceManager.connectInstance(
        refreshedBuiltinInstance,
      );

      if (!mounted) {
        return;
      }
      Navigator.pop(context);

      if (success) {
        BuiltinInstanceService().clearPendingApply(appliedMode: applyMode);
        setState(() {
          _isSaving = false;
        });
        _showSettingsSnackBar(successMessage);
      } else {
        setState(() {
          _isSaving = false;
        });
        _showSettingsSnackBar(
          l10n.settingsSavedRestartFailed,
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        setState(() {
          _isSaving = false;
        });
        _showSettingsSnackBar(
          l10n.settingsSavedRestartFailedWithError('$e'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        );
      }
    }
  }

  Future<void> _refreshBuiltinInstanceSnapshot() async {
    if (!mounted) {
      return;
    }
    final instanceManager = Provider.of<InstanceManager>(
      context,
      listen: false,
    );
    final builtinInstance = instanceManager.getBuiltinInstance();
    await instanceManager.refreshBuiltinInstanceConfig(
      preserveStatus: builtinInstance?.status,
      preserveVersion: builtinInstance?.version,
    );
  }

  void _syncDraftFromSettings(Settings settings) {
    if (!mounted) {
      return;
    }
    setState(() {
      _loadDraft(settings);
    });
  }

  Future<void> _resetSessionRecord() async {
    final l10n = AppLocalizations.of(context)!;
    final sessionPath = BuiltinInstanceService().getEffectiveSessionPath();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.resetSessionRecord),
        content: Text(l10n.resetSessionRecordConfirm(sessionPath)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              l10n.reset,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    final instanceManager = Provider.of<InstanceManager>(
      context,
      listen: false,
    );
    final builtinInstance = instanceManager.getBuiltinInstance();
    if (builtinInstance == null) {
      _showSettingsSnackBar(
        l10n.builtinInstanceMissing,
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 3),
      );
      return;
    }

    final wasConnected =
        builtinInstance.status == ConnectionStatus.connected ||
        builtinInstance.status == ConnectionStatus.reconnecting;

    setState(() {
      _isResettingSession = true;
    });

    if (mounted) {
      _showProgressDialog(l10n.resettingSessionRecord);
    }

    try {
      if (wasConnected) {
        await instanceManager.disconnectInstance(builtinInstance);
      }

      final removedExistingFile = await BuiltinInstanceService()
          .resetSessionFile();

      if (wasConnected) {
        await Future.delayed(const Duration(milliseconds: 500));
        final refreshedBuiltinInstance =
            instanceManager.getBuiltinInstance() ?? builtinInstance;
        final reconnected = await instanceManager.connectInstance(
          refreshedBuiltinInstance,
        );

        if (!mounted) {
          return;
        }
        Navigator.pop(context);
        setState(() {
          _isResettingSession = false;
        });
        _showSettingsSnackBar(
          reconnected
              ? (removedExistingFile
                    ? l10n.sessionRecordResetSuccess
                    : l10n.sessionRecordAlreadyClean)
              : l10n.sessionRecordResetReconnectFailed,
          backgroundColor: reconnected ? null : Colors.orange,
          duration: Duration(seconds: reconnected ? 2 : 3),
        );
        return;
      }

      if (!mounted) {
        return;
      }
      Navigator.pop(context);
      setState(() {
        _isResettingSession = false;
      });
      _showSettingsSnackBar(
        removedExistingFile
            ? l10n.sessionRecordResetSuccess
            : l10n.sessionRecordAlreadyClean,
      );
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        setState(() {
          _isResettingSession = false;
        });
        _showSettingsSnackBar(
          l10n.sessionRecordResetFailedWithError('$e'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        );
      }
    }
  }

  void _showSettingsSnackBar(
    String message, {
    Color? backgroundColor,
    Duration duration = const Duration(seconds: 2),
  }) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: duration,
        behavior: SnackBarBehavior.floating,
        backgroundColor: backgroundColor,
      ),
    );
  }

  void _showProgressDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        content: Row(
          children: [
            SizedLoading.medium,
            const SizedBox(width: 16),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
  }

  void _showBackConfirmationDialog(BuildContext context, Settings settings) {
    final l10n = AppLocalizations.of(context)!;
    if (!_hasChanges(settings)) {
      Navigator.pop(context);
      return;
    }

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.leavePage),
        content: Text(l10n.unsavedChangesPrompt),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              final saved = await _saveAndApplySettings(settings);
              if (saved && mounted) {
                Navigator.pop(this.context);
              }
            },
            child: Text(l10n.saveAndApply),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              final saved = await _saveSettings(settings);
              if (saved && mounted) {
                Navigator.pop(this.context);
              }
            },
            child: Text(l10n.save),
          ),
          TextButton(
            onPressed: _isBusy
                ? null
                : () {
                    Navigator.pop(dialogContext);
                    Navigator.pop(this.context);
                  },
            child: Text(l10n.discard),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.cancel),
          ),
        ],
      ),
    );
  }
}
