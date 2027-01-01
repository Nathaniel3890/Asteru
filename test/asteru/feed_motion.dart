import 'package:dartotsu/Utils/Animation/ExitFrame.dart';
import 'package:dartotsu/Widgets/Components/FeedMotion.dart';
import 'package:dartotsu/Widgets/Components/PagedShelf.dart';
import 'package:dartotsu/Widgets/Components/TabSwipe.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void feedMotionTests() {
  const glide = FeedGlidePhysics();
  const standard = BouncingScrollPhysics();
  ScrollMetrics metrics(double pixels, {AxisDirection axis = AxisDirection.down}) =>
      FixedScrollMetrics(minScrollExtent: 0, maxScrollExtent: 6000, pixels: pixels,
          viewportDimension: 800, axisDirection: axis, devicePixelRatio: 3.5);

  test('a vertical fling travels farther without a kick or a direction change', () {
    final position = metrics(3000);
    for (final velocity in [-1200.0, 1200.0]) {
      final motion = glide.createBallisticSimulation(position, velocity)!;
      final baseline = standard.createBallisticSimulation(position, velocity)!;
      expect(motion.x(0), closeTo(3000, .001));
      expect(motion.dx(0), closeTo(velocity, .001));
      var last = position.pixels;
      for (var frame = 1; frame <= 180; frame++) {
        final current = motion.x(frame / 120);
        expect((current - last) * velocity.sign, greaterThan(0));
        last = current;
      }
      final distance = (motion.x(8) - position.pixels).abs();
      final oldDistance = (baseline.x(8) - position.pixels).abs();
      expect(distance / oldDistance, closeTo(1.10, .001));
      expect(motion.isDone(8), isTrue);
    }
    expect(glide.createBallisticSimulation(position, 0), isNull);
  });

  test('coasting settles at an edge and leaves horizontal and pull physics alone', () {
    for (final (start, speed, end) in [(10.0, -2400.0, 0.0), (5990.0, 2400.0, 6000.0)]) {
      final flight = glide.createBallisticSimulation(metrics(start), speed)!;
      expect(flight.x(5), closeTo(end, .01));
      expect(flight.isDone(5), isTrue);
    }
    for (final p in [metrics(200, axis: AxisDirection.right), metrics(-45)]) {
      final ordinary = standard.createBallisticSimulation(p, 550)!;
      final active = glide.createBallisticSimulation(p, 550)!;
      expect(active.x(.05), closeTo(ordinary.x(.05), .00001));
      expect(active.dx(.1), closeTo(ordinary.dx(.1), .00001));
    }
    expect(glide.applyPhysicsToUserOffset(metrics(2000), 32), 32);
  });

  test('motion is confined to partially visible rows at either screen edge', () {
    expect(feedRowShift(0, 220, 800, 800), 0);
    expect(feedRowShift(600, 200, 800, 800), 0);
    expect(feedRowShift(785, 8, 800, 800), 0);
    expect(feedRowShift(-100, 1100, 800, 800), 0);
    for (var visible = 1.0; visible < 180; visible += 5) {
      final lower = feedRowShift(800 - visible, 300, 800, 800);
      final upper = feedRowShift(visible - 300, 300, 800, 800);
      expect(lower, inInclusiveRange(0, 16.2));
      expect(upper, closeTo(-lower, .00001));
      expect(feedRowShift(799 - visible, 300, 800, 800), lessThanOrEqualTo(lower));
    }
  });

  for (final kind in ['shelf', 'separated', 'offline grid']) {
    testWidgets('scrolling keeps paint and tap locations together for $kind', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var middleBuilds = 0;
      var tapped = -1;
      Widget item(BuildContext context, int index) {
        if (index == 1) middleBuilds++;
        return GestureDetector(
          key: ValueKey(index),
          behavior: HitTestBehavior.opaque,
          onTap: () => tapped = index,
          child: const SizedBox(height: 200, width: 320),
        );
      }
      Widget scene(bool enabled) => MaterialApp(home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 320, height: 400, child: FeedViewport(
          isMoving: () => false, animateScroll: enabled,
          child: CustomScrollView(controller: scroll, slivers: [
            if (kind == 'offline grid')
              FeedSliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 1, mainAxisExtent: 200),
                delegate: SliverChildBuilderDelegate(item, childCount: 10),
              )
            else if (kind == 'separated')
              FeedSliverList.separated(itemCount: 10, itemBuilder: item,
                  separatorBuilder: (_, _) => const SizedBox.shrink())
            else
              FeedSliverList(delegate: SliverChildBuilderDelegate(item, childCount: 10)),
          ]),
        )),
      ));
      await tester.pumpWidget(scene(true));
      await tester.pumpAndSettle();
      final before = middleBuilds;
      final card = find.byKey(const ValueKey(2));
      scroll.jumpTo(24);
      await tester.pump();
      final extent = scroll.position.maxScrollExtent;
      expect(tester.getTopLeft(card).dy, closeTo(376 + feedRowShift(376, 200, 400, 400), .01));
      await tester.tapAt(const Offset(80, 378));
      expect(tapped, -1);
      await tester.tapAt(const Offset(80, 390));
      expect(tapped, 2);
      scroll.jumpTo(130);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(card).dy, 270);
      expect(middleBuilds, before);
      expect(tester.binding.hasScheduledFrame, isFalse);
      scroll.jumpTo(24);
      await tester.pumpWidget(scene(false));
      expect(tester.getTopLeft(card).dy, 376);
      expect(scroll.position.maxScrollExtent, extent);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('main tabs honor reduced motion and the in-app animation setting', (tester) async {
    for (final (disabled, scale, enabled) in [
      (false, 1.0, true), (true, 1.0, false), (false, 0.0, false),
    ]) {
      await tester.pumpWidget(MaterialApp(home: MediaQuery(
        data: MediaQueryData(disableAnimations: disabled, size: const Size(400, 800)),
        child: FeedPager(count: 1, index: 0, motionScale: scale, onChanged: (_) {},
          builder: (context, i) => PagedShelf<int>(
            columns: true,
            id: (id) => id.toString(),
            load: (_, _) async => (entries: [1, 2, 3, 4], more: false),
            card: (id) => SizedBox(height: 180, child: Text('Season $id')),
          ),
        ),
      )));
      await tester.pumpAndSettle();
      final list = tester.widget<CustomScrollView>(find.byType(CustomScrollView).last);
      expect(list.physics is FeedGlidePhysics, enabled);
      expect(find.text('Season 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  test('large or invalid surfaces fall back to normal painting', () {
    expect(ExitFrame.fits(const Size(411, 891), 3.5), isTrue);
    expect(ExitFrame.fits(const Size(1200, 1600), 2), isFalse);
    expect(ExitFrame.fits(Size.zero, 3), isFalse);
    expect(ExitFrame.fits(const Size(300, 2200), 2), isFalse);
  });

  testWidgets('only a closing page reuses a frame and memory pressure releases it', (tester) async {
    final clock = AnimationController(vsync: tester, duration: const Duration(milliseconds: 150));
    addTearDown(clock.dispose);
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(size: Size(320, 600)),
      child: ExitFrame(animation: clock, child: const ColoredBox(color: Colors.blue)),
    ));
    final cache = tester.widget<SnapshotWidget>(find.byType(SnapshotWidget)).controller;
    clock.forward();
    await tester.pumpAndSettle();
    expect(cache.allowSnapshotting, isFalse);
    clock.reverse();
    expect(cache.allowSnapshotting, isFalse);
    await tester.pump();
    expect(cache.allowSnapshotting, isTrue);
    await tester.pump(const Duration(milliseconds: 20));
    clock.forward();
    expect(cache.allowSnapshotting, isFalse);
    await tester.pumpAndSettle();
    clock.reverse();
    await tester.pump();
    expect(cache.allowSnapshotting, isTrue);
    tester.binding.handleMemoryPressure();
    expect(cache.allowSnapshotting, isFalse);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
