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

  testWidgets('settings tab indicator animates while content switches', (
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

    final controller = tester.widget<TabBar>(find.byType(TabBar)).controller;
    expect(controller, isNotNull);

    await tester.tap(find.widgetWithText(Tab, 'System Integration'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    // The body already shows the new tab while the indicator is still moving.
    expect(controller!.index, 1);
    final progress = controller.animation!.value;
    debugPrint('indicator value mid-animation: $progress');
    expect(progress, greaterThan(0));
    expect(progress, lessThan(1));
    expect(find.text('Run at startup'), findsWidgets);

    // The incoming page is still fading in and still offset at this point.
    final opacity = tester.widget<Opacity>(
      find
          .descendant(
            of: find.byType(InstantTabView),
            matching: find.byType(Opacity),
          )
          .first,
    );
    expect(opacity.opacity, lessThan(1));
    final transform = tester.widget<Transform>(
      find
          .descendant(
            of: find.byType(InstantTabView),
            matching: find.byType(Transform),
          )
          .first,
    );
    expect(transform.transform.getTranslation().x.abs(), greaterThan(0));

    await tester.pumpAndSettle();
    expect(controller.animation!.value, 1);
    final settledOpacity = tester.widget<Opacity>(
      find
          .descendant(
            of: find.byType(InstantTabView),
            matching: find.byType(Opacity),
          )
          .first,
    );
    expect(settledOpacity.opacity, 1);
  });
}
