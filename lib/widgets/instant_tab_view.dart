import 'package:flutter/material.dart';

/// Switches tab content at the midpoint of a short, symmetric fade.
///
/// [TabBarView] slides the whole page a full tab width, which reads as
/// sluggish on desktop. Here the content swaps once and only one page is ever
/// mounted (tabs keep their state through [IndexedStack]); the transition is a
/// symmetric dim: the outgoing page fades to [minOpacity], the index swaps, and
/// the incoming page fades back to opaque while sliding in.
///
/// Opacity follows `|2t - 1|`, so the fade-out is the exact mirror of the
/// fade-in and the two halves take the same time. Ties to
/// `TabController.animationDuration`, i.e. [kPageTransitionDuration].
class InstantTabView extends StatefulWidget {
  const InstantTabView({
    super.key,
    required this.controller,
    required this.children,
    this.minOpacity = 0.2,
    this.slideDistance = 10,
  });

  final TabController controller;
  final List<Widget> children;

  /// Opacity at the swap point. 1 keeps the content fully opaque and only
  /// leaves the slide; 0 makes the transition a full fade through the
  /// background.
  final double minOpacity;

  /// Pixels the incoming page travels when it fades back in.
  final double slideDistance;

  @override
  State<InstantTabView> createState() => _InstantTabViewState();
}

class _InstantTabViewState extends State<InstantTabView> {
  late int _displayedIndex = widget.controller.index;
  late int _targetIndex = widget.controller.index;
  late int _startIndex = widget.controller.index;

  @override
  void initState() {
    super.initState();
    _attach(widget.controller);
  }

  @override
  void didUpdateWidget(covariant InstantTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _detach(oldWidget.controller);
      _displayedIndex = widget.controller.index;
      _targetIndex = widget.controller.index;
      _startIndex = widget.controller.index;
      _attach(widget.controller);
    }
    if (_displayedIndex >= widget.children.length) {
      _displayedIndex = widget.children.length - 1;
    }
    if (_targetIndex >= widget.children.length) {
      _targetIndex = widget.children.length - 1;
    }
  }

  @override
  void dispose() {
    _detach(widget.controller);
    super.dispose();
  }

  void _attach(TabController controller) {
    controller.addListener(_handleControllerChanged);
    controller.animation?.addListener(_handleTick);
  }

  void _detach(TabController controller) {
    controller.removeListener(_handleControllerChanged);
    controller.animation?.removeListener(_handleTick);
  }

  void _handleControllerChanged() {
    if (widget.controller.index != _targetIndex) {
      _startIndex = _displayedIndex;
      _targetIndex = widget.controller.index;
    }
    // A direct `index` assignment (or a zero duration) produces no animation
    // tick, so the page would stay on the old tab. Check after the frame has
    // had a chance to start the animation.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final animating = widget.controller.animation?.isAnimating ?? false;
      if (!animating && _displayedIndex != _targetIndex) {
        setState(() => _displayedIndex = _targetIndex);
      }
    });
  }

  void _handleTick() {
    if (!mounted) {
      return;
    }
    if (_progress >= 0.5 && _displayedIndex != _targetIndex) {
      setState(() => _displayedIndex = _targetIndex);
      return;
    }
    setState(() {});
  }

  /// 0 at the start of the switch, 1 once the new tab has settled.
  double get _progress {
    final controller = widget.controller;
    final value = controller.animation?.value ?? controller.index.toDouble();
    final target = _targetIndex.toDouble();
    final span = (_targetIndex - _startIndex).abs();
    if (span == 0) {
      return controller.index == _targetIndex && value == target ? 1 : 0;
    }
    return (1 - (value - target).abs() / span).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final index = _displayedIndex.clamp(0, widget.children.length - 1);
    final progress = _progress;
    // |2t - 1|: 1 -> minOpacity at the swap, back to 1 when settled.
    final dip = (2 * progress - 1).abs();
    final opacity = widget.minOpacity + (1 - widget.minOpacity) * dip;
    // The slide belongs to the incoming page only. Applying it before the
    // swap made the outgoing page jump sideways and then drift, which read as
    // "the tab twitches left" on every switch.
    final phaseIn = ((progress * 2) - 1).clamp(0.0, 1.0);
    final fromRight = _targetIndex >= _startIndex;
    final slide = phaseIn <= 0 ? 0.0 : widget.slideDistance * (1 - phaseIn);
    final offset = (fromRight ? 1 : -1) * slide;

    return ClipRect(
      child: Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(offset, 0),
          child: IndexedStack(index: index, children: widget.children),
        ),
      ),
    );
  }
}
