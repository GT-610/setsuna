import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:setsuna/theme/desktop_theme.dart';

void main() {
  test('theme surfaces keep a tint of the chosen color', () {
    final theme = buildDesktopTheme(
      seedColor: Colors.blue,
      brightness: Brightness.light,
    );
    // The neutral variant produces achromatic surfaces; the app uses the
    // default tonal-spot variant so surfaces carry the seed hue.
    final neutral = ColorScheme.fromSeed(
      seedColor: Colors.blue,
      brightness: Brightness.light,
      dynamicSchemeVariant: DynamicSchemeVariant.neutral,
    );

    expect(theme.colorScheme.surface, isNot(neutral.surface));
    expect(theme.scaffoldBackgroundColor, theme.colorScheme.surface);
  });

  test('dark theme keeps the same tint behavior', () {
    final theme = buildDesktopTheme(
      seedColor: Colors.red,
      brightness: Brightness.dark,
    );
    final neutral = ColorScheme.fromSeed(
      seedColor: Colors.red,
      brightness: Brightness.dark,
      dynamicSchemeVariant: DynamicSchemeVariant.neutral,
    );

    expect(theme.colorScheme.surface, isNot(neutral.surface));
  });
}
