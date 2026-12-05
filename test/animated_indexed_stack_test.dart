import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:setsuna/widgets/animated_indexed_stack.dart';

Opacity _opacity(WidgetTester tester) => tester.widget<Opacity>(
  find
      .descendant(
        of: find.byType(AnimatedIndexedStack),
        matching: find.byType(Opacity),
      )
      .first,
);

Transform _transform(WidgetTester tester) => tester.widget<Transform>(
  find
      .descendant(
        of: find.byType(AnimatedIndexedStack),
        matching: find.byType(Transform),
      )
      .first,
);

void main() {
  testWidgets('keeps page state and animates the incoming page', (
    tester,
  ) async {
    var index = 0;
    late StateSetter setIndex;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              setIndex = setState;
              return AnimatedIndexedStack(
                index: index,
                children: const [
                  Center(child: Text('download')),
                  Center(child: Text('instances')),
                  Center(child: Text('settings')),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('download'), findsOneWidget);
    expect(_opacity(tester).opacity, 1);

    setIndex(() => index = 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    // New page is visible immediately, still fading and offset.
    expect(find.text('instances'), findsOneWidget);
    final opacity = _opacity(tester).opacity;
    expect(opacity, lessThan(1));
    expect(opacity, greaterThan(0));
    final transform = _transform(tester).transform;
    expect(transform.getTranslation().x, greaterThan(0));

    await tester.pumpAndSettle();
    expect(_opacity(tester).opacity, 1);
    expect(_transform(tester).transform.getTranslation().x, 0);

    // Going back slides from the other side.
    setIndex(() => index = 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(_transform(tester).transform.getTranslation().x, lessThan(0));
    await tester.pumpAndSettle();
  });
}
