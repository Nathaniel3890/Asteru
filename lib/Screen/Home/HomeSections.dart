import 'dart:async';
import 'package:flutter/material.dart';
import '../../Core/Services/MediaService.dart';
import '../../Core/Services/Model/Media.dart';
import '../../Core/Services/Model/Season.dart';
import '../../Core/State/State.dart';
import '../Detail/Watch/Data/Media/ResumeStore.dart';
import '../Feed/FeedNavigation.dart';
import '../Feed/ScreenWidgetListState.dart';
import '../MediaList/CatchUp.dart';
import '../Social/Stories/StoriesRow.dart';
import '../Widgets/ScreenWidgetView.dart';
import 'Components/LoginPrompt.dart';
import 'Components/UpNext.dart';
import 'HomeHeader.dart';
import 'HomeHides.dart';
import 'HomeLayout.dart';
import 'HomeSchedule.dart';
import 'HomeShelf.dart';

/// Keep the existing feed's account-scoped snapshots, deferred updates,
/// pull-to-refresh, section visibility and load-more callbacks.
class HomeSections extends StatefulWidget {
  final MediaService service;
  final ScreenWidgetListState feed;
  final List<ScreenWidget> rows;
  final Widget? message;
  final bool signedIn;
  const HomeSections({super.key, required this.service, required this.feed,
    required this.rows, required this.signedIn, required this.message});
  @override
  State<HomeSections> createState() => _HomeSectionsState();
}

class _HomeSectionsState extends State<HomeSections> {
  MediaService get service => widget.service;
  final catalogs = <(int, bool, bool), HomeSeasonCatalog>{};

  @override
  void initState() {
    super.initState();
    if (HomeLayout(service).current(const [])[upNext]!) {
      unawaited(ResumeStore.verify(service));
    }
  }

  @override
  void dispose() {
    for (final catalog in catalogs.values) {
      catalog.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Watch(_compose);

  Widget _compose() {
    final layout = HomeLayout(service);
    final density = layout.density.rx.value;
    final feed = widget.feed;
    final titles = widget.rows.where((e) => e.isMedia && !feed.isHidden(e.title))
        .map((e) => e.title!).toList();
    final order = layout.current(titles);
    final hides = HomeHides.forService(service).pref.rx.value;
    final raw = <String, ScreenWidget>{
      for (final row in widget.rows)
        if (row.isMedia && !feed.isHidden(row.title)) row.title!: row,
    };

    // Always offer an anchor if the last visible title or shelf was hidden.
    final concealed = widget.rows.where((e) => feed.isHidden(e.title)).toList();
    final ordered = [for (final e in order.entries)
      if (e.value && raw.containsKey(e.key)) raw[e.key]!];
    if (ordered.isEmpty && concealed.isNotEmpty) {
      ordered.add(const ScreenWidget.media(watching, []));
      order[watching] = true;
    }
    final visible = feed.visible([...ordered, ...concealed]);
    final data = <String, ScreenWidget>{for (final row in visible) row.title!: row};
    final current = <Media>[
      for (final row in raw.values)
        if (isContinueTitle(row.title!)) ...row.media!,
    ];
    final active = <String, Media>{
      for (final m in current) HomeHides.key(m): m,
    }.values.toList();
    final listed = <Media>[...active, ...?raw['Planned Anime']?.media];
    final pool = service.seasonalView;
    final adult = pool?.allowAdult ?? true;
    final exclude = pool?.excludeList ?? false;
    bool eligible(Media m) => !hides.contains(HomeHides.key(m)) &&
        !service.isHiddenMedia(m) && (adult || !m.isAdult);
    final canResume = order[upNext] == true;
    final saved = canResume ? ResumeStore.visible(service)
        .where((e) => !hides.contains(HomeHides.resumeKey(e))).toList() : <ResumeEntry>[];
    final deck = canResume ? nextItems(saved, active.where(eligible)) : <NextItem>[];
    final enabled = order.keys.where((key) => order[key]!).toList();
    final overlay = deck.isNotEmpty && enabled.firstOrNull == upNext &&
        density != HomeDensity.compact;
    void edit() => layout.edit(context, titles);
    final header = HomeHeader(customize: edit, overlay: overlay);
    final parts = <Widget>[];
    void add(String id, Widget child) {
      // The sliver already isolates the row. Never translate it separately
      // from the user's vertical drag, including when it re-enters from above.
      parts.add(KeyedSubtree(key: ValueKey(id), child: child));
    }

    Widget shelf(String title, List<Media> items, {String? label, bool loading = false}) => HomeShelf(
      key: PageStorageKey((feed.cacheId, feed.cacheScope, title)),
      title: title, service: service, items: items, density: density, label: label,
      loading: loading,
      hold: feed.titleLongPress(title),
      sectionBuilder: feed.sectionBuilders[title],
      loadMore: !feed.loadMoreFns.containsKey(title) ? null : () async {
        final next = await feed.loadMoreSection(title);
        final hidden = HomeHides.forService(service).pref.value;
        return next?.where((m) => !hidden.contains(HomeHides.key(m))).toList();
      });

    Widget season(String title, int offset) => Builder(builder: (context) {
      final now = AnimeSeason.fromDate(DateTime.now()).shift(offset);
      final request = SeasonRequest(season: now, allowAdult: adult, onList: exclude ? false : null);
      final catalog = catalogs.putIfAbsent((now.ordinal, adult, exclude),
          () => HomeSeasonCatalog(() => pool!.load(request, false)));
      return catalog.build((page) {
        if (page == null) return shelf(title, const [], loading: true);
        final items = <Media>[
          for (final e in page.entries)
            if (eligible(e.media) && (offset == 0 || e.media.status == 'NOT_YET_RELEASED'))
              e.media,
        ];
        return shelf(title, items.take(16).toList());
      });
    });

    if (!overlay) add('header', header);
    if (layout.stories && enabled.contains(social) && !enabled.contains(friends)) {
      add('activity-loader', StoriesRow(service: service, loadOnly: true));
    }
    if (!widget.signedIn && service.auth != null) add('login', LoginPrompt(service: service));
    for (final (i, row) in widget.rows.indexed) {
      if (!row.isMedia) add('extra-$i', ScreenWidgetView(row));
    }

    final hiddenIndex = visible.indexWhere((r) => feed.isHidden(r.title));
    final anchor = hiddenIndex > 0 ? visible[hiddenIndex - 1].title : null;
    final watched = active.where((m) => m.isAnime && m.genres.isNotEmpty &&
        (m.userProgress ?? 0) > 0).firstOrNull;
    final recommendations = raw['Recommended']?.media ?? const <Media>[];
    final matches = <Media>[];
    if (enabled.contains(similar) && watched != null) {
      final tags = watched.genres.toSet();
      int similarity(Media m) => m.genres.where(tags.contains).length;
      matches.addAll(recommendations.where((m) => m.isAnime &&
        m.id != watched.id && m.userStatus == null && similarity(m) > 0 && eligible(m)));
      matches.sort((a, b) => similarity(b).compareTo(similarity(a)));
      if (matches.length > 10) matches.length = 10;
    }
    for (final title in enabled) {
      switch (title) {
        case upNext:
          if (deck.isEmpty) break;
          final pager = UpNext(items: deck, service: service, density: density, atTop: overlay);
          add(title, overlay ? Stack(children: [pager, header]) : pager);
        case friends:
          add(title, StoriesRow(service: service));
        case airing:
          if (listed.isNotEmpty) add(title, HomeSchedule(service, listed));
        case catchUp:
          final behind = catchUpItems(active);
          if (behind.isNotEmpty) add(title, shelf(title, behind));
        case spotlight:
        case coming:
          if (pool != null && (widget.signedIn || service.id == 'anilist')) {
            add(title, season(title, title == spotlight ? 0 : 1));
          }
        case similar:
          if (matches.isNotEmpty && watched != null) {
            add(title, shelf(title, matches, label: 'Because You Watched ${watched.mainName}'));
          }
        case social:
          if (layout.stories) {
            add(title, Watch(() => shelf(title,
              StoriesRow.watching(service).value.where(eligible).toList())));
          }
        case recent:
          final updates = active.where((m) => (m.userUpdatedAt ?? 0) > 0).toList()
            ..sort((a, b) => b.userUpdatedAt!.compareTo(a.userUpdatedAt!));
          if (updates.isNotEmpty) add(title, shelf(title, updates.take(12).toList()));
        default:
          final source = data[title];
          if (source == null) break;
          final list = title == 'Recommended' && matches.isNotEmpty
              ? recommendations.where((m) => !matches.contains(m)).toList() : source.media!;
          add(title, shelf(title, list));
      }
      if (title == anchor) {
        for (final row in concealed) {
          add(row.title!, shelf(row.title!, row.media!));
        }
      }
    }
    if (parts.isEmpty) add('header', header);
    if (widget.message != null) {
      parts.insert(1, KeyedSubtree(key: const ValueKey("feed-state"), child: widget.message!));
    } else if (saved.isEmpty && ordered.isEmpty && concealed.isEmpty &&
        widget.rows.every((e) => e.isMedia)) {
      final empty = raw.isEmpty;
      final search = empty && service.searchView != null;
      parts.insert(1, Padding(padding: const EdgeInsets.all(22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(empty ? 'Start your list' : 'Your Home, your order',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          if (search) const Padding(padding: EdgeInsets.symmetric(vertical: 10),
            child: Text('Track an episode or chapter to pick up here next time.')),
          FilledButton.icon(onPressed: search ? () => openSearch(context, service) : edit,
            icon: Icon(search ? Icons.search : Icons.tune),
            label: Text(search ? 'Search titles' : 'Customize Home')),
        ])));
    }
    return SliverList(delegate: SliverChildListDelegate(parts));
  }
}

/// Keep the result above the lazy list, without retaining the poster widgets.
/// A new FutureBuilder on an already completed Future would still render a
/// waiting frame every time a shelf leaves the cache and comes back.
class HomeSeasonCatalog {
  final _page = ValueNotifier<SeasonPage?>(null);
  bool _disposed = false;

  HomeSeasonCatalog(Future<SeasonPage> Function() load) {
    unawaited(_read(load));
  }

  Future<void> _read(Future<SeasonPage> Function() load) async {
    SeasonPage page;
    try {
      page = await load();
    } catch (_) {
      // No catalog available. Hide this optional shelf as for an empty page.
      page = (entries: const <SeasonEntry>[], more: false);
    }
    if (!_disposed) _page.value = page;
  }

  Widget build(Widget Function(SeasonPage?) builder) =>
      ValueListenableBuilder<SeasonPage?>(
        valueListenable: _page,
        builder: (_, page, _) => builder(page),
      );

  void dispose() {
    _disposed = true;
    _page.dispose();
  }
}
