import 'package:dartotsu/Core/Services/Features/NavbarProvider.dart';
import 'package:dartotsu/Screen/MainTabBar.dart';
import 'package:dartotsu/Widgets/Components/TabSwipe.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _items = [
  NavItem(index: 0, icon: Icons.movie_filter_rounded, label: 'Anime'),
  NavItem(index: 1, icon: Icons.home_rounded, label: 'Home'),
  NavItem(index: 2, icon: Icons.menu_book_rounded, label: 'Manga'),
  NavItem(index: 3, icon: Icons.calendar_month_rounded, label: 'Seasonal'),
];

void mainTabTests() {
  for (final flat in [false, true]) {
    testWidgets('mobile tab bar handles rapid taps and narrow screens (flat $flat)',
        (tester) async {
      final drag = ValueNotifier<double?>(null);
      addTearDown(drag.dispose);
      var index = 1;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
        child: SizedBox(width: 288, child: StatefulBuilder(
          builder: (_, set) => MainTabBar(
            flat: flat, items: _items, index: index, drag: drag, motionScale: 1,
            onSelect: (next) => set(() => index = next),
          ),
        )),
      ))));
      await tester.pumpAndSettle();
      final bar = find.byType(MainTabBar);
      expect(tester.getSize(bar), Size(288, flat ? 60 : 56));
      final center = tester.getCenter(bar);
      await tester.tapAt(center + const Offset(103, 0));
      await tester.pump();
      expect(index, 3);
      await tester.pump(const Duration(milliseconds: 65));
      await tester.tapAt(center - const Offset(103, 0));
      await tester.pumpAndSettle();
      expect(index, 0);
      expect(tester.getCenter(find.text('ANIME')).dy, closeTo(center.dy, 1));
      expect(tester.getCenter(find.byIcon(Icons.home_rounded)).dy, closeTo(center.dy, 1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('rapid taps show only the requested page in the next layout', (tester) async {
    var index = 0;
    final visits = <int>{};
    final drag = ValueNotifier<double?>(null);
    addTearDown(drag.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (_, set) => Column(children: [
        Expanded(child: FeedPager(
          index: index, count: 4,
          onChanged: (_) => fail('a direct tap should not report a swipe'),
          builder: (_, i) {
            visits.add(i);
            return Center(child: Text('Page $i'));
          },
        )),
        MainTabBar(items: _items, index: index, drag: drag, motionScale: 1,
            onSelect: (i) => set(() => index = i)),
      ]),
    ))));
    await tester.pumpAndSettle();
    final bar = find.byType(MainTabBar);
    final left = tester.getTopLeft(bar);
    final width = tester.getSize(bar).width;
    for (final next in [3, 0, 3]) {
      await tester.tapAt(left + Offset(width * (next + .5) / 4, 28));
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Page $next').hitTestable(), findsOneWidget);
    }
    await tester.pumpAndSettle();
    expect(visits, {0, 3});
    expect(tester.takeException(), isNull);
  });

  testWidgets('swipe moves the bar without rebuilding the feed each frame',
      (tester) async {
    final drag = ValueNotifier<double?>(null);
    addTearDown(drag.dispose);
    var tab = 1;
    var builds = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, set) => Column(children: [
        Expanded(child: FeedPager(
          index: tab, count: 4,
          onDragPage: (value) => drag.value = value,
          onChanged: (i) => set(() => tab = i),
          builder: (_, i) {
            if (i == 1) builds++;
            return Text('Feed $i');
          },
        )),
        MainTabBar(items: _items, index: tab, drag: drag, motionScale: 1,
          onSelect: (i) => set(() => tab = i)),
      ]),
    ))));
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(const Offset(750, 240));
    await finger.moveBy(const Offset(-70, 0));
    await tester.pump();
    final start = builds;
    for (int i = 0; i < 12; i++) {
      await finger.moveBy(const Offset(-18, 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(drag.value, inExclusiveRange(1.1, 1.5));
    expect(builds, start);
    // The outgoing label drops while its icon descends from above.
    // At the destination the icon rises and the label comes in below it.
    final center = tester.getCenter(find.byType(MainTabBar)).dy;
    final progress = drag.value! - 1;
    final travel = tester.getSize(find.byType(Flow).first).height;
    expect(tester.getCenter(find.text('HOME')).dy,
        closeTo(center + travel * progress, 1));
    expect(tester.getCenter(find.byIcon(Icons.home_rounded)).dy,
        closeTo(center - travel * (1 - progress), 1));
    expect(tester.getCenter(find.byIcon(Icons.menu_book_rounded)).dy,
        closeTo(center - travel * progress, 1));
    expect(tester.getCenter(find.text('MANGA')).dy,
        closeTo(center + travel * (1 - progress), 1));
    await finger.moveBy(const Offset(-310, 0));
    await finger.up();
    await tester.pumpAndSettle();
    expect(tab, 2);
    expect(drag.value, isNull);
    expect(tester.takeException(), isNull);
  });
}
