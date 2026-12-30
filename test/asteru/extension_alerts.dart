import 'package:dartotsu/Core/ThemeManager/ThemeManager.dart';
import 'package:dartotsu/Utils/Nav/DpadNav.dart' show Dpad, DpadThemeData;
import 'package:dartotsu/Screen/Extension/ExtensionBrowserState.dart';
import 'package:dartotsu/Screen/Extension/ExtensionListState.dart';
import 'package:dartotsu/Screen/Extension/ExtensionUpdateAlert.dart';
import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart'
    show ExtensionState, Source, ItemType;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void extensionAlertTests() {
  test('only unique, installed updates matching the language filter appear', () {
    final en = Source(id: '1', name: 'One', lang: 'EN', hasUpdate: true);
    final fr = Source(id: '2', name: 'Two', lang: 'fr', hasUpdate: true);
    final sources = [
      en, en, fr, Source(id: '3'), Source(id: 'loading:4', hasUpdate: true),
    ];
    expect(extensionUpdates(sources, {'en'}), [en]);
    expect(extensionUpdates(sources, {}), [en, fr]);
    expect(extensionUpdates(sources, {'ja'}), isEmpty);
    en.hasUpdate = false;
    expect(extensionUpdates(sources, {'en'}), isEmpty);
  });

  test('empty categories skip fetching and existing checks are reused', () async {
    final state = ExtensionState();
    var calls = 0;
    Future<void> fetch() async { calls++; }
    await prepareExtensionUpdates(state, fetch);
    expect(calls, 0);
    state.installed.value = [Source(id: '1')];
    await prepareExtensionUpdates(state, fetch);
    await prepareExtensionUpdates(state, fetch);
    expect(calls, 1);
  });

  test('failed repository fetches can be retried in Extensions', () async {
    final state = ExtensionState();
    state.installed.value = [Source(id: '1')];
    await expectLater(prepareExtensionUpdates(state, () async {
      state.loadingAvailable.value = true;
      throw StateError('not reachable');
    }), throwsStateError);
    expect(state.loadingAvailable.value, isFalse);
    expect(state.availableInitialized, isFalse);
    await prepareExtensionUpdates(state, () async {});
    expect(state.availableInitialized, isTrue);
  });

  Future<void> launch(
    WidgetTester tester,
    Map<ItemType, List<Source>> groups, {
    ValueChanged<ItemType?>? onResult,
    Size size = const Size(411, 891),
    double scale = 1,
    AppTheme palette = AppTheme.red,
    Brightness brightness = Brightness.dark,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final theme = buildAppTheme(palette.themeFor(brightness), isOled: true);
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      builder: Dpad.wrap(onBack: () => false, theme: const DpadThemeData()),
      home: Scaffold(
        body: Builder(builder: (context) => Center(child: TextButton(
          onPressed: () async {
            final choice = await showModalBottomSheet<ItemType>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              backgroundColor: theme.colorScheme.surfaceContainerHigh,
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                child: ExtensionUpdatePanel(groups: groups),
              ),
            );
            onResult?.call(choice);
          },
          child: const Text('Show'),
        ))),
      ),
    ));
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
  }

  testWidgets('update counts, previews and Later dismissal', (tester) async {
    ItemType? chosen = ItemType.anime;
    await launch(tester, {
      ItemType.manga: [Source(name: 'C')],
      ItemType.anime: [Source(name: 'A'), Source(name: 'B')],
      ItemType.novel: [],
    }, onResult: (item) => chosen = item);
    expect(find.text('3 updates available'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('A · B'), findsOneWidget);
    expect(find.text('Novels'), findsNothing);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(chosen, isNull);
    expect(find.text('Later'), findsNothing);
  });

  for (final (type, title, index) in [
    (ItemType.anime, 'Anime', 0),
    (ItemType.manga, 'Manga', 2),
    (ItemType.novel, 'Novels', 4),
  ]) {
    testWidgets('$title returns the corresponding Installed tab', (tester) async {
      ItemType? chosen;
      await launch(tester, {type: [Source(name: '   ', id: 'Sample')]},
          onResult: (v) => chosen = v, palette: AppTheme.monochrome);
      expect(find.text('1 update available'), findsOneWidget);
      expect(find.text('Sample'), findsOneWidget);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(chosen, type);
      expect(ExtensionBrowserState.installedIndex(chosen!), index);
    });
  }

  testWidgets('long previews and large type stay scrollable on small screens', (tester) async {
    await launch(tester, {
      ItemType.anime: [for (var i = 1; i <= 12; i++) Source(name: 'Example $i')],
      ItemType.manga: [Source(name: 'VeryLongSourceWithoutAnySpaces' * 6)],
      ItemType.novel: [Source()],
    }, size: const Size(320, 400), scale: 2, palette: AppTheme.oneDark,
       brightness: Brightness.light);
    expect(find.text('14 updates available'), findsOneWidget);
    expect(find.textContaining('+9 more'), findsOneWidget);
    expect(find.text('Unnamed extension'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.byType(ExtensionUpdatePanel), findsNothing);
  });

  testWidgets('dragging the sheet away makes no selection', (tester) async {
    ItemType? chosen = ItemType.novel;
    await launch(tester, {ItemType.manga: [Source(name: 'Reader')]},
        onResult: (v) => chosen = v);
    await tester.fling(find.text('EXTENSIONS'), const Offset(0, 480), 1400);
    await tester.pumpAndSettle();
    expect(chosen, isNull);
    expect(find.byType(ExtensionUpdatePanel), findsNothing);
  });
}
