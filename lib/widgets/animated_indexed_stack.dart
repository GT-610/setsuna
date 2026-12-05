import 'package:flutter/material.dart';

import '../utils/app_motion.dart';

/// An [IndexedStack] whose incoming page fades and slides in when [index]
/// changes, while every page keeps its state.
///
/// The animation runs on its own controller instead of a keyed
/// [TweenAnimationBuilder]: re-keying the builder replaced the element that
/// owns the stack, so page state (scroll offsets, the selected settings tab)
/// was lost on every navigation.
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

class _AnimatedIndexedStackState extends State<AnimatedIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: kPageTransitionDuration,
    value: 1,
  );
  double _direction = 1;

  @override
  void didUpdateWidget(covariant AnimatedIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      _direction = widget.index > oldWidget.index ? 1 : -1;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final progress = _controller.value;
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
