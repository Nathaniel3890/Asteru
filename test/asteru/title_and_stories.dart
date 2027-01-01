import 'package:dartotsu/Core/Performance/PerformanceMonitor.dart';
import 'package:dartotsu/Screen/Detail/TitleArrival.dart';
import 'package:dartotsu/Screen/Social/Stories/StoryMotion.dart';
import 'package:dartotsu/Screen/Social/Stories/StorySeen.dart';
import 'package:dartotsu/Utils/Animation/TitleMotion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void titleAndStoryTests() {
  for (final mode in ['finish', 'interrupt', 'instant']) {
    testWidgets('title opens and backs out with the feed intact ($mode)', (tester) async {
      var builds = 0;
      var bodyBuilds = 0;
      final instant = mode == 'instant';
      final nav = GlobalKey<NavigatorState>();
      const poster = Hero(tag: 'poster', child: SizedBox(width: 60, height: 90));
      await tester.pumpWidget(MaterialApp(
        navigatorKey: nav,
        home: TitleUnderlay(
          child: Builder(builder: (context) {
            builds++;
            return Scaffold(body: Column(children: [
              poster,
              TextButton(onPressed: () {
                final route = PageRouteBuilder<void>(
                  settings: titleRouteSettings,
                  transitionDuration: instant ? Duration.zero : const Duration(milliseconds: 210),
                  reverseTransitionDuration: instant ? Duration.zero : const Duration(milliseconds: 145),
                  transitionsBuilder: (_, animation, _, child) =>
                      TitleUnderlay.transition(animation, child),
                  pageBuilder: (_, _, _) => Scaffold(body: Column(children: [
                    poster,
                    TitleArrival(
                      preview: const Text('Preview'),
                      child: Builder(builder: (_) {
                        bodyBuilds++;
                        return const Text('Title sections');
                      }),
                    ),
                  ])),
                );
                Navigator.of(context).push(route);
                TitleUnderlay.follow(context, route);
              }, child: const Text('Open title')),
            ]));
          }),
        ),
      ));
      await tester.pumpAndSettle();
      final before = builds;
      await tester.tap(find.text('Open title'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      if (instant) {
        expect(find.text('Title sections'), findsOneWidget);
      } else {
        expect(bodyBuilds, 0);
        expect(find.text('Preview'), findsOneWidget);
        final clips = find.descendant(of: find.byType(TitleUnderlay), matching: find.byType(ClipRect));
        final clip = tester.widget<ClipRect>(clips.first);
        final rect = clip.clipper!.getClip(const Size(411, 891));
        expect(rect.height, greaterThanOrEqualTo(891 * TitleUnderlay.travel));
        expect(rect.height, lessThan(24));
        var invalidations = 0;
        void onClipChange() => invalidations++;
        clip.clipper!.addListener(onClipChange);
        await tester.pump(const Duration(milliseconds: 12));
        await tester.pump(const Duration(milliseconds: 12));
        clip.clipper!.removeListener(onClipChange);
        expect(invalidations, 0);
      }
      if (mode != 'interrupt') {
        await tester.pumpAndSettle();
        expect(find.text('Title sections'), findsOneWidget);
      }
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      if (mode == 'interrupt') expect(bodyBuilds, 0);
      expect(find.text('Open title').hitTestable(), findsOneWidget);
      expect(builds, before);
      expect(tester.takeException(), isNull);
    });
  }

  test('slow and severe frames stay separate for titles, story taps and friend changes', () {
    final frames = FrameSamples()
      ..markFrame(1, FrameActivity.titleOpen)
      ..markFrame(2, FrameActivity.titleBack)
      ..markFrame(3, FrameActivity.storySkip)
      ..markFrame(4, FrameActivity.storyGroup)
      ..frame(58000, 59000, 120, frameNumber: 2)
      ..frame(50000, 2000, 120, frameNumber: 1)
      ..frame(1500, 49999, 120, frameNumber: 3)
      ..frame(7000, 7000, 120, frameNumber: 4);
    expect(frames.longFrames, 2);
    expect(frames.slow, 3);
    final rows = {for (final row in frames.rows) row.$1: row.$2};
    expect(rows['Opening title · slow/total'], contains('≥50 ms 1 · peak 50.0 ms'));
    expect(rows['Closing title · slow/total'], contains('≥50 ms 1 · peak 59.0 ms'));
    expect(rows['Closing title · slow/total'], contains('UI 58.0 ms, raster 59.0 ms'));
    expect(rows['Skipping stories · slow/total'], '1/1 · UI 0 · raster 1');
    expect(rows['Changing friends · slow/total'], '0/1 · UI 0 · raster 0');
  });

  testWidgets('rapid story taps keep just one slide in either direction', (tester) async {
    Widget slide(int i, bool forward) => MaterialApp(home: Center(
      child: StorySlide(id: 'story-$i', forward: forward,
          duration: const Duration(milliseconds: 125), child: Text('Story $i')),
    ));
    await tester.pumpWidget(slide(0, true));
    for (final i in [1, 2, 3, 2, 1, 0, 1]) {
      await tester.pumpWidget(slide(i, i.isOdd));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.textContaining('Story '), findsOneWidget);
      expect(find.text('Story $i'), findsOneWidget);
    }
    await tester.pumpAndSettle();
    expect(find.text('Story 1').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stories tapped past never start stale blur work', (tester) async {
    final loads = <String>[];
    Widget photo(String url) => StoryBackdrop(url: url, load: (url, _) async {
      loads.add(url);
      return null;
    });
    for (final id in ['a', 'b', 'c', 'd']) {
      await tester.pumpWidget(photo(id));
      await tester.pump(const Duration(milliseconds: 36));
    }
    expect(loads, isEmpty);
    await tester.pump(const Duration(milliseconds: 120));
    expect(loads, ['d']);
    await tester.pumpWidget(photo('e'));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
    expect(loads, ['d']);
  });

  testWidgets('progress ticks repaint without rebuilding a story', (tester) async {
    final progress = AnimationController(vsync: tester, duration: const Duration(seconds: 7));
    addTearDown(progress.dispose);
    var builds = 0;
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.rtl,
      child: Center(child: Builder(builder: (_) {
        builds++;
        return StoryProgress(index: 3, count: 20, progress: progress);
      })),
    ));
    progress.forward();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    await tester.pump(const Duration(milliseconds: 110));
    expect(builds, 1);
    expect(tester.getSize(find.byType(StoryProgress)).height, 4);
    progress.stop();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('seen stories update immediately and save once per burst or pause', (tester) async {
    final saved = <String>[];
    final writes = StorySeenWrites((key, ids) => saved.add('$key:${ids.join()}'));
    addTearDown(writes.flush);
    writes.queue('a', ['1']);
    await tester.pump(const Duration(milliseconds: 300));
    writes.queue('a', ['1', '2']);
    expect(writes.pending('a'), ['1', '2']);
    await tester.pump(const Duration(milliseconds: 200));
    expect(saved, isEmpty);
    await tester.pump(const Duration(milliseconds: 225));
    expect(saved, ['a:12']);
    writes.queue('b', ['3']);
    writes.didChangeAppLifecycleState(AppLifecycleState.paused);
    writes.flush();
    expect(saved, ['a:12', 'b:3']);
    expect(writes.pending('b'), isNull);
  });

  test('seen history preserves the 300 newest IDs without mutating the source', () {
    final ids = {for (var i = 301; i > 0; i--) '$i'};
    expect(StorySeen.newest(ids).toSet(), {for (var i = 2; i <= 301; i++) '$i'});
    expect(ids.length, 301);
    expect(StorySeen.newest({'7', '3'}), ['7', '3']);
  });
}
