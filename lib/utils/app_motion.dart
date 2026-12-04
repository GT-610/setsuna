import 'package:flutter/animation.dart';

/// Shared motion token for tab switching.
///
/// Only the tab indicator animates now: tab bodies are swapped instantly by
/// `InstantTabView`, so this value is deliberately short (desktop apps do not
/// slide tab content). The 677ms page-slide timing that used to live here is
/// gone with the `PageView` shell.
const Duration kPageTransitionDuration = Duration(milliseconds: 180);
const Curve kPageTransitionCurve = Curves.easeOutCubic;
