import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../generated/l10n/l10n.dart';
import '../../../models/aria2_instance.dart';
import '../../../services/protocol_integration_service.dart';
import '../../../utils/logging.dart';
import '../utils/add_task_options.dart';
import 'directory_picker.dart';

const pauseMetadataOptionKey = 'pause-metadata';

class AddTaskDialog extends StatefulWidget {
  final List<Aria2Instance> targetInstances;
  final String? defaultTargetInstanceId;
  final String? initialUri;
  final String? initialTorrentFilePath;
  final String? initialMetalinkFilePath;
  final bool initialShowDownloadsAfterAdd;
  final Future<bool> Function(
    String taskType,
    String uri,
    String downloadDir,
    String? fileContent,
    String targetInstanceId,
    Map<String, dynamic> taskOptions,
    bool showDownloadsAfterAdd,
  )
  onAddTask;

  const AddTaskDialog({
    super.key,
    required this.targetInstances,
    required this.defaultTargetInstanceId,
    this.initialUri,
    this.initialTorrentFilePath,
    this.initialMetalinkFilePath,
    required this.initialShowDownloadsAfterAdd,
    required this.onAddTask,
  });

  @override
  State<AddTaskDialog> createState() => _AddTaskDialogState();
}

class _AddTaskDialogState extends State<AddTaskDialog> with Loggable {
  String saveLocation = '';
  final TextEditingController uriController = TextEditingController();
  final TextEditingController outputFileNameController =
      TextEditingController();
  final TextEditingController splitController = TextEditingController();
  final TextEditingController userAgentController = TextEditingController();
  final TextEditingController authorizationController = TextEditingController();
  final TextEditingController refererController = TextEditingController();
  final TextEditingController cookieController = TextEditingController();
  final TextEditingController proxyController = TextEditingController();

  bool _isSubmitting = false;
  bool _hasAttemptedClipboardAutofill = false;
  bool continueDownloads = true;
  bool autoFileRenaming = true;
  bool allowOverwrite = false;
  bool showDownloadsAfterAdd = false;
  bool selectFilesAfterMetadata = false;
  String? selectedTorrentFilePath;
  String? selectedMetalinkFilePath;
  late String? _selectedTargetInstanceId;
  String? _lastAppliedInstanceDirectory;

  @override
  void initState() {
    super.initState();
    _selectedTargetInstanceId =
        widget.defaultTargetInstanceId ??
        (widget.targetInstances.isNotEmpty
            ? widget.targetInstances.first.id
            : null);
    showDownloadsAfterAdd = widget.initialShowDownloadsAfterAdd;

    if (widget.initialUri != null && widget.initialUri!.trim().isNotEmpty) {
      uriController.text = widget.initialUri!.trim();
    }
    if (widget.initialTorrentFilePath != null &&
        widget.initialTorrentFilePath!.trim().isNotEmpty) {
      selectedTorrentFilePath = widget.initialTorrentFilePath!.trim();
    }
    if (widget.initialMetalinkFilePath != null &&
        widget.initialMetalinkFilePath!.trim().isNotEmpty) {
      selectedMetalinkFilePath = widget.initialMetalinkFilePath!.trim();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_maybeAutofillUriFromClipboard());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_syncSaveLocationFromSelectedTarget(force: true));
    });
  }

  @override
  void dispose() {
    uriController.dispose();
    outputFileNameController.dispose();
    splitController.dispose();
    userAgentController.dispose();
    authorizationController.dispose();
    refererController.dispose();
    cookieController.dispose();
    proxyController.dispose();
    super.dispose();
  }

  String get _currentTaskType => selectedTorrentFilePath != null
      ? 'torrent'
      : selectedMetalinkFilePath != null
      ? 'metalink'
      : 'uri';

  Map<String, dynamic>? _buildTaskOptions(AppLocalizations l10n) {
    try {
      return buildAria2TaskOptions(
        AddTaskOptionsData(
          outputFileName: outputFileNameController.text,
          split: splitController.text,
          userAgent: userAgentController.text,
          referer: refererController.text,
          cookie: cookieController.text,
          authorization: authorizationController.text,
          allProxy: proxyController.text,
          continueDownloads: continueDownloads,
          autoFileRenaming: autoFileRenaming,
          allowOverwrite: allowOverwrite,
        ),
      );
    } on FormatException {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.addTaskSplitInvalid)));
      return null;
    }
  }

  Future<void> _maybeAutofillUriFromClipboard() async {
    if (_hasAttemptedClipboardAutofill ||
        selectedTorrentFilePath != null ||
        selectedMetalinkFilePath != null ||
        (widget.initialUri != null && widget.initialUri!.trim().isNotEmpty) ||
        uriController.text.trim().isNotEmpty) {
      return;
    }

    _hasAttemptedClipboardAutofill = true;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final clipboardText = data?.text?.trim();
      if (clipboardText == null || clipboardText.isEmpty) {
        return;
      }

      final normalized = _normalizeUriInput(
        clipboardText,
        showThunderWarning: false,
      );
      if (normalized == null ||
          normalized.isEmpty ||
          !mounted ||
          uriController.text.trim().isNotEmpty) {
        return;
      }

      setState(() {
        uriController.text = normalized;
      });
    } catch (e, stackTrace) {
      this.e(
        'Failed to autofill add task URI from clipboard',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  String? _normalizeUriInput(
    String rawValue, {
    required bool showThunderWarning,
  }) {
    final lines = rawValue
        .split(RegExp(r'[\r\n]+'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      return null;
    }

    final protocolService = ProtocolIntegrationService();
    final normalizedLines = <String>[];
    var hasRecognizedUri = false;
    var hasInvalidThunder = false;

    for (final line in lines) {
      final normalized = protocolService.normalizeIncomingUri(line);
      if (normalized != null) {
        normalizedLines.add(normalized);
        hasRecognizedUri = true;
        continue;
      }

      final parsed = Uri.tryParse(line);
      if (parsed != null && parsed.hasScheme) {
        if (parsed.scheme.toLowerCase() == 'thunder') {
          hasInvalidThunder = true;
          continue;
        }
        normalizedLines.add(line);
        hasRecognizedUri = true;
      }
    }

    if (hasInvalidThunder && showThunderWarning && mounted) {
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.thunderLinkNormalizationFailed)),
      );
    }

    if (!hasRecognizedUri || normalizedLines.isEmpty) {
      return null;
    }

    return normalizedLines.join('\n');
  }

  Future<void> _pasteFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final clipboardText = data?.text;
      if (clipboardText == null || clipboardText.isEmpty) {
        return;
      }

      final normalized = _normalizeUriInput(
        clipboardText,
        showThunderWarning: true,
      );
      if (normalized == null) {
        return;
      }

      setState(() {
        uriController.text = normalized;
      });
    } catch (e, stackTrace) {
      this.e('Failed to paste', error: e, stackTrace: stackTrace);
    }
  }

  Future<void> _selectTorrentFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['torrent'],
        dialogTitle: 'Select torrent file',
      );

      if (result != null) {
        setState(() {
          selectedTorrentFilePath = result.files.single.path;
          selectedMetalinkFilePath = null;
        });
      }
    } catch (e, stackTrace) {
      this.e('Failed to select torrent file', error: e, stackTrace: stackTrace);
    }
  }

  Future<void> _selectMetalinkFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['metalink', 'meta4'],
        dialogTitle: 'Select metalink file',
      );

      if (result != null) {
        setState(() {
          selectedMetalinkFilePath = result.files.single.path;
          selectedTorrentFilePath = null;
        });
      }
    } catch (e, stackTrace) {
      this.e(
        'Failed to select Metalink file',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _submitCurrentTask() async {
    await _submitTask(_currentTaskType);
  }

  Future<void> _syncSaveLocationFromSelectedTarget({
    required bool force,
  }) async {
    final targetInstanceId = _selectedTargetInstanceId;
    if (targetInstanceId == null) {
      return;
    }

    Aria2Instance? targetInstance;
    for (final instance in widget.targetInstances) {
      if (instance.id == targetInstanceId) {
        targetInstance = instance;
        break;
      }
    }

    if (targetInstance == null) {
      return;
    }

    _applyDefaultDirectory(targetInstance.downloadDir.trim(), force: force);
  }

  void _applyDefaultDirectory(String directory, {required bool force}) {
    if (!mounted) {
      return;
    }

    final shouldApply =
        force ||
        saveLocation.trim().isEmpty ||
        saveLocation == _lastAppliedInstanceDirectory;
    if (!shouldApply) {
      return;
    }

    setState(() {
      saveLocation = directory;
      _lastAppliedInstanceDirectory = directory;
    });
  }

  void _stepSplitCount(int delta) {
    final current = int.tryParse(splitController.text.trim()) ?? 64;
    final nextValue = (current + delta).clamp(1, 999);
    setState(() {
      splitController.text = nextValue.toString();
    });
  }

  Future<void> _submitTask(String taskType) async {
    final l10n = AppLocalizations.of(context)!;
    if (_isSubmitting) {
      return;
    }

    final targetInstanceId = _selectedTargetInstanceId;
    if (targetInstanceId == null) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.selectTargetInstanceFirst)));
      }
      return;
    }

    final downloadDir = saveLocation;
    final uri = uriController.text.trim();
    String? fileContent;
    final taskOptions = _buildTaskOptions(l10n);
    if (taskOptions == null) {
      return;
    }
    if (taskType == 'uri' && uri.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.enterOneOrMoreLinks)));
      }
      return;
    }

    if (taskType == 'torrent' && selectedTorrentFilePath == null) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.selectTorrentFile)));
      }
      return;
    }

    if (taskType == 'metalink' && selectedMetalinkFilePath == null) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.selectMetalinkFile)));
      }
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      if (taskType == 'torrent' && selectedTorrentFilePath != null) {
        final file = File(selectedTorrentFilePath!);
        fileContent = base64Encode(await file.readAsBytes());
      } else if (taskType == 'metalink' && selectedMetalinkFilePath != null) {
        final file = File(selectedMetalinkFilePath!);
        fileContent = base64Encode(await file.readAsBytes());
      }

      final inputs = taskType == 'uri'
          ? uri
                .split(RegExp(r'[\r\n]+'))
                .map((line) => line.trim())
                .where((line) => line.isNotEmpty)
                .toList()
          : [uri];
      for (var index = 0; index < inputs.length; index++) {
        final options = <String, dynamic>{...taskOptions};
        if (taskType == 'uri' &&
            selectFilesAfterMetadata &&
            inputs[index].toLowerCase().startsWith('magnet:?')) {
          options[pauseMetadataOptionKey] = 'true';
          options['bt-save-metadata'] = 'true';
        }
        final added = await widget.onAddTask(
          taskType,
          inputs[index],
          downloadDir,
          fileContent,
          targetInstanceId,
          options,
          showDownloadsAfterAdd,
        );
        if (!mounted) return;
        if (!added) return;
        if (taskType == 'uri') {
          // Keep only unsubmitted links so retrying cannot duplicate successes.
          uriController.text = inputs.skip(index + 1).join('\n');
        }
      }
      if (mounted) {
        setState(() => _isSubmitting = false);
        Navigator.pop(context);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  bool get _hasAvailableTargets => widget.targetInstances.isNotEmpty;

  Widget _buildPrimaryContent(AppLocalizations l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: uriController,
          enabled: !_isSubmitting,
          minLines: 3,
          maxLines: 4,
          decoration: InputDecoration(
            labelText: l10n.urlOrMagnetLink,
            hintText: l10n.enterOneOrMoreLinks,
            // A selected torrent/metalink wins over the text field; say so
            // before submission instead of dropping the pasted link silently.
            helperText:
                (selectedTorrentFilePath != null ||
                    selectedMetalinkFilePath != null)
                ? l10n.fileSourceTakesPrecedence
                : null,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            TextButton.icon(
              onPressed: _isSubmitting ? null : _selectTorrentFile,
              icon: const Icon(Icons.file_open),
              label: Text(l10n.selectTorrentFile),
            ),
            TextButton.icon(
              onPressed: _isSubmitting ? null : _selectMetalinkFile,
              icon: const Icon(Icons.file_open),
              label: Text(l10n.selectMetalinkFile),
            ),
            TextButton.icon(
              onPressed: _isSubmitting ? null : _pasteFromClipboard,
              icon: const Icon(Icons.paste),
              label: Text(l10n.pasteFromClipboard),
            ),
          ],
        ),
        if (selectedTorrentFilePath != null)
          _buildSelectedFileRow(
            selectedTorrentFilePath!,
            icon: Icons.file_download_outlined,
            onClear: () => setState(() => selectedTorrentFilePath = null),
          ),
        if (selectedMetalinkFilePath != null)
          _buildSelectedFileRow(
            selectedMetalinkFilePath!,
            icon: Icons.link,
            onClear: () => setState(() => selectedMetalinkFilePath = null),
          ),
      ],
    );
  }

  Widget _buildSelectedFileRow(
    String path, {
    required IconData icon,
    required VoidCallback onClear,
  }) {
    final l10n = AppLocalizations.of(context)!;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(icon),
      title: Text(
        l10n.selectedFile(path.split(Platform.pathSeparator).last),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: IconButton(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        onPressed: _isSubmitting ? null : onClear,
        icon: const Icon(Icons.close),
      ),
    );
  }

  Widget _buildOutputAndSplitFields(AppLocalizations l10n) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final useTwoColumns = constraints.maxWidth >= 480;

        if (!useTwoColumns) {
          return Column(
            children: [
              TextField(
                controller: outputFileNameController,
                enabled: !_isSubmitting,
                decoration: InputDecoration(
                  labelText: l10n.renameOutput,
                  hintText: l10n.renameOutputPlaceholder,
                ),
              ),
              const SizedBox(height: 12),
              _buildSplitStepper(l10n),
            ],
          );
        }

        final splitField = _buildSplitStepper(l10n);
        final outputField = Expanded(
          flex: 3,
          child: TextField(
            controller: outputFileNameController,
            enabled: !_isSubmitting,
            decoration: InputDecoration(
              labelText: l10n.renameOutput,
              hintText: l10n.renameOutputPlaceholder,
            ),
          ),
        );

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [outputField, const SizedBox(width: 12), splitField],
        );
      },
    );
  }

  Widget _buildSplitStepper(AppLocalizations l10n) {
    return SizedBox(
      width: 160,
      child: TextField(
        controller: splitController,
        enabled: !_isSubmitting,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        decoration: InputDecoration(
          labelText: l10n.splitCount,
          suffixIcon: SizedBox(
            width: 36,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: 20,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    splashRadius: 14,
                    onPressed: _isSubmitting ? null : () => _stepSplitCount(1),
                    icon: const Icon(Icons.keyboard_arrow_up, size: 18),
                  ),
                ),
                SizedBox(
                  height: 20,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    splashRadius: 14,
                    onPressed: _isSubmitting ? null : () => _stepSplitCount(-1),
                    icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProxyField(AppLocalizations l10n) {
    return TextField(
      controller: proxyController,
      enabled: !_isSubmitting,
      decoration: InputDecoration(
        labelText: l10n.perTaskProxy,
        hintText: '${l10n.exampleProxy}  ${l10n.perTaskProxyTip}',
      ),
    );
  }

  Widget _buildShowDownloadsAfterAddSwitch(AppLocalizations l10n) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: showDownloadsAfterAdd,
      onChanged: _isSubmitting
          ? null
          : (value) {
              setState(() {
                showDownloadsAfterAdd = value;
              });
            },
      title: Text(l10n.showDownloadsAfterAdd),
      subtitle: Text(l10n.addTaskShowDownloadsAfterAddTip),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
    );
  }

  Widget _buildAdvancedSection(AppLocalizations l10n) {
    return ExpansionTile(
      enabled: !_isSubmitting,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      title: Text(l10n.showAdvancedOptions),
      children: [
        _buildOutputAndSplitFields(l10n),
        const SizedBox(height: 12),
        _buildShowDownloadsAfterAddSwitch(l10n),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: continueDownloads,
          onChanged: _isSubmitting
              ? null
              : (value) => setState(() => continueDownloads = value),
          title: Text(l10n.continueUnfinishedDownloads),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: autoFileRenaming,
          onChanged: _isSubmitting
              ? null
              : (value) => setState(() => autoFileRenaming = value),
          title: Text(l10n.autoRenameFiles),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: allowOverwrite,
          onChanged: _isSubmitting
              ? null
              : (value) => setState(() => allowOverwrite = value),
          title: Text(l10n.allowOverwrite),
        ),
        CheckboxListTile(
          value: selectFilesAfterMetadata,
          onChanged: _isSubmitting
              ? null
              : (value) =>
                    setState(() => selectFilesAfterMetadata = value ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(l10n.selectFilesAfterMetadata),
        ),
        TextField(
          controller: userAgentController,
          enabled: !_isSubmitting,
          decoration: InputDecoration(labelText: l10n.userAgent),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: authorizationController,
          enabled: !_isSubmitting,
          decoration: InputDecoration(labelText: l10n.authorization),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: refererController,
          enabled: !_isSubmitting,
          decoration: InputDecoration(labelText: l10n.referer),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: cookieController,
          enabled: !_isSubmitting,
          decoration: InputDecoration(labelText: l10n.cookie),
        ),
        const SizedBox(height: 12),
        _buildProxyField(l10n),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dialogMaxHeight = (MediaQuery.sizeOf(context).height * 0.78)
        .clamp(360.0, 760.0)
        .toDouble();

    final dialog = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
          unawaited(_submitCurrentTask());
        },
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): () {
          unawaited(_submitCurrentTask());
        },
      },
      child: Focus(
        autofocus: true,
        child: AlertDialog(
          title: Text(l10n.addTaskDialogTitle),
          content: SizedBox(
            width: 560,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: dialogMaxHeight),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Scrollbar(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(right: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildPrimaryContent(l10n),
                            const SizedBox(height: 4),
                            const Divider(),
                            const SizedBox(height: 8),
                            if (!_hasAvailableTargets) ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.errorContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(l10n.noConnectedInstancesAvailable),
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (widget.targetInstances.length > 1) ...[
                              DropdownButtonFormField<String>(
                                initialValue: _selectedTargetInstanceId,
                                decoration: InputDecoration(
                                  labelText: l10n.targetInstance,
                                ),
                                items: widget.targetInstances.map((instance) {
                                  final label =
                                      instance.type == InstanceType.builtin
                                      ? l10n.builtInInstance(instance.name)
                                      : instance.name;
                                  return DropdownMenuItem(
                                    value: instance.id,
                                    child: Text(label),
                                  );
                                }).toList(),
                                onChanged: (value) {
                                  if (_isSubmitting) {
                                    return;
                                  }
                                  setState(() {
                                    _selectedTargetInstanceId = value;
                                  });
                                  unawaited(
                                    _syncSaveLocationFromSelectedTarget(
                                      force: true,
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 8),
                            ],
                            DirectoryPicker(
                              initialDirectory: saveLocation,
                              labelText: l10n.saveLocation,
                              onDirectoryChanged: (newLocation) {
                                if (_isSubmitting) {
                                  return;
                                }
                                setState(() {
                                  saveLocation = newLocation;
                                  _lastAppliedInstanceDirectory = null;
                                });
                              },
                              onError: (error) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(error)),
                                  );
                                }
                              },
                            ),
                            const SizedBox(height: 8),
                            _buildAdvancedSection(l10n),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _isSubmitting
                  ? null
                  : () => Navigator.of(context).pop(),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: _hasAvailableTargets && !_isSubmitting
                  ? () => unawaited(_submitCurrentTask())
                  : null,
              child: Text(MaterialLocalizations.of(context).okButtonLabel),
            ),
          ],
        ),
      ),
    );
    return PopScope(canPop: !_isSubmitting, child: dialog);
  }
}
