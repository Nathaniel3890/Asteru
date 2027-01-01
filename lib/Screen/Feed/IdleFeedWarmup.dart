import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show PointerEvent;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Prepare only neighbouring disk snapshots, one at a time, after interaction
/// has stopped. Never build a hidden tab or issue a speculative API request.
class IdleFeedWarmup extends StatefulWidget {
  const IdleFeedWarmup({
    super.key,
    required this.keys,
    required this.index,
    required this.prepare,
    required this.clear,
    this.onResume,
    required this.child,
  });

  final List<String?> keys;
  final int index;
  final Future<void> Function(String id) prepare;
  final VoidCallback clear;
  final VoidCallback? onResume;
  final Widget child;

  @override
  State<IdleFeedWarmup> createState() => _IdleFeedWarmupState();
}

class _IdleFeedWarmupState extends State<IdleFeedWarmup> with WidgetsBindingObserver {
  final _done = <String>{};
  final _touches = <int>{};
  Timer? _delay;
  bool _current = false;
  bool _foreground = true;
  bool _limited = false;
  bool _queued = false;
  bool _busy = false;
  bool _idle = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    _schedule();
  }

  @override
  void didUpdateWidget(IdleFeedWarmup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.keys, widget.keys)) {
      _done.clear();
      widget.clear();
    } else if (oldWidget.index == widget.index) {
      return;
    }
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final previous = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    if (_current && _foreground && !previous) widget.onResume?.call();
    if (!_foreground) {
      _done.clear();
      _touches.clear();
      widget.clear();
    }
    _schedule();
  }

  @override
  void didHaveMemoryPressure() {
    _limited = true;
    _cancel();
    widget.clear();
  }

  String? get _next {
    for (final i in [widget.index - 1, widget.index + 1]) {
      if (i < 0 || i >= widget.keys.length) continue;
      final key = widget.keys[i];
      if (key != null && !_done.contains(key)) return key;
    }
    return null;
  }

  bool get _eligible => mounted && _current && _foreground && !_limited &&
      _touches.isEmpty && !_busy;

  void _cancel() {
    _delay?.cancel();
    _delay = null;
    _idle = false;
  }

  void _schedule() {
    _cancel();
    if (!mounted || !_current || !_foreground || _limited || _touches.isNotEmpty) return;
    final current = widget.keys[widget.index];
    if (current != null) _done.add(current);
    if (_next == null) return;
    _delay = Timer(const Duration(milliseconds: 650), () {
      _idle = true;
      if (_queued || !_eligible) return;
      _queued = true;
      unawaited(SchedulerBinding.instance.scheduleTask<void>(_prepare, Priority.idle));
    });
  }

  Future<void> _prepare() async {
    _queued = false;
    if (!_eligible || !_idle) return;
    final key = _next;
    if (key == null) return;
    _done.add(key);
    _busy = true;
    try {
      await widget.prepare(key);
    } finally {
      _busy = false;
      if (mounted && _idle) _schedule();
    }
  }

  void _release(PointerEvent event) {
    _touches.remove(event.pointer);
    if (_touches.isEmpty) _schedule();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      _touches.add(e.pointer);
      _cancel();
    },
    onPointerCancel: _release,
    onPointerUp: _release,
    child: NotificationListener<ScrollNotification>(
      onNotification: (event) {
        if (event is ScrollStartNotification || event is ScrollUpdateNotification) {
          if (_delay != null || _idle) _cancel();
        } else if (event is ScrollEndNotification) {
          _schedule();
        }
        return false;
      },
      child: widget.child,
    ),
  );

  @override
  void dispose() {
    _cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.clear();
    super.dispose();
  }
}
