import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:setsuna/generated/l10n/l10n.dart';
import 'package:setsuna/models/settings.dart';
import 'package:setsuna/pages/settings_page/settings_page.dart';
import 'package:setsuna/widgets/instant_tab_view.dart';
import 'support/memory_settings_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder inView(Type type) => find
      .descendant(of: find.byType(InstantTabView), matching: find.byType(type))
      .first;

  testWidgets('tab switch fades out, swaps at the midpoint, fades in', (
    tester,
  ) async {
    final settings = Settings(
      repository: MemorySettingsRepository(<String, dynamic>{}),
    );
    await settings.loadSettings();
    addTearDown(settings.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<Settings>.value(
        value: settings,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final controller = tester.widget<TabBar>(find.byType(TabBar)).controller!;
    expect(controller.index, 0);
    expect(tester.widget<Opacity>(inView(Opacity)).opacity, 1);

    await tester.tap(find.widgetWithText(Tab, 'System Integration'));
    await tester.pump();
    // Early in the transition the first tab is still the one on screen and the
    // fade-out has already started.
    await tester.pump(const Duration(milliseconds: 25));
    expect(tester.widget<IndexedStack>(inView(IndexedStack)).index, 0);
    final earlyOpacity = tester.widget<Opacity>(inView(Opacity)).opacity;
    expect(earlyOpacity, lessThan(1));
    expect(earlyOpacity, greaterThan(0.2));
    // Before the swap the outgoing page must not move at all.
    expect(
      tester.widget<Transform>(inView(Transform)).transform.getTranslation().x,
      0,
    );

    // Past the midpoint the index has swapped and opacity is on its way back.
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.widget<IndexedStack>(inView(IndexedStack)).index, 1);
    expect(tester.widget<Opacity>(inView(Opacity)).opacity, lessThan(1));

    await tester.pumpAndSettle();
    expect(tester.widget<Opacity>(inView(Opacity)).opacity, 1);
    expect(tester.widget<IndexedStack>(inView(IndexedStack)).index, 1);
    expect(controller.index, 1);
  });
}
