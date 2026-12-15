import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Intercepts mouse-wheel pointer signals in its subtree and replaces the
/// default per-notch jump with a short eased scroll animation.
///
/// Must be placed inside a [Scrollable] (e.g. around each list/grid item) so
/// its pointer signal listener registers before the Scrollable's own handler.
class SmoothWheelScroll extends StatefulWidget {
  const SmoothWheelScroll({
    super.key,
    required this.controller,
    required this.child,
    this.speed = 1.0,
  });

  final ScrollController controller;
  final Widget child;
  final double speed;

  @override
  State<SmoothWheelScroll> createState() => _SmoothWheelScrollState();
}

class _SmoothWheelScrollState extends State<SmoothWheelScroll> {
  double? _target;
  int _generation = 0;

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final delta = event.scrollDelta.dy;
    if (delta == 0 || !widget.controller.hasClients) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _animateBy(delta);
    });
  }

  void _animateBy(double delta) {
    final controller = widget.controller;
    if (!controller.hasClients) return;
    final position = controller.position;
    final base = _target ?? position.pixels;
    final target = (base + delta * widget.speed)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if ((target - position.pixels).abs() < 0.5 && target == base) return;
    _target = target;
    final generation = ++_generation;
    final distance = (target - position.pixels).abs();
    final durationMs =
        (90 + distance.clamp(0, 500) * 0.18).round().clamp(80, 190);
    unawaited(() async {
      try {
        await controller.animateTo(
          target,
          duration: Duration(milliseconds: durationMs),
          curve: Curves.easeOutCubic,
        );
      } catch (_) {
        // A newer wheel event or user drag may cancel this animation.
      }
      if (_generation == generation) _target = null;
    }());
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerSignal: _onPointerSignal,
      child: widget.child,
    );
  }
}
