import 'package:dartotsu/Api/Services/Anilist/AnilistService.dart';
import 'package:dartotsu/Api/Services/MyAnimeList/MalService.dart';
import 'package:dartotsu/Core/Preferences/PrefManager.dart';
import 'package:dartotsu/Screen/Feed/FeedTabs.dart';
import 'package:dartotsu/Screen/Feed/RootBackGuard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void backNavigationTests() {
  test('stable destinations, service isolation and unavailable tab fallback', () {
    expect(PrefName.defaultTab('mal').defaultValue, 'home');
    expect(PrefName.defaultTab('mal').storageKey,
        isNot(PrefName.defaultTab('anilist').storageKey));
    for (final service in [AnilistService(), MalService()]) {
      expect(defaultTabIndex(service, 'anime'), 0);
      expect(defaultTabIndex(service, 'home'), 1);
      expect(defaultTabIndex(service, 'manga'), 2);
      expect(defaultTabIndex(service, 'seasonal'), 3);
      expect(defaultTabIndex(service, 'missing'), homeTabIndex(service));
    }
  });

  final hint = find.text('Press Back again to exit Asteru');
  late int exits;
  late StateSetter update;
  late int selected;
  late int start;
  late String service;

  Future<void> mount(WidgetTester tester, int tab, int preferred) async {
    selected = tab;
    start = preferred;
    service = 'anilist';
    exits = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exits++;
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(builder: (context, setState) {
          update = setState;
          return RootBackGuard(
            serviceId: service,
            selectedIndex: selected,
            defaultIndex: start,
            onSelect: (index) => setState(() => selected = index),
            child: const Text('Shell'),
          );
        }),
      ),
    ));
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
  }

  testWidgets('returning to Home never counts as an exit press', (tester) async {
    await mount(tester, 2, 1);
    await back(tester);
    expect(selected, 1);
    expect(hint, findsNothing);
    await back(tester);
    expect(hint, findsOneWidget);
    expect(exits, 0);
    await back(tester);
    expect(exits, 1);
    expect(hint, findsNothing);
  });

  testWidgets('custom default replaces Home and confirmation expires', (tester) async {
    await mount(tester, 1, 3);
    await back(tester);
    expect(selected, 3);
    await back(tester);
    expect(hint, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(hint, findsNothing);
    await back(tester);
    expect(exits, 0);
    await back(tester);
    expect(exits, 1);
  });

  testWidgets('tabs, tracker changes and backgrounding reset exit', (tester) async {
    await mount(tester, 1, 1);
    await back(tester);
    update(() => selected = 0);
    await tester.pump();
    expect(hint, findsNothing);
    await back(tester);
    await back(tester);
    expect(hint, findsOneWidget);
    update(() => service = 'mal');
    await tester.pump();
    expect(hint, findsNothing);
    await back(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(hint, findsNothing);
    await back(tester);
    expect(exits, 0);
    await back(tester);
    expect(exits, 1);
  });

  testWidgets('Back dismisses a dialog first and needs fresh presses below', (tester) async {
    await mount(tester, 1, 1);
    await back(tester);
    showDialog<void>(
      context: tester.element(find.text('Shell')),
      builder: (_) => const AlertDialog(title: Text('Options')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Options'), findsOneWidget);
    await back(tester);
    await tester.pumpAndSettle();
    expect(find.text('Options'), findsNothing);
    expect(hint, findsNothing);
    await back(tester);
    expect(exits, 0);
    await back(tester);
    expect(exits, 1);
  });
}
