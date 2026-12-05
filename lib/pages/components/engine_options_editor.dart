import 'package:flutter/material.dart';

import '../../generated/l10n/l10n.dart';
import '../../models/engine_options.dart';
import '../../widgets/instant_tab_view.dart';
import '../../widgets/section_title.dart';

/// Edits the shared [EngineOptions] with native Material 3 tiles.
///
/// The built-in and remote instance pages both embed this widget, so an
/// option is labelled, validated and rendered the same way everywhere. The
/// three tabs mirror the engine's own grouping: transfer, BitTorrent/network
/// and files/maintenance.
class EngineOptionsEditor extends StatefulWidget {
  const EngineOptionsEditor({
    super.key,
    required this.options,
    required this.onChanged,
    this.enabled = true,
    this.onPickDirectory,
    this.showFileOptions = true,
    this.showSpeedLimits = true,
    this.extraConnectionTiles = const [],
    this.extraNetworkTiles = const [],
    this.extraFileTiles = const [],
    this.extraMaintenanceTiles = const [],
  });

  final EngineOptions options;
  final ValueChanged<EngineOptions> onChanged;
  final bool enabled;

  /// When provided, the directory tile offers a folder picker button.
  final VoidCallback? onPickDirectory;

  /// Hides `auto-file-renaming`/`allow-overwrite` for engines that already
  /// manage those options elsewhere.
  final bool showFileOptions;

  /// The built-in engine edits its limits in the app speed-limit settings, so
  /// it hides the duplicate speed fields here. Remote engines keep them.
  final bool showSpeedLimits;

  /// Built-in-only tiles: RPC connection, UPnP, session/log paths, reset.
  final List<Widget> extraConnectionTiles;
  final List<Widget> extraNetworkTiles;
  final List<Widget> extraFileTiles;
  final List<Widget> extraMaintenanceTiles;

  @override
  State<EngineOptionsEditor> createState() => _EngineOptionsEditorState();
}

class _EngineOptionsEditorState extends State<EngineOptionsEditor> {
  late EngineOptions _value = widget.options;

  final _downloadDirController = TextEditingController();
  final _seedRatioController = TextEditingController();
  final _btListenPortController = TextEditingController();
  final _dhtListenPortController = TextEditingController();
  final _btTrackerController = TextEditingController();
  final _btExcludeTrackerController = TextEditingController();
  final _allProxyController = TextEditingController();
  final _noProxyController = TextEditingController();
  final _userAgentController = TextEditingController();

  List<TextEditingController> get _controllers => [
    _downloadDirController,
    _seedRatioController,
    _btListenPortController,
    _dhtListenPortController,
    _btTrackerController,
    _btExcludeTrackerController,
    _allProxyController,
    _noProxyController,
    _userAgentController,
  ];

  @override
  void initState() {
    super.initState();
    _syncControllers(_value);
    for (final controller in _controllers) {
      controller.addListener(_handleTextChanged);
    }
  }

  @override
  void didUpdateWidget(covariant EngineOptionsEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.options != oldWidget.options && widget.options != _value) {
      _value = widget.options;
      _syncControllers(_value);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  bool _syncingControllers = false;

  void _syncControllers(EngineOptions options) {
    _syncingControllers = true;
    _setText(_downloadDirController, options.downloadDir);
    _setText(_seedRatioController, options.seedRatio);
    _setText(_btListenPortController, options.btListenPort);
    _setText(_dhtListenPortController, options.dhtListenPort);
    _setText(_btTrackerController, options.btTracker);
    _setText(_btExcludeTrackerController, options.btExcludeTracker);
    _setText(_allProxyController, options.allProxy);
    _setText(_noProxyController, options.noProxy);
    _setText(_userAgentController, options.userAgent);
    _syncingControllers = false;
  }

  void _setText(TextEditingController controller, String value) {
    if (controller.text == value) {
      return;
    }
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _handleTextChanged() {
    if (!mounted || _syncingControllers) {
      return;
    }
    _emit(_readTextFields(_value));
  }

  EngineOptions _readTextFields(EngineOptions base) {
    return base.copyWith(
      downloadDir: _downloadDirController.text,
      seedRatio: _seedRatioController.text,
      btListenPort: _btListenPortController.text,
      dhtListenPort: _dhtListenPortController.text,
      btTracker: _btTrackerController.text,
      btExcludeTracker: _btExcludeTrackerController.text,
      allProxy: _allProxyController.text,
      noProxy: _noProxyController.text,
      userAgent: _userAgentController.text,
    );
  }

  void _emit(EngineOptions next) {
    setState(() {
      _value = next;
    });
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return DefaultTabController(
      length: 3,
      child: Builder(
        builder: (context) {
          final controller = DefaultTabController.of(context);
          return Column(
            children: [
              TabBar(
                controller: controller,
                dividerHeight: 0,
                tabAlignment: TabAlignment.start,
                isScrollable: true,
                tabs: [
                  Tab(text: l10n.connectionTransferTab),
                  Tab(text: l10n.btNetworkTab),
                  Tab(text: l10n.filesMaintenanceTab),
                ],
              ),
              Expanded(
                child: InstantTabView(
                  controller: controller,
                  children: [
                    _buildTab(l10n, [
                      if (widget.extraConnectionTiles.isNotEmpty)
                        _section(
                          l10n.connectionSection,
                          widget.extraConnectionTiles,
                        ),
                      _section(l10n.transferSection, _transferTiles(l10n)),
                      if (widget.showSpeedLimits)
                        _section(l10n.speedLimits, _speedTiles(l10n)),
                    ]),
                    _buildTab(l10n, [
                      _section(l10n.btPtSection, _btTiles(l10n)),
                      _section(l10n.networkSection, _networkTiles(l10n)),
                    ]),
                    _buildTab(l10n, [
                      _section(l10n.filesSection, _fileTiles(l10n)),
                      if (widget.extraMaintenanceTiles.isNotEmpty)
                        _section(
                          l10n.maintenance,
                          widget.extraMaintenanceTiles,
                        ),
                    ]),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTab(AppLocalizations l10n, List<Widget> sections) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: sections,
      ),
    );
  }

  Widget _section(String title, List<Widget> tiles) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(title),
          for (var index = 0; index < tiles.length; index++) ...[
            if (index > 0) const Divider(height: 1),
            tiles[index],
          ],
        ],
      ),
    );
  }

  List<Widget> _transferTiles(AppLocalizations l10n) {
    final enabled = widget.enabled;
    return [
      _buildDirectoryTile(l10n, enabled),
      _buildIntTile(
        l10n.maxConcurrentDownloads,
        value: _value.maxConcurrentDownloads,
        min: EngineOptions.minConcurrentDownloadsLimit,
        max: EngineOptions.maxConcurrentDownloadsLimit,
        enabled: enabled,
        onChanged: (value) =>
            _emit(_value.copyWith(maxConcurrentDownloads: value)),
      ),
      _buildIntTile(
        l10n.maxConnectionPerServer,
        value: _value.maxConnectionPerServer,
        min: EngineOptions.minConnectionsPerServerLimit,
        max: EngineOptions.maxConnectionsPerServerLimit,
        enabled: enabled,
        onChanged: (value) =>
            _emit(_value.copyWith(maxConnectionPerServer: value)),
      ),
      _buildIntTile(
        l10n.splitCount,
        value: _value.split,
        min: EngineOptions.minSplitLimit,
        max: EngineOptions.maxSplitLimit,
        enabled: enabled,
        onChanged: (value) => _emit(_value.copyWith(split: value)),
      ),
      _buildSwitchTile(
        l10n.continueUnfinishedDownloads,
        _value.continueDownloads,
        enabled,
        (value) => _emit(_value.copyWith(continueDownloads: value)),
      ),
    ];
  }

  List<Widget> _speedTiles(AppLocalizations l10n) {
    final enabled = widget.enabled;
    return [
      _buildIntTile(
        l10n.maxOverallDownloadLimit,
        value: _value.maxOverallDownloadLimitKbps,
        min: 0,
        max: EngineOptions.maxSpeedLimitKbps,
        enabled: enabled,
        helperText: l10n.downloadLimitTip,
        onChanged: (value) =>
            _emit(_value.copyWith(maxOverallDownloadLimitKbps: value)),
      ),
      _buildIntTile(
        l10n.maxOverallUploadLimit,
        value: _value.maxOverallUploadLimitKbps,
        min: 0,
        max: EngineOptions.maxSpeedLimitKbps,
        enabled: enabled,
        helperText: l10n.uploadLimitTip,
        onChanged: (value) =>
            _emit(_value.copyWith(maxOverallUploadLimitKbps: value)),
      ),
    ];
  }

  List<Widget> _btTiles(AppLocalizations l10n) {
    final enabled = widget.enabled;
    return [
      _buildSwitchTile(
        l10n.saveBtMetadata,
        _value.btSaveMetadata,
        enabled,
        (value) => _emit(_value.copyWith(btSaveMetadata: value)),
      ),
      _buildSwitchTile(
        l10n.loadSavedBtMetadata,
        _value.btLoadSavedMetadata,
        enabled,
        (value) => _emit(_value.copyWith(btLoadSavedMetadata: value)),
      ),
      _buildSwitchTile(
        l10n.forceBtEncryption,
        _value.btRequireCrypto,
        enabled,
        (value) => _emit(_value.copyWith(btRequireCrypto: value)),
      ),
      _buildSwitchTile(
        l10n.keepSeedingAfterCompletion,
        _value.keepSeeding,
        enabled,
        (value) => _emit(_value.copyWith(keepSeeding: value)),
      ),
      if (!_value.keepSeeding) ...[
        _buildTextTile(
          l10n.seedRatio,
          _seedRatioController,
          enabled: enabled,
          helperText: l10n.seedingRatioTip,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        _buildIntTile(
          l10n.seedTimeMinutes,
          value: _value.seedTime,
          min: 0,
          max: EngineOptions.maxSeedTimeMinutes,
          enabled: enabled,
          helperText: l10n.seedingTimeTip,
          onChanged: (value) => _emit(_value.copyWith(seedTime: value)),
        ),
      ],
      _buildTextTile(
        l10n.btListenPort,
        _btListenPortController,
        enabled: enabled,
        helperText: l10n.btListenPortTip,
      ),
      _buildTextTile(
        l10n.dhtListenPort,
        _dhtListenPortController,
        enabled: enabled,
      ),
      _buildSwitchTile(
        l10n.enableDht6,
        _value.enableDht6,
        enabled,
        (value) => _emit(_value.copyWith(enableDht6: value)),
      ),
      _buildTrackerTile(l10n.btTrackerServers, _btTrackerController, enabled),
      _buildTrackerTile(
        l10n.excludedTrackers,
        _btExcludeTrackerController,
        enabled,
      ),
    ];
  }

  List<Widget> _networkTiles(AppLocalizations l10n) {
    final enabled = widget.enabled;
    return [
      _buildSwitchTile(
        l10n.enableProxy,
        _value.proxyEnabled,
        enabled,
        (value) => _emit(_value.copyWith(proxyEnabled: value)),
        helperText: l10n.enableProxyTip,
      ),
      _buildTextTile(
        l10n.globalProxy,
        _allProxyController,
        enabled: enabled && _value.proxyEnabled,
        helperText: l10n.exampleProxy,
      ),
      _buildTextTile(
        l10n.noProxyHosts,
        _noProxyController,
        enabled: enabled && _value.proxyEnabled,
        helperText: l10n.multipleHostsComma,
      ),
      ...widget.extraNetworkTiles,
    ];
  }

  List<Widget> _fileTiles(AppLocalizations l10n) {
    final enabled = widget.enabled;
    return [
      if (widget.showFileOptions) ...[
        _buildSwitchTile(
          l10n.autoRenameFiles,
          _value.autoFileRenaming,
          enabled,
          (value) => _emit(_value.copyWith(autoFileRenaming: value)),
        ),
        _buildSwitchTile(
          l10n.allowOverwrite,
          _value.allowOverwrite,
          enabled,
          (value) => _emit(_value.copyWith(allowOverwrite: value)),
        ),
      ],
      _buildTextTile(l10n.userAgent, _userAgentController, enabled: enabled),
      ...widget.extraFileTiles,
    ];
  }

  Widget _buildDirectoryTile(AppLocalizations l10n, bool enabled) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(l10n.defaultDownloadDir),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: TextField(
          controller: _downloadDirController,
          enabled: enabled,
          decoration: const InputDecoration(
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.zero,
          ),
          style: theme.textTheme.bodyMedium,
        ),
      ),
      trailing: widget.onPickDirectory == null
          ? null
          : IconButton(
              tooltip: l10n.chooseSaveLocation,
              icon: const Icon(Icons.folder_open),
              onPressed: enabled ? widget.onPickDirectory : null,
            ),
    );
  }

  Widget _buildSwitchTile(
    String title,
    bool value,
    bool enabled,
    ValueChanged<bool> onChanged, {
    String helperText = '',
  }) {
    final theme = Theme.of(context);
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: helperText.isEmpty
          ? null
          : Text(
              helperText,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
      value: value,
      onChanged: enabled ? onChanged : null,
    );
  }

  Widget _buildIntTile(
    String title, {
    required int value,
    required int min,
    required int max,
    required bool enabled,
    required ValueChanged<int> onChanged,
    String helperText = '',
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: helperText.isEmpty ? null : Text(helperText),
      trailing: SizedBox(
        width: 96,
        child: _EngineNumberField(
          value: value,
          min: min,
          max: max,
          enabled: enabled,
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _buildTextTile(
    String title,
    TextEditingController controller, {
    required bool enabled,
    String helperText = '',
    TextInputType keyboardType = TextInputType.text,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: TextField(
          controller: controller,
          enabled: enabled,
          keyboardType: keyboardType,
          decoration: InputDecoration(
            helperText: helperText.isEmpty ? null : helperText,
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.zero,
          ),
          style: theme.textTheme.bodyMedium,
        ),
      ),
    );
  }

  /// Trackers are comma/newline separated strings; a text tile is enough for
  /// editing here and avoids a second bespoke list widget per page.
  Widget _buildTrackerTile(
    String title,
    TextEditingController controller,
    bool enabled,
  ) {
    return _buildTextTile(
      title,
      controller,
      enabled: enabled,
      helperText: AppLocalizations.of(context)!.multipleHostsComma,
    );
  }
}

/// Localized message for a failed [EngineOptions.validate] result.
String engineOptionValidationMessage(
  AppLocalizations l10n,
  EngineOptionsValidationError error,
) {
  return switch (error) {
    EngineOptionsValidationError.downloadDirRequired =>
      l10n.engineSettingsDownloadDirRequired,
    EngineOptionsValidationError.seedRatioInvalid =>
      l10n.engineSettingsSeedRatioInvalid,
    EngineOptionsValidationError.btListenPortRequired =>
      l10n.engineSettingsBtPortRequired,
    EngineOptionsValidationError.btListenPortInvalid =>
      l10n.engineSettingsBtPortInvalid,
    EngineOptionsValidationError.dhtListenPortRequired =>
      l10n.engineSettingsDhtPortRequired,
    EngineOptionsValidationError.dhtListenPortInvalid =>
      l10n.engineSettingsDhtPortInvalid,
    EngineOptionsValidationError.dhtListenPortRangeNotSupported =>
      l10n.engineSettingsDhtPortSingleInvalid,
  };
}

/// A compact numeric field that only reports in-range values while the user
/// types, and re-syncs from [value] when it changes externally.
class _EngineNumberField extends StatefulWidget {
  const _EngineNumberField({
    required this.value,
    required this.min,
    required this.max,
    required this.enabled,
    required this.onChanged,
  });

  final int value;
  final int min;
  final int max;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  State<_EngineNumberField> createState() => _EngineNumberFieldState();
}

class _EngineNumberFieldState extends State<_EngineNumberField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value.toString(),
  );
  final FocusNode _focusNode = FocusNode();
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChanged);
  }

  /// Leaves the field showing the value the draft actually holds: out-of-range
  /// text is reverted, in-range text that was never emitted (for example when
  /// the user typed and immediately left) is committed.
  void _handleFocusChanged() {
    if (_focusNode.hasFocus) {
      return;
    }
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null || parsed < widget.min || parsed > widget.max) {
      _setText(widget.value.toString());
      if (_invalid) {
        setState(() => _invalid = false);
      }
      return;
    }
    if (parsed != widget.value) {
      widget.onChanged(parsed);
    }
    if (_invalid) {
      setState(() => _invalid = false);
    }
  }

  void _setText(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  void didUpdateWidget(covariant _EngineNumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value && !_focusNode.hasFocus) {
      final text = widget.value.toString();
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleChanged(String raw) {
    final parsed = int.tryParse(raw.trim());
    final invalid =
        parsed == null || parsed < widget.min || parsed > widget.max;
    if (invalid != _invalid) {
      setState(() => _invalid = invalid);
    }
    if (invalid) {
      return;
    }
    widget.onChanged(parsed);
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      focusNode: _focusNode,
      enabled: widget.enabled,
      textAlign: TextAlign.end,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        isDense: true,
        border: const OutlineInputBorder(),
        errorText: _invalid ? '' : null,
        errorStyle: const TextStyle(fontSize: 0, height: 0),
      ),
      onChanged: _handleChanged,
    );
  }
}
