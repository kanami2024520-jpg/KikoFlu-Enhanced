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
}
