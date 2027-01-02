import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../Core/Performance/PerformanceMonitor.dart';
import 'TabSwipe.dart' show FeedViewport;

/// Main feeds only. Small horizontal shelves retain their brief entrance.
/// Full-width cards track visibility on both the way in and the way out.
class FeedCardMotion extends StatelessWidget {
  const FeedCardMotion({super.key, required this.child, this.large = true});
  final Widget child;
  final bool large;

  @override
  Widget build(BuildContext context) {
    if (!FeedViewport.motionOf(context) || MediaQuery.disableAnimationsOf(context)) {
      return large ? RepaintBoundary(child: child) : child;
    }
    final scale = FeedViewport.of(context)!.motionScale;
    if (scale <= 0) return large ? RepaintBoundary(child: child) : child;
    if (!large) return _ShelfEntrance(scale: scale, child: child);
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (position == null) return RepaintBoundary(child: child);
    return _Zoom(position: position, child: child);
  }
}

class _Zoom extends SingleChildRenderObjectWidget {
  const _Zoom({required this.position, required super.child});
  final ScrollPosition position;

  @override
  _RenderZoom createRenderObject(BuildContext context) => _RenderZoom(position);

  @override
  void updateRenderObject(BuildContext context, _RenderZoom renderObject) {
    renderObject.position = position;
  }
}

/// The transform layer doubles as the card's repaint boundary. No second
/// ticker, opacity pass, artwork layer, bitmap copy or per-tick widget build.
class _RenderZoom extends RenderProxyBox {
  _RenderZoom(this._position);
  ScrollPosition _position;
  Matrix4 _matrix = Matrix4.identity();

  @override
  bool get isRepaintBoundary => true;

  set position(ScrollPosition value) {
    // Also refresh after a card has been moved or its neighbours changed.
    markNeedsCompositedLayerUpdate();
    if (identical(value, _position)) return;
    if (attached) _position.removeListener(_scroll);
    _position = value;
    if (attached) _position.addListener(_scroll);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position.addListener(_scroll);
    markNeedsCompositedLayerUpdate();
  }

  @override
  void detach() {
    _position.removeListener(_scroll);
    super.detach();
  }

  void _scroll() {
    // A prefetched card has no layer before its first paint. Also mark
    // retained layers so reversing into the cache uses the new position.
    if (layer != null) markNeedsCompositedLayerUpdate();
  }

  @override
  TransformLayer updateCompositedLayer({required covariant TransformLayer? oldLayer}) {
    final result = oldLayer ?? TransformLayer();
    final viewport = RenderAbstractViewport.maybeOf(this);
    final extent = _position.hasViewportDimension ? _position.viewportDimension : 0.0;
    var scale = 1.0;
    var anchor = 0.0;
    if (viewport != null && extent > 0 && size.height > 0) {
      final top = localToGlobal(Offset.zero, ancestor: viewport).dy;
      final above = top + size.height;
      final below = extent - top;
      final visible = math.min(above, below);
      final band = math.min(size.height, extent * .5);
      if (visible.isFinite && visible < band) {
        // Keep the inward edge under the finger. The outward end scales
        // towards it. A smoothstep joins the middle at zero slope.
        final t = (visible / band).clamp(0.0, 1.0);
        scale = .56 + .44 * t * t * (3 - 2 * t);
        if (above < below) anchor = size.height;
      }
    }
    final x = size.width * .5 * (1 - scale);
    final y = anchor * (1 - scale);
    if (_matrix.storage[0] != scale || _matrix.storage[12] != x || _matrix.storage[13] != y) {
      _matrix = Matrix4.translationValues(x, y, 0)..scaleByDouble(scale, scale, 1, 1);
      PerformanceMonitor.instance.markCardZoom();
    }
    result.transform = _matrix;
    return result;
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    transform.multiply(_matrix);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return result.addWithPaintTransform(
      transform: _matrix,
      position: position,
      hitTest: (result, point) => super.hitTestChildren(result, position: point),
    );
  }
}

class _ShelfEntrance extends StatefulWidget {
  const _ShelfEntrance({required this.child, required this.scale});
  final Widget child;
  final double scale;

  @override
  State<_ShelfEntrance> createState() => _ShelfEntranceState();
}

class _ShelfEntranceState extends State<_ShelfEntrance> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, value: 1)
    ..addListener(() => PerformanceMonitor.instance.mark(FrameActivity.entry));
  ScrollPosition? _position;
  double? _origin;
  double _height = 0;
  bool _scheduled = false;
  int _outside = 0;
  int _from = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = TickerMode.of(context)
        ? Scrollable.maybeOf(context, axis: Axis.vertical)?.position : null;
    if (!identical(next, _position)) {
      _listen(next);
      _origin = null;
      if (_clock.isAnimating) _clock.value = 1;
    }
    _queueMeasure();
  }

  void _listen(ScrollPosition? next) {
    _position?.removeListener(_scroll);
    _position?.isScrollingNotifier.removeListener(_queueMeasure);
    _position = next;
    next?.addListener(_scroll);
    next?.isScrollingNotifier.addListener(_queueMeasure);
  }

  @override
  void didUpdateWidget(_ShelfEntrance old) {
    super.didUpdateWidget(old);
    _queueMeasure();
  }

  // Measure after layout or content changes, never on each scroll tick.
  void _queueMeasure() {
    if (_scheduled || _position == null) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final position = _position;
      if (!mounted || position == null || !position.hasPixels ||
          !position.hasViewportDimension) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) return;
      final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (!y.isFinite) return;
      _origin = position.pixels + y;
      _height = box.size.height;
      _update(position, y, animate: false);
    });
  }

  void _scroll() {
    final origin = _origin;
    final position = _position;
    if (origin == null || position == null || !position.hasViewportDimension) return;
    _update(position, origin - position.pixels, animate: true);
  }

  void _update(ScrollPosition position, double y, {required bool animate}) {
    final viewport = position.viewportDimension;
    if (_height <= 0 || viewport <= 0) return;
    final edge = y + _height <= 0 ? -1 : y >= viewport ? 1 : 0;
    final from = _outside;
    _outside = edge;
    if (edge != 0) {
      if (_clock.isAnimating) _clock.value = 1;
      return;
    }
    if (!animate || from == 0 || !position.isScrollingNotifier.value ||
        position.outOfRange || position.recommendDeferredLoading(context) ||
        (FeedViewport.of(context)?.isMoving() ?? false)) {
      return;
    }
    _from = from;
    _clock.duration = Duration(milliseconds:
        (120 * widget.scale).round().clamp(1, 500));
    _clock.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => MatrixTransition(
    animation: _clock,
    onTransform: (t) {
      final x = 1 - t;
      return Matrix4.translationValues(0, _from * 7.0 * x * x * x, 0);
    },
    child: RepaintBoundary(child: widget.child),
  );

  @override
  void dispose() {
    _listen(null);
    _clock.dispose();
    super.dispose();
  }
}
