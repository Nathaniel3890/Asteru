import 'dart:math' as math;
import 'package:flutter/material.dart';

/// A normalized, critically damped step response. Scale the duration with
/// the user's animation setting without tying motion to a fixed frame rate.
class AppMotion extends Curve {
  const AppMotion._(this.response);
  final double response;
  static const settle = AppMotion._(6.5);
  static const page = SpringDescription(mass: 1, stiffness: 1089, damping: 66);

  @override
  double transformInternal(double t) {
    final x = response * t;
    return (1 - (1 + x) * math.exp(-x)) /
        (1 - (1 + response) * math.exp(-response));
  }

  // Preserve the small overshoot of the floating bar and direct selections.
  static double accent(double t) {
    final x = t - 1;
    return 1 + x * x * (2.4 * x + 1.4);
  }

  static const accentCurve = _AccentCurve();
}

class _AccentCurve extends Curve {
  const _AccentCurve();
  @override
  double transformInternal(double t) => AppMotion.accent(t);
}
