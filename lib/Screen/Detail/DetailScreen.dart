import '../../Core/Performance/PerformanceMonitor.dart';
import '../../Utils/Animation/TitleMotion.dart';
import 'TitleArrival.dart';
import 'TitlePalette.dart';
import '../../Core/ThemeManager/Themes/DynamicThemes.dart' show getImageMainColor;
import 'DetailTabHistory.dart';
import 'Components/InfoLayout.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../Widgets/Components/ThemedContainer.dart';

import '../../Core/Offline/OfflineMode.dart';
import '../../Core/State/State.dart';

import 'package:skeletonizer/skeletonizer.dart';

import '../../Core/Services/MediaServiceController.dart';
import '../../Core/Services/Model/Media.dart';
import '../../Widgets/Components/BaseScreen.dart';
import '../../Utils/Extensions/ContextExtensions.dart';
import '../../Api/Services/MyAnimeList/Screens/ThemeSongs.dart';
import '../../Utils/Extensions/IntExtensions.dart';
import '../../Utils/Extensions/Responsive.dart';
import '../../Utils/Nav/DpadNav.dart';
import '../Navbar.dart';
import '../../Widgets/Components/ScrollConfig.dart';
import '../Widgets/ScreenWidgetView.dart';
import '../../Core/ThemeManager/ThemeController.dart';
import '../Widgets/Components/DataSection.dart';
import '../Share/ShareCardSheet.dart';
import 'Comments/CommentsSection.dart';
import 'Components/ThemesSection.dart';
import 'Trailer/TrailerGallery.dart';
import '../Review/ReviewsShelf.dart';
import 'Watch/WatchSection.dart';
import 'Components/DetailHeader.dart';
import '../../Api/Discord/DiscordPresence.dart';
import '../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../Widgets/Components/ScreenState.dart';
import 'DetailState.dart';

class DetailScreen extends StatelessWidget implements TitleDestination {
  final Media media;
  final DetailScreenView view;
  final Mutations? mutations;
  final String? heroTag;
  final int? commentId;

  const DetailScreen({
    super.key,
    required this.media,
    required this.view,
    this.mutations,
    this.heroTag,
    this.commentId,
  });

  static final _colors = TitleColors(getImageMainColor);

  @override
  Widget build(BuildContext context) {
    final theme = find<ThemeController>();
    final page = _TitlePage(this);
    return Watch(() => TitlePalette(
      cover: media.cover,
      enabled: theme.cover.enabled.value,
      load: _colors.resolve,
      decorate: theme.forTitle,
      child: page,
    ));
  }
}

class _TitlePage extends StatefulWidget {
  const _TitlePage(this.screen);
  final DetailScreen screen;

  @override
  State<_TitlePage> createState() => _DetailScreenState();
}

class _DetailScreenState extends BaseScreen<_TitlePage>
    with ScreenStateHost<_TitlePage, DetailState> {
  late final _history = DetailTabHistory(state.tab.value);

  @override
  Widget build(BuildContext context) => TitleUnderlay(child: super.build(context));

  @override
  bool get safeArea => false;

  @override
  DetailState buildState() => DetailState(
    media: widget.screen.media,
    view: widget.screen.view,
    mutations: widget.screen.mutations,
    heroTag: widget.screen.heroTag,
    commentId: widget.screen.commentId,
  );

  @override
  String? get glassBackgroundUrl =>
      state.glassImage ?? super.glassBackgroundUrl;

  @override
  DiscordPresence? get presence => state.presence;

  @override
  Widget buildContent(BuildContext context) {
    // Keep the section widgets stable when only their visibility changes.
    // Each section still observes its own data, theme and layout settings.
    final info = Watch(_infoSliver);
    late final watch = WatchSection(
      key: ValueKey('watch-${state.host.media.value.id}'),
      service: state.view.service,
      media: state.host.media,
      mutations: state.mutations,
    );
    late final comments = CommentsSection(
      key: ValueKey('comments-${state.host.media.value.id}'),
      service: state.view.service,
      media: state.host.media,
      scroll: state.scroll,
      focusId: state.commentId,
    );
    final sections = TitleArrival(
      preview: Watch(() => _entryPreview(context)),
      child: Watch(() => _sheet(context, info, () => watch, () => comments)),
    );
    final content = RefreshIndicator(
      onRefresh: () => state.load(force: true),
      child: Watch(
        () => CustomScrollConfig(
          context,
          physics: const AlwaysScrollableScrollPhysics(),
          controller: state.scroll,
          children: [
            SliverPersistentHeader(
              pinned: true,
              delegate: DetailHeaderDelegate(
                host: state.host,
                top: MediaQuery.paddingOf(context).top,
                glass: find<ThemeController>().useGlassMode.value,
                listLabel: state.listLabel,
                sourceName: state.view.sourceName,
                onEditList: state.mutations == null ? null : state.editList,
                onFavourite: state.canFavourite ? state.toggleFavourite : null,
                favouriteBusy: state.favouriteBusy,
                onLayout: _editLayout,
                onShareCard: _shareCard,
                actionFocus: state.actionFocus,
                toolbarLane: state.lane(0),
                actionsLane: state.lane(1),
                onLaneEdge: state.laneEdge,
                horizontalEdge: state.horizontalEdge,
              ),
            ),
            sections,
          ],
        ),
      ),
    );

    final nav = Watch(
      () => FloatingBottomNavBar(
        standalone: true,
        animateEntrance: false,
        laneKey: state.navLane,
        selectedIndex: state.tab.value,
        onTabSelected: _selectTab,
        items: [
          NavItem(index: 0, icon: Icons.info_rounded, label: getString.navInfo),
          NavItem(
            index: 1,
            icon: state.isAnime
                ? Icons.movie_filter_rounded
                : Icons.import_contacts_rounded,
            label: (state.isAnime ? getString.watch : getString.read)
                .toUpperCase(),
          ),
          if (!find<OfflineMode>().isOffline.value)
            NavItem(
              index: 2,
              icon: Icons.chat_bubble_rounded,
              label: getString.navComments,
            ),
          if (!find<OfflineMode>().isOffline.value)
            const NavItem(index: 3, icon: Icons.ondemand_video_rounded, label: 'TRAILERS'),
        ],
      ),
    );
    final page = Scaffold(
      backgroundColor: Colors.transparent,
      body: FloatingNavLayout(
        nav: nav,
        content: NotificationListener<ScrollNotification>(
          onNotification: (event) {
            if (event is ScrollUpdateNotification) {
              PerformanceMonitor.instance.mark(FrameActivity.titleScroll);
            }
            if (event.depth == 0 && event.metrics.axis == Axis.vertical) {
              if (event is ScrollStartNotification) state.cancelSnap();
              if (event is ScrollEndNotification) state.scheduleSnap();
            }
            return false;
          },
          child: content,
        ),
      ),
    );
    return Watch(() {
      state.tab.value;
      return DetailTabBack(
        previous: _history.previous,
        select: _selectTab,
        child: page,
      );
    });
  }

  // Keep title loading and theme requests running. Only mount the first
  // statistics row if it actually leads this user's Info layout. Don't parse
  // HTML, start trailer players or enumerate sources during the cover flight.
  Widget _entryPreview(BuildContext context) {
    const empty = SliverToBoxAdapter(child: SizedBox(height: 120));
    if (state.tab.value != 0 || state.widgets.isEmpty) return empty;
    final first = state.widgets.first;
    if (infoBlock(first) != InfoBlock.stats) return empty;
    final saved = infoPreference(state.isAnime).rx.value;
    if (saved.isNotEmpty) {
      final layout = InfoLayout.decode(saved, anime: state.isAnime);
      if (layout.order.where((b) => !layout.hidden.contains(b)).firstOrNull
          != InfoBlock.stats) return empty;
    }
    return SliverToBoxAdapter(child: Padding(
      padding: EdgeInsets.only(top: Dimens.gapLg),
      child: first.widget,
    ));
  }

  Widget _sheet(
    BuildContext context,
    Widget info,
    Widget Function() watch,
    Widget Function() comments,
  ) {
    final scheme = context.colorScheme;
    final glass = find<ThemeController>().useGlassMode.value;
    final current = state.tab.value;
    final visited = state.visited.toList();
    Widget keep(int index, Widget sliver) => HeroMode(
      key: ValueKey('title-section-$index'),
      enabled: current == index,
      child: SliverVisibility(
        visible: current == index,
        maintainState: true,
        sliver: sliver,
      ),
    );
    final group = SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: SizedBox(height: Dimens.gapLg)),
        if (visited.contains(0)) keep(0, info),
        if (visited.contains(1)) keep(1, watch()),
        if (visited.contains(2)) keep(2, comments()),
        if (current == 3)
          SliverToBoxAdapter(child: _trailers(true)),
        SliverLayoutBuilder(
          builder: (context, constraints) {
            final base = context.isPhone ? 120.bottomBar() : Dimens.gapXl * 2;
            final fill =
                constraints.viewportMainAxisExtent +
                detailHeaderCollapseRange() -
                constraints.precedingScrollExtent;
            return SliverToBoxAdapter(
              child: SizedBox(height: fill > base ? fill : base),
            );
          },
        ),
      ],
    );
    if (glass) return group;
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(Dimens.radius),
        ),
      ),
      sliver: group,
    );
  }

  void _shareCard() => unawaited(
    showShareCard(context, state.view.service, state.host.media.value),
  );

  Future<void> _editLayout() async {
    final anime = state.isAnime;
    final pref = infoPreference(anime);
    final saved = await editInfoLayout(context, anime, pref.rx.value);
    if (!mounted || saved == null) return;
    final old = InfoLayout.decode(pref.rx.value, anime: anime);
    final next = InfoLayout.decode(saved, anime: anime);
    if (anime && next.hidden.contains(InfoBlock.themes)) state.themes.stopAudio?.call();
    pref.rx.value = saved;
    if (anime && old.hidden.contains(InfoBlock.themes) &&
        !next.hidden.contains(InfoBlock.themes) && !find<OfflineMode>().isOffline.value) {
      unawaited(state.themes.load());
    }
    _selectTab(0, resetScroll: true);
    if (state.scroll.hasClients) state.scroll.jumpTo(0);
  }

  Widget _infoSliver() {
    final preview = !state.ready.value;
    if (preview && (state.view.service.id != 'anilist' || state.widgets.isEmpty)) {
      return SliverToBoxAdapter(child: _skeleton());
    }
    final widgets = state.widgets.toList();
    final reviews = widgets.indexWhere((item) => item.widget is ReviewsShelf);
    final trailerAt = widgets.length.clamp(0, 2);
    final themesAt = reviews < 0 ? widgets.length : reviews;
    final saved = infoPreference(state.isAnime).rx.value;
    final layout = InfoLayout.decode(saved, anime: state.isAnime);
    final blocks = <(InfoBlock?, Widget)>[];
    for (var i = 0; i <= widgets.length; i++) {
      if (!preview && i == trailerAt && !layout.hidden.contains(InfoBlock.trailers)) {
        // Stop the inline player when leaving Info without rebuilding
        // the entire Info list on every tab change.
        blocks.add((InfoBlock.trailers, Watch(() => _trailers(false))));
      }
      if (!preview && i == themesAt && state.isAnime && !layout.hidden.contains(InfoBlock.themes)) {
        blocks.add((InfoBlock.themes, _themes()));
      }
      if (i == widgets.length) break;
      final item = widgets[i];
      blocks.add((infoBlock(item), KeyedSubtree(
        key: ValueKey('detail-$i-${item.title ?? item.type}'),
        child: ScreenWidgetView(
          item, heroPrefix: 'detail:${state.host.media.value.id}',
          onMediaTap: state.open, onCharacterTap: state.openCharacter,
          onStaffTap: state.openStaff,
        ),
      )));
    }
    final arranged = layout.arrange(blocks, original: saved.isEmpty);
    final items = <Widget>[
      if (state.error.value != null) _errorCard(),
      for (final (i, child) in arranged.indexed)
        DpadLane(
          laneKey: state.lane(i + 2),
          memoryKey: 'detail-${state.host.media.value.id}-$i',
          verticalEdge: DpadEdgeBehavior.stop,
          horizontalEdge: state.horizontalEdge,
          onEdge: (d) => state.laneEdge(i + 2, d),
          child: child,
        ),
      if (!preview && arranged.isEmpty)
        Center(child: TextButton(onPressed: _editLayout, child: const Text('Edit Info layout'))),
      if (preview) const LinearProgressIndicator(minHeight: 2),
    ];
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, i) => _KeepAlive(
          child: Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : Dimens.gapLg),
            child: items[i],
          ),
        ),
        childCount: items.length,
      ),
    );
  }

  void _selectTab(int index, {bool resetScroll = false}) {
    final from = state.tab.value;
    if (from == index) return;
    PerformanceMonitor.instance.mark(FrameActivity.titleTab);
    final scroll = state.scroll;
    final offset = scroll.hasClients ? scroll.offset : null;
    final saved = _history.visit(index, offset);
    state.selectTab(index);
    if (resetScroll || offset == null) return;
    final target = saved ?? (index == 3 || from == 3
        ? 0.0
        : offset.clamp(0.0, detailHeaderCollapseRange()).toDouble());
    // Sliver extents belong to the old tab until the next layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || state.tab.value != index || !scroll.hasClients) return;
      final p = scroll.position;
      final value = target.clamp(p.minScrollExtent, p.maxScrollExtent).toDouble();
      if ((p.pixels - value).abs() > 0.5) scroll.jumpTo(value);
    });
  }

  Widget _trailers(bool gallery) {
    if (find<OfflineMode>().isOffline.value || (!gallery && state.tab.value != 0)) {
      return const SizedBox.shrink();
    }
    final media = state.host.media.value;
    return TrailerGallery(
      key: ValueKey('trailers-${media.id}-$gallery-${media.trailer}'),
      media: media,
      service: state.view.service,
      expanded: gallery,
      onExpand: () => _selectTab(3),
    );
  }

  Widget _themes() {
    final media = state.host.media.value;
    if (find<OfflineMode>().isOffline.value) {
      return Column(children: [
        if (media.anime?.op?.isNotEmpty ?? false)
          ThemeSongs(title: getString.openings, anime: media.mainName, opening: true, songs: media.anime!.op!),
        if (media.anime?.ed?.isNotEmpty ?? false)
          ThemeSongs(title: getString.endings, anime: media.mainName, opening: false, songs: media.anime!.ed!),
      ]);
    }
    return ThemesSection(
      key: ValueKey('themes-${media.id}'),
      state: state.themes,
      media: media,
    );
  }

  Widget _errorCard() => Padding(
    padding: EdgeInsets.symmetric(horizontal: Dimens.pagePad),
    child: Material(
      color: context.colorScheme.errorContainer,
      borderRadius: Dimens.borderSm,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(
          Icons.cloud_off_rounded,
          color: context.colorScheme.onErrorContainer,
        ),
        title: Text(
          getString.couldntLoadAllDetails,
          style: context.textTheme.bodyLarge?.copyWith(
            color: context.colorScheme.onErrorContainer,
          ),
        ),
        trailing: FilledButton.tonal(
          onPressed: () => state.load(force: true),
          child: Text(getString.retry),
        ),
      ),
    ),
  );

  Widget _skeleton() => Skeletonizer(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: Dimens.pagePad),
          child: ThemedContainer(
            blur: false,
            color: context.colorScheme.surfaceContainerLow,
            borderRadius: Dimens.borderSm,
            padding: EdgeInsets.symmetric(vertical: Dimens.gapLg - 2),
            child: Row(
              children: [
                for (final label in const [
                  'Score',
                  'Popularity',
                  'Favorites',
                  'Duration',
                ])
                  Expanded(
                    child: Column(
                      children: [
                        Text('8.8', style: context.textTheme.titleLarge),
                        Text(label, style: context.textTheme.labelMedium),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        SizedBox(height: Dimens.gapLg),
        DataSection(
          title: getString.synopsis,
          data: const ScreenData(
            text:
                'Loading the details for this title, this should only take a '
                'moment. Loading the details for this title, this should only '
                'take a moment.',
          ),
        ),
        SizedBox(height: Dimens.gapLg),
        DataSection(
          title: getString.details,
          data: const ScreenData(
            rows: [
              ('Episodes', '12'),
              ('Format', 'TV'),
              ('Source', 'Manga'),
              ('Studio', 'Studio Name'),
              ('Season', 'Summer 2016'),
              ('Aired', 'Jan 1, 2016'),
            ],
          ),
        ),
      ],
    ),
  );
}

class _KeepAlive extends StatefulWidget {
  final Widget child;
  const _KeepAlive({required this.child});

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
