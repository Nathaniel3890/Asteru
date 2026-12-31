import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// A downward pull belongs to the viewer even when a scrollable caption
/// wins Flutter's drag gesture. Observe one pointer without taking taps and
/// horizontal swipes away from the story controls.
class StoryDismissRegion extends StatefulWidget {
  const StoryDismissRegion({
    super.key,
    required this.child,
    required this.onPull,
    required this.onEnd,
  });

  final Widget child;
  final ValueChanged<double> onPull;
  final ValueChanged<bool> onEnd;

  @override
  State<StoryDismissRegion> createState() => _StoryDismissRegionState();
}

class _StoryDismissRegionState extends State<StoryDismissRegion> {
  int? _pointer;
  Offset _start = Offset.zero;
  bool _pulling = false;
  VelocityTracker? _tracker;

  void _down(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _start = event.position;
    _tracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
  }

  void _move(PointerMoveEvent event) {
    if (_pointer != event.pointer || _tracker == null) return;
    _tracker!.addPosition(event.timeStamp, event.position);
    final delta = event.position - _start;
    if (!_pulling) {
      if (delta.distance < kTouchSlop) return;
      if (delta.dy <= delta.dx.abs()) {
        // Lock the direction for the rest of this gesture.
        _tracker = null;
        return;
      }
      _pulling = true;
    }
    widget.onPull(delta.dy.clamp(0.0, double.infinity));
  }

  void _finish(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (_pulling) {
      final dy = event.position.dy - _start.dy;
      final velocity = _tracker?.getVelocity().pixelsPerSecond.dy ?? 0;
      final distance = (MediaQuery.sizeOf(context).height * .15).clamp(72.0, 140.0);
      widget.onEnd(event is PointerUpEvent &&
          (dy >= distance || (dy >= 42 && velocity > 700)));
    }
    _pointer = null;
    _tracker = null;
    _pulling = false;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _finish,
    onPointerCancel: _finish,
    child: widget.child,
  );
}
