import 'dart:ui';

import '../../Utils/Nav/DpadLayers.dart';
import '../../Utils/Nav/DpadNav.dart';

import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../Core/ThemeManager/CardStyleController.dart';
import '../../Model/CardStyle.dart';
import '../../Utils/Animation/WidgetAnimations.dart';
import '../../Utils/Extensions/CardStyleMetrics.dart';
import '../../Utils/Extensions/Responsive.dart';
import '../Components/ScrollConfig.dart';
import '../Components/TabSwipe.dart' show FeedViewport;
import 'CardShelfState.dart';
import 'PosterCard.dart';
import 'ShelfFrame.dart';
import '../../Core/State/State.dart';

class CardShelf extends StatefulWidget {
  final String? title;
  final IconData? trailingIcon;
  final void Function()? onTrailingIconTap;
  final void Function()? onTrailingIconLongPress;
  final void Function()? onTitleTap;
  final void Function()? onTitleLongPress;
  final List<ShelfCardItem>? items;
  final Future<List<ShelfCardItem>?> Function()? onLoadMore;
  final ScrollController? scrollController;

  final Object? dataKey;

  final CardStyle? styleOverride;

  const CardShelf({
    super.key,
    this.title,
    this.trailingIcon,
    this.onTrailingIconTap,
    this.onTrailingIconLongPress,
    this.onTitleTap,
    this.onTitleLongPress,
    required this.items,
    this.onLoadMore,
    this.scrollController,
    this.dataKey,
    this.styleOverride,
  });

  @override
  State<CardShelf> createState() => _CardShelfState();
}

class _CardShelfState extends State<CardShelf> {
  final state = CardShelfState();
  DisposableBuildContext<State<StatefulWidget>>? _feed;
  int _direction = 1;
  bool _scrolled = false;
  bool _entrance = true;
  bool _entranceSet = false;

  bool get _loading => widget.items == null;

  ThemeData get theme => Theme.of(context);

  CardStyle get _style =>
      widget.styleOverride ??
      tryFind<CardStyleController>()?.current ??
      CardStyle.cozy;

  double get _cardW => _style.itemWidth;

  double get _cardH => _style.imageHeight;

  double get _railH => _style.itemHeightFor(context);

  double get _gap => Dimens.cardGap;

  static const _pop = 4.0;

  @override
  void initState() {
    super.initState();
    state.updateItems(widget.items);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entranceSet) return;
    _entranceSet = true;
    // Main tabs already have a page entrance. Avoid an animation controller
    // per poster on top of that, including for off-screen cached shelves.
    if (FeedViewport.of(context) != null) {
      // Above the inner row, the nearest scrollable is the vertical feed.
      _feed = DisposableBuildContext(this);
      _entrance = false;
      return;
    }
    final position = Scrollable.maybeOf(context)?.position;
    _entrance =
        position == null ||
        !position.hasPixels ||
        position.pixels < MediaQuery.sizeOf(context).height * 0.25;
  }

  @override
  void dispose() {
    _feed?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CardShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.dataKey, widget.dataKey)) {
      state.updateItems(widget.items);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && FeedViewport.of(context) != null) {
      final style = _style;
      // For a known category use the real title, header height and content
      // insets from the first frame, including bare shelves and large text.
      final named = widget.title?.isNotEmpty == true;
      return ShelfFrame(
        title: widget.title,
        trailing: named ? const IconButton(
          onPressed: null, icon: Icon(Icons.arrow_forward_rounded, size: 24),
        ) : null,
        child: FeedShelfPlaceholder(
          showHeader: !named,
          width: style.itemWidth,
          imageHeight: style.imageHeight,
          rowHeight: style.itemHeightFor(context) + _pop * 2,
          gap: _gap,
          inset: _inset,
          radius: style.radius,
        ),
      );
    }
    final frame = ShelfFrame(
      title: _loading ? 'Loading' : widget.title,
      onTitleTap: widget.onTitleTap,
      onTitleLongPress: widget.onTitleLongPress,
      trailing: _trailingButton(),
      onHeaderSelect:
          widget.onTrailingIconTap ?? widget.onTrailingIconLongPress,
      child: _buildBody(),
    );
    return _loading ? Skeletonizer(child: frame) : frame;
  }

  Widget? _trailingButton() {
    final icon = widget.trailingIcon;
    if (icon == null || _loading) return null;
    return IconButton(
      icon: Icon(icon, size: 24, color: theme.colorScheme.onSurface),
      onPressed: widget.onTrailingIconTap,
      onLongPress: widget.onTrailingIconLongPress,
    );
  }

  double get _inset => Dimens.cardPad + 8;

  EdgeInsetsDirectional _horizontalPadding(int index, int length) =>
      EdgeInsetsDirectional.only(start: index == 0 ? _inset : _gap, end: _gap);

  Widget _stretchBubble(double progress) {
    return AnimatedContainer(
      duration: animDuration(140),
      curve: Curves.easeOutCubic,
      width: lerpDouble(34, 64, progress),
      height: 42,
      decoration: BoxDecoration(
        color: theme.primaryColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Center(
        child: Transform.translate(
          offset: Offset(progress * 10, 0),
          child: Icon(
            Icons.arrow_forward_ios_rounded,
            color: theme.colorScheme.onPrimary,
            size: 20,
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return SizedBox(
        height: _railH + _pop * 2,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsetsDirectional.only(start: _inset, top: _pop),
          itemCount: 8,
          itemBuilder: (context, index) => Padding(
            padding: EdgeInsetsDirectional.only(end: _gap),
            child: _cardFor(index, ShelfCardItem.skeleton()),
          ),
        ),
      );
    }
    return DpadRow(
      child: SizedBox(
        height: _railH + _pop * 2,
        child: NotificationListener<ScrollNotification>(
          onNotification: (scroll) {
            if (_entrance && scroll is ScrollUpdateNotification &&
                (scroll.scrollDelta ?? 0) != 0) {
              _scrolled = true;
              _direction = scroll.scrollDelta! > 0 ? 1 : -1;
            }
            if (widget.onLoadMore == null) return false;
            return state.scrollListener(scroll, widget.onLoadMore);
          },
          child: CustomScrollConfig(
            context,
            scrollDirection: Axis.horizontal,
            controller: widget.scrollController,
            // One extra cover on each side of each retained feed row.
            cacheExtent: FeedViewport.of(context) == null ? null : _cardW + 2 * _gap,
            physics: const BouncingScrollPhysics(
              decelerationRate: ScrollDecelerationRate.normal,
              parent: AlwaysScrollableScrollPhysics(),
            ),
            children: [
              Watch(() {
                final list = state.items;
                return SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    if (index == list.length) return _loadMoreTrailer();

                    final item = list[index];
                    return RepaintBoundary(
                      key: ValueKey('item:${item.id}'),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: _horizontalPadding(
                            index,
                            list.length,
                          ).add(const EdgeInsets.only(top: _pop)),
                          child: _cardFor(index, item),
                        ),
                      ),
                    );
                  }, childCount: list.length + 1, addRepaintBoundaries: false),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _loadMoreTrailer() {
    if (widget.onLoadMore == null) return const SizedBox(width: 17.5);
    return Watch(() {
      final canLoadMore = state.canLoadMore.value;
      final isLoadingMore = state.isLoadingMore.value;
      final overscroll = state.overscrollProgress.value;
      if (!canLoadMore) return const SizedBox(width: 17.5);

      return Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: 6.5,
            end: _inset,
            top: Dimens.gapSm,
          ),
          child: SizedBox(
            width: _cardW,
            height: _cardH,
            child: DpadFocusable(
              onFocusChange: (focused) {
                state.overscrollProgress.value = focused ? 1 : 0;
              },
              onSelect: () => state.loadMore(widget.onLoadMore),
              child: Center(
                child: AnimatedSwitcher(
                  duration: animDuration(180),
                  child: (overscroll == 0 && !isLoadingMore)
                      ? const SizedBox.shrink()
                      : isLoadingMore
                      ? Skeletonizer(
                          child: OverflowBox(
                            alignment: Alignment.topCenter,
                            minHeight: 0,
                            maxHeight: double.infinity,
                            child: _cardFor(0, ShelfCardItem.skeleton()),
                          ),
                        )
                      : _stretchBubble(overscroll),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _cardFor(int index, ShelfCardItem item) {
    final defaultCard = PosterCard.item(
      item,
      style: widget.styleOverride,
      feedContext: _feed,
    );
    final card = item.cardBuilder?.call(defaultCard) ?? defaultCard;
    if (!_entrance || _scrolled) return card;
    return card.animateHorizontalEntrance(
      index: index,
      direction: _direction,
    );
  }
}

/// A loading shelf needs neither a scrollable nor a controller per poster.
/// Paint the silhouette once, using the user's actual row dimensions.
class FeedShelfPlaceholder extends StatelessWidget {
  const FeedShelfPlaceholder({
    super.key,
    required this.width,
    required this.imageHeight,
    required this.rowHeight,
    required this.gap,
    required this.inset,
    required this.radius,
    this.showHeader = true,
  });

  final bool showHeader;
  final double width, imageHeight, rowHeight, gap, inset, radius;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: rowHeight + (showHeader ? 44 : 0),
    child: CustomPaint(
      painter: _ShelfSilhouette(
        width, imageHeight, gap, inset, radius, showHeader,
        Theme.of(context).colorScheme.onSurface.withValues(alpha: .1),
        Directionality.of(context),
      ),
    ),
  );
}

class _ShelfSilhouette extends CustomPainter {
  const _ShelfSilhouette(this.width, this.imageHeight, this.gap,
      this.inset, this.radius, this.showHeader, this.color, this.direction);

  final bool showHeader;
  final double width, imageHeight, gap, inset, radius;
  final Color color;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || width <= 0 || width + 2 * gap <= 0) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (direction == TextDirection.rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final brush = Paint()..color = color;
    void bar(double x, double y, double w, double h, double r) {
      canvas.drawRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h), Radius.circular(r),
      ), brush);
    }

    if (showHeader) bar(inset, 8, width * 1.2, 17, 8);
    final top = showHeader ? 44.0 : 4.0;
    for (var x = inset; x < size.width; x += width + 2 * gap) {
      bar(x, top, width, imageHeight, radius);
      if (size.height >= top + imageHeight + 24) {
        bar(x, top + 10 + imageHeight, width * .78, 11, 5);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShelfSilhouette old) =>
      width != old.width || imageHeight != old.imageHeight ||
      gap != old.gap || inset != old.inset || radius != old.radius ||
      showHeader != old.showHeader || color != old.color || direction != old.direction;
}
