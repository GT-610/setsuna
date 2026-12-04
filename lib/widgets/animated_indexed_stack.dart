import 'package:flutter/material.dart';

import '../utils/app_motion.dart';

/// An [IndexedStack] whose incoming page fades and slides in when [index]
/// changes, while every page keeps its state.
///
/// Used for the primary navigation (download / instances / settings), which
/// previously swapped instantly. The motion matches `InstantTabView`: 180ms,
/// constant deceleration, a short offset in the direction of travel.
class AnimatedIndexedStack extends StatefulWidget {
  const AnimatedIndexedStack({
    super.key,
    required this.index,
    required this.children,
    this.fadeFrom = 0.45,
    this.slideDistance = 10,
  });

  final int index;
  final List<Widget> children;
  final double fadeFrom;
  final double slideDistance;

  @override
  State<AnimatedIndexedStack> createState() => _AnimatedIndexedStackState();
}

class _AnimatedIndexedStackState extends State<AnimatedIndexedStack> {
  double _direction = 1;

  @override
  void didUpdateWidget(covariant AnimatedIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      _direction = widget.index > oldWidget.index ? 1 : -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: TweenAnimationBuilder<double>(
        key: ValueKey<int>(widget.index),
        tween: Tween<double>(begin: 0, end: 1),
        duration: kPageTransitionDuration,
        curve: kPageTransitionCurve,
        builder: (context, progress, child) {
          final remaining = 1 - progress;
          return Opacity(
            opacity: (widget.fadeFrom + (1 - widget.fadeFrom) * progress).clamp(
              0.0,
              1.0,
            ),
            child: Transform.translate(
              offset: Offset(_direction * widget.slideDistance * remaining, 0),
              child: child,
            ),
          );
        },
        child: IndexedStack(index: widget.index, children: widget.children),
      ),
    );
  }
}
