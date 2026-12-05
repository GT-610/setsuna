import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:setsuna/generated/l10n/l10n.dart';
import 'package:setsuna/models/settings.dart';
import 'package:setsuna/pages/instance_page/components/instance_dialog.dart';
import 'package:setsuna/pages/settings_page/components/appearance_dialog.dart';

import 'support/memory_settings_repository.dart';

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

  Widget host(Widget child) => ChangeNotifierProvider<Settings>.value(
    value: settings,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );

  testWidgets('instance dialog lays out at 900px', (tester) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(const InstanceDialog()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Switching the protocol segment re-renders the connection fields.
    await tester.tap(find.text('WSS'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('appearance dialog lays out at 900px', (tester) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(AppearanceDialog(settings: settings)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
