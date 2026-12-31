import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart' show SpringDescription;

/// A horizontal swipe on an existing control, such as the bottom tab bar.
/// Child scrollers keep priority, and a single gesture can move only one tab.
class TabSwipe extends StatefulWidget {
  const TabSwipe({
    super.key,
    required this.onStep,
    required this.child,
  });

  final ValueChanged<int> onStep;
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
      widget.onStep(forward != rtl ? 1 : -1);
    },
    child: widget.child,
  );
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

  // Flutter normally blocks child hit tests for the whole ballistic scroll.
  // Let a new pointer reach the feed in the last tenth of a page. The pager
  // still participates in the gesture arena and finishes snapping on cancel.
  bool _handoff(ScrollUpdateNotification update) {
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
  Widget build(BuildContext context) => NotificationListener<ScrollUpdateNotification>(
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
