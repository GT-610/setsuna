import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:setsuna/generated/l10n/l10n.dart';
import 'package:setsuna/models/aria2_instance.dart';
import 'package:setsuna/models/settings.dart';
import 'package:setsuna/pages/builtin_instance_settings_page.dart';
import 'package:setsuna/pages/components/remote_instance_maintenance_dialog.dart';
import 'package:setsuna/services/download_data_service.dart';
import 'package:setsuna/services/instance_manager.dart';
import 'package:setsuna/services/settings_service.dart';

import 'support/memory_settings_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('built-in engine settings lay out at 900px', (tester) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final settings = Settings(
      repository: MemorySettingsRepository(<String, dynamic>{}),
    );
    await settings.loadSettings();
    final settingsService = SettingsService();
    settingsService.initialize(settings);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<Settings>.value(value: settings),
          ChangeNotifierProvider<SettingsService>.value(value: settingsService),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const BuiltinInstanceSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    for (final tab in ['BT / Network', 'Files & Maintenance']) {
      await tester.tap(find.widgetWithText(Tab, tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    settingsService.dispose();
    settings.dispose();
  });

  testWidgets('remote maintenance dialog lays out its error state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final manager = InstanceManager();
    final data = DownloadDataService();
    addTearDown(manager.dispose);
    addTearDown(data.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<InstanceManager>.value(value: manager),
          ChangeNotifierProvider<DownloadDataService>.value(value: data),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: RemoteInstanceMaintenanceDialog(
              instance: Aria2Instance(
                id: 'remote',
                name: 'A remote instance with a fairly long display name',
                type: InstanceType.remote,
                protocol: 'http',
                host: '127.0.0.1',
                port: 1,
                status: ConnectionStatus.connected,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
