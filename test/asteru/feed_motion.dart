import 'package:dartotsu/Utils/Animation/ExitFrame.dart';
import 'package:dartotsu/Widgets/Components/FeedMotion.dart';
import 'package:dartotsu/Widgets/Components/FeedCardMotion.dart';
import 'package:dartotsu/Widgets/Components/PagedShelf.dart';
import 'package:dartotsu/Widgets/Components/TabSwipe.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void feedMotionTests() {
  const glide = FeedGlidePhysics();
  const standard = ClampingScrollPhysics();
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
      for (var frame = 1; frame <= 180 && !motion.isDone(frame / 120); frame++) {
        final current = motion.x(frame / 120);
        expect((current - last) * velocity.sign, greaterThan(0));
        last = current;
      }
      final distance = (motion.x(8) - position.pixels).abs();
      final oldDistance = (baseline.x(8) - position.pixels).abs();
      expect(distance / oldDistance, closeTo(1.10, .005));
      expect(motion.isDone(8), isTrue);
    }
    expect(glide.createBallisticSimulation(position, 0), isNull);
  });

  test('Android flings stop at the feed edges and allow pull to refresh', () {
    expect(glide.createBallisticSimulation(metrics(0), -2400), isNull);
    expect(glide.createBallisticSimulation(metrics(6000), 2400), isNull);
    expect(glide.applyBoundaryConditions(metrics(5990), 6010), 10);
    expect(glide.applyBoundaryConditions(metrics(10), -10), -10);
    expect(glide.applyPhysicsToUserOffset(metrics(2000), 32), 32);
    expect(glide.carriedMomentum(4500), 0);
    expect(glide.shouldAcceptUserOffset(FixedScrollMetrics(
      minScrollExtent: 0, maxScrollExtent: 0, pixels: 0, viewportDimension: 600,
      axisDirection: AxisDirection.down, devicePixelRatio: 3.5)), isTrue);
    final horizontal = metrics(200, axis: AxisDirection.right);
    final ordinary = standard.createBallisticSimulation(horizontal, 550)!;
    final active = glide.createBallisticSimulation(horizontal, 550)!;
    expect(active.x(.05), closeTo(ordinary.x(.05), .00001));
    expect(active.dx(.1), closeTo(ordinary.dx(.1), .00001));
  });

  Widget cardScene(ScrollController scroll, {bool enabled = true, bool large = true,
      VoidCallback? onTap}) => MaterialApp(home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 320, height: 400, child: FeedViewport(
      isMoving: () => false,
      animateScroll: enabled,
      child: ListView.builder(
        controller: scroll, physics: glide, itemCount: 12, itemExtent: 200,
        cacheExtent: 420, padding: EdgeInsets.zero,
        itemBuilder: (_, index) => FeedCardMotion(
          large: large, key: ValueKey('block-$index'),
          child: GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: Stack(fit: StackFit.expand, children: [
              FeedCardArt(child: ColoredBox(key: ValueKey('art-$index'), color: Colors.blue)),
              Center(child: Text('item $index')),
            ]),
          ),
        ),
      ),
    )),
  ));

  testWidgets('a cached card enters from each direction and settles without replay', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(cardScene(scroll));
    await tester.pumpAndSettle();
    Finder inside(int i, Type type) => find.descendant(
      of: find.byKey(ValueKey('block-$i')), matching: find.byType(type));
    double opacity(int i) => tester.widget<FadeTransition>(inside(i, FadeTransition)).opacity.value;
    Matrix4 pose(int i) {
      final transition = tester.widget<MatrixTransition>(inside(i, MatrixTransition));
      return transition.onTransform(transition.animation.value);
    }
    expect(opacity(0), 1);
    final finger = await tester.startGesture(const Offset(140, 350));
    await finger.moveBy(const Offset(0, -40));
    await tester.pump();
    await finger.moveBy(const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 12));
    expect(opacity(2), lessThan(1));
    expect(pose(2).storage[0], lessThan(1));
    expect(pose(2).storage[13], greaterThan(0));
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(2), 1);
    expect(pose(2).storage[0], 1);
    expect(pose(2).storage[13], 0);
    await finger.moveBy(const Offset(0, -155));
    await tester.pump();
    expect(scroll.offset, greaterThan(200));
    await finger.moveBy(const Offset(0, 135));
    await tester.pump();
    expect(pose(0).storage[13], lessThan(0));
    expect(opacity(0), lessThan(1));
    expect(opacity(2), 1);
    await finger.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('art pans within stable card bounds and never needs an idle animation', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    var taps = 0;
    await tester.pumpWidget(cardScene(scroll, onTap: () => taps++));
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('block-1'));
    final art = find.byKey(const ValueKey('art-1'));
    final first = tester.getTopLeft(art).dy;
    scroll.jumpTo(80);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(card).dy, 120);
    expect(tester.getTopLeft(art).dy, greaterThan(first - 80));
    expect(tester.getTopLeft(art).dy, lessThanOrEqualTo(120));
    expect(tester.getBottomRight(art).dy, greaterThanOrEqualTo(320));
    await tester.tapAt(const Offset(130, 142));
    expect(taps, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(cardScene(scroll, enabled: false));
    await tester.pumpAndSettle();
    expect(find.descendant(of: card, matching: find.byType(Flow)), findsNothing);
    expect(find.descendant(of: card, matching: find.byType(MatrixTransition)), findsNothing);
    expect(tester.getTopLeft(art).dy, 120);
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
          child: CustomScrollView(controller: scroll, physics: glide, slivers: [
            if (kind == 'offline grid')
              SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 1, mainAxisExtent: 200),
                delegate: SliverChildBuilderDelegate(item, childCount: 10),
              )
            else if (kind == 'separated')
              SliverList.separated(itemCount: 10, itemBuilder: item,
                  separatorBuilder: (_, _) => const SizedBox.shrink())
            else
              SliverList(delegate: SliverChildBuilderDelegate(item, childCount: 10)),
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
      expect(tester.getTopLeft(card).dy, 376);
      await tester.tapAt(const Offset(80, 378));
      expect(tapped, 2);
      await tester.tapAt(const Offset(80, 390));
      expect(tapped, 2);
      for (var tick = 1; tick <= 35; tick++) {
        scroll.jumpTo(24 + tick * .75);
        await tester.pump(const Duration(microseconds: 8333));
        expect(tester.getTopLeft(card).dy, closeTo(376 - tick * .75, .001));
      }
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
