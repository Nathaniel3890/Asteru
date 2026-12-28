import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Only the Android tab shell handles exit. Routes above it handle their own Back.
class RootBackGuard extends StatefulWidget {
  const RootBackGuard({
    super.key,
    required this.serviceId,
    required this.selectedIndex,
    required this.defaultIndex,
    required this.onSelect,
    required this.child,
  });

  final String serviceId;
  final int selectedIndex;
  final int defaultIndex;
  final ValueChanged<int> onSelect;
  final Widget child;

  @override
  State<RootBackGuard> createState() => _RootBackGuardState();
}

class _RootBackGuardState extends State<RootBackGuard>
    with WidgetsBindingObserver {
  static const _window = Duration(seconds: 2);
  Timer? _timer;
  final _elapsed = Stopwatch();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _clear() {
    _timer?.cancel();
    _timer = null;
    _elapsed.stop();
  }

  void _cancel() {
    if (_timer != null) setState(_clear);
  }

  @override
  void didUpdateWidget(RootBackGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.serviceId != widget.serviceId ||
        oldWidget.selectedIndex != widget.selectedIndex ||
        oldWidget.defaultIndex != widget.defaultIndex) {
      _clear();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) _clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clear();
    super.dispose();
  }

  void _back(bool didPop, Object? result) {
    if (didPop || !mounted || ModalRoute.isCurrentOf(context) != true) return;
    if (widget.selectedIndex != widget.defaultIndex) {
      _cancel();
      widget.onSelect(widget.defaultIndex);
      return;
    }
    // Check elapsed time too, in case the timer is delayed by a busy frame.
    if (_timer != null && _elapsed.elapsed < _window) {
      _cancel();
      SystemNavigator.pop();
      return;
    }
    setState(() {
      _clear();
      _elapsed
        ..reset()
        ..start();
      _timer = Timer(_window, _cancel);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: _back,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_timer != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.paddingOf(context).bottom + 96,
              child: IgnorePointer(
                child: Center(
                  child: Material(
                    shape: const StadiumBorder(),
                    color: colors.inverseSurface,
                    elevation: 4,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 12,
                      ),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          'Press Back again to exit Asteru',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.onInverseSurface),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
