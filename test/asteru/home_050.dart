import 'dart:async';

import 'package:dartotsu/Core/Services/Model/Season.dart';
import 'package:dartotsu/Screen/Home/HomeSections.dart';
import 'package:dartotsu/Widgets/Components/TabSwipe.dart';
import 'package:dartotsu/Widgets/Shelf/CardShelf.dart';
import 'package:dartotsu/Core/Services/Model/Anime.dart';
import 'package:dartotsu/Core/Services/Model/Media.dart';
import 'package:dartotsu/Screen/Home/Components/UpNext.dart';
import 'package:dartotsu/Screen/Home/HomeHides.dart';
import 'package:dartotsu/Screen/Home/HomeLayout.dart';
import 'package:dartotsu/Screen/Home/HomeSchedule.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void home050Tests() {
  final now = DateTime(2027, 1, 15, 12);
  Media show(String id, int hours, {int progress = 2}) => Media(
    id: id, name: 'Series $id', shareLink: '', userProgress: progress, userStatus: 'CURRENT',
    anime: Anime(nextAiringEpisode: 4,
      nextAiringEpisodeTime: now.add(Duration(hours: hours)).millisecondsSinceEpoch ~/ 1000));

  test('keep section order, disabled rows and new provider rows', () {
    final result = homeOrder([upNext, friends, reading], {reading: true, 'other': true, upNext: false});
    expect(result.keys, [reading, upNext, friends]);
    expect(result[upNext], false);
    expect(result[friends], true);
  });

  test('up next skips duplicate, completed and not-yet-aired episodes', () {
    final a = show('1', 2);
    final done = show('2', 2)..userStatus = 'COMPLETED';
    final caughtUp = show('3', 2, progress: 3);
    expect(nextItems([], [a, a, done, caughtUp]).map((e) => e.media), [a]);
  });

  test('local date boundary, old cache, watched, ordering and deduplication', () {
    final a = show('1', 3);
    final b = show('2', 1);
    final old = show('7', 0)..anime!.nextAiringEpisodeTime = 3600;
    expect(todayFor([a, b, b, show('4', 12), old, show('5', -1), show('6', 2, progress: 4)], now)
        .map((e) => e.media.id), ['2', '1']);
  });

  test('seasonal titles can be restored even after the source has changed', () {
    final a = show('72', 1)..notes = 'private note';
    final pref = HomeHides('anilist', 9).snapshots;
    final encoded = pref.encode!({'video/72': a});
    expect(encoded.toString(), isNot(contains('private note')));
    final saved = pref.decode!(encoded);
    expect(homeRows([], {'video/72'}, resume: saved.values).last.media!.single.name, 'Series 72');
  });

  testWidgets('Home keeps a category in place through loading, eviction and a reverse drag',
      (tester) async {
    final scroll = ScrollController();
    final horizontal = ScrollController();
    addTearDown(scroll.dispose);
    addTearDown(horizontal.dispose);
    final result = Completer<SeasonPage>();
    var requests = 0;
    final catalog = HomeSeasonCatalog(() {
      requests++;
      return result.future;
    });
    addTearDown(catalog.dispose);
    final states = <bool>[];
    const nextKey = ValueKey('following row');
    const frame = Duration(microseconds: 8333);

    // Use the same lazy sliver lifetime as Home. No cache here, so moving
    // past this category forces a complete rebuild on the way back.
    await tester.pumpWidget(MaterialApp(home: FeedViewport(
      isMoving: () => false,
      child: CustomScrollView(controller: scroll, cacheExtent: 0, slivers: [
        SliverList(delegate: SliverChildListDelegate([
          const SizedBox(height: 60),
          Builder(builder: (_) => catalog.build((page) {
            states.add(page != null);
            if (page == null) {
              return const FeedShelfPlaceholder(
                width: 112, imageHeight: 160, rowHeight: 220,
                gap: 10, inset: 24, radius: 14, showHeader: false,
              );
            }
            return SizedBox(
              key: const PageStorageKey('seasonal'),
              height: 220,
              child: ListView.builder(
                controller: horizontal, scrollDirection: Axis.horizontal,
                itemExtent: 124, itemCount: 16,
                itemBuilder: (_, i) => Text('poster $i'),
              ),
            );
          })),
          const SizedBox(key: nextKey, height: 220),
          for (var i = 0; i < 14; i++) const SizedBox(height: 220),
        ])),
      ]),
    )));
    final next = find.byKey(nextKey);
    void aligned() {
      expect(tester.getTopLeft(next).dy, closeTo(280 - scroll.offset, .001));
    }
    expect(find.byType(FeedShelfPlaceholder), findsOneWidget);
    aligned();
    result.complete((entries: [SeasonEntry(show('42', 1), '')], more: false));
    await tester.pumpAndSettle();
    aligned();
    expect(horizontal.hasClients, isTrue);
    horizontal.jumpTo(170);
    await tester.pumpAndSettle();
    scroll.jumpTo(1050);
    await tester.pumpAndSettle();
    expect(horizontal.hasClients, isFalse);
    states.clear();

    // Inspect the very first frame, before any FutureBuilder could settle.
    scroll.jumpTo(210);
    await tester.pump(frame);
    expect(states, isNotEmpty);
    expect(states, everyElement(isTrue));
    expect(find.byType(FeedShelfPlaceholder), findsNothing);
    expect(horizontal.offset, closeTo(170, .001));
    aligned();
    final finger = await tester.startGesture(const Offset(140, 220));
    for (final dy in [30.0, 42.0, -18.0, -29.0, 15.0]) {
      await finger.moveBy(Offset(0, dy));
      await tester.pump(frame);
      aligned();
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(states, everyElement(isTrue));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a season page can complete while its shelf or Home is gone', (tester) async {
    final page = Completer<SeasonPage>();
    final catalog = HomeSeasonCatalog(() => page.future);
    addTearDown(catalog.dispose);
    Widget scene() => MaterialApp(home: catalog.build((value) =>
        Text(value == null ? 'waiting' : 'count ${value.entries.length}')));
    await tester.pumpWidget(scene());
    await tester.pumpWidget(const SizedBox());
    page.completeError(StateError('offline'));
    await tester.pump();
    await tester.pumpWidget(scene());
    expect(find.text('count 0'), findsOneWidget);
    final latePage = Completer<SeasonPage>();
    HomeSeasonCatalog(() => latePage.future).dispose();
    latePage.complete((entries: [SeasonEntry(show('73', 1), '')], more: false));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('pager follows a partial drag and retains selection during refresh', (tester) async {
    Widget ui(List<String> ids) => MaterialApp(home: Scaffold(body: SizedBox(
      width: 411, height: 345, child: SwipeDeck(ids: ids,
        itemBuilder: (_, i) => Center(child: Text(ids[i]))))));
    await tester.pumpWidget(ui(['A', 'B', 'C']));
    final gesture = await tester.startGesture(const Offset(380, 125));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-150, 0));
    await tester.pump();
    final pager = tester.widget<PageView>(find.byType(PageView)).controller!;
    expect(pager.page, inExclusiveRange(0, 1));
    await gesture.moveBy(const Offset(-145, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(pager.page, closeTo(1, .01));
    await tester.pumpWidget(ui(['B', 'C']));
    await tester.pumpAndSettle();
    expect(pager.page, closeTo(0, .01));
    await tester.pumpWidget(ui(['C']));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
