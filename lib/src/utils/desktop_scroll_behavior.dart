import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Allows mouse drag scrolling so Flutter's RefreshIndicator works on desktop.
class KikoScrollBehavior extends MaterialScrollBehavior {
  const KikoScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.unknown,
      };

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.android ||
        platform == TargetPlatform.iOS ||
        platform == TargetPlatform.fuchsia ||
        (details.direction != AxisDirection.up &&
            details.direction != AxisDirection.down)) {
      return child;
    }
    // Persistent, interactive desktop scrollbar avoids fade-in/out flicker
    // during slow wheel scrolling.
    return RawScrollbar(
      controller: details.controller,
      thumbVisibility: true,
      trackVisibility: true,
      interactive: true,
      thickness: 8,
      radius: const Radius.circular(4),
      minThumbLength: 48,
      crossAxisMargin: 2,
      mainAxisMargin: 2,
      child: child,
    );
  }
}
