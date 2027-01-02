import 'package:dartotsu/Api/Services/Anilist/Data/Mapper.dart'
    show mapAnilistMedia, mapAnilistDetail;
import 'package:dartotsu/Api/Services/MyAnimeList/Data/TitleStats.dart';
import 'package:dartotsu/Screen/Detail/Components/MalStatistics.dart';
import 'dart:async';

import 'package:dartotsu/Api/Services/Anilist/AnilistService.dart';
import 'package:dartotsu/Api/Services/MyAnimeList/Data/Mapper.dart';
import 'package:dartotsu/Api/Services/MyAnimeList/MalService.dart';
import 'package:dartotsu/Api/Services/MyAnimeList/Seasonal.dart';
import 'package:dartotsu/Core/Services/Api/LibraryCache.dart';
import 'package:dartotsu/Core/Services/Model/Season.dart';
import 'package:dartotsu/Core/Services/Screens/SeasonalView.dart';
import 'package:dartotsu/Screen/Feed/FeedTabs.dart';
import 'package:dartotsu/Api/Services/MyAnimeList/SeasonDefault.dart';
import 'package:dartotsu/Screen/Feed/SeasonalFeed.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void malSeasonalTests() {
  final winter = AnimeSeason.fromDate(DateTime(2027, 1));
  const genres = {'Action': 1, 'Romance': 22};

  test('statistics require an exact MAL ID and distinguish manga from anime', () {
    final anime = mapMalMedia({'id': 7, 'mean': 8.47, 'rank': 123}, anime: true);
    final manga = mapMalMedia({'id': 7}, anime: false);
    expect(malStatsPath('mal', anime), '/anime/7/statistics');
    expect(malStatsPath('mal', manga), '/manga/7/statistics');
    expect(malExtras[anime]?.mean, 8.47);
    expect(knownMalScore('mal', anime), 8.47);
    expect(knownMalScore('anilist', anime), isNull);
    final other = mapAnilistMedia({'id': 333, 'type': 'MANGA'});
    expect(malStatsPath('anilist', other), isNull);
    mapAnilistDetail(other, {'idMal': 555});
    expect(malStatsPath('anilist', other), '/manga/555/statistics');
    expect(malStatsPath('kitsu', other), isNull);
  });

  test('MAL title scores use the exact anime or manga ID and published mean', () async {
    for (final kind in ['anime', 'manga']) {
      final score = await fetchMalScore('/$kind/55/statistics', (path) async {
        expect(path, '/$kind/55');
        return {'id': 55, 'mean': 8.47, 'my_list_status': {'score': 6}};
      });
      expect(score, 8.47);
    }
    expect(await fetchMalScore('/manga/4/statistics', (_) async =>
        {'id': 4, 'mean': null, 'score': 8}), isNull);
    await expectLater(fetchMalScore('/anime/4/statistics', (_) async =>
        {'id': 5, 'mean': 7.77}), throwsFormatException);
    for (final value in [0, -1, 11, 'NaN', null]) {
      expect(malTitleScore(value), isNull);
    }
    expect(malTitleScore(10), 10.0);
  });

  testWidgets('MAL button only shows its label even when a score is known', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body:
      MalStatisticsButton(path: '/anime/55/statistics', title: 'Example anime',
          anime: true, initialScore: 8.4))));
    expect(find.text('MAL statistics'), findsOneWidget);
    expect(find.textContaining('8.40'), findsNothing);
  });

  testWidgets('a failed MAL score lookup leaves charts usable and can be retried',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MalStatisticsSheet(
      title: 'Example anime',
      loadScore: (refresh) async {
        if (!refresh) throw StateError('Network error');
        return 9.02;
      },
      load: (_) async => MalTitleStats.parse({'data': {
        'watching': 15, 'scores': [{'score': 7, 'votes': 100}],
      }}, anime: true),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('MAL score unavailable'), findsOneWidget);
    expect(find.text('Watching'), findsOneWidget);
    expect(find.text('100 votes'), findsOneWidget);
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('9.02'), findsOneWidget);
    expect(find.textContaining('/10'), findsNothing);
    expect(find.text('7.00'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('member count is separate from actual votes and invalid bins are ignored', () {
    final stats = MalTitleStats.parse({'data': {
      'watching': 50, 'completed': 180, 'on_hold': 5,
      'dropped': 5, 'plan_to_watch': 10, 'total': 250,
      'scores': [
        {'score': 9, 'votes': 40}, {'score': 10, 'votes': 60},
        {'score': 0, 'votes': 11}, {'score': 3, 'votes': -1},
      ],
    }}, anime: true);
    expect(stats.votes, 100);
    expect(stats.total, 250);
    expect(stats.statuses['Watching'], 50);
    expect(stats.statuses['Plan to watch'], 10);
    expect(stats.statuses.containsKey('Reading'), isFalse);
    expect(stats.scores, {9: 40, 10: 60});
    expect(() => MalTitleStats.parse({}, anime: false), throwsFormatException);
  });

  testWidgets('manga chart renders status totals and ten score bars, then refreshes',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 790));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final calls = <bool>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MalStatisticsSheet(
      title: 'Example manga',
      loadScore: (refresh) async => refresh ? null : 8.47,
      load: (refresh) async {
        calls.add(refresh);
        return MalTitleStats.parse({'data': {
          'reading': 2000, 'completed': 600, 'on_hold': 400, 'plan_to_read': 900,
          'dropped': 100, 'total': 4000,
          'scores': [
            {'score': 10, 'votes': refresh ? 0 : 80},
            {'score': 8, 'votes': refresh ? 0 : 20},
          ],
        }}, anime: false);
      },
    ))));
    await tester.pumpAndSettle();
    final number = find.text('8.47');
    expect(number, findsOneWidget);
    final style = tester.widget<Text>(number).style!;
    expect(style.fontSize, greaterThanOrEqualTo(24));
    expect(style.fontWeight, FontWeight.w800);
    expect(find.textContaining('/10'), findsNothing);
    expect(find.bySemanticsLabel('MyAnimeList score, 8.47 out of 10'), findsOneWidget);
    expect(find.text('Reading'), findsOneWidget);
    expect(find.text('Watching'), findsNothing);
    expect(find.text('Plan to read'), findsOneWidget);
    expect(find.text('4,000 members'), findsOneWidget);
    expect(find.text('100 votes'), findsOneWidget);
    expect(find.text('80.0%'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNWidgets(15));
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(calls, [false, true]);
    expect(find.text('No scores yet.'), findsOneWidget);
    expect(find.text('Not yet rated on MAL'), findsOneWidget);
    expect(find.text('8.47'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('both tracker tabs keep Home and Manga in place', () {
    for (final service in [MalService(), AnilistService()]) {
      final tabs = feedTabsFor(service);
      expect(tabs.map((t) => t.label), ['Anime', 'Home', 'Manga', 'Seasonal']);
      expect(homeTabIndex(service), 1);
      final feed = tabs.last.build(service) as SeasonalFeed;
      expect(feed.service, same(service));
    }
  });

  test('MAL uses its own filters and no account details in public requests', () {
    final query = malSeasonQuery(SeasonRequest(
      season: winter, format: SeasonFormat.continuing, allowAdult: false,
      order: SeasonOrder.trending, page: 2, onList: true, genre: 'Romance',
    ), genres);
    expect(query.path, '/seasons/2027/winter');
    expect(query.params, {
      'page': '2', 'limit': '50', 'order_by': 'members_gained_7d',
      'sort': 'desc', 'sfw': 'true', 'continuing': 'only',
      'filter': 'tv', 'genres': '22',
    });
    final upcoming = malSeasonQuery(const SeasonRequest(
      season: null, format: SeasonFormat.specials,
      order: SeasonOrder.date, allowAdult: true,
    ), genres);
    expect(upcoming.path, '/seasons/upcoming');
    expect(upcoming.params['filter'], 'special,tv_special');
    expect(upcoming.params['order_by'], 'start_date');
    expect(upcoming.params['sort'], 'asc');
    expect(upcoming.params.containsKey('continuing'), isFalse);
    expect(upcoming.params.containsKey('sfw'), isFalse);
    for (final format in SeasonFormat.values) {
      final q = malSeasonQuery(SeasonRequest(
        season: winter, format: format, allowAdult: true,
      ), genres);
      expect(q.params['continuing'], format == SeasonFormat.continuing ? 'only' : 'false');
    }
  });

  test('MAL identifiers, scores, partial dates, duplicate IDs and list overlay', () {
    final mine = mapMalMedia({
      'id': 123, 'my_list_status': {'status': 'plan_to_watch'},
    }, anime: true);
    final data = <String, dynamic>{
      'pagination': {'current_page': 1, 'has_next_page': true},
      'data': [
        {'mal_id': 123, 'title': 'Example', 'type': 'TV', 'score': 8.47,
          'aired': {'prop': {'from': {'year': 2027, 'month': 1}}},
          'studios': [{'name': 'A'}, {'name': 'B'}]},
        {'mal_id': 123},
        {'mal_id': 124, 'rating': 'Rx - Hentai'},
        {'mal_id': 125, 'title': 'Announced'},
      ],
    };
    final result = parseMalSeasonPage(data,
        const SeasonRequest(season: null, allowAdult: false), [mine]);
    expect(result.more, isTrue);
    expect(result.entries.map((e) => e.media.id), ['anime/123', 'anime/125']);
    final card = result.entries.first;
    expect(card.media.userStatus, 'PLANNING');
    expect(card.media.shareLink, 'https://myanimelist.net/anime/123');
    expect(card.scoreLabel, '8.47');
    expect(card.studio, 'A • B');
    expect(card.premiere, 'January 2027');
    expect(result.entries.last.premiere, 'Date TBA');
    expect(result.entries.last.media.userStatus, isNull);
    expect(() => parseMalSeasonPage(data,
        const SeasonRequest(season: null, page: 2, allowAdult: true), []),
        throwsFormatException);
  });

  test('an old account cannot refill the cache after logout', () async {
    final first = Completer<int>();
    final second = Completer<int>();
    var loads = 0;
    final cache = LibraryCache<int>(load: (_) =>
        ++loads == 1 ? first.future : second.future);
    final old = cache.get();
    cache.clear();
    final active = cache.get();
    first.complete(10);
    await old;
    expect(cache.value, isNull);
    expect(cache.get(), same(active));
    second.complete(20);
    expect(await active, 20);
    expect(await cache.get(), 20);
    expect(loads, 2);
  });

  testWidgets('MAL account controls skip unmatched pages and track edits', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final changes = StreamController<SeasonListChange>.broadcast();
    addTearDown(changes.close);
    final pages = <int>[];
    String? edited;
    String? opened;
    final saved = mapMalMedia({
      'id': 32, 'title': 'Saved show',
      'my_list_status': {'status': 'plan_to_watch'},
    }, anime: true);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SeasonBrowser(
      trackerName: 'MyAnimeList', genres: const ['Action', 'Drama'],
      defaults: SeasonDefaults(now: () => DateTime(2027, 1, 2), fetch: () async => winter),
      allowAdult: false, signedIn: true,
      excludeList: false, changes: changes.stream,
      onEdit: (m) => edited = m.id, onOpen: (m) => opened = m.id,
      hidden: (_) => false,
      load: (request, _) async {
        if (request.onList == true) pages.add(request.page);
        final item = request.page == 1
            ? mapMalMedia({'id': 31, 'title': 'Other show'}, anime: true)
            : saved;
        return (entries: [SeasonEntry(item, '')], more: request.page == 1);
      },
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Winter 2027'), findsOneWidget);
    await tester.tap(find.text('Most popular'));
    await tester.pumpAndSettle();
    expect(find.text('MyAnimeList'), findsOneWidget);
    expect(find.text('AniList'), findsNothing);
    await tester.ensureVisible(find.text('On my list'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('On my list'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Show anime'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show anime'));
    await tester.pumpAndSettle();
    expect(pages, [1, 2]);
    expect(find.text('Other show'), findsNothing);
    await tester.tap(find.text('Saved show'));
    expect(opened, 'anime/32');
    await tester.tap(find.text('Planning'));
    expect(edited, 'anime/32');
    changes.add((id: 'anime/32', status: 'CURRENT'));
    await tester.pumpAndSettle();
    expect(find.text('Watching'), findsOneWidget);
    changes.add((id: 'anime/32', status: null));
    await tester.pumpAndSettle();
    expect(find.text('Saved show'), findsNothing);
    expect(find.textContaining('No anime match'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
