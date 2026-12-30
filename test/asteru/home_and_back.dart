import 'package:dartotsu/Core/Services/Model/Anime.dart';
import 'package:dartotsu/Core/Services/Model/Manga.dart';
import 'package:dartotsu/Core/Services/Model/Media.dart';
import 'package:dartotsu/Core/Services/Screens/ServiceScreens.dart';
import 'package:dartotsu/Screen/Detail/DetailTabHistory.dart';
import 'package:dartotsu/Screen/Feed/ScreenWidgetListState.dart';
import 'package:dartotsu/Screen/Home/HomeHides.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void homeAndBackTests() {
  final a = Media(id: '42', shareLink: '', anime: Anime(), userProgress: 7);
  final b = Media(id: '42', shareLink: '', manga: Manga(), userProgress: 9);
  final c = Media(id: '77', shareLink: '', anime: Anime());
  final rows = [
    ScreenWidget.media('Planned Anime', [c, a]),
    ScreenWidget.media('Continue Watching', [a]),
    ScreenWidget.media('Continue Reading', [b]),
  ];

  test('hide preferences round trip and stay separate by account and service', () {
    final pref = HomeHides('mal', 1).pref;
    final keys = {HomeHides.key(a), HomeHides.key(b)};
    expect(keys.length, 2);
    expect(pref.decode!(pref.encode!(keys)), keys);
    expect(pref.storageKey, isNot(HomeHides('mal', 2).pref.storageKey));
    expect(pref.storageKey, isNot(HomeHides('anilist', 1).pref.storageKey));
    expect(pref.storageKey, isNot(HomeHides('mal', null).pref.storageKey));
  });

  test('duplicates and Resume merge once without touching progress or source rows', () {
    final filtered = homeRows(rows, {HomeHides.key(a)}, resume: [a]);
    expect(filtered.first.media, [c]);
    expect(filtered[1].media, isEmpty);
    expect(filtered[2].media, [b]);
    expect(filtered.last.title, hiddenHomeTitle);
    expect(filtered.last.media, [a]);
    expect(a.userProgress, 7);
    expect(homeRows(rows, {}).first.media, [c, a]);
    expect(rows[1].media, [a]);
  });

  test('a resume-only title still has a reveal gesture', () {
    final filtered = homeRows([], {HomeHides.key(b)}, resume: [b]);
    expect(filtered.first.title, 'Continue Reading');
    expect(filtered.last.media, [b]);
  });

  test('hidden private entries stay separate from restoring a Home title', () {
    final original = [...rows, ScreenWidget.media(kHiddenMediaTitle, [c])];
    final hidden = homeRows(original, {HomeHides.key(a)}, mergePrivate: true);
    expect(hidden.last.media, containsAll([a, c]));
    final restored = homeRows(original, {}, mergePrivate: true);
    expect(restored.last.media, [c]);
    expect(restored[1].media, [a]);
  });

  testWidgets('holding either Continue heading reveals and conceals after reordering',
      (tester) async {
    final state = ScreenWidgetListState(
      loader: () => const Stream<List<ScreenWidget>>.empty(),
      cacheId: null,
      reloadOn: null,
      sectionTypeOf: null,
      isHiddenFn: (title) => title == hiddenHomeTitle,
      chips: const [],
      onChipFn: null,
      isVisible: () => true,
      verticalTail: false,
    );
    addTearDown(state.onClose);
    final filtered = homeRows(rows, {HomeHides.key(a)});
    expect(state.visible(filtered).length, 3);
    state.titleLongPress('Continue Watching')!();
    expect(state.visible(filtered)[2].title, hiddenHomeTitle);
    state.titleLongPress('Continue Reading')!();
    expect(state.visible(filtered).length, 3);
    state.titleLongPress('Continue Reading')!();
    expect(state.visible(filtered).last.title, hiddenHomeTitle);
    state.titleLongPress(hiddenHomeTitle)!();
    expect(state.visible(filtered).length, 3);
    state.visible(rows);
    expect(state.titleLongPress('Continue Watching'), isNull);
  });

  test('saved tab, deep link and fresh Info all unwind without loops', () {
    for (final start in [0, 1, 2]) {
      final history = DetailTabHistory(start);
      final next = (start + 1) % 3;
      history.visit(next, 875);
      history.visit(3, 123);
      expect(history.previous, next);
      expect(history.visit(next, 0), 123);
      expect(history.previous, start);
      expect(history.visit(start, 90), 875);
      expect(history.previous, isNull);
      history.visit(start, 0);
      expect(history.previous, isNull);
    }
  });

  testWidgets('system Back and maybePop walk title tabs before closing the route',
      (tester) async {
    final history = DetailTabHistory(1);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => StatefulBuilder(builder: (context, update) {
            void select(int tab) => update(() { history.visit(tab, 10); });
            return DetailTabBack(
              previous: history.previous,
              select: select,
              child: Scaffold(body: Column(children: [
                Text('tab ${history.current}'),
                TextButton(onPressed: () => select(0), child: const Text('Info')),
                TextButton(onPressed: () => select(3), child: const Text('Trailers')),
              ])),
            );
          }),
        )),
        child: const Text('Open'),
      ),
    ))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Info'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trailers'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('tab 0'), findsOneWidget);
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await tester.pumpAndSettle();
    expect(find.text('tab 1'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
  });
}
