import 'dart:async';

import 'package:dartotsu/Api/Services/Anilist/Reads.dart';
import 'package:dartotsu/Api/Services/MyAnimeList/Client.dart';
import 'package:dartotsu/Core/NetworkManager/NetworkManager.dart';
import 'package:dartotsu/Core/Services/Api/SectionJobs.dart';
import 'package:dartotsu/Core/Services/Model/Media.dart';
import 'package:dartotsu/Core/Services/Screens/ScreenWidget.dart';
import 'package:dartotsu/Widgets/Shelf/MediaCarousel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Network extends Fake implements NetworkManager {
  final gate = Completer<void>();
  int gets = 0;
  bool offline = false;

  @override
  Future<NetworkResponse<dynamic>> get(
    String url, {
    Map<String, String>? query,
    Map<String, String>? headers,
    Object? cancelToken,
    bool decodeJson = true,
    bool largeIndex = false,
  }) async {
    final id = ++gets;
    await gate.future;
    if (offline) throw StateError('offline');
    return NetworkResponse<dynamic>(
      statusCode: 200,
      data: '{"id":$id}',
      headers: const {},
    );
  }

  @override
  Future<NetworkResponse<dynamic>> put(
    String url, {
    Object? data,
    Map<String, String>? query,
    Map<String, String>? headers,
    Object? cancelToken,
  }) async => NetworkResponse<dynamic>(
    statusCode: 200,
    data: '{}',
    headers: const {},
  );
}

void phaseOneTests() {
  Media show(int id) => Media(id: '$id', name: 'Title $id', shareLink: '');

  test('12 incremental sections build 12 descriptors and preserve order', () async {
    var builds = 0;
    final frames = await sectionWidgets(
      List<SectionJob>.generate(12, (i) => () async => {'row$i': [show(i)]}),
      build: (title, rows) {
        builds++;
        return ScreenWidget.media(title, rows);
      },
    ).toList();
    expect(frames.length, 12);
    expect(builds, 12);
    expect(frames.last.map((e) => e.title), List.generate(12, (i) => 'row$i'));
  });

  test('a longer duplicate replaces the shelf while unrelated rows stay intact', () async {
    final frames = await sectionWidgets([
      () async => {'a': [show(1)], 'b': [show(2)]},
      () async => {'a': [show(1), show(3)]},
    ], parallel: false, build: ScreenWidget.media).toList();
    expect(frames.last.first.media!.length, 2);
    expect(frames.last.last, same(frames.first.last));
  });

  test('disposing an active feed stops queued jobs even before its first row', () async {
    final scope = SectionReload();
    final gate = Completer<void>();
    final entered = Completer<void>();
    var started = 0;
    final result = scope.run(() => runSectionJobsIndexed(
      List<SectionJob>.generate(14, (i) => () async {
        started++;
        if (started == 4) entered.complete();
        await gate.future;
        return {'row$i': [show(i)]};
      }),
    ).toList());
    await entered.future;
    scope.cancel();
    gate.complete();
    expect(await result, isEmpty);
    expect(started, 4);
  });

  test('a pull leaves overlapping automatic refreshes alone', () async {
    final gate = Completer<void>();
    Future<bool> load() async {
      await gate.future;
      return SectionReload.manual;
    }
    final a = SectionReload(force: true).run(load);
    final b = SectionReload().run(load);
    gate.complete();
    expect(await Future.wait([a, b, load()]), [true, false, false]);
  });

  test('AniList shares reads during decoding and isolates fresh pages', () async {
    final reads = AniListReads();
    final entered = Completer<void>();
    final wait = Completer<void>();
    var loads = 0;
    Future<String> read(int page, {bool slow = false, bool fresh = false}) =>
        reads.run<String>(
          session: 'a',
          gql: '{ Page { media { id } } }',
          variables: {'page': page},
          authenticated: true,
          load: () async => 'response ${++loads}',
          reuse: true,
          fresh: fresh,
          decode: (body) async {
            if (slow) {
              entered.complete();
              await wait.future;
            }
            return body;
          },
        );
    final first = read(1, slow: true);
    await entered.future;
    expect(await read(2, fresh: true), 'response 2');
    expect(await read(1), 'response 1');
    wait.complete();
    expect(await first, 'response 1');
    expect(await read(1), 'response 1');
    expect(loads, 2);
  });

  test('memory trim drops saved reads and prevents late cache refills', () async {
    final reads = AniListReads();
    var loads = 0;
    Future<String> read(int page) => reads.run<String>(
      session: 'a',
      gql: '{ Page { media { id } } }',
      variables: {'page': page},
      authenticated: true,
      load: () async => 'response ${++loads}',
      reuse: true,
      decode: (body) => body,
    );
    await read(1);
    final second = read(2);
    reads.trim();
    expect(await second, 'response 2');
    await read(1);
    await read(2);
    expect(loads, 4);
  });

  test('concurrent MAL reads share the request but keep independent models', () async {
    final network = _Network();
    final client = MalClient(() => 'user', () async => false, network: network);
    final responses = Future.wait(List.generate(10, (i) => client.get(
      '/anime',
      query: i.isEven ? {'a': '1', 'b': '2'} : {'b': '2', 'a': '1'},
    )));
    network.gate.complete();
    final data = await responses;
    expect(network.gets, 1);
    data.first['id'] = 0;
    expect(data.last['id'], 1);
    await client.get('/anime', query: {'a': '1', 'b': '2'});
    expect(network.gets, 2);
  });

  test('MAL isolates edits and account switches while reads are pending', () async {
    final network = _Network();
    var user = 'a';
    final client = MalClient(() => user, () async => false, network: network);
    final first = client.get('/anime/1');
    user = 'b';
    final second = client.get('/anime/1');
    await client.put('/anime/1/my_list_status', {'num_watched_episodes': '3'});
    final third = client.get('/anime/1');
    network.gate.complete();
    final data = await Future.wait([first, second, third]);
    expect(data.map((e) => e['id']), [1, 2, 3]);
  });

  test('failed MAL requests can be retried', () async {
    final network = _Network()..offline = true;
    network.gate.complete();
    final client = MalClient(() => 'a', () async => false, network: network);
    await expectLater(client.get('/anime/1'), throwsStateError);
    network.offline = false;
    expect((await client.get('/anime/1'))['id'], 2);
  });

  testWidgets('carousel sleeps behind a tab, route and inactive app', (tester) async {
    var calls = 0;
    const tick = Duration(seconds: 5);
    const idle = Duration(seconds: 30);
    Widget home(bool visible) => MaterialApp(
      home: TickerMode(
        enabled: visible,
        child: CarouselAutoAdvance(
          enabled: true,
          advance: () => calls++,
          child: const SizedBox(),
        ),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(home(true));
    await tester.pump(tick);
    expect(calls, 1);
    await tester.pumpWidget(home(false));
    await tester.pump(idle);
    expect(calls, 1);
    await tester.pumpWidget(home(true));
    await tester.pump(tick);
    expect(calls, 2);
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(nav.push<void>(MaterialPageRoute<void>(builder: (_) => const Scaffold())));
    await tester.pumpAndSettle();
    await tester.pump(idle);
    expect(calls, 2);
    nav.pop();
    await tester.pumpAndSettle();
    await tester.pump(tick);
    expect(calls, 3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(idle);
    expect(calls, 3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(tick);
    expect(calls, 4);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(idle);
    expect(calls, 4);
  });
}
