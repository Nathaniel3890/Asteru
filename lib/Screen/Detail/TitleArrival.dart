import 'package:flutter/widgets.dart';

/// The cover must be laid out during Hero measurement. The sections below it
/// can use an inexpensive preview until the real entrance has finished.
class TitleArrival extends StatefulWidget {
  const TitleArrival({super.key, required this.preview, required this.child});

  final Widget preview;
  final Widget child;

  @override
  State<TitleArrival> createState() => _TitleArrivalState();
}

class _TitleArrivalState extends State<TitleArrival> {
  ModalRoute<dynamic>? _route;
  Animation<double>? _animation;
  bool _ready = false;
  bool _queued = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    final route = ModalRoute.of(context);
    final animation = route?.animation;
    if (route == null || animation == null || route.transitionDuration == Duration.zero) {
      _finish();
      return;
    }
    if (!identical(_route, route) || !identical(_animation, animation)) {
      _animation?.removeStatusListener(_status);
      _route = route;
      _animation = animation..addStatusListener(_status);
    }
    // An offstage route can temporarily report progress 1.0. Never mistake
    // that layout pass for completion or mount and tear down the full list.
    if (!route.offstage && animation.isCompleted) _queueFinish();
  }

  void _status(AnimationStatus status) {
    if (status == AnimationStatus.completed) _queueFinish();
  }

  void _queueFinish() {
    if (_queued || _ready) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (!mounted || _ready || _route?.offstage != false ||
          _animation?.isCompleted != true) return;
      setState(_finish);
    });
  }

  void _finish() {
    _animation?.removeStatusListener(_status);
    _animation = null;
    _route = null;
    _ready = true;
  }

  @override
  void dispose() {
    _animation?.removeStatusListener(_status);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ready ? widget.child : widget.preview;
}
