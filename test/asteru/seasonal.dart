import 'dart:async';

import 'package:dartotsu/Api/Services/Anilist/Data/Mapper.dart';
import 'package:dartotsu/Core/Services/Model/Season.dart';
import 'package:dartotsu/Api/Services/Anilist/Seasonal.dart';
import 'package:dartotsu/Api/Services/Anilist/Threads.dart';
import 'package:dartotsu/Core/Services/Api/AniTrendz.dart';
import 'package:dartotsu/Core/ThemeManager/AppTheme.dart';
import 'package:dartotsu/Screen/Detail/Components/InfoLayout.dart';
import 'package:dartotsu/Screen/Detail/Components/MediaNewsSheet.dart';
import 'package:dartotsu/Api/Services/MyAnimeList/SeasonDefault.dart';
import 'package:dartotsu/Screen/Feed/SeasonalFeed.dart';
import 'package:dartotsu/Widgets/Components/PagedShelf.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void seasonalTests() {
  final now = DateTime(2026, 12, 28);
  final fall = AnimeSeason.fromDate(now);
  final winter = fall.shift(1);
  test('calendar quarters and year rollover', () {
    expect(fall.label, 'Fall 2026');
    expect(winter.firstDay, 20270101);
    expect(winter.shift(-1).ordinal, fall.ordinal);
    for (var month = 1; month <= 12; month++) {
      expect(AnimeSeason.fromDate(DateTime(2027, month, 28)).name,
          ['Winter', 'Spring', 'Summer', 'Fall'][(month - 1) ~/ 3]);
    }
  });

  test('read the active MAL season, ignoring other links and challenge pages', () {
    const html = '''
      <a class="on">Spring 2027</a>
      <div class="navi-seasonal">
        <a>Fall 2026</a>
        <a class="link on">Winter&nbsp;2027</a>
        <a>Spring 2027</a>
      </div>''';
    expect(parseMalSeasonDefault(html)?.ordinal, winter.ordinal);
    expect(parseMalSeasonDefault('<title>Spring 2027 Anime - MyAnimeList.net</title>')?.label,
        'Spring 2027');
    expect(parseMalSeasonDefault(html.replaceAll('link on', 'link')), isNull);
    expect(parseMalSeasonDefault('<title>Just a moment...</title>Winter 2027'), isNull);
    expect(parseMalSeasonDefault(html.replaceAll('Winter', 'Upcoming')), isNull);
  });

  test('share a lookup, cache an early rollover and expire it at the next quarter', () async {
    var time = DateTime(2026, 12, 31, 23, 58);
    var calls = 0;
    final saved = <int>[];
    final result = Completer<AnimeSeason?>();
    final defaults = SeasonDefaults(now: () => time, remember: saved.add, fetch: () {
      calls++;
      return result.future;
    });
    final a = defaults.refresh();
    final b = defaults.refresh();
    expect(defaults.value.preferred, fall.ordinal);
    result.complete(winter);
    await Future.wait([a, b]);
    await defaults.refresh();
    expect(calls, 1);
    expect(saved, [winter.ordinal]);
    expect(defaults.value, (current: fall.ordinal, preferred: winter.ordinal));
    expect(defaults.untilCheck, const Duration(minutes: 2));
    final restart = SeasonDefaults(now: () => time, confirmed: saved.single,
        fetch: () async => throw TimeoutException('offline'));
    await restart.refresh();
    expect(restart.value.preferred, winter.ordinal);
    time = DateTime(2027, 1);
    expect(defaults.value, (current: winter.ordinal, preferred: winter.ordinal));
    time = DateTime(2027, 4);
    expect(restart.value.preferred, winter.ordinal + 1);
  });

  test('unavailable, old and implausible website results cannot change the default', () async {
    for (final response in [null, fall.shift(-1), fall.shift(2)]) {
      final defaults = SeasonDefaults(now: () => now, fetch: () async => response);
      await defaults.refresh();
      expect(defaults.value.preferred, fall.ordinal);
    }
    final offline = SeasonDefaults(now: () => now, fetch: () => throw StateError('offline'));
    await offline.refresh();
    expect(offline.value.preferred, fall.ordinal);
  });

  Widget browser(SeasonDefaults defaults, List<SeasonRequest> requests, {bool active = true}) =>
      MaterialApp(home: Scaffold(body: TickerMode(enabled: active, child: SeasonBrowser(
        trackerName: 'AniList', genres: const [], defaults: defaults,
        signedIn: false, excludeList: false, allowAdult: false,
        onEdit: (_) {}, onOpen: (_) {}, hidden: (_) => false,
        load: (request, _) async {
          requests.add(request);
          return (entries: <SeasonEntry>[], more: false);
        },
      ))));

  testWidgets('an early MAL change keeps filters and both calendar buttons usable',
      (tester) async {
    final site = Completer<AnimeSeason?>();
    final defaults = SeasonDefaults(now: () => now, fetch: () => site.future);
    final calls = <SeasonRequest>[];
    await tester.pumpWidget(browser(defaults, calls));
    await tester.pumpAndSettle();
    expect(calls.single.season?.label, 'Fall 2026');
    await tester.tap(find.text('TV'));
    await tester.pumpAndSettle();
    site.complete(winter);
    await tester.pumpAndSettle();
    expect(calls.last.season?.label, 'Winter 2027');
    expect(calls.last.format, SeasonFormat.tv);
    expect(find.text('Winter 2027'), findsOneWidget);
    await tester.tap(find.text('This season'));
    await tester.pumpAndSettle();
    expect(calls.last.season?.label, 'Fall 2026');
    await tester.tap(find.text('Next season'));
    await tester.pumpAndSettle();
    expect(calls.last.season?.label, 'Winter 2027');
  });

  for (final upcoming in [false, true]) {
    testWidgets('late MAL result respects a manual choice (upcoming = $upcoming)', (tester) async {
      final site = Completer<AnimeSeason?>();
      final defaults = SeasonDefaults(now: () => now, fetch: () => site.future);
      final calls = <SeasonRequest>[];
      await tester.pumpWidget(browser(defaults, calls));
      await tester.pumpAndSettle();
      await tester.tap(upcoming ? find.text('All upcoming') : find.byTooltip('Previous season'));
      await tester.pumpAndSettle();
      expect(calls.last.season?.label, upcoming ? null : 'Summer 2026');
      final count = calls.length;
      site.complete(winter);
      await tester.pumpAndSettle();
      expect(defaults.value.preferred, winter.ordinal);
      expect(calls.length, count);
      expect(calls.last.season?.label, upcoming ? null : 'Summer 2026');
    });
  }

  testWidgets('retained tab advances on return and while left open without MAL', (tester) async {
    var time = DateTime(2026, 12, 31);
    var checks = 0;
    final defaults = SeasonDefaults(now: () => time, fetch: () async {
      checks++;
      return null;
    });
    final calls = <SeasonRequest>[];
    await tester.pumpWidget(browser(defaults, calls, active: false));
    await tester.pumpAndSettle();
    expect(checks, 0);
    time = DateTime(2027, 3, 31, 23, 59);
    await tester.pumpWidget(browser(defaults, calls));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pumpAndSettle();
    expect(checks, 1);
    expect(calls.last.season?.label, 'Winter 2027');
    time = DateTime(2027, 4);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(calls.last.season?.label, 'Spring 2027');
  });

  test('server-side filters apply across all pages and announcements', () {
    final vars = SeasonRequest(season: winter, allowAdult: false,
      page: 2, onList: false, genre: 'Drama', format: SeasonFormat.movies).variables(now);
    expect(vars, containsPair('year', 2027));
    expect(vars['season'], 'WINTER');
    expect(vars['formats'], ['MOVIE']);
    expect([vars['page'], vars['genre'], vars['adult'], vars['onList']],
        [2, 'Drama', false, false]);
    final upcoming = const SeasonRequest(season: null, allowAdult: true).variables(now);
    expect(upcoming['status'], 'NOT_YET_RELEASED');
    expect(upcoming.keys, isNot(anyOf(contains('season'), contains('year'), contains('adult'))));
  });

  test('continuing TV excludes shows ending before the season', () {
    final request = SeasonRequest(season: winter, allowAdult: false,
      format: SeasonFormat.continuing);
    expect(request.variables(now)['before'], 20270101);
    final page = parseSeasonPage({'Page': {
      'pageInfo': {'hasNextPage': true},
      'media': [
        {'id': 1, 'endDate': {'year': 2026, 'month': 12, 'day': 31}},
        {'id': 2, 'endDate': {'year': 2027, 'month': 1, 'day': 1}},
        {'id': 3, 'isAdult': true},
      ],
    }}, request);
    expect(page.entries.single.media.id, '2');
    expect(page.more, isTrue);
  });

  test('date precision, studios and AniList status survive mapping', () {
    final page = parseSeasonPage({'Page': {
      'pageInfo': {'hasNextPage': false},
      'media': [
        {'id': 1, 'startDate': {'year': 2027, 'month': 7},
         'studios': {'nodes': [{'name': 'Studio A'}]},
         'mediaListEntry': {'id': 42, 'status': 'PLANNING'}},
        {'id': 2}, {'id': 3, 'season': 'FALL', 'seasonYear': 2028},
      ],
    }}, const SeasonRequest(season: null, allowAdult: false));
    expect(page.entries.map((e) => e.premiere), ['July 2027', 'Date TBA', 'Fall 2028']);
    expect(page.entries.first.studio, 'Studio A');
    expect(page.entries.first.media.userStatus, 'PLANNING');
    expect(page.more, isFalse);
  });

  testWidgets('phone starts on this season, ignores a stale result and opens the list editor',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final wait = Completer<SeasonPage>();
    final calls = <SeasonRequest>[];
    String? selected;
    SeasonPage result(String name) => (entries: [
      SeasonEntry(mapAnilistMedia({'id': 1, 'title': {'romaji': name},
        'popularity': 12000, 'averageScore': 82, 'genres': ['Drama']}), 'Example'),
    ], more: false);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SeasonBrowser(
      trackerName: 'AniList', genres: const ['Drama'],
      defaults: SeasonDefaults(now: () => now, fetch: () async => null),
      signedIn: true, excludeList: false, allowAdult: false,
      onEdit: (m) => selected = m.id, onOpen: (_) {}, hidden: (_) => false,
      load: (request, refresh) async {
        calls.add(request);
        if (calls.length == 1) return wait.future;
        return result('Next series');
      },
    ))));
    expect(find.text('Fall 2026'), findsOneWidget);
    expect(calls.single.season?.ordinal, fall.ordinal);
    await tester.tap(find.text('Next season'));
    await tester.pumpAndSettle();
    wait.complete(result('Old result'));
    await tester.pumpAndSettle();
    expect(find.text('Winter 2027'), findsOneWidget);
    expect(calls.last.season?.ordinal, winter.ordinal);
    expect(find.text('Next series'), findsOneWidget);
    expect(find.text('Old result'), findsNothing);
    await tester.tap(find.text('Add to list'));
    expect(selected, '1');
    await tester.tap(find.text('All upcoming'));
    await tester.pumpAndSettle();
    expect(calls.last.season, isNull);
    await tester.tap(find.text('Most popular'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('On my list'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('On my list'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Show anime'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show anime'));
    await tester.pumpAndSettle();
    expect(calls.last.onList, true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retry a failed second page without dropping or duplicating rows', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PagedShelf<String>(
      id: (s) => s, card: (s) => Text(s), load: (page, _) async {
        calls++;
        if (page == 1) return (entries: ['First'], more: true);
        if (calls == 2) throw StateError('interrupted');
        return (entries: ['First', 'Second'], more: false);
      },
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show more'));
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    await tester.tap(find.textContaining('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
  });

  test('tagged thread preview, nested replies and title-specific posting', () {
    expect(mediaThreadsQuery, contains('mediaCategoryId: \$media'));
    final preview = parseTaggedThreads({'Page': {
      'threads': [{'id': 77, 'title': 'Discussion', 'replyCount': 5}],
      'pageInfo': {'hasNextPage': true},
    }});
    expect(preview.entries.single.replies, 5);
    expect(preview.more, true);
    final replies = flattenComments([
      {'id': 1, 'childComments': '[{"id":2,"comment":"~!secret!~"}]'},
      {'id': 3, 'threadId': 78}, {'id': 2},
    ], 77);
    expect(replies.map((e) => e.depth), [0, 1]);
    expect(replies.last.html, contains('markdown_spoiler'));
    for (final (type, format, category) in [
      ('ANIME', 'TV', 1), ('MANGA', 'MANGA', 2), ('MANGA', 'NOVEL', 3),
    ]) {
      final media = mapAnilistMedia({'id': 77, 'type': type, 'format': format});
      final vars = threadVariables(media, ' Title ', ' Message ');
      expect(vars['mediaCategories'], [77]);
      expect(vars['categories'], [category]);
      expect(vars['title'], 'Title');
      expect(InfoLayout.decode('reviews,-threads', anime: media.isAnime).hidden,
          contains(InfoBlock.threads));
    }
  });

  test('news handles article IDs and permits only web links', () {
    expect(normalizeNewsLink('.1234'), 'https://www.animenewsnetwork.com/news/.1234');
    expect(normalizeNewsLink('https://example.org/post'), 'https://example.org/post');
    expect(normalizeNewsLink('javascript:alert(1)'), isEmpty);
    expect(normalizeNewsLink('file:///tmp/example'), isEmpty);
  });

  test('both theme song charts validate slugs and filter missing credits', () {
    for (final chart in [TrendzChart.opening, TrendzChart.ending]) {
      final payload = [{'chart_slug': chart.slug, 'week_number': 10, 'entries': [
        {'rank_current': 2, 'music': {'name': 'B', 'subtext': 'Unknown Artist'}},
        {'rank_current': 1, 'music': {'name': 'A', 'anime_name': 'Series'}},
        {'rank_current': 3, 'unranked': true, 'music': {'name': 'Skip'}},
      ]}];
      final result = parseTrendzApi(chart, payload)!;
      expect(result.entries.map((e) => e.name), ['A', 'B']);
      expect(result.entries.first.sub, 'Series');
      expect(result.entries.last.sub, isEmpty);
      expect(parseTrendzApi(TrendzChart.anime, payload), isNull);
    }
  });

  test('Monochrome and Red preserve readable controls in both brightness modes', () {
    for (final brightness in Brightness.values) {
      for (final name in ['monochrome', 'red']) {
        final theme = AppTheme.byName(name);
        expect(theme.name, name);
        final scheme = theme.themeFor(brightness).colorScheme;
        final fg = scheme.onPrimary.computeLuminance() + 0.05;
        final bg = scheme.primary.computeLuminance() + 0.05;
        expect(fg > bg ? fg / bg : bg / fg, greaterThanOrEqualTo(4.5));
        if (name == 'red') {
          expect(scheme.primary.r, greaterThan(scheme.primary.b));
        } else {
          expect(scheme.primary.r, scheme.primary.b);
        }
      }
    }
  });
}
