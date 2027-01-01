import 'package:dartotsu/Core/Services/MediaService.dart';
import 'package:dartotsu/Core/Services/Model/Anime.dart';
import 'package:dartotsu/Core/Services/Model/Media.dart';
import 'package:dartotsu/Core/State/Host.dart';
import 'package:dartotsu/Screen/Detail/Watch/Data/Media/ResumeStore.dart';
import 'package:dartotsu/Screen/Home/Components/UpNext.dart';
import 'package:dartotsu/Screen/Home/HomeLayout.dart';
import 'package:dartotsu/Widgets/Components/TabSwipe.dart';
import 'package:dartotsu/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Service extends Fake implements MediaService {}

ResumeEntry _paused(String id, int episode, int at, {bool tracked = false}) => ResumeEntry(
  kind: ResumeKind.watch, serviceId: 'test',
  media: {'id': id, 'shareLink': '', 'name': 'Test $id', 'anime': <String, dynamic>{}},
  sourceId: 'test', unitKey: '$episode', number: episode.toDouble(), title: 'Episode $episode',
  thumbnail: null, position: 1250, duration: 1420, at: at, pastThreshold: tracked,
);

Media _series(String id) => Media(
  id: id, name: 'Series $id', shareLink: '', userProgress: 3,
  anime: Anime(totalEpisodes: 12, episodeDuration: 24),
);

void resume053Tests() {
  test('newest unfinished episodes lead, then bottom-up watching without shelf mutation', () {
    final rows = ['a','b','c','d'].map(_series).toList();
    final older = _paused('b', 6, 2);
    final recent = _paused('b', 7, 4);
    final other = _paused('z', 5, 3);
    final order = nextItems([older, recent, other, older], rows);
    expect(order.map((e) => e.media.id), ['b','z','b','d','c','a']);
    expect(order.map(nextItemId).toSet(), hasLength(6));
    expect(order.first.entry, same(recent));
    expect(rows.map((m) => m.id), ['a','b','c','d']);
    expect(nextItems([], rows).map((e) => e.media.id), ['d','c','b','a']);
    expect(nextItems(List.generate(10, (i) => _paused('$i', 2, i)), rows), hasLength(14));
  });

  test('local stop survives the tracking threshold, restart and thumbnail refresh', () {
    final sample = _paused('s',7,1,tracked:true);
    final entry = ResumeEntry.fromJson(sample.toJson())!.withProgress(7)
        .withThumbnail('https://example.test/frame.jpg');
    expect(ResumeStore.hides(entry, 7), isFalse);
    expect(ResumeStore.hides(entry, 8), isTrue);
    expect(ResumeStore.hides(_paused('s',7,2), 7), isTrue);
    expect(stoppedAt(entry), '20:50 / 23:40');
    expect(entry.startSeconds, 1250);
    expect(ResumeStore.completed(ResumeKind.watch, 1400, 1420), isFalse);
    expect(ResumeStore.completed(ResumeKind.watch, 1420, 1420), isTrue);
    expect(ResumeStore.completed(ResumeKind.read, 95, 100), isTrue);
    final media = entry.buildMedia()..banner = 'https://example.test/banner.jpg';
    expect(nextArtwork((media: media, entry: entry)), entry.thumbnail);
    expect(nextArtwork((media: media, entry: null)), media.banner);
  });

  testWidgets('paused hero shows Resume and exact time, next unstarted episode offers Play',
      (tester) async {
    final theme = ThemeData.dark();
    await tester.pumpWidget(AppRoot(
      title: 'Home', themeMode: ThemeMode.dark, theme: theme, darkTheme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: const [Locale('en')],
      home: Scaffold(body: SizedBox(width: 411, child: UpNext(
        service: _Service(), density: HomeDensity.comfortable, atTop: true,
        items: nextItems([_paused('x',7,5)], [_series('a')]),
      ))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Resume').hitTestable(), findsOneWidget);
    expect(find.text('20:50 / 23:40').hitTestable(), findsOneWidget);
    await tester.dragFrom(const Offset(370,140), const Offset(-300,0));
    await tester.pumpAndSettle();
    expect(find.text('Play').hitTestable(), findsOneWidget);
    expect(find.text('24 min').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fast and repeated poster flicks stay in the row at both ends',
      (tester) async {
    int tab = 1;
    final cards = ScrollController();
    addTearDown(cards.dispose);
    final visits = <int>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, set) => FeedPager(
        index: tab,
        count: 4,
        onChanged: (i) { visits.add(i); set(() => tab = i); },
        builder: (_, i) => i == 1 ? ListView(
          controller: cards, scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          children: const [SizedBox(width: 3200)],
        ) : const ColoredBox(color: Colors.black),
      ),
    ))));
    for (final left in [true, false]) {
      for (int i = 0; i < 3; i++) {
        await tester.flingFrom(Offset(left ? 720 : 80, 200),
          Offset(left ? -580 : 580, 0), 5500);
        if (i == 0) {
          // Start the second flick while the first is still coasting.
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 64));
        } else {
          await tester.pumpAndSettle();
          expect(cards.offset, closeTo(left ? cards.position.maxScrollExtent : 0, .01));
        }
        expect(tab, 1);
        expect(visits, isEmpty);
      }
    }
  });

  testWidgets('a fast or oversized swipe can only reach a neighbouring main tab',
      (tester) async {
    int tab = 1;
    final visits = <int>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, set) => FeedPager(
        index: tab, count: 5,
        onChanged: (i) { visits.add(i); set(() => tab = i); },
        builder: (_, i) => Text('Page $i'),
      ),
    ))));
    final pager = tester.widget<PageView>(find.byType(PageView)).controller!;
    for (final distance in [-600.0, -1560.0, 600.0, 1560.0]) {
      final target = tab + (distance < 0 ? 1 : -1);
      await tester.flingFrom(Offset(distance < 0 ? 720 : 80, 300),
          Offset(distance, 0), 6200);
      await tester.pumpAndSettle();
      expect(tab, target);
      expect(pager.page, closeTo(target, .001));
    }
    expect(visits, [2, 3, 2, 1]);
  });

  testWidgets('fast bottom bar swipes step once in either direction', (tester) async {
    final steps = <int>[];
    await tester.pumpWidget(MaterialApp(home: TabSwipe(
      onStep: steps.add, child: const SizedBox.expand(),
    )));
    await tester.flingFrom(const Offset(720, 300), const Offset(-620, 0), 5700);
    await tester.pumpAndSettle();
    await tester.flingFrom(const Offset(80, 300), const Offset(620, 0), 5700);
    await tester.pumpAndSettle();
    expect(steps, [1, -1]);
  });

  for (final reduced in [false, true]) {
    testWidgets('direct tab entrance respects reduced motion ($reduced)', (tester) async {
      Widget pager(int index) => MaterialApp(home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: FeedPager(
          index: index, count: 4, onChanged: (_) => fail('unrequested tab change'),
          builder: (_, i) => Text('Tab $i'),
        ),
      ));
      await tester.pumpWidget(pager(0));
      await tester.pumpAndSettle();
      await tester.pumpWidget(pager(3));
      expect(find.text('Tab 3').hitTestable(), findsOneWidget);
      await tester.pump();
      final label = find.text('Tab 3');
      final viewport = find.descendant(of: find.byType(FeedPager),
          matching: find.byType(SlideTransition));
      double shift() => tester.widget<SlideTransition>(viewport).position.value.dx;
      expect(find.descendant(of: find.byType(FeedPager),
          matching: find.byType(ScaleTransition)), findsNothing);
      expect(find.descendant(of: find.byType(FeedPager),
          matching: find.byType(Opacity)), findsNothing);
      expect(shift(), closeTo(reduced ? 0 : .035, .001));
      await tester.pump(const Duration(milliseconds: 100));
      if (!reduced) expect(shift(), inExclusiveRange(0, .035));
      await tester.pumpAndSettle();
      expect(shift(), 0);
      expect(label.hitTestable(), findsOneWidget);
      await tester.pumpWidget(pager(1));
      await tester.pump();
      expect(shift(), closeTo(reduced ? 0 : -.035, .001));
      await tester.pumpAndSettle();
      expect(shift(), 0);
      expect(find.text('Tab 1').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('an ordinary fast swipe of the hero still changes episodes',
      (tester) async {
    int tab = 1;
    final inner = PageController();
    addTearDown(inner.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, set) => FeedPager(
        index: tab, count: 4, onChanged: (i) => set(() => tab = i),
        builder: (_, i) => i == 1 ? PageView(controller: inner,
          children: const [Text('A'),Text('B')]) : const SizedBox.shrink(),
      ),
    ))));
    await tester.flingFrom(const Offset(720,150), const Offset(-440,0), 3300);
    await tester.pumpAndSettle();
    expect(tab, 1);
    expect(inner.page, closeTo(1,.01));
  });
}
