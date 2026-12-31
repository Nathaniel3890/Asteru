import 'package:dartotsu/Core/ThemeManager/GlassTheme.dart';
import 'package:dartotsu/Screen/Home/Components/UpNext.dart';
import 'package:dartotsu/Core/Services/MediaService.dart';
import 'package:dartotsu/Core/Services/Model/Anime.dart';
import 'package:dartotsu/Core/Services/Model/Media.dart';
import 'package:dartotsu/Screen/Home/HomeLayout.dart';
import 'package:dartotsu/Screen/Home/HomeShelf.dart';
import 'package:dartotsu/Screen/Notifications/NotificationsState.dart';
import 'package:dartotsu/Screen/Social/Stories/StoryDismissRegion.dart';
import 'package:dartotsu/Widgets/Components/TabSwipe.dart';
import 'package:dartotsu/Widgets/Shelf/MediaSection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Service extends Fake implements MediaService {
  @override
  String get id => 'test';
}

class _Notifications extends Fake implements NotificationScreenView {
  @override
  List<NotificationKind> get kinds => const [
    NotificationKind.airing,
    NotificationKind.like,
  ];
}

void swipe051Tests() {
  for (final cards in [false, true]) {
    testWidgets('first ${cards ? "card" : "feed"} drag works during tab settling',
        (tester) async {
      var tab = 0;
      final vertical = ScrollController();
      final horizontal = ScrollController();
      addTearDown(vertical.dispose);
      addTearDown(horizontal.dispose);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
        builder: (context, set) => FeedPager(
          index: tab,
          count: 3,
          onChanged: (i) => set(() => tab = i),
          builder: (_, i) => i != 1
              ? const ColoredBox(color: Colors.black)
              : ListView(controller: vertical, children: [
                  SizedBox(height: 140, child: ListView(
                    controller: horizontal,
                    scrollDirection: Axis.horizontal,
                    children: const [SizedBox(width: 2000)],
                  )),
                  const SizedBox(height: 2000),
                ]),
        ),
      ))));
      await tester.dragFrom(const Offset(720, 310), const Offset(-580, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 96));
      final pager = tester.widget<PageView>(find.byType(PageView)).controller!;
      expect(tab, 1);
      expect(pager.page, inExclusiveRange(.90, 1));
      // No pumpAndSettle before this gesture. A blocked child would either
      // lose the vertical drag or accidentally move to tab 2.
      if (cards) {
        await tester.dragFrom(const Offset(680, 70), const Offset(-450, 0));
      } else {
        await tester.dragFrom(const Offset(400, 440), const Offset(0, -210));
      }
      await tester.pumpAndSettle();
      expect(tab, 1);
      expect(pager.page, closeTo(1, .001));
      expect((cards ? horizontal : vertical).offset, greaterThan(100));
      expect((cards ? vertical : horizontal).offset, 0);
    });
  }

  testWidgets('glass blends only the Up Next background', (tester) async {
    Widget preview(bool glass) => Directionality(textDirection: TextDirection.ltr, child: Theme(
      data: ThemeData(extensions: [if (glass) const GlassTheme(edge: BorderSide.none)]),
      child: const UpNextBackdrop(atTop: true, art: ColoredBox(color: Colors.red)),
    ));
    await tester.pumpWidget(preview(false));
    expect(find.byType(ShaderMask), findsNothing);
    await tester.pumpWidget(preview(true));
    final mask = tester.widget<ShaderMask>(find.byType(ShaderMask));
    expect(mask.blendMode, BlendMode.dstIn);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(ColoredBox), findsOneWidget);
  });

  testWidgets('a pull starting on a cover, caption, or background dismisses once',
      (tester) async {
    var taps = 0;
    final result = <bool>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: StoryDismissRegion(
        onPull: (_) {},
        onEnd: result.add,
        child: Center(child: SizedBox(width: 300, height: 400,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
            child: Column(children: [
              GestureDetector(
                onTap: () => taps++,
                child: const SizedBox(width: 300, height: 230,
                  child: ColoredBox(color: Colors.blue)),
              ),
              const SizedBox(height: 650, child: Text('Caption')),
            ]),
          ))),
      ),
    )));
    await tester.tapAt(const Offset(400, 150));
    expect(taps, 1);
    for (final point in [const Offset(400, 160), const Offset(400, 340), const Offset(20, 160)]) {
      await tester.dragFrom(point, const Offset(0, 180));
      await tester.pumpAndSettle();
    }
    expect(result, [true, true, true]);
    expect(taps, 1);
    await tester.dragFrom(const Offset(400, 300), const Offset(-240, 4));
    await tester.dragFrom(const Offset(400, 300), const Offset(3, -180));
    await tester.pumpAndSettle();
    expect(result, hasLength(3));
    final cancelled = await tester.startGesture(const Offset(240, 160));
    await cancelled.moveBy(const Offset(0, 180));
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(result.last, false);
  });

  testWidgets('notification swipes follow filter order and ignore vertical drags',
      (tester) async {
    final feed = NotificationFeed(_Service(), _Notifications());
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: TabSwipe(onStep: (d) => feed.stepKind(d),
        child: ListView(children: const [SizedBox(height: 1400)])),
    )));
    Future<void> drag(double x, double y) async {
      await tester.dragFrom(const Offset(400, 300), Offset(x, y));
      await tester.pumpAndSettle();
    }
    await drag(200, 0);
    expect(feed.kind.value, isNull);
    await drag(-220, 4);
    expect(feed.kind.value, NotificationKind.airing);
    await drag(0, -160);
    expect(feed.kind.value, NotificationKind.airing);
    await drag(-220, 0);
    expect(feed.kind.value, NotificationKind.like);
    await drag(210, 1);
    expect(feed.kind.value, NotificationKind.airing);
    await drag(210, 1);
    expect(feed.kind.value, isNull);
  });

  testWidgets('external tab selection, swipes, nested rows and Back stay in sync',
      (tester) async {
    int index = 1;
    late ValueChanged<int> select;
    final visits = <int>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, rebuild) {
        select = (i) => rebuild(() => index = i);
        return FeedPager(
          index: index,
          count: 4,
          onChanged: (i) { visits.add(i); select(i); },
          builder: (_, i) => Column(children: [
            Text('Page $i'),
            SizedBox(height: 125, child: ListView(
              scrollDirection: Axis.horizontal,
              children: const [SizedBox(width: 2000)],
            )),
            const Expanded(child: ColoredBox(color: Colors.grey, child: SizedBox.expand())),
          ]),
        );
      },
    ))));
    Future<void> page(int to) async {
      select(to);
      await tester.pumpAndSettle();
      expect(find.text('Page $to').hitTestable(), findsOneWidget);
    }
    await page(3);
    await page(1);
    expect(visits, isEmpty);
    await tester.dragFrom(const Offset(690, 72), const Offset(-550, 0));
    await tester.pumpAndSettle();
    expect(index, 1);
    for (final i in [2, 3, 2, 1, 0]) {
      final left = i > index;
      await tester.dragFrom(Offset(left ? 680 : 120, 340),
        Offset(left ? -545 : 545, 0));
      await tester.pumpAndSettle();
      expect(index, i);
    }
    expect(visits, [2, 3, 2, 1, 0]);
    await page(1);
  });

  testWidgets('Home sends progress, score and unread metadata to the original card',
      (tester) async {
    final title = Media(id: '20', name: 'Test', shareLink: '', userProgress: 3,
      userScore: 87, status: 'RELEASING', anime: Anime(totalEpisodes: 12, nextAiringEpisode: 6));
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      for (final density in HomeDensity.values) {
        final shelf = HomeShelf(title: watching, items: [title],
          service: _Service(), density: density, hold: () {});
        final wrapper = shelf.build(context) as Padding;
        final section = wrapper.child! as MediaSection;
        final card = section.toItem(context, 0, title);
        expect(card.score, 8.7);
        expect(card.unread, 2);
        expect(card.progress, .25);
        expect(card.airing, true);
        expect(card.onLongPress, isNotNull);
        expect(section.data.onTitleLongPress, isNotNull);
      }
      return const SizedBox.shrink();
    })));
  });
}
