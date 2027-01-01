import 'dart:math' as math;

import 'package:flutter/physics.dart' show Simulation;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'TabSwipe.dart' show FeedViewport;

/// Only the main vertical feeds opt into this. Nested card shelves, carousels
/// and the horizontal tab view all keep their own physics.
class FeedGlidePhysics extends BouncingScrollPhysics {
  const FeedGlidePhysics({super.parent = const AlwaysScrollableScrollPhysics()});

  static ScrollPhysics of(BuildContext context) => FeedViewport.motionOf(context)
      ? const FeedGlidePhysics()
      : const AlwaysScrollableScrollPhysics();

  @override
  FeedGlidePhysics applyTo(ScrollPhysics? ancestor) =>
      FeedGlidePhysics(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if (position.axis != Axis.vertical || position.outOfRange ||
        position.maxScrollExtent <= position.minScrollExtent ||
        velocity.abs() < toleranceFor(position).velocity) {
      return super.createBallisticSimulation(position, velocity);
    }
    // Let Flutter handle edge springs and interruptions. Stretch time and
    // distance together so releasing a finger never adds a velocity jump.
    final flight = super.createBallisticSimulation(position, velocity * _Coast.factor);
    return flight == null ? null : _Coast(flight);
  }

  @override
  bool recommendDeferredLoading(double velocity, ScrollMetrics metrics, BuildContext context) {
    // Use screens per second as well as the platform threshold. A dense
    // display otherwise uploads many covers that just pass through the feed.
    if (metrics.axis == Axis.vertical &&
        velocity.abs() > math.max(1450.0, metrics.viewportDimension * 2.25)) {
      return true;
    }
    return super.recommendDeferredLoading(velocity, metrics, context);
  }
}

class _Coast extends Simulation {
  static const factor = 1.10;
  final Simulation flight;
  _Coast(this.flight) : super(tolerance: flight.tolerance);

  @override
  double x(double time) => flight.x(time / factor);

  @override
  double dx(double time) => flight.dx(time / factor) / factor;

  @override
  bool isDone(double time) => flight.isDone(time / factor);
}

/// Ease a partially visible row into place from either edge. Motion is tied
/// to the scroll offset, so reversing or stopping a drag has no trailing
/// animation. Fully visible rows are always at their normal layout position.
double feedRowShift(double top, double height, double bottom, double viewport) {
  if (height < 56 || viewport <= 0 || bottom <= 0 || top >= bottom ||
      top + height <= 0 || (top < 0 && top + height > bottom)) return 0;
  final visible = top < 0 ? top + height : bottom - top;
  final band = math.min(180.0, math.min(viewport * .24, height * .8));
  if (visible >= band) return 0;
  final t = 1 - visible / band;
  final distance = band * .09 * t * t;
  return top < 0 ? -distance : distance;
}

/// The sliver uses this single position to paint, hit-test, locate Heroes
/// and report accessibility bounds. Never rebuild a row on scroll ticks.
mixin _FeedEdges on RenderSliverMultiBoxAdaptor {
  bool _enabled = false;
  set motionEnabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  double childMainAxisPosition(RenderBox child) {
    final y = super.childMainAxisPosition(child);
    if (!_enabled || constraints.axisDirection != AxisDirection.down ||
        !child.hasSize || y >= constraints.remainingPaintExtent) return y;
    return y + feedRowShift(y, child.size.height, constraints.remainingPaintExtent,
        constraints.viewportMainAxisExtent);
  }
}

class FeedSliverList extends SliverList {
  const FeedSliverList({super.key, required super.delegate});
  FeedSliverList.separated({super.key, required super.itemBuilder,
    required super.separatorBuilder, required super.itemCount}) : super.separated();

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _FeedList(childManager: context as SliverMultiBoxAdaptorElement)
        ..motionEnabled = FeedViewport.motionOf(context);

  @override
  void updateRenderObject(BuildContext context, RenderSliverList renderObject) {
    (renderObject as _FeedList).motionEnabled = FeedViewport.motionOf(context);
  }
}

class _FeedList extends RenderSliverList with _FeedEdges {
  _FeedList({required super.childManager});
}

class FeedSliverGrid extends SliverGrid {
  const FeedSliverGrid({super.key, required super.delegate, required super.gridDelegate});

  @override
  RenderSliverGrid createRenderObject(BuildContext context) =>
      _FeedGrid(childManager: context as SliverMultiBoxAdaptorElement, gridDelegate: gridDelegate)
        ..motionEnabled = FeedViewport.motionOf(context);

  @override
  void updateRenderObject(BuildContext context, RenderSliverGrid renderObject) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _FeedGrid).motionEnabled = FeedViewport.motionOf(context);
  }
}

class _FeedGrid extends RenderSliverGrid with _FeedEdges {
  _FeedGrid({required super.childManager, required super.gridDelegate});
}
