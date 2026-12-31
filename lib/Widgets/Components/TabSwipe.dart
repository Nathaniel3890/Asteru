import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'dart:async';

/// A horizontal swipe on an existing control, such as the bottom tab bar.
/// Only the main bar opts into skipping. Notification filters stay single-step.
class TabSwipe extends StatefulWidget {
  const TabSwipe({
    super.key,
    required this.onStep,
    this.allowSkip = false,
    required this.child,
  });

  final ValueChanged<int> onStep;
  final bool allowSkip;
  final Widget child;

  @override
  State<TabSwipe> createState() => _TabSwipeState();
}

class _TabSwipeState extends State<TabSwipe> {
  double _distance = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    dragStartBehavior: DragStartBehavior.down,
    onHorizontalDragStart: (_) => _distance = 0,
    onHorizontalDragUpdate: (d) => _distance += d.delta.dx,
    onHorizontalDragEnd: (d) {
      final velocity = d.primaryVelocity ?? 0;
      final threshold = (MediaQuery.sizeOf(context).width * .17).clamp(48.0, 96.0);
      final fling = velocity.abs() > 450 && _distance.abs() > 24;
      if (!fling && _distance.abs() < threshold) return;
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final forward = (fling ? velocity : _distance) < 0;
      final width = MediaQuery.sizeOf(context).width;
      final count = widget.allowSkip && fling
          ? flickPages(_distance.abs() / width, velocity.abs() / width) : 1;
      widget.onStep(forward != rtl ? count : -count);
    },
    child: widget.child,
  );
}

/// Measure both travel and speed in screen widths so a short tap or an
/// ordinary poster swipe is never interpreted as a multi-page fling.
int flickPages(double travel, double speed) {
  if (speed >= 5 && travel >= .63) return 3;
  if (speed >= 2.65 && travel >= .31) return 2;
  return 1;
}

/// Keep Flutter's fling thresholds and page selection. A critically damped
/// spring shortens the tail of the snap without bouncing past the destination.
class _FeedPhysics extends ClampingScrollPhysics {
  const _FeedPhysics({super.parent});

  @override
  _FeedPhysics applyTo(ScrollPhysics? ancestor) =>
      _FeedPhysics(parent: buildParent(ancestor));

  static final _snap = SpringDescription.withDampingRatio(
    mass: 1, stiffness: 1600, ratio: 1,
  );

  @override
  SpringDescription get spring => _snap;
}

/// Swipes track the finger. Button selections and Android Back jump directly
/// to the chosen page without opening every tab on the way there.
class FeedPager extends StatefulWidget {
  const FeedPager({
    super.key,
    required this.index,
    required this.count,
    required this.onChanged,
    required this.builder,
  });

  final int index;
  final int count;
  final ValueChanged<int> onChanged;
  final IndexedWidgetBuilder builder;

  @override
  State<FeedPager> createState() => _FeedPagerState();
}

class _FeedPagerState extends State<FeedPager> {
  late final pages = PageController(initialPage: widget.index, keepPage: false);
  late int _reported;
  int? _pending;

  @override
  void initState() {
    super.initState();
    _reported = widget.index;
  }

  @override
  void didUpdateWidget(FeedPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;
    _pending = null;
    if (widget.index == _reported) return;
    _serial++;
    _released = null;
    _pending = widget.index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pending == null || !pages.hasClients) return;
      _reported = widget.index;
      pages.jumpToPage(_reported);
      _pending = null;
    });
  }

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  // Observe the original pointer path without stealing Flutter's drag
  // recognizer from vertical lists, the Home carousel or horizontal rows.
  PointerDownEvent? _down;
  int _origin = 0;
  int _lastDir = 0;
  int? _destination;
  Duration? _released;
  ScrollPosition? _row;
  double? _rowStart;
  bool _innerPage = false;
  bool _vertical = false;
  int _serial = 0;

  void _begin(PointerDownEvent e) {
    if (_down != null || !pages.hasClients) {
      _down = null;
      return;
    }
    _serial++;
    _down = e;
    _origin = (pages.page ?? widget.index.toDouble()).round();
    _vertical = false;
    _innerPage = false;
    _row = null;
    _rowStart = null;
  }

  void _move(PointerMoveEvent e) {
    final down = _down;
    if (down == null || e.pointer != down.pointer) return;
    final delta = e.position - down.position;
    if (delta.dy.abs() > kTouchSlop && delta.dy.abs() > delta.dx.abs()) {
      _vertical = true;
    }
  }

  void _end(PointerUpEvent e) {
    final down = _down;
    if (down == null || e.pointer != down.pointer) return;
    _down = null;
    final row = _row;
    final start = _rowStart;
    _row = null;
    final delta = e.position - down.position;
    final elapsed = (e.timeStamp - down.timeStamp).inMicroseconds;
    if (_vertical || elapsed <= 0 || !pages.hasClients ||
        delta.dx.abs() < delta.dy.abs() * 1.35) return;
    final width = pages.position.viewportDimension;
    if (width <= 0) return;
    final travel = delta.dx.abs() / width;
    final speed = travel * 1000000 / elapsed;
    final dir = (delta.dx < 0) != (Directionality.of(context) == TextDirection.rtl) ? 1 : -1;
    final gap = _released == null ? null : down.timeStamp - _released!;
    final repeat = gap != null && !gap.isNegative && gap.inMilliseconds < 430 &&
        _lastDir == dir && speed > 1.2 && travel >= .07;
    final origin = repeat ? (_destination ?? _origin) : _origin;
    final target = (origin + dir * flickPages(travel, speed)).clamp(0, widget.count - 1);
    if (origin == target) return;
    // A new flick on the large artwork belongs to the episode carousel.
    // Only an ongoing tab gesture can carry through it.
    if (!repeat && _innerPage) return;
    final quick = speed > 2.25 && travel >= .235;
    if (!repeat && !quick) {
      if (row == null && (travel >= .5 || (travel >= .14 && speed >= .8))) {
        _destination = target;
        _released = e.timeStamp;
        _lastDir = dir;
      }
      return;
    }
    _released = e.timeStamp;
    _lastDir = dir;
    _destination = target;
    final serial = _serial;
    // Let both recognizers finish handling pointer-up first, then replace
    // their fling. Keeping the original row offset prevents a jump on return.
    scheduleMicrotask(() {
      if (!mounted || serial != _serial || !pages.hasClients || _pending != null) return;
      if (row != null && start != null && row.context.notificationContext?.mounted == true &&
          row.hasPixels && row.hasContentDimensions) {
        row.jumpTo(start.clamp(row.minScrollExtent, row.maxScrollExtent));
      }
      if (MediaQuery.disableAnimationsOf(context)) {
        pages.jumpToPage(target);
      } else {
        pages.animateToPage(target,
          duration: Duration(milliseconds: 154 + 24 * (target - origin).abs()),
          curve: Curves.easeOutCubic);
      }
    });
  }

  // Flutter normally blocks child hit tests for the whole ballistic scroll.
  // Let a new pointer reach the feed in the last tenth of a page. The pager
  // still participates in the gesture arena and finishes snapping on cancel.
  bool _handoff(ScrollUpdateNotification update) {
    if (_down != null && update.depth > 0 && update.dragDetails != null &&
        update.metrics.axis == Axis.horizontal) {
      _innerPage = _innerPage || update.metrics is PageMetrics;
      final source = update.context;
      final nested = source == null ? null : Scrollable.maybeOf(source)?.position;
      if (_row == null && nested != null && nested != pages.position &&
          nested.axis == Axis.horizontal) {
        _row = nested;
        _rowStart = update.metrics.pixels - (update.scrollDelta ?? 0);
      }
    }
    if (update.depth != 0 || update.dragDetails != null || !pages.hasClients) {
      return false;
    }
    final page = pages.page;
    if (page == null) return false;
    final remaining = page.roundToDouble() - page;
    if (remaining.abs() <= .10 && remaining * (update.scrollDelta ?? 0) >= 0) {
      pages.position.context.setIgnorePointer(false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _begin,
    onPointerMove: _move,
    onPointerUp: _end,
    onPointerCancel: (_) { _down = null; _row = null; },
    child: NotificationListener<ScrollUpdateNotification>(
      onNotification: _handoff,
      child: PageView.builder(
        controller: pages,
        physics: const _FeedPhysics(),
        itemCount: widget.count,
        onPageChanged: (index) {
          if (_pending != null) return;
          _reported = index;
          widget.onChanged(index);
        },
        itemBuilder: (context, i) => _RetainedPage(
          child: TickerMode(
            enabled: i == widget.index,
            child: ExcludeFocus(
              excluding: i != widget.index,
              child: RepaintBoundary(child: widget.builder(context, i)),
            ),
          ),
        ),
      ),
    ),
  );
}

class _RetainedPage extends StatefulWidget {
  const _RetainedPage({required this.child});
  final Widget child;

  @override
  State<_RetainedPage> createState() => _RetainedPageState();
}

class _RetainedPageState extends State<_RetainedPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
