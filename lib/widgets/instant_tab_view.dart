import 'package:flutter/material.dart';

/// Switches tab content instantly while giving the incoming page a short
/// fade and a small horizontal offset.
///
/// [TabBarView] slides the whole page by a full tab width over
/// `TabController.animationDuration`, which reads as sluggish on desktop.
/// Here the content is already in place (an [IndexedStack], so each tab keeps
/// its scroll position), and only the last ~10px of travel plus a fade are
/// animated: enough to signal the switch, short enough to stay out of the way.
class InstantTabView extends StatelessWidget {
  const InstantTabView({
    super.key,
    required this.controller,
    required this.children,
    this.fadeFrom = 0.45,
    this.slideDistance = 10,
  });

  final TabController controller;
  final List<Widget> children;

  /// Opacity the incoming page starts from; 1 disables the fade.
  final double fadeFrom;

  /// Pixels the incoming page travels; 0 disables the slide.
  final double slideDistance;

  @override
  Widget build(BuildContext context) {
    final animation = controller.animation ?? controller;
    return ClipRect(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final index = controller.index.clamp(0, children.length - 1);
          final position = controller.animation?.value ?? index.toDouble();
          // 0 at the start of the switch, 1 once the new tab is settled.
          final progress = (1 - (index - position).abs()).clamp(0.0, 1.0);
          final fromRight = position <= index;
          final remaining = 1 - progress;
          return Opacity(
            opacity: (fadeFrom + (1 - fadeFrom) * progress).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(
                (fromRight ? 1 : -1) * slideDistance * remaining,
                0,
              ),
              child: IndexedStack(index: index, children: children),
            ),
          );
        },
      ),
    );
  }
}
