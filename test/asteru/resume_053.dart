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

  testWidgets('fast poster flick passes through tabs and leaves the row in place',
      (tester) async {
    int tab = 1;
    final cards = ScrollController();
    addTearDown(cards.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, set) => FeedPager(
        index: tab, count: 4, onChanged: (i) => set(() => tab = i),
        builder: (_, i) => i == 1 ? ListView(
          controller: cards, scrollDirection: Axis.horizontal,
          children: const [SizedBox(width: 2400)],
        ) : const ColoredBox(color: Colors.black),
      ),
    ))));
    await tester.flingFrom(const Offset(710,200), const Offset(-405,0), 3300);
    await tester.pumpAndSettle();
    expect(tab, 3);
    expect(cards.offset, closeTo(0, .01));
    await tester.flingFrom(const Offset(60,200), const Offset(580,0), 4900);
    await tester.pumpAndSettle();
    expect(tab, 0);
  });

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
