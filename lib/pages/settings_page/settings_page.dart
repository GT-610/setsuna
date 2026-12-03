import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../constants/app_branding.dart';
import '../../constants/github_id.dart';
import '../../generated/l10n/l10n.dart';
import '../../models/settings.dart';
import '../../pages/debug_log_page.dart';
import '../../services/clipboard_monitor_service.dart';
import '../../services/protocol_integration_service.dart';
import '../../services/startup_integration_service.dart';
import '../../services/update_check_service.dart';
import '../../utils/logging.dart';
import '../../widgets/app_card.dart';
import '../../widgets/desktop_page_header.dart';
import '../../widgets/section_title.dart';
import '../../widgets/sized_loading.dart';
import '../../widgets/synced_tab_controller.dart';
import '../components/file_category_editor_dialog.dart';
import './components/appearance_dialog.dart';
import './components/speed_limit_card.dart';

enum _SettingsTab { global, system, about }

class _SettingsSection {
  const _SettingsSection({required this.title, required this.child});

  final String title;
  final Widget child;
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.updateCheckService});

  final UpdateCheckService? updateCheckService;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with
        AutomaticKeepAliveClientMixin,
        Loggable,
        SingleTickerProviderStateMixin {
  String _versionLabel = '';
  bool _isLoading = true;
  bool _isCheckingForUpdates = false;
  late final TabController _tabController = SyncedTabController(
    length: _SettingsTab.values.length,
    vsync: this,
  );

  @override
  void initState() {
    super.initState();
    _loadVersionInfo();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadSettings();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      await Provider.of<Settings>(context, listen: false).loadSettings();
    } catch (err) {
      e('Failed to load settings', error: err);
      if (mounted) {
        _showErrorSnackBar(AppLocalizations.of(context)!.loadSettingsFailed);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadVersionInfo() async {
    final packageInfo = await PackageInfo.fromPlatform();
    if (!mounted) {
      return;
    }
    setState(() {
      _versionLabel = _formatVersionLabel(
        version: packageInfo.version,
        buildNumber: packageInfo.buildNumber,
      );
    });
  }

  String _formatVersionLabel({
    required String version,
    required String buildNumber,
  }) {
    final normalizedBuildNumber = buildNumber.trim();
    if (normalizedBuildNumber.isEmpty) {
      return 'v$version';
    }
    return 'v$version (rev $normalizedBuildNumber)';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_isLoading) {
      return const Scaffold(body: Center(child: SizedLoading.medium));
    }

    final settings = Provider.of<Settings>(context);
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      body: Column(
        children: [
          DesktopPageHeader(title: l10n.settings),
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border(
                bottom: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
            child: TabBar(
              controller: _tabController,
              dividerHeight: 0,
              tabAlignment: TabAlignment.start,
              isScrollable: true,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tabs: _SettingsTab.values
                  .map((tab) => Tab(text: _tabTitle(tab, l10n)))
                  .toList(growable: false),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildTabView([
                    _buildBehaviorSection(settings, l10n),
                    _buildSpeedSection(settings, l10n),
                    _buildAppearanceSection(settings, l10n),
                    _buildMaintenanceSection(l10n),
                  ]),
                  _buildTabView([
                    _buildDesktopShellSection(settings, l10n),
                    if (ProtocolIntegrationService().isSupported)
                      _buildProtocolSection(settings, l10n),
                  ]),
                  _buildAboutTabView(l10n),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;

  String _tabTitle(_SettingsTab tab, AppLocalizations l10n) {
    switch (tab) {
      case _SettingsTab.global:
        return l10n.globalSettings;
      case _SettingsTab.system:
        return l10n.systemIntegration;
      case _SettingsTab.about:
        return l10n.about;
    }
  }

  Widget _buildTabView(List<_SettingsSection> sections) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 1440
            ? 3
            : width >= 900
            ? 2
            : 1;
        const gap = 16.0;
        final itemWidth = columns == 1
            ? width
            : (width - (gap * (columns - 1))) / columns;

        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 16),
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            children: sections
                .map(
                  (section) => SizedBox(
                    width: itemWidth,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [SectionTitle(section.title), section.child],
                    ),
                  ),
                )
                .toList(),
          ),
        );
      },
    );
  }

  Widget _buildAboutTabView(AppLocalizations l10n) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: _buildAboutContent(l10n),
    );
  }

  Widget _buildSettingsGroup(List<Widget> children) {
    return Column(
      children: [
        for (final child in children) ...[const SizedBox(height: 4), child],
      ],
    );
  }

  _SettingsSection _buildBehaviorSection(
    Settings settings,
    AppLocalizations l10n,
  ) {
    return _SettingsSection(
      title: l10n.globalSettings,
      child: _buildSettingsGroup([
        _buildSwitchTile(
          title: l10n.taskNotification,
          subtitle: l10n.taskNotificationTip,
          value: settings.taskNotification,
          onChanged: (value) => settings.setTaskNotification(value),
        ),
        _buildSwitchTile(
          title: l10n.skipDeleteConfirm,
          subtitle: l10n.skipDeleteConfirmTip,
          value: settings.skipDeleteConfirm,
          onChanged: (value) => settings.setSkipDeleteConfirm(value),
        ),
        _buildSwitchTile(
          title: l10n.resumeAllOnLaunch,
          subtitle: l10n.resumeAllOnLaunchTip,
          value: settings.resumeAllOnLaunch,
          onChanged: (value) => settings.setResumeAllOnLaunch(value),
        ),
        _buildSwitchTile(
          title: l10n.showDownloadsAfterAdd,
          subtitle: l10n.showDownloadsAfterAddTip,
          value: settings.showDownloadsAfterAdd,
          onChanged: (value) => settings.setShowDownloadsAfterAdd(value),
        ),
        _buildSwitchTile(
          title: l10n.showProgressBar,
          subtitle: l10n.showProgressBarTip,
          value: settings.showProgressBar,
          onChanged: (value) => settings.setShowProgressBar(value),
        ),
        _buildSwitchTile(
          title: l10n.keepAwake,
          subtitle: l10n.keepAwakeTip,
          value: settings.keepAwake,
          onChanged: (value) => settings.setKeepAwake(value),
        ),
        _buildSwitchTile(
          title: l10n.shutdownWhenComplete,
          subtitle: l10n.shutdownWhenCompleteTip,
          value: settings.shutdownWhenComplete,
          onChanged: (value) => settings.setShutdownWhenComplete(value),
        ),
        _buildSwitchTile(
          title: l10n.fileCategoryRouting,
          value: settings.fileCategoryRoutingEnabled,
          onChanged: (value) => settings.setFileCategoryRoutingEnabled(value),
        ),
        _buildTextCardTile(
          title: l10n.fileCategoriesTitle,
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showFileCategoryEditorDialog(context, settings),
        ),
        _buildSwitchTile(
          title: l10n.clipboardMonitorEnabled,
          subtitle: l10n.clipboardMonitorEnabledTip,
          value: settings.clipboardMonitorEnabled,
          onChanged: (value) => settings.setClipboardMonitorEnabled(value),
        ),
        if (settings.clipboardMonitorEnabled)
          _buildClipboardSchemeSelector(settings),
      ]),
    );
  }

  _SettingsSection _buildSpeedSection(
    Settings settings,
    AppLocalizations l10n,
  ) {
    return _SettingsSection(
      title: l10n.speedLimits,
      child: SpeedLimitCard(settings: settings),
    );
  }

  _SettingsSection _buildAppearanceSection(
    Settings settings,
    AppLocalizations l10n,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return _SettingsSection(
      title: l10n.appearance,
      child: _buildSettingsGroup([
        _buildTextCardTile(
          title: l10n.appearance,
          subtitle: Text(l10n.appearanceTip),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                margin: const EdgeInsets.only(right: 16),
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: settings.primaryColor,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: colorScheme.outline),
                ),
              ),
              Text(
                settings.themeMode.name == 'light'
                    ? l10n.light
                    : settings.themeMode.name == 'dark'
                    ? l10n.dark
                    : l10n.system,
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right),
            ],
          ),
          onTap: () => _showAppearanceDialog(context, settings),
        ),
        _buildTextCardTile(
          title: l10n.language,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_getLanguageName(settings.locale, l10n)),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right),
            ],
          ),
          onTap: () => _showLanguageDialog(context, settings, l10n),
        ),
        if (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
          _buildSwitchTile(
            title: l10n.hideTitleBar,
            subtitle: l10n.hideTitleBarTip,
            value: settings.hideTitleBar,
            onChanged: (value) => settings.setHideTitleBar(value),
          ),
      ]),
    );
  }

  _SettingsSection _buildDesktopShellSection(
    Settings settings,
    AppLocalizations l10n,
  ) {
    final theme = Theme.of(context);
    return _SettingsSection(
      title: l10n.systemIntegration,
      child: _buildSettingsGroup([
        _buildSwitchTile(
          title: l10n.runAtStartup,
          subtitle: l10n.runAtStartupTip,
          value: settings.autoStart,
          onChanged: (value) => _setRunAtStartupPreference(value, settings),
        ),
        AppCard(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  title: Text(l10n.runMode, style: theme.textTheme.bodyLarge),
                  subtitle: Text(
                    _runModeDescription(settings.runMode, l10n),
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<AppRunMode>(
                      segments: [
                        ButtonSegment(
                          value: AppRunMode.standard,
                          label: Text(l10n.runModeStandard),
                        ),
                        ButtonSegment(
                          value: AppRunMode.tray,
                          label: Text(l10n.runModeTray),
                        ),
                        ButtonSegment(
                          value: AppRunMode.hideTray,
                          label: Text(l10n.runModeHideTray),
                        ),
                      ],
                      selected: {settings.runMode},
                      onSelectionChanged: (selection) async {
                        if (selection.isEmpty) {
                          return;
                        }
                        await _runSettingAction(
                          () => settings.setRunMode(selection.first),
                          l10n.saveSettingsFailed,
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        _buildSwitchTile(
          title: l10n.autoHideWindow,
          subtitle: l10n.autoHideWindowTip,
          value: settings.autoHideWindow,
          enabled: settings.runMode != AppRunMode.hideTray,
          onChanged: (value) => settings.setAutoHideWindow(value),
        ),
        _buildSwitchTile(
          title: l10n.showTraySpeed,
          subtitle: l10n.showTraySpeedTip,
          value: settings.showTraySpeed,
          enabled: settings.runMode != AppRunMode.hideTray,
          onChanged: (value) => settings.setShowTraySpeed(value),
        ),
      ]),
    );
  }

  _SettingsSection _buildProtocolSection(
    Settings settings,
    AppLocalizations l10n,
  ) {
    return _SettingsSection(
      title: l10n.setAsDefaultClient,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text(
              l10n.setAsDefaultClientTip,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (ProtocolIntegrationService.supportsProgrammaticRegistration)
            _buildSettingsGroup([
              _buildSwitchTile(
                title: l10n.handleMagnetLinks,
                subtitle: l10n.handleMagnetLinksTip,
                value: settings.protocolMagnetEnabled,
                onChanged: (value) => _setProtocolPreference(
                  scheme: 'magnet',
                  protocolLabel: 'magnet://',
                  value: value,
                  persist: settings.setProtocolMagnetEnabled,
                ),
              ),
              _buildSwitchTile(
                title: l10n.handleThunderLinks,
                subtitle: l10n.handleThunderLinksTip,
                value: settings.protocolThunderEnabled,
                onChanged: (value) => _setProtocolPreference(
                  scheme: 'thunder',
                  protocolLabel: 'thunder://',
                  value: value,
                  persist: settings.setProtocolThunderEnabled,
                ),
              ),
            ])
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(
                l10n.protocolPreferenceSystemManagedTip,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  _SettingsSection _buildMaintenanceSection(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return _SettingsSection(
      title: l10n.maintenance,
      child: _buildSettingsGroup([
        _buildTextCardTile(
          title: l10n.checkForUpdates,
          trailing: _isCheckingForUpdates
              ? SizedLoading.small
              : const Icon(Icons.refresh_rounded),
          onTap: _isCheckingForUpdates ? null : _checkForUpdates,
        ),
        _buildTextCardTile(
          title: l10n.viewLogs,
          subtitle: Text(l10n.viewLogsTip),
          trailing: const Icon(Icons.article_outlined),
          onTap: _openLogPage,
        ),
        _buildWidgetCardTile(
          title: Text(
            l10n.resetAppSettings,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: colorScheme.error,
            ),
          ),
          subtitle: Text(l10n.resetAppSettingsTip),
          trailing: Icon(Icons.restart_alt, color: colorScheme.error),
          onTap: _confirmResetSettings,
        ),
      ]),
    );
  }

  Widget _buildAboutContent(AppLocalizations l10n) {
    final repositoryUrl = Uri.parse('https://github.com/GT-610/aria2-desktop');
    final issuesUrl = Uri.parse(
      'https://github.com/GT-610/aria2-desktop/issues',
    );
    return Padding(
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 13),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 47, maxWidth: 47),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset(kAppLogoAssetPath, fit: BoxFit.cover),
              ),
            ),
          ),
          const SizedBox(height: 13),
          Text(
            '$kAppName\n'
            '${_versionLabel.isEmpty ? l10n.versionLoading : _versionLabel}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15),
          ),
          const SizedBox(height: 13),
          SizedBox(
            height: 77,
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 7),
              scrollDirection: Axis.horizontal,
              children:
                  [
                    _buildAboutActionButton(
                      icon: Icons.code,
                      label: l10n.sourceCode,
                      onTap: () => _launchExternalUri(repositoryUrl),
                    ),
                    _buildAboutActionButton(
                      icon: Icons.feedback_outlined,
                      label: l10n.reportIssue,
                      onTap: () => _launchExternalUri(issuesUrl),
                    ),
                    _buildAboutActionButton(
                      icon: Icons.article_outlined,
                      label: l10n.license,
                      onTap: () => showLicensePage(context: context),
                    ),
                  ].map((button) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 13),
                      child: button,
                    );
                  }).toList(),
            ),
          ),
          const SizedBox(height: 13),
          AppCard(
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: _buildAboutRichText(context, l10n),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAboutRichText(BuildContext context, AppLocalizations l10n) {
    final linkColor = Theme.of(context).colorScheme.primary;

    Widget linkText(String text, String url) {
      return GestureDetector(
        onTap: () => _launchExternalUri(Uri.parse(url)),
        child: Text(text, style: TextStyle(color: linkColor, fontSize: 14)),
      );
    }

    Widget section(String title, List<Widget> children) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 12, children: children),
          const SizedBox(height: 16),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.aboutProjectDescription),
        const SizedBox(height: 16),
        if (GithubIds.author.isNotEmpty)
          section(l10n.author, [
            linkText(GithubIds.author, GithubIds.author.url),
          ]),
        if (GithubIds.contributors.isNotEmpty)
          section(
            l10n.contributors,
            GithubIds.contributors.map((id) => linkText(id, id.url)).toList(),
          ),
        if (GithubIds.participants.isNotEmpty)
          section(
            l10n.participants,
            GithubIds.participants.map((id) => linkText(id, id.url)).toList(),
          ),
      ],
    );
  }

  Widget _buildAboutActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return FilledButton.icon(
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: colorScheme.surfaceContainer,
        foregroundColor: colorScheme.primary,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  Widget _buildWidgetCardTile({
    required Widget title,
    Widget? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return AppCard(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        minVerticalPadding: 0,
        title: DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.bodyLarge,
          child: title,
        ),
        subtitle: subtitle == null
            ? null
            : DefaultTextStyle.merge(
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                child: subtitle,
              ),
        trailing: trailing,
        onTap: onTap,
      ),
    );
  }

  Widget _buildTextCardTile({
    required String title,
    Widget? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return _buildWidgetCardTile(
      title: Text(title),
      subtitle: subtitle,
      trailing: trailing,
      onTap: onTap,
    );
  }

  Future<void> _checkForUpdates() async {
    if (_isCheckingForUpdates) {
      return;
    }
    setState(() => _isCheckingForUpdates = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final service = widget.updateCheckService ?? UpdateCheckService();
      final result = await service.checkForUpdate();
      if (!mounted) {
        return;
      }
      final l10n = AppLocalizations.of(context)!;
      if (result.isSelfBuild) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.updateCheckSelfBuild)),
        );
        return;
      }
      if (result.isFailed) {
        _showErrorSnackBar(l10n.operationFailed(l10n.checkForUpdates));
        return;
      }
      if (result.isUpdateAvailable) {
        await service.showUpdateDialog(context, result);
      } else {
        messenger.showSnackBar(SnackBar(content: Text(l10n.upToDate)));
      }
    } finally {
      if (mounted) {
        setState(() => _isCheckingForUpdates = false);
      }
    }
  }

  Widget _buildClipboardSchemeSelector(Settings settings) {
    const schemes = <(String, int)>[
      ('HTTP(S)', ClipboardMonitorService.schemeHttp),
      ('FTP', ClipboardMonitorService.schemeFtp),
      ('Magnet', ClipboardMonitorService.schemeMagnet),
      ('Thunder', ClipboardMonitorService.schemeThunder),
    ];
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final scheme in schemes)
              FilterChip(
                label: Text(scheme.$1),
                selected: settings.clipboardMonitorSchemes & scheme.$2 != 0,
                onSelected: (selected) {
                  final current = settings.clipboardMonitorSchemes;
                  final next = selected
                      ? current | scheme.$2
                      : current & ~scheme.$2;
                  if (next == 0) {
                    _showWarningSnackBar(
                      AppLocalizations.of(
                        context,
                      )!.clipboardMonitorSchemeRequired,
                    );
                    return;
                  }
                  _runSettingAction(
                    () => settings.setClipboardMonitorSchemes(next),
                    AppLocalizations.of(context)!.saveSettingsFailed,
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSwitchTile({
    required String title,
    String? subtitle,
    required bool value,
    required Future<void> Function(bool value) onChanged,
    bool enabled = true,
  }) {
    return AppCard(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        minVerticalPadding: 0,
        title: Text(title),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
        trailing: Switch.adaptive(
          value: value,
          onChanged: !enabled
              ? null
              : (next) => _runSettingAction(
                  () => onChanged(next),
                  AppLocalizations.of(context)!.saveSettingsFailed,
                ),
        ),
      ),
    );
  }

  Future<void> _runSettingAction(
    Future<void> Function() action,
    String errorMessage,
  ) async {
    try {
      await action();
    } catch (e, stackTrace) {
      this.e('Failed to update setting', error: e, stackTrace: stackTrace);
      _showErrorSnackBar(errorMessage);
    }
  }

  void _showAppearanceDialog(BuildContext context, Settings settings) {
    showDialog(
      context: context,
      builder: (context) {
        return AppearanceDialog(settings: settings);
      },
    );
  }

  String _getLanguageName(Locale? locale, AppLocalizations l10n) {
    if (locale == null) {
      return l10n.system;
    }
    switch (locale.languageCode) {
      case 'en':
        return 'English';
      case 'zh':
        return '中文';
      default:
        return locale.languageCode;
    }
  }

  String _runModeDescription(AppRunMode runMode, AppLocalizations l10n) {
    switch (runMode) {
      case AppRunMode.standard:
        return l10n.runModeStandardTip;
      case AppRunMode.tray:
        return l10n.runModeTrayTip;
      case AppRunMode.hideTray:
        return l10n.runModeHideTrayTip;
    }
  }

  void _showLanguageDialog(
    BuildContext context,
    Settings settings,
    AppLocalizations l10n,
  ) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(l10n.language),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(l10n.system),
                trailing: settings.locale == null
                    ? const Icon(Icons.check, color: Colors.green)
                    : null,
                onTap: () async {
                  await settings.setLocale(null);
                  if (!context.mounted) return;
                  Navigator.pop(context);
                },
              ),
              ListTile(
                title: Text(l10n.english),
                trailing: settings.locale?.languageCode == 'en'
                    ? const Icon(Icons.check, color: Colors.green)
                    : null,
                onTap: () async {
                  await settings.setLocale(const Locale('en'));
                  if (!context.mounted) return;
                  Navigator.pop(context);
                },
              ),
              ListTile(
                title: Text(l10n.chinese),
                trailing: settings.locale?.languageCode == 'zh'
                    ? const Icon(Icons.check, color: Colors.green)
                    : null,
                onTap: () async {
                  await settings.setLocale(const Locale('zh'));
                  if (!context.mounted) return;
                  Navigator.pop(context);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _setProtocolPreference({
    required String scheme,
    required String protocolLabel,
    required bool value,
    required Future<void> Function(bool value) persist,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await persist(value);
    } catch (e) {
      this.e('Failed to save protocol preference for $scheme', error: e);
      _showErrorSnackBar(l10n.saveSettingsFailed);
      return;
    }

    try {
      await ProtocolIntegrationService().setProtocolEnabled(scheme, value);
      i('Protocol preference updated: $scheme enabled=$value');
    } catch (e, stackTrace) {
      w(
        'Failed to apply protocol preference for $scheme immediately',
        error: e,
        stackTrace: stackTrace,
      );
      _showWarningSnackBar(l10n.protocolPreferenceRetryWarning(protocolLabel));
    }
  }

  Future<void> _setRunAtStartupPreference(bool value, Settings settings) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await settings.setAutoStart(value);
    } catch (e, stackTrace) {
      this.e(
        'Failed to save run-at-startup preference',
        error: e,
        stackTrace: stackTrace,
      );
      _showErrorSnackBar(l10n.saveSettingsFailed);
      return;
    }

    try {
      await StartupIntegrationService.instance.setEnabled(value);
    } catch (e, stackTrace) {
      w(
        'Failed to apply run-at-startup preference immediately',
        error: e,
        stackTrace: stackTrace,
      );
      _showWarningSnackBar(l10n.runAtStartupRetryWarning);
    }
  }

  void _openLogPage() {
    final l10n = AppLocalizations.of(context)!;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DebugLogPage(title: l10n.viewLogs),
      ),
    );
  }

  Future<void> _launchExternalUri(Uri uri) async {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      _showErrorSnackBar(AppLocalizations.of(context)!.operationFailed('$uri'));
    }
  }

  Future<void> _confirmResetSettings() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(l10n.resetAppSettings),
          content: Text(l10n.resetAppSettingsConfirmMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.resetAppSettingsAction),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    final settings = Provider.of<Settings>(context, listen: false);
    try {
      await settings.resetToDefaults();
      final failedProtocols = await ProtocolIntegrationService()
          .reconcileProtocolPreferences(settings);
      var startupPreferenceFailed = false;
      try {
        await StartupIntegrationService.instance.reconcileStartupPreference(
          settings,
        );
      } catch (e, stackTrace) {
        startupPreferenceFailed = true;
        w(
          'Failed to reconcile run-at-startup preference after reset',
          error: e,
          stackTrace: stackTrace,
        );
      }
      if (!mounted) {
        return;
      }

      if (failedProtocols.isNotEmpty) {
        final protocolWarning = l10n.protocolReconcileFailed(
          failedProtocols.join(', '),
        );
        _showWarningSnackBar(
          startupPreferenceFailed
              ? '$protocolWarning ${l10n.runAtStartupRetryWarning}'
              : protocolWarning,
        );
      } else if (startupPreferenceFailed) {
        _showWarningSnackBar(l10n.runAtStartupRetryWarning);
      } else {
        _showInfoSnackBar(l10n.resetAppSettingsSuccess);
      }
      i('Application settings reset to defaults');
    } catch (e, stackTrace) {
      this.e(
        'Failed to reset application settings',
        error: e,
        stackTrace: stackTrace,
      );
      _showErrorSnackBar(l10n.saveSettingsFailed);
    }
  }

  void _showErrorSnackBar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  void _showInfoSnackBar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.blue,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  void _showWarningSnackBar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.orange,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }
}
