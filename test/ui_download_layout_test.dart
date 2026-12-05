import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:setsuna/generated/l10n/l10n.dart';
import 'package:setsuna/models/aria2_instance.dart';
import 'package:setsuna/models/settings.dart';
import 'package:setsuna/pages/download_page/download_page.dart';
import 'package:setsuna/repositories/instance_repository.dart';
import 'package:setsuna/services/builtin_instance_service.dart';
import 'package:setsuna/services/download_data_service.dart';
import 'package:setsuna/services/instance_manager.dart';
import 'package:setsuna/services/settings_service.dart';

import 'support/memory_settings_repository.dart';

class _EmptyRepository extends InstanceRepository {
  @override
  Future<InstanceLoadResult> load() async =>
      const InstanceLoadResult(instances: [], credentialsBlocked: false);

  @override
  Future<void> save(
    List<Aria2Instance> values, {
    bool credentialsBlocked = false,
  }) async {}

  @override
  Future<void> deleteCredentials(String id) async {}
}

class _IdleEngine implements BuiltinInstanceService {
  @override
  bool isRunning() => false;

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final size in const [Size(900, 600), Size(1200, 800)]) {
    testWidgets('download page lays out at ${size.width.toInt()}px', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final settings = Settings(
        repository: MemorySettingsRepository(<String, dynamic>{}),
      );
      await settings.loadSettings();
      final settingsService = SettingsService();
      settingsService.initialize(settings);
      final manager = InstanceManager(
        repository: _EmptyRepository(),
        builtinInstanceService: _IdleEngine(),
      );
      await manager.initialize();
      manager.updateInstanceInList(
        'builtin',
        ConnectionStatus.connected,
        version: '2.5.5',
      );
      final data = DownloadDataService();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<Settings>.value(value: settings),
            ChangeNotifierProvider<SettingsService>.value(
              value: settingsService,
            ),
            ChangeNotifierProvider<InstanceManager>.value(value: manager),
            ChangeNotifierProvider<DownloadDataService>.value(value: data),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const DownloadPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      settingsService.dispose();
      data.dispose();
      manager.dispose();
      settings.dispose();
    });
  }
}
