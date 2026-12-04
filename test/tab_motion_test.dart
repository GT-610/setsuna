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

  testWidgets('tab content swaps at once and fades in', (tester) async {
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
    await tester.pump(const Duration(milliseconds: 40));

    // The new tab is already the displayed one; only its fade-in and offset
    // are still running.
    expect(controller.index, 1);
    expect(tester.widget<IndexedStack>(inView(IndexedStack)).index, 1);
    final opacity = tester.widget<Opacity>(inView(Opacity)).opacity;
    expect(opacity, lessThan(1));
    expect(opacity, greaterThan(0));
    expect(
      tester.widget<Transform>(inView(Transform)).transform.getTranslation().x,
      greaterThan(0),
    );

    await tester.pumpAndSettle();
    expect(tester.widget<Opacity>(inView(Opacity)).opacity, 1);
    expect(
      tester.widget<Transform>(inView(Transform)).transform.getTranslation().x,
      0,
    );
  });
}
