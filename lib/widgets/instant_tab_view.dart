import 'package:flutter/material.dart';

/// Switches tab content immediately, keeping only the [TabBar] indicator
/// animated.
///
/// [TabBarView] slides the whole page over `TabController.animationDuration`,
/// which reads as sluggish on desktop. macOS and Windows settings switch their
/// content instantly, so an [IndexedStack] is closer to the platform behavior
/// and also avoids rebuilding the tab body on every switch.
class InstantTabView extends StatelessWidget {
  const InstantTabView({
    super.key,
    required this.controller,
    required this.children,
  });

  final TabController controller;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final index = controller.index.clamp(0, children.length - 1);
        return IndexedStack(index: index, children: children);
      },
    );
  }
}
