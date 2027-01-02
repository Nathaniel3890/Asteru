import 'dart:async';

import 'package:dartotsu/Core/Performance/PerformanceMonitor.dart';
import 'package:dartotsu/Core/Services/SectionCache.dart';
import 'package:dartotsu/Screen/Feed/IdleFeedWarmup.dart';
import 'package:dartotsu/Screen/Settings/Categories/PerformanceSheet.dart';
import 'package:dartotsu/Utils/Animation/AppMotion.dart';
import 'package:dartotsu/Widgets/Components/CachedNetworkImage.dart';
import 'package:dartotsu/Widgets/Components/UserAvatar.dart';
import 'package:dartotsu/Widgets/Components/TabSwipe.dart';
import 'package:dartotsu/Widgets/Shelf/CardShelf.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void performanceTests() {
  testWidgets('loading rows stay still without mounting a second scrollable', (tester) async {
    for (final direction in TextDirection.values) {
      await tester.pumpWidget(MaterialApp(
        home: Center(child: Directionality(
          textDirection: direction,
          child: const SizedBox(
            width: 294,
            child: FeedShelfPlaceholder(
              width: 112, imageHeight: 160, rowHeight: 220,
              gap: 10, inset: 24, radius: 14,
            ),
          ),
        )),
      ));
      await tester.pumpAndSettle();
      final shelf = find.byType(FeedShelfPlaceholder);
      expect(tester.getSize(shelf), const Size(294, 264));
      expect(find.descendant(of: shelf, matching: find.byType(Scrollable)), findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('tap layout counts distinguish new and retained pages', (tester) async {
    final monitor = PerformanceMonitor.instance;
    addTearDown(monitor.clear);
    Widget pager(int index) => MaterialApp(home: FeedPager(
      index: index, count: 4, onChanged: (_) {},
      builder: (_, i) => Text('Feed $i'),
    ));
    await tester.pumpWidget(pager(0));
    await tester.pumpAndSettle();
    monitor.start();
    for (final index in [3, 0, 3]) {
      await tester.pumpWidget(pager(index));
      await tester.pumpAndSettle();
    }
    monitor.stop();
    final report = {for (final row in monitor.sample!.rows) row.$1: row.$2};
    expect(report['First tab layout · median'], contains('(n=1)'));
    expect(report['Repeat tab layout · median'], contains('(n=2)'));
    expect(report['Tab tap to layout · median'], contains('(n=3)'));
  });

  test('120 Hz and 60 Hz have separate budgets and pipelined stages', () {
    final frames = FrameSamples()
      ..frame(7800, 7900, 120)
      ..frame(9000, 9000, 120)
      ..frame(9000, 9000, 60)
      ..frame(2000, 51000, 60);
    expect(frames.count, 4);
    expect(frames.slow, 2);
    expect(frames.buildSlow, 1);
    expect(frames.rasterSlow, 2);
    expect(frames.longFrames, 1);
    expect(frames.overBudget, 50);
    expect(frames.rates, {60, 120});
    expect(Map.fromEntries(frames.rows.map((r) => MapEntry(r.$1, r.$2)))['UI build · p95'],
        '9.00 ms');
  });

  test('coast zoom is a subset and counts a frame only once across multiple cards', () {
    final frames = FrameSamples()
      ..markFrame(1, FrameActivity.coast)
      ..markFrame(2, FrameActivity.coast)
      ..markFrame(3, FrameActivity.scroll)
      ..markZoom(1)
      ..markZoom(1)
      ..markZoom(3)
      ..frame(3500, 5000, 120, frameNumber: 2)
      ..frame(2800, 9200, 120, frameNumber: 1)
      ..frame(3700, 4700, 120, frameNumber: 3);
    final rows = {for (final row in frames.rows) row.$1: row.$2};
    expect(rows['Feed coast · slow/total'], '1/2 · UI 0 · raster 1');
    expect(rows['Of feed coast · zoom moving'], '1/1 · UI 0 · raster 1');
    expect(rows['Of feed coast · no zoom change'], '0/1 · UI 0 · raster 0');
    expect(frames.count, 3);
    expect(frames.slow, 1);
  });

  test('per-tab breakdown attributes stalls at frame time without counting twice', () {
    final frames = FrameSamples()
      ..markFrame(7, FrameActivity.scroll, panel: FeedPanel.home)
      ..markFrame(8, FrameActivity.coast, panel: FeedPanel.seasonal)
      ..markFrame(9, FrameActivity.coast, panel: FeedPanel.home)
      ..markFrame(10, FrameActivity.coast, panel: FeedPanel.anime)
      ..markFrame(10, FrameActivity.titleOpen)
      ..markZoom(8)
      ..frame(500, 77600, 120, frameNumber: 8)
      ..frame(1200, 2900, 120, frameNumber: 9)
      ..frame(2600, 72200, 120, frameNumber: 7)
      ..frame(3700, 4900, 120, frameNumber: 10);
    final rows = {for (final row in frames.rows) row.$1: row.$2};
    expect(rows['Vertical · Home'], startsWith('1/2 · UI 0 · raster 1 · ≥50 ms 1'));
    expect(rows['Vertical · Seasonal'], contains('peak 77.6 ms'));
    expect(rows['Of feed coast · zoom moving'], contains('peak 77.6 ms'));
    expect(rows.containsKey('Vertical · Anime'), isFalse);
    expect(FeedPanel.forTab('manga'), FeedPanel.manga);
    expect(FeedPanel.forTab('unknown'), isNull);
    expect(frames.count, 4);
    expect(frames.slow, 2);
    expect(frames.longFrames, 2);
  });

  test('vertical scrolling owns entry frames until the list stops', () {
    final frames = FrameSamples()
      ..markFrame(1, FrameActivity.entry)
      ..markFrame(1, FrameActivity.scroll)
      ..markFrame(2, FrameActivity.coast)
      ..markFrame(2, FrameActivity.entry)
      ..markFrame(3, FrameActivity.entry)
      ..frame(3500, 5000, 120, frameNumber: 1)
      ..frame(2800, 9200, 120, frameNumber: 2)
      ..frame(3700, 4700, 120, frameNumber: 3);
    final rows = {for (final row in frames.rows) row.$1: row.$2};
    expect(rows['Feed drag · slow/total'], '0/1 · UI 0 · raster 0');
    expect(rows['Feed coast · slow/total'], '1/1 · UI 0 · raster 1');
    expect(rows['Card settling · slow/total'], '0/1 · UI 0 · raster 0');
    expect(frames.slow, 1);
  });

  test('activity grouping handles delayed batches and overlapping motion', () {
    final frames = FrameSamples()
      ..markFrame(81, FrameActivity.scroll)
      ..markFrame(82, FrameActivity.row)
      ..markFrame(82, FrameActivity.swipe)
      ..markFrame(82, FrameActivity.row)
      ..markFrame(83, FrameActivity.tap)
      ..markFrame(-1, FrameActivity.navigation)
      ..frame(9000, 9000, 120, frameNumber: 82)
      ..frame(7000, 9200, 120, frameNumber: 81)
      ..frame(5000, 4000, 120, frameNumber: 83)
      ..frame(9300, 5000, 120, frameNumber: -1);
    final rows = {for (final row in frames.rows) row.$1: row.$2};
    expect(rows['Tab swipes · slow/total'], '1/1 · UI 1 · raster 1');
    expect(rows['Feed drag · slow/total'], '1/1 · UI 0 · raster 1');
    expect(rows['Tab changes · slow/total'], '0/1 · UI 0 · raster 0');
    expect(rows['Other · slow/total'], '1/1 · UI 1 · raster 0');
    expect(rows.containsKey('Card rows · slow/total'), isFalse);
    expect(frames.slow, 3);
    expect(frames.buildSlow, 2);
    expect(frames.rasterSlow, 2);
  });

  test('grouping keeps a 120 Hz baseline comparable across releases', () {
    final frames = FrameSamples();
    for (var i = 0; i < 4718; i++) {
      frames.markFrame(i, FrameActivity.row);
      frames.frame(i < 80 ? 9500 : 3500, i >= 75 && i < 252 ? 9300 : 6000,
          120, frameNumber: i);
    }
    expect(frames.buildSlow, 80);
    expect(frames.rasterSlow, 177);
    expect(frames.slow, 252);
    expect(frames.overBudget.toStringAsFixed(1), '5.3');
    expect(frames.rows, contains(('Card rows · slow/total', '252/4718 · UI 80 · raster 177')));
  });

  testWidgets('story avatars keep circular clipping without a save layer', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Center(child: UserAvatar(name: 'Viewer', url: null, size: 66)),
    ));
    final clip = find.descendant(of: find.byType(UserAvatar), matching: find.byType(ClipOval));
    expect(tester.widget<ClipOval>(clip).clipBehavior, Clip.antiAlias);
    expect(tester.getSize(clip), const Size.square(66));
    expect(find.text('V'), findsOneWidget);
  });

  test('sample limits, memory peaks and unknown rate fallback', () {
    final frames = FrameSamples()
      ..memory(40 << 20, 12 << 20)
      ..memory(30 << 20, 16 << 20);
    for (int i = 0; i < FrameSamples.capacity + 1; i++) {
      frames.frame(10000, 7000, double.nan);
    }
    expect(frames.overBudget, 0);
    expect(frames.count, FrameSamples.capacity);
    expect(frames.peakRss, 40 << 20);
    expect(frames.peakImages, 16 << 20);
  });

  testWidgets('a restored feed is not timed as a blank feed', (tester) async {
    final monitor = PerformanceMonitor.instance;
    addTearDown(monitor.clear);
    expect(monitor.measureFeed(), isNull);
    monitor.start();
    final old = monitor.measureFeed()!;
    monitor.stop();
    monitor.start();
    old(false);
    final restored = monitor.measureFeed()!;
    restored(true);
    restored(false);
    expect(monitor.summary, isNot(contains('First feed response')));
    expect(monitor.summary, contains('Feed refresh with content'));
    final empty = monitor.measureFeed()!;
    empty(false);
    empty(true);
    monitor.stop();
    final rows = {for (final row in monitor.sample!.rows) row.$1: row.$2};
    expect(rows['First feed response · median'], contains('(n=1)'));
    expect(rows['Feed refresh with content · median'], contains('(n=1)'));
    expect(monitor.summary, isNot(contains('AniList rate-limit wait')));
  });

  testWidgets('monitor is opt-in, session scoped and stops in the background', (tester) async {
    final monitor = PerformanceMonitor.instance;
    addTearDown(monitor.clear);
    expect(monitor.measure(LoadStep.detail), isNull);
    monitor.start();
    final lateResponse = monitor.measure(LoadStep.feed)!;
    monitor.stop();
    monitor.start();
    lateResponse();
    final complete = monitor.measure(LoadStep.detail)!;
    complete();
    complete();
    monitor.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(monitor.running.value, isFalse);
    expect(monitor.summary, contains('Title details'));
    expect(monitor.summary, contains('n=1'));
    expect(monitor.summary, isNot(contains('First feed response')));
    monitor.clear();
    expect(monitor.sample, isNull);
  });

  testWidgets('test ends automatically and summary fits a narrow phone', (tester) async {
    final monitor = PerformanceMonitor.instance;
    addTearDown(monitor.clear);
    monitor.start();
    for (final activity in FrameActivity.values) {
      monitor.sample!
        ..markFrame(activity.index, activity)
        ..frame(7500, 9200, 120, frameNumber: activity.index);
    }
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox(
      width: 300, child: PerformanceSheet(),
    ))));
    expect(find.text('Stop and view results'), findsOneWidget);
    await tester.pump(PerformanceMonitor.duration);
    await tester.pump();
    expect(monitor.running.value, isFalse);
    expect(find.text('Over budget'), findsOneWidget);
    expect(find.text('Copy report'), findsOneWidget);
    expect(find.text('Feed drag · slow/total'), findsOneWidget);
    expect(monitor.summary, contains('Card rows · slow/total  1/1'));
    expect(tester.takeException(), isNull);
  });

  test('warming is bounded, single-use, and invalidated by a new snapshot', () async {
    final pool = WarmSnapshots();
    final loading = Completer<FeedSnapshot?>();
    final job = pool.warm('a', 'old', () => loading.future);
    final first = pool.take('a', 'old');
    expect(first, same(loading.future));
    expect(pool.take('a', 'old'), isNull);
    loading.complete({});
    await job;
    for (final id in ['a', 'b', 'c']) {
      await pool.warm(id, 'snapshot', () async => {});
    }
    expect(pool.length, 2);
    expect(pool.take('a', 'snapshot'), isNull);
    expect(pool.take('b', 'changed'), isNull);
    pool.clear();
    expect(pool.length, 0);
  });

  testWidgets('idle preparation waits for release and respects memory pressure',
      (tester) async {
    final visits = <String>[];
    var trims = 0;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(home: IdleFeedWarmup(
      keys: const ['anime', 'home', 'manga', null], index: 1,
      prepare: (key) async { visits.add(key); },
      clear: () => trims++,
      child: const ColoredBox(color: Colors.black),
    )));
    final finger = await tester.startGesture(const Offset(100, 100));
    await tester.pump(const Duration(seconds: 1));
    expect(visits, isEmpty);
    await finger.up();
    await tester.pump(const Duration(milliseconds: 680));
    await tester.pump();
    expect(visits, ['anime']);
    tester.binding.handleMemoryPressure();
    await tester.pump(const Duration(seconds: 2));
    expect(visits, ['anime']);
    expect(trims, greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('cover resolution tracks layout and stays bounded on high density phones', () {
    expect(artworkWidth(108, 3.5), artworkWidth(112, 3.5));
    expect(feedPosterWidth(112, 3.5), 288);
    expect(feedPosterWidth(112, 2), artworkWidth(112, 2));
    expect(feedPosterWidth(128, 3.5), 320);
    expect(feedPosterWidth(180, 3.5), artworkWidth(180, 3.5));
    expect(artworkWidth(112, 3.5), 336);
    expect(artworkWidth(82, 3.5), 256);
    expect(artworkWidth(81, 3.5), 256);
    expect(artworkWidth(411, 3.5, limit: 1080), 1080);
    expect(artworkWidth(1300, 2), 1440);
    expect(artworkWidth(200, 1.5), 304);
  });

  test('spring timing is monotonic and independent of frame rate', () {
    for (final rate in [60, 90, 120]) {
      var last = 0.0;
      for (var i = 1; i <= rate; i++) {
        final value = AppMotion.settle.transform(i / rate);
        expect(value, greaterThan(last));
        last = value;
      }
      expect(last, 1);
    }
    expect(AppMotion.accent(0), closeTo(0, .00001));
    expect(AppMotion.accent(1), 1);
  });
}
