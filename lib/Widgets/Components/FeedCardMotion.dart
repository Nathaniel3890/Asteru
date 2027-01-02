import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/widgets.dart';

import '../../Core/Performance/PerformanceMonitor.dart';
import 'TabSwipe.dart' show FeedViewport;

/// Large vertical cards use a centered, timed entrance. Shelf posters keep
/// their native size and the entire row gets just a short vertical glide.
class FeedCardMotion extends StatelessWidget {
  const FeedCardMotion({super.key, required this.child, this.large = true});
  final Widget child;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final feed = context.dependOnInheritedWidgetOfExactType<FeedViewport>();
    if (feed == null || !feed.animateScroll || feed.motionScale <= 0 ||
        MediaQuery.disableAnimationsOf(context)) {
      return large ? RepaintBoundary(child: child) : child;
    }
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (position == null) return RepaintBoundary(child: child);
    return _Entrance(
      position: position,
      large: large,
      enabled: TickerMode.of(context),
      duration: Duration(milliseconds:
          ((large ? 150 : 120) * feed.motionScale).round().clamp(1, 600)),
      child: child,
    );
  }
}

class _Entrance extends SingleChildRenderObjectWidget {
  const _Entrance({required this.position, required this.enabled,
    required this.duration, required this.large, required super.child});
  final ScrollPosition position;
  final bool enabled;
  final Duration duration;
  final bool large;

  @override
  _RenderEntrance createRenderObject(BuildContext context) =>
      _RenderEntrance(position, enabled, duration, large);

  @override
  void updateRenderObject(BuildContext context, _RenderEntrance renderObject) {
    renderObject.configure(position, enabled, duration, large);
  }
}

/// RecyclerView starts its ScaleAnimation when the bound view is first
/// drawn. A sliver may build a card hundreds of pixels before it is visible.
/// Start the clock at first paint, so prefetching cannot use up the animation.
/// Only the transform layer changes. The card itself is a repaint boundary.
class _RenderEntrance extends RenderProxyBox {
  _RenderEntrance(this._position, this._enabled, this._duration, this._large);

  ScrollPosition _position;
  bool _enabled;
  Duration _duration;
  bool _large;
  Ticker? _clock;
  bool _armed = true;
  double _progress = 1;
  double _from = 1;
  Matrix4 _matrix = Matrix4.identity();

  @override
  bool get isRepaintBoundary => true;

  void configure(ScrollPosition next, bool enabled, Duration duration, bool large) {
    if (!identical(_position, next)) {
      if (attached) _position.removeListener(_scroll);
      _position = next;
      if (attached) _position.addListener(_scroll);
      _finish();
    }
    if (_large != large || !enabled || duration != _duration) _finish();
    _duration = duration;
    _large = large;
    _enabled = enabled;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    markNeedsCompositedLayerUpdate();
    _position.addListener(_scroll);
  }

  @override
  void detach() {
    _position.removeListener(_scroll);
    _clock?.stop();
    _progress = 1;
    _armed = true;
    super.detach();
  }

  @override
  void dispose() {
    _clock?.dispose();
    super.dispose();
  }

  void _finish() {
    _clock?.stop();
    if (_progress == 1) return;
    _progress = 1;
    markNeedsCompositedLayerUpdate();
  }

  void _scroll() {
    // The viewport removes fully hidden layers. Re-arm only those, so a
    // direction change, image arrival or partial clip never restarts a card.
    if (_armed || layer?.attached != false) return;
    _armed = true;
    _clock?.stop();
    _progress = 1;
    markNeedsCompositedLayerUpdate();
  }

  void _tick(Duration elapsed) {
    if (!attached || layer?.attached != true || !_enabled) {
      _armed = true;
      _finish();
      return;
    }
    if (elapsed >= _duration) {
      _finish();
    } else {
      _progress = elapsed.inMicroseconds / _duration.inMicroseconds;
      markNeedsCompositedLayerUpdate();
    }
  }

  // Keep the centered Android overshoot short on these wide cards.
  // At normal speed it peaks around 108.5% at 89 ms and settles at 150 ms.
  static double _zoom(double t) {
    if (t == 0 || t == 1) return t;
    final x = t - 1;
    const tension = 1.55;
    return 1 + x * x * ((1 + tension) * x + tension);
  }

  @override
  TransformLayer updateCompositedLayer({required covariant TransformLayer? oldLayer}) {
    final result = oldLayer ?? TransformLayer();
    if (_armed) {
      _armed = false;
      if (_enabled && _position.isScrollingNotifier.value &&
          _position.hasContentDimensions && !_position.outOfRange && !size.isEmpty) {
        if (!_large) {
          final viewport = RenderAbstractViewport.maybeOf(this);
          final top = localToGlobal(Offset.zero, ancestor: viewport).dy;
          _from = top < 0 ? -1 : 1;
        }
        _progress = 0;
        (_clock ??= Ticker(_tick)).start();
      }
    }

    final scale = _large ? _zoom(_progress) : 1.0;
    final remaining = 1 - _progress;
    final x = size.width * .5 * (1 - scale);
    final y = _large ? size.height * .5 * (1 - scale)
        : _from * 7 * remaining * remaining * remaining;
    if (_matrix.storage[0] != scale || _matrix.storage[12] != x || _matrix.storage[13] != y) {
      _matrix = Matrix4.translationValues(x, y, 0)..scaleByDouble(scale, scale, 1, 1);
      final monitor = PerformanceMonitor.instance;
      if (_large) monitor.markCardZoom();
      monitor.mark(FrameActivity.entry);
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
    if (_matrix.storage[0] == 0) return false;
    return result.addWithPaintTransform(
      transform: _matrix,
      position: position,
      hitTest: (result, point) => super.hitTestChildren(result, position: point),
    );
  }
}
