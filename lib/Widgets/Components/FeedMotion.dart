import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform, ValueListenable;
import 'package:flutter/gestures.dart' show kMinFlingVelocity;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'TabSwipe.dart' show FeedViewport;

/// Use Android's bounded fling model on the main vertical feeds. Parent
/// scroll behavior is bouncy, so keep its momentum and drag threshold out
/// of this gesture. Horizontal shelves keep their own physics.
class FeedGlidePhysics extends ClampingScrollPhysics {
  const FeedGlidePhysics({super.parent = const AlwaysScrollableScrollPhysics()})
      : _pacer = null;

  // applyTo creates independent state for each vertical scroll position.
  FeedGlidePhysics._attached(ScrollPhysics? ancestor)
      : _pacer = _FeedPacer(), super(parent: ancestor);

  final _FeedPacer? _pacer;

  static ScrollPhysics of(BuildContext context) =>
      defaultTargetPlatform == TargetPlatform.android && FeedViewport.motionOf(context)
          ? const FeedGlidePhysics()
          : const AlwaysScrollableScrollPhysics();

  @override
  FeedGlidePhysics applyTo(ScrollPhysics? ancestor) =>
      FeedGlidePhysics._attached(buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    // A drag reports zero ballistic velocity even when covers are moving
    // rapidly. Read the position's own activity flag without installing
    // another per-frame listener. Each attached physics has its own pacer.
    if (position is ScrollPosition && position.axis == Axis.vertical) {
      _pacer?.moving = position.isScrollingNotifier;
    }
    return super.applyPhysicsToUserOffset(position, offset);
  }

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
    if (super.recommendDeferredLoading(velocity, metrics, context)) return true;
    if (metrics.axis != Axis.vertical) return false;
    if (velocity == 0 && _pacer?.moving?.value != true) return false;
    if (velocity.abs() > math.max(1450.0, metrics.viewportDimension * 2.25)) {
      return true;
    }
    // ScrollAwareImageProvider resolves cache hits before asking us. When a
    // fling slows or a drag reveals another row, stagger cold starts.
    // Flutter retries deferred work only while the image is still mounted.
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.idle) return false;
    return _pacer?.defer(scheduler.currentFrameTimeStamp) ?? false;
  }
}

class _FeedPacer {
  ValueListenable<bool>? moving;
  Duration? _last;
  bool defer(Duration frame) {
    if (_last == frame) return true;
    _last = frame;
    return false;
  }
}
