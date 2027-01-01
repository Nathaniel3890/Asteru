import 'dart:async';

import 'package:dartotsu/Screen/Detail/TitlePalette.dart';
import 'package:dartotsu/Core/Performance/PerformanceMonitor.dart';
import 'package:dartotsu/Screen/Detail/TitleArrival.dart';
import 'package:dartotsu/Screen/Social/Stories/StoryMotion.dart';
import 'package:dartotsu/Screen/Social/Stories/StorySeen.dart';
import 'package:dartotsu/Utils/Animation/TitleMotion.dart';
import 'package:dartotsu/Utils/Functions/NavigateToScreen.dart';
import 'package:dartotsu/Screen/Social/Components/ProfileSkeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _StoryStub extends SizedBox implements StoriesDestination {
  const _StoryStub();
}

class _ProfileStub extends SizedBox implements ProfileDestination {
  const _ProfileStub();
}

void titleAndStoryTests() {
  test('story and profile entry and exit have independent frame groups', () {
    const stories = _StoryStub();
    const profile = _ProfileStub();
    expect(pageActivity(stories, closing: false), FrameActivity.storyOpen);
    expect(pageActivity(stories, closing: true), FrameActivity.storyBack);
    expect(pageActivity(stories, closing: true, exit: StoryExit.pull), FrameActivity.storySwipeBack);
    expect(pageActivity(stories, closing: true, exit: StoryExit.button), FrameActivity.storyButtonBack);
    expect(pageActivity(stories, closing: true, exit: StoryExit.finished), FrameActivity.storyFinished);
    expect(pageActivity(profile, closing: false), FrameActivity.profileOpen);
    expect(pageActivity(profile, closing: true), FrameActivity.profileBack);
    expect(pageActivity(const SizedBox(), closing: false), FrameActivity.navigation);
    final frames = FrameSamples();
    for (final page in [stories, profile]) {
      for (final closing in [false, true]) {
        final activity = pageActivity(page, closing: closing);
        frames
          ..markFrame(activity.index, FrameActivity.navigation)
          ..markFrame(activity.index, activity)
          ..frame(3000, 9400, 120, frameNumber: activity.index);
      }
    }
    final rows = {for (final row in frames.rows) row.$1: row.$2};
    for (final label in ['Opening Stories', 'Closing Stories · Back', 'Opening profile', 'Closing profile']) {
      expect(rows['$label · slow/total'], '1/1 · UI 0 · raster 1');
    }
    expect(frames.slow, 4);
  });

  testWidgets('profile loading stays still in a narrow viewport', (tester) async {
    for (final chart in [false, true]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: SizedBox(width: 280, child: ProfileSkeleton(chart: chart)),
      )));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('nested title colors leave the feed and earlier title intact', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    final base = ThemeData(colorSchemeSeed: Colors.blue);
    final red = ColorScheme.fromSeed(seedColor: Colors.red);
    final green = ColorScheme.fromSeed(seedColor: Colors.green);
    final reads = <String>[];
    var builds = 0;
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      theme: base,
      home: Builder(builder: (context) {
        builds++;
        return Text('Feed', style: TextStyle(color: Theme.of(context).colorScheme.primary));
      }),
    ));
    await tester.pumpAndSettle();
    final original = builds;
    Future<void> open(String name) async {
      nav.currentState!.push(PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 210),
        reverseTransitionDuration: const Duration(milliseconds: 145),
        pageBuilder: (_, _, _) => TitlePalette(
          cover: name,
          enabled: true,
          load: (url, brightness) async {
            reads.add(url);
            return url == 'first' ? red : green;
          },
          decorate: (scheme) => ThemeData(colorScheme: scheme),
          child: Builder(builder: (context) => Text(name,
              style: TextStyle(color: Theme.of(context).colorScheme.primary))),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(reads, isNot(contains(name)));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
    }

    Color? ink(String name) => tester.widget<Text>(find.text(name)).style?.color;
    await open('first');
    expect(ink('first'), red.primary);
    await open('second');
    expect(ink('second'), green.primary);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(ink('first'), red.primary);
    await tester.pump(const Duration(milliseconds: 500));
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(ink('Feed'), base.colorScheme.primary);
    expect(builds, original);
    expect(reads, ['first', 'second']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a quick exit, disabled colors and a late poster cannot recolor a page',
      (tester) async {
    final old = Completer<ColorScheme>();
    final reads = <String>[];
    final green = ColorScheme.fromSeed(seedColor: Colors.green);
    Widget page(String url, {bool enabled = true}) => MaterialApp(
      home: TitlePalette(
        enabled: enabled, cover: url,
        load: (cover, brightness) async {
          reads.add(cover);
          if (cover == 'old') return old.future;
          return green;
        },
        decorate: (scheme) => ThemeData(colorScheme: scheme),
        child: Builder(builder: (context) => Text('Title',
            style: TextStyle(color: Theme.of(context).colorScheme.primary))),
      ),
    );
    const settle = Duration(milliseconds: 500);
    await tester.pumpWidget(page('disabled', enabled: false));
    await tester.pump(settle);
    await tester.pumpWidget(page('quick'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(settle);
    expect(reads, isEmpty);
    await tester.pumpWidget(page('old'));
    await tester.pump(settle);
    expect(reads, ['old']);
    TitlePalette.update(tester.element(find.text('Title')), 'new');
    await tester.pump(settle);
    await tester.pumpAndSettle();
    old.complete(ColorScheme.fromSeed(seedColor: Colors.red));
    await tester.pumpAndSettle();
    expect(reads, ['old', 'new']);
    expect(tester.widget<Text>(find.text('Title')).style?.color, green.primary);
    expect(tester.takeException(), isNull);
  });

  test('cover colors cache the active brightness and evict old entries', () async {
    var reads = 0;
    final palette = TitleColors((url, brightness) async {
      reads++;
      return ColorScheme.fromSeed(seedColor: Colors.indigo, brightness: brightness);
    });
    final first = await palette.resolve('0', Brightness.dark);
    expect(await palette.resolve('0', Brightness.dark), same(first));
    expect((await palette.resolve('0', Brightness.light)).brightness, Brightness.light);
    expect(reads, 2);
    for (var i = 1; i <= 11; i++) {
      await palette.resolve('$i', Brightness.dark);
    }
    await palette.resolve('0', Brightness.dark);
    expect(reads, 14);
  });

  for (final mode in ['finish', 'interrupt', 'instant', 'side', 'pull']) {
    testWidgets('page opens and backs out with the feed intact ($mode)', (tester) async {
      var builds = 0;
      var bodyBuilds = 0;
      final instant = mode == 'instant';
      final axis = mode == 'side' ? Axis.horizontal : Axis.vertical;
      final nav = GlobalKey<NavigatorState>();
      const poster = Hero(tag: 'poster', child: SizedBox(width: 60, height: 90));
      await tester.pumpWidget(MaterialApp(
        navigatorKey: nav,
        home: PageUnderlay(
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
                      PageUnderlay.transition(animation, child, axis: axis),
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
                PageUnderlay.follow(context, route, axis: axis);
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
        final clips = find.descendant(of: find.byType(PageUnderlay), matching: find.byType(ClipRect));
        final clip = tester.widget<ClipRect>(clips.first);
        final rect = clip.clipper!.getClip(const Size(411, 891));
        if (axis == Axis.horizontal) {
          expect(rect.width, closeTo(411 * PageUnderlay.sideTravel + 1, .01));
          expect(rect.height, 891);
        } else {
          expect(rect.height, greaterThanOrEqualTo(891 * PageUnderlay.travel));
          expect(rect.height, lessThan(24));
        }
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
      if (mode == 'pull') {
        PageUnderlay.markStoryExit(tester.element(find.text('Title sections')), StoryExit.pull);
      }
      nav.currentState!.pop();
      if (mode == 'pull' || mode == 'side') {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        final clips = find.descendant(of: find.byType(PageUnderlay), matching: find.byType(ClipRect));
        final clip = tester.widget<ClipRect>(clips.first);
        final rect = clip.clipper!.getClip(const Size(411, 891));
        expect(rect.height, 891);
        expect(rect.width, mode == 'pull' ? 411 : 411 * PageUnderlay.sideTravel + 1);
      }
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

  testWidgets('story fallback survives a failed blur load', (tester) async {
    const fallback = ColoredBox(color: Colors.black);
    await tester.pumpWidget(StoryBackdrop(url: 'missing', placeholder: fallback,
        load: (_, _) async => null));
    expect(find.byWidget(fallback), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 130));
    expect(find.byWidget(fallback), findsOneWidget);
    expect(find.byType(RawImage), findsNothing);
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
