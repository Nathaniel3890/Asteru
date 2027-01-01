import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/gestures.dart' show kMinFlingVelocity;
import 'package:flutter/widgets.dart';

import 'TabSwipe.dart' show FeedViewport;

/// Use Android's bounded fling model on the main vertical feeds. Parent
/// scroll behavior is bouncy, so keep its momentum and drag threshold out
/// of this gesture. Horizontal shelves keep their own physics.
class FeedGlidePhysics extends ClampingScrollPhysics {
  const FeedGlidePhysics({super.parent = const AlwaysScrollableScrollPhysics()});

  static ScrollPhysics of(BuildContext context) =>
      defaultTargetPlatform == TargetPlatform.android && FeedViewport.motionOf(context)
          ? const FeedGlidePhysics()
          : const AlwaysScrollableScrollPhysics();

  @override
  FeedGlidePhysics applyTo(ScrollPhysics? ancestor) =>
      FeedGlidePhysics(parent: buildParent(ancestor));

  @override
  double carriedMomentum(double existingVelocity) => 0;

  @override
  double get minFlingVelocity => kMinFlingVelocity;

  @override
  double? get dragStartDistanceMotionThreshold => null;

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    final flight = super.createBallisticSimulation(position, velocity);
    if (position.axis != Axis.vertical || flight is! ClampingScrollSimulation) {
      return flight;
    }
    // A little more travel than stock Android while keeping release speed
    // and the native deceleration curve. No time stretching or second spring.
    return ClampingScrollSimulation(
      position: position.pixels,
      velocity: velocity,
      friction: .0132,
      tolerance: flight.tolerance,
    );
  }

  @override
  bool recommendDeferredLoading(double velocity, ScrollMetrics metrics, BuildContext context) {
    if (metrics.axis == Axis.vertical &&
        velocity.abs() > math.max(1450.0, metrics.viewportDimension * 2.25)) {
      return true;
    }
    return super.recommendDeferredLoading(velocity, metrics, context);
  }
}
