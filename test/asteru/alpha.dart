import 'dart:async';

import 'package:dartotsu/Api/Services/Anilist/Data/Mapper.dart';
import 'package:dartotsu/Api/Services/MyAnimeList/Screens/ThemeSongs.dart';
import 'package:dartotsu/Core/Services/Api/IdMapper.dart';
import 'package:dartotsu/Core/Services/Model/Media.dart';
import 'package:dartotsu/Screen/Detail/Components/ThemeLinks.dart';
import 'package:dartotsu/Screen/Detail/Components/ThemeSongCard.dart';
import 'package:dartotsu/Screen/Detail/Components/ThemesState.dart';
import 'package:dartotsu/Screen/Detail/Watch/Data/EpisodeMeta.dart';
import 'package:dartotsu/Screen/Detail/Watch/Data/EpisodeMetaService.dart';
import 'package:dartotsu/Screen/Detail/Watch/Data/Providers/AniZip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Source implements EpisodeMetaProvider {
  @override
  final String id;
  final Future<Map<String, EpisodeMeta>> Function() run;
  _Source(this.id, this.run);

  @override
  String get name => id;
  @override
  bool supports(MetaIds ids) => id == 'mapped' ? ids.mal != null : ids.anilist != null;
  @override
  Future<Map<String, EpisodeMeta>> fetch(MetaIds ids) => run();
}

void alphaTests() {
  setUp(EpisodeMetaService.clearCache);

  test('Auto paints descriptions before mapping and merges by provider order', () async {
    final slow = Completer<MetaIds>();
    final sources = [
      _Source('mapped', () async => {'1.0': EpisodeMeta(number: '1', title: 'Highest', description: ' ')}),
      _Source('direct', () async => {'1': EpisodeMeta(number: '1', title: 'Lower', description: 'Synopsis')}),
    ];
    final results = StreamIterator(EpisodeMetaService.loadProviders(
      MetaIds(anilist: 1), sources, expand: () => slow.future, window: Duration.zero));
    expect(await results.moveNext().timeout(const Duration(seconds: 2)), isTrue);
    expect(results.current['1']?.description, 'Synopsis');
    slow.complete(MetaIds(anilist: 1, mal: 2));
    expect(await results.moveNext(), isTrue);
    expect(results.current['1']?.title, 'Highest');
    expect(results.current['1']?.description, 'Synopsis');
    expect(await results.moveNext(), isFalse);
  });

  test('concurrent episode views share one fetch and reuse completed data', () async {
    var calls = 0;
    final wait = Completer<Map<String, EpisodeMeta>>();
    final source = _Source('fast', () { calls++; return wait.future; });
    Future<Map<String, EpisodeMeta>> read() => EpisodeMetaService.loadProviders(
      MetaIds(anilist: 4), [source], expand: () => throw StateError('No mapping needed')).last;
    final both = Future.wait([read(), read()]);
    await Future<void>.delayed(Duration.zero);
    wait.complete({'2': EpisodeMeta(number: '2', description: 'Ready')});
    expect((await both).length, 2);
    expect((await read())['2']?.description, 'Ready');
    expect(calls, 1);
  });

  test('season and absolute episode numbers can resolve the same description', () {
    final eps = parseAniZipEpisodes({'1': {'absoluteEpisodeNumber': 13, 'summary': 'Premiere'}});
    expect(eps['1']?.description, 'Premiere');
    expect(eps['13']?.description, 'Premiere');
  });

  test('fresh and restored ID indexes work immediately', () {
    final packed = prepareMapping((raw: '[{"anilist_id":1,"mal_id":2}]', anime: true, cached: false));
    expect(packed.index.expand({'anilist': 1})['mal'], 2);
    final restored = prepareMapping((raw: packed.flatJson, anime: true, cached: true));
    expect(restored.index.expand({'mal': 2})['anilist'], 1);
  });

  test('a cached song only appears on the matching title', () {
    final saved = {'id': 1, 'at': DateTime.now().millisecondsSinceEpoch,
      'op': ['#2: "Sky" by Band (eps 12-14)'], 'ed': ['Outro']};
    expect(readSongNames(saved, 129), isNull);
    final match = readSongNames(saved, 1)!;
    final track = textThemeTracks('Series', match.op, true).single;
    expect([track.label, track.title, track.artist, track.episodes],
        ['OP2', 'Sky', 'Band', 'eps 12-14']);
    expect(match.ed, ['Outro']);
  });

  testWidgets('theme play and note are independent on a narrow phone', (tester) async {
    var played = 0;
    const track = ThemeTrack(anime: 'Series', title: 'Song', artist: 'Artist',
        opening: false, number: 'ED2', episodes: 'eps 2-6');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width: 300, child: ThemeSongCard(
        track: track, play: () => played++, audio: () {},
      )),
    ))));
    expect(find.text('ED2'), findsOneWidget);
    await tester.tap(find.byTooltip('Play video'));
    expect(played, 1);
    await tester.tap(find.byTooltip('Open in'));
    await tester.pumpAndSettle();
    for (final label in ['Apple Music', 'Spotify', 'YouTube', 'Play audio in Asteru']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(played, 1);
  });

  test('rankings and filtered links also work on cached media', () {
    final item = Media(id: '4', shareLink: '');
    mapAnilistDetail(item, {
      'rankings': [<String, dynamic>{'rank': 7, 'type': 'RATED', 'year': 2026}],
      'externalLinks': [
        <String, dynamic>{'site': 'Official', 'url': 'https://example.org'},
        <String, dynamic>{'site': 'Duplicate', 'url': 'https://example.org'},
        <String, dynamic>{'site': 'Unsupported', 'url': 'file:///private'},
      ],
    });
    expect(item.rankings.single, contains('2026'));
    expect(item.externalLinks.single, ('Official', 'https://example.org'));
  });
}
