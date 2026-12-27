import 'dart:async';
import 'dart:convert';

import 'package:dartotsu/Api/Services/Anilist/AnilistService.dart';
import 'package:dartotsu/Api/Services/Anilist/Data/User.dart';
import 'package:dartotsu/Api/Services/Anilist/Prefs.dart';
import 'package:dartotsu/Api/Services/Anilist/Queries.dart';
import 'package:dartotsu/Api/Services/Anilist/Reads.dart';
import 'package:dartotsu/Core/Services/Api/SectionJobs.dart';
import 'package:dartotsu/Core/Services/Model/Media.dart';
import 'package:dartotsu/Core/Services/Screens/ScreenWidget.dart';
import 'package:dartotsu/Core/Services/SectionCache.dart';
import 'package:flutter_test/flutter_test.dart';

void loadingTests() {
  late AniListReads reads;
  late DateTime now;
  late int calls;
  setUp(() {
    calls = 0;
    now = DateTime.utc(2026);
    reads = AniListReads(clock: () => now);
  });

  Future<String> get({
    String session = 'a', bool fresh = false, bool reuse = true,
    bool auth = true, String gql = '{ Media { id } }', int page = 1,
    Future<String> Function()? load,
  }) => reads.run<String>(
    session: session, gql: gql, variables: {'page': page}, authenticated: auth,
    fresh: fresh, reuse: reuse, load: load ?? () async => (++calls).toString(),
    decode: (body) => body,
  );

  test('concurrent reads share one request, and the next manual refresh is fresh', () async {
    final results = await Future.wait(List.generate(10, (_) => get()));
    expect(results.toSet(), {'1'});
    expect(await get(), '1');
    expect(await get(fresh: true), '2');
    expect(await get(), '2');
    now = now.add(const Duration(seconds: 46));
    expect(await get(), '3');
  });

  test('read cache separates accounts, public calls and query variables', () async {
    await get();
    expect(await get(page: 2), '2');
    expect(await get(auth: false), '3');
    expect(await get(session: 'b'), '4');
    expect(await get(), '5');
    expect(await get(reuse: false), '6');
    expect(await get(reuse: false), '7');
  });

  test('two progress mutations always run and invalidate older in-flight reads', () async {
    final gate = Completer<String>();
    final slow = get(load: () => gate.future);
    await Future.wait([
      get(gql: 'mutation { SaveMediaListEntry }'),
      get(gql: 'mutation { SaveMediaListEntry }'),
    ]);
    expect(calls, 2);
    expect(await get(), '3');
    gate.complete('old progress');
    await slow;
    expect(await get(), '3');
  });

  test('do not reuse notification resets or failed requests', () async {
    const reset = '{ Page { notifications(resetNotificationCount: true) { id } } }';
    await Future.wait([get(gql: reset), get(gql: reset)]);
    expect(calls, 2);
    await expectLater(get(load: () async => throw StateError('offline')), throwsStateError);
    await get(load: () async => '{"errors":[{}]}');
    expect(await get(), '3');
  });

  test('bounded recent queries evict older responses', () async {
    for (var i = 1; i <= 25; i++) {
      await get(page: i);
    }
    expect(await get(page: 25), '25');
    expect(await get(page: 1), '26');
  });

  test('auto prioritizes the first rows while respecting explicit feed settings', () {
    final rows = [1, 2, 3, 4, 5, 6, 7];
    expect(feedBatches(rows, QueryLoadMode.adaptive), [[1, 2], [3, 4, 5, 6, 7]]);
    expect(feedBatches(rows, QueryLoadMode.sequential).length, 4);
    expect(feedBatches(rows, QueryLoadMode.stacked), [rows]);
    expect(feedBatches([], QueryLoadMode.adaptive), isEmpty);
  });

  test('home shares planned data with recommendations only within the same query', () {
    const all = ['Planned Anime', 'Planned Manga', 'Recommended'];
    final combined = homeSelection(all, 9, 'UPDATED_TIME_DESC', excludeList: false);
    expect('MediaListCollection('.allMatches(combined).length, 2);
    expect(combined, contains('recommended:'));
    final separate = homeSelection(['Recommended'], 9, 'UPDATED_TIME_DESC', excludeList: false);
    expect(separate, contains('recommendedAnime:'));
    expect(separate, contains('recommendedManga:'));
    expect(homeSelection(['Recommended'], 9, 'UPDATED_TIME_DESC', excludeList: true),
        isNot(contains('MediaListCollection(')));
  });

  test('badge changes do not reload feeds, account and language changes do', () {
    final first = anilistFeedScope(const AnilistUser(id: 1, name: 'A'));
    expect(anilistFeedScope(const AnilistUser(id: 1, name: 'A', unreadNotifications: 3)), first);
    expect(anilistFeedScope(const AnilistUser(id: 2, name: 'A')), isNot(first));
    expect(anilistFeedScope(const AnilistUser(id: 1, name: 'A', titleLanguage: 'NATIVE')), isNot(first));
    expect(anilistFeedScope(null), isNot(first));
  });

  test('calendar fetches two pages per round trip and retains list membership', () {
    final doc = calendarSelection(3, 200000);
    expect(doc, contains('first: Page(page: 3'));
    expect(doc, contains('second: Page(page: 4'));
    Map page(int id, bool more) => {
      'pageInfo': {'hasNextPage': more},
      'airingSchedules': [
        {'episode': 7, 'airingAt': 200000, 'media': {
          'id': id, 'countryOfOrigin': 'JP', 'mediaListEntry': {'id': 17, 'status': 'CURRENT'},
        }},
      ],
    };
    final batch = parseCalendarBatch(jsonEncode({'data': {
      'first': page(1, true), 'second': page(2, false),
    }}));
    expect(batch.$1.map((m) => m.id), ['1', '2']);
    expect(batch.$1.first.userListId, 17);
    expect(batch.$2, isFalse);
    final short = parseCalendarBatch(jsonEncode({'data': {'first': page(1, false)}}));
    expect(short.$1.length, 1);
  });

  test('cached rows survive serialization, including legacy snapshots', () async {
    final title = Media(id: '1', name: 'Show', shareLink: '', userProgress: 4);
    final raw = encodeSections({'Anime': [title]});
    for (final source in [raw, jsonDecode(raw)]) {
      expect(decodeSections(source)['Anime']!.single.userProgress, 4);
    }
    final rows = await sectionWidgets([
      () async => {'first': [title]},
      () async => {'second': [title]},
    ], build: ScreenWidget.media).toList();
    expect(rows.length, 2);
    expect(rows.last.map((item) => item.title), ['first', 'second']);
  });
}
