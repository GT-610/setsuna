import 'package:flutter/animation.dart';

/// Time a tab indicator takes to reach the new tab.
///
/// Tab bodies are swapped instantly by `InstantTabView`, so this only drives
/// the indicator. Kept short on purpose: desktop tab bars read as "instant",
/// and anything past ~200ms starts to feel like a page transition.
const Duration kPageTransitionDuration = Duration(milliseconds: 180);

/// Constant deceleration: the indicator starts at its highest speed and loses
/// speed linearly until it stops (`Curves.decelerate` is the upside-down
/// `t²` parabola, i.e. the Android `DecelerateInterpolator`).
///
/// A pure decelerate curve has no acceleration phase, so the motion starts at
/// full speed. That is inaudible over 180ms; for longer, distance-bearing
/// motions use a two-phase curve such as `Cubic(0.2, 0, 0, 1)` instead.
const Curve kPageTransitionCurve = Curves.decelerate;
