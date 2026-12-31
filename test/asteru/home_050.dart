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
