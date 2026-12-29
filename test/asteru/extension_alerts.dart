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

  testWidgets('Later dismisses and a category opens its installed tab', (tester) async {
    ItemType? chosen;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: Builder(builder: (context) => TextButton(
        onPressed: () async {
          chosen = await showDialog<ItemType>(
            context: context,
            builder: (_) => ExtensionUpdateDialog(groups: {
              ItemType.anime: [Source(name: 'A'), Source(name: 'B')],
              ItemType.manga: [Source(name: 'C')],
            }),
          );
        },
        child: const Text('Show'),
      )),
    )));
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.text('Anime (2)'), findsOneWidget);
    expect(find.text('A, B'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(chosen, isNull);
    expect(find.text('Later'), findsNothing);
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manga (1)'));
    await tester.pumpAndSettle();
    expect(chosen, ItemType.manga);
    expect(ExtensionBrowserState.installedIndex(chosen!), 2);
    expect(ExtensionBrowserState.installedIndex(ItemType.anime), 0);
    expect(ExtensionBrowserState.installedIndex(ItemType.novel), 4);
  });
}
