import '../../Core/Performance/PerformanceMonitor.dart';
import '../../Utils/Animation/AppMotion.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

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

  @override
  SpringDescription get spring => AppMotion.page;
}

/// Lets a feed defer nonessential work without subscribing to every frame.
class FeedViewport extends InheritedWidget {
  const FeedViewport({super.key, required this.isMoving, this.animateScroll = true,
      this.motionScale = 1,
      required super.child});

  final bool animateScroll;
  final double motionScale;

  static bool motionOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FeedViewport>()?.animateScroll ?? false;

  final bool Function() isMoving;

  static FeedViewport? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FeedViewport>();

  @override
  bool updateShouldNotify(FeedViewport oldWidget) =>
      oldWidget.animateScroll != animateScroll || oldWidget.motionScale != motionScale;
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
    this.onDragPage,
    this.panel,
  });

  final int index;
  final int count;
  final ValueChanged<int> onChanged;
  final IndexedWidgetBuilder builder;
  final double motionScale;
  final ValueChanged<double?>? onDragPage;
  final FeedPanel? panel;

  @override
  State<FeedPager> createState() => _FeedPagerState();
}

class _FeedPagerState extends State<FeedPager> with SingleTickerProviderStateMixin {
  late final _entrance = AnimationController(vsync: this, value: 1);
  static const _still = AlwaysStoppedAnimation<Offset>(Offset.zero);
  Animation<Offset> _slide = _still;
  final _builtPages = <int>{};
  bool _dragging = false;
  final _rowActivity = Stopwatch();
  bool get _moving => _dragging || _entrance.isAnimating ||
      (_rowActivity.isRunning && _rowActivity.elapsedMilliseconds < 140);
  late int _origin;
  late final pages = PageController(initialPage: widget.index, keepPage: false);
  late int _reported;
  int? _pending;

  @override
  void initState() {
    super.initState();
    _origin = _reported = widget.index;
    _entrance.addListener(_markTabFrame);
  }

  void _markTabFrame() => PerformanceMonitor.instance.mark(FrameActivity.tap);

  @override
  void didUpdateWidget(FeedPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;
    _pending = null;
    if (widget.index == _reported) return;
    final target = widget.index;
    _pending = target;
    final monitor = PerformanceMonitor.instance;
    final finish = monitor.measure(LoadStep.tap);
    final finishVisit = monitor.measure(
      _builtPages.contains(target) ? LoadStep.returnTap : LoadStep.firstTap,
    );
    void selectPage() {
      if (!mounted || _pending != target || !pages.hasClients) return;
      if (_dragging) {
        _dragging = false;
        widget.onDragPage?.call(null);
      }
      final forward = target > _reported;
      _origin = _reported = target;
      pages.jumpToPage(target);
      _pending = null;
      if (finish != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _reported == target && widget.index == target) {
            finish();
            finishVisit?.call();
          }
        });
      }
      if (_animate) {
        // Translate the retained feed at its native raster size. Rescaling
        // every poster and text layer is costly on high-density displays.
        _slide = Tween<Offset>(
          begin: Offset(forward ? .035 : -.035, 0),
          end: Offset.zero,
        ).chain(CurveTween(curve: AppMotion.settle)).animate(_entrance);
        _entrance.duration = Duration(milliseconds: (300 * widget.motionScale).round());
        _entrance.forward(from: 0);
      } else {
        _entrance.value = 1;
      }
    }

    // An attached viewport can show the destination in the same layout as
    // its selected button. Only wait when the pager has not been sized yet.
    if (pages.hasClients && pages.position.hasViewportDimension) {
      selectPage();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => selectPage());
    }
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
    if (!pages.hasClients) return false;
    if (event.depth != 0) {
      if (event is ScrollUpdateNotification) {
        final activity = event.metrics.axis == Axis.horizontal
            ? FrameActivity.row
            : event.dragDetails != null ? FrameActivity.scroll : FrameActivity.coast;
        PerformanceMonitor.instance.mark(activity, panel: widget.panel);
      }
      if (event.metrics.axis == Axis.horizontal) {
        // Do not hold a row's ScrollPosition after the list recycles it.
        if (event is ScrollStartNotification || event is ScrollUpdateNotification) {
          _rowActivity..reset()..start();
        } else if (event is ScrollEndNotification) {
          _rowActivity.stop();
        }
      }
      return false;
    }
    if (event is ScrollStartNotification && event.dragDetails != null) {
      _origin = _reported;
      _dragging = true;
      if (_entrance.isAnimating) _entrance.value = 1;
    } else if (event is ScrollEndNotification && _dragging) {
      _dragging = false;
      widget.onDragPage?.call(null);
    }
    if (_dragging && event is ScrollUpdateNotification) {
      PerformanceMonitor.instance.mark(FrameActivity.swipe);
      widget.onDragPage?.call(pages.page);
    }
    if (event is ScrollUpdateNotification && event.dragDetails == null) {
      // Let the next touch reach a row even while the page finishes snapping.
      pages.position.context.setIgnorePointer(false);
    }
    return false;
  }

  // A swipe is a plain horizontal scroll. A tap gets one short entrance on
  // the retained viewport, never a full-screen opacity layer on each feed.
  @override
  Widget build(BuildContext context) {
    final pager = NotificationListener<ScrollNotification>(
      onNotification: _scroll,
      child: PageView.builder(
        controller: pages,
        physics: _FeedPhysics(() => _origin),
        itemCount: widget.count,
        onPageChanged: (index) {
          if (_pending != null) return;
          _reported = index;
          final finish = PerformanceMonitor.instance.measure(LoadStep.swipe);
          widget.onChanged(index);
          if (finish != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _reported == index) finish();
            });
          }
        },
        itemBuilder: (context, i) {
          _builtPages.add(i);
          return _RetainedPage(
            child: TickerMode(
              enabled: i == widget.index,
              child: ExcludeFocus(
                excluding: i != widget.index,
                child: HeroMode(
                  enabled: i == widget.index,
                  child: widget.builder(context, i),
                ),
              ),
            ),
          );
        },
      ),
    );
    return ClipRect(
      child: SlideTransition(
        textDirection: Directionality.of(context),
        position: _animate ? _slide : _still,
        child: FeedViewport(
          isMoving: () => _moving,
          animateScroll: _animate,
          motionScale: widget.motionScale,
          child: RepaintBoundary(child: pager),
        ),
      ),
    );
  }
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
