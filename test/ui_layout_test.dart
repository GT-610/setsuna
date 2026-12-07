import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:setsuna/generated/l10n/l10n.dart';
import 'package:setsuna/models/aria2_instance.dart';
import 'package:setsuna/models/settings.dart';
import 'package:setsuna/pages/download_page/components/add_task_dialog.dart';
import 'package:setsuna/pages/instance_page/instance_page.dart';
import 'package:setsuna/pages/settings_page/settings_page.dart';
import 'package:setsuna/repositories/instance_repository.dart';
import 'package:setsuna/services/builtin_instance_service.dart';
import 'package:setsuna/services/instance_manager.dart';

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

Future<void> useWindow(
  WidgetTester tester,
  Size size, {
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Widget wrap(Widget child, Settings settings) {
  return ChangeNotifierProvider<Settings>.value(
    value: settings,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Settings settings;
  setUp(() async {
    settings = Settings(
      repository: MemorySettingsRepository(<String, dynamic>{}),
    );
    await settings.loadSettings();
  });
  tearDown(() => settings.dispose());

  for (final size in const [Size(900, 600), Size(1200, 800)]) {
    testWidgets('settings page lays out at ${size.width.toInt()}px', (
      tester,
    ) async {
      await useWindow(tester, size);
      await tester.pumpWidget(wrap(const SettingsPage(), settings));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      for (final tab in ['System Integration', 'About']) {
        await tester.tap(find.widgetWithText(Tab, tab));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('every settings tab survives larger text', (tester) async {
    await useWindow(tester, const Size(900, 600), scale: 1.3);
    await tester.pumpWidget(wrap(const SettingsPage(), settings));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    for (final tab in ['System Integration', 'About']) {
      await tester.tap(find.widgetWithText(Tab, tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('instance page lays out at 900px', (tester) async {
    await useWindow(tester, const Size(900, 600), scale: 1.3);
    final manager = InstanceManager(
      repository: _EmptyRepository(),
      builtinInstanceService: _IdleEngine(),
    );
    addTearDown(manager.dispose);
    await manager.initialize();
    manager.updateInstanceInList(
      'builtin',
      ConnectionStatus.connected,
      version: '2.5.5',
    );
    manager.addInstance(
      Aria2Instance(
        id: 'remote',
        name: 'A very long remote instance name that should not overflow',
        type: InstanceType.remote,
        protocol: 'ws',
        host: '192.168.100.200',
        port: 6800,
        status: ConnectionStatus.connected,
        version: '2.5.5',
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<InstanceManager>.value(
        value: manager,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const InstancePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // AppBar's action IconTheme must not tint the filled add button; the
    // icon has to match the button's onPrimary foreground.
    final addIcon = tester.widget<Icon>(find.byIcon(Icons.add));
    final colorScheme = Theme.of(
      tester.element(find.byType(InstancePage)),
    ).colorScheme;
    expect(addIcon.color, colorScheme.onPrimary);
  });

  testWidgets('add task dialog lays out at 900px', (tester) async {
    await useWindow(tester, const Size(900, 600));
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: AddTaskDialog(
            targetInstances: [
              Aria2Instance(
                id: 'builtin',
                name: 'Built-in Instance',
                type: InstanceType.builtin,
                protocol: 'ws',
                host: '127.0.0.1',
                port: 16800,
              ),
            ],
            defaultTargetInstanceId: 'builtin',
            initialUri: 'https://example.org/a-very-long-file-name.zip',
            initialShowDownloadsAfterAdd: true,
            onAddTask: (_, _, _, _, _, _, _) async => true,
          ),
        ),
        settings,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Expanding the advanced block at 600px height must not overflow.
    final advanced = find.text('Show advanced options').first;
    await tester.ensureVisible(advanced);
    await tester.pumpAndSettle();
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
