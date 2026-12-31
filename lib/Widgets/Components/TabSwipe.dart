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
  const _FeedPhysics(this.origin, {super.parent});

  final int Function() origin;

  @override
  _FeedPhysics applyTo(ScrollPhysics? ancestor) =>
      _FeedPhysics(origin, parent: buildParent(ancestor));

  // Lock both drag and ballistic travel to the neighbours of the tab on
  // which the drag began. A new drag gets its own bounds immediately.
  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (position.viewportDimension <= 0) {
      return super.applyBoundaryConditions(position, value);
    }
    final width = position.viewportDimension;
    final start = origin() * width;
    final pixels = position.pixels;
    final lower = (start - width).clamp(position.minScrollExtent, position.maxScrollExtent);
    final upper = (start + width).clamp(position.minScrollExtent, position.maxScrollExtent);
    if (value < lower && value < pixels) {
      return value - (pixels < lower ? pixels : lower);
    }
    if (value > upper && value > pixels) {
      return value - (pixels > upper ? pixels : upper);
    }
    return 0;
  }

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
    this.motionScale = 1,
  });

  final int index;
  final int count;
  final ValueChanged<int> onChanged;
  final IndexedWidgetBuilder builder;
  final double motionScale;

  @override
  State<FeedPager> createState() => _FeedPagerState();
}

class _FeedPagerState extends State<FeedPager> with SingleTickerProviderStateMixin {
  late final _entrance = AnimationController(vsync: this, value: 1);
  late final _motion = Listenable.merge([pages, _entrance]);
  late int _origin;
  late final pages = PageController(initialPage: widget.index, keepPage: false);
  late int _reported;
  int? _pending;

  @override
  void initState() {
    super.initState();
    _origin = _reported = widget.index;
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
      _origin = _reported = widget.index;
      pages.jumpToPage(_reported);
      if (_animate) {
        _entrance.duration = Duration(milliseconds: (300 * widget.motionScale).round());
        _entrance.forward(from: 0);
      } else {
        _entrance.value = 1;
      }
      _pending = null;
    });
  }

  @override
  void dispose() {
    _entrance.dispose();
    pages.dispose();
    super.dispose();
  }

  bool get _animate => widget.motionScale > 0 &&
      !MediaQuery.disableAnimationsOf(context);

  bool _scroll(ScrollNotification event) {
    // Nested lists and the episode carousel own their entire gesture, even
    // when bouncing at an edge. Never redirect their velocity or reset them.
    if (event.depth != 0 || !pages.hasClients) return false;
    if (event is ScrollStartNotification && event.dragDetails != null) {
      _origin = _reported;
      if (_entrance.isAnimating) _entrance.value = 1;
    } else if (event is ScrollUpdateNotification && event.dragDetails == null) {
      // Let the next touch reach a row even while the page finishes snapping.
      pages.position.context.setIgnorePointer(false);
    }
    return false;
  }

  // Direct selections use a 300 ms top-centred zoom with a 200 ms fade.
  // Scrub the same effect with swipe progress so there is no second animation
  // on release. Only transform the retained layer, never rebuild its feed.
  Widget _transition(int index, Widget child) {
    final enabled = _animate;
    return AnimatedBuilder(
      animation: _motion,
      child: child,
      builder: (context, feed) {
        var t = 1.0;
        if (enabled && pages.hasClients && pages.position.hasContentDimensions) {
          if (index == _origin) {
            t = _entrance.value;
          } else {
            final distance = ((pages.page ?? _origin.toDouble()) - index).abs();
            t = (1 - distance).clamp(0.0, 1.0);
          }
        }
        final remaining = 1 - t;
        final scale = 1 + .30 * remaining * remaining * (2.4 * remaining - 1.4);
        final opacity = t >= 2 / 3 ? 1.0 : Curves.easeInOut.transform(t * 1.5);
        return ClipRect(
          child: Opacity(
            opacity: opacity,
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.topCenter,
              child: feed,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
    onNotification: _scroll,
    child: PageView.builder(
      controller: pages,
      physics: _FeedPhysics(() => _origin),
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
            child: _transition(i, RepaintBoundary(child: widget.builder(context, i))),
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
