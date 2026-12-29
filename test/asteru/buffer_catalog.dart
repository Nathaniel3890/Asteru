import 'dart:async';

import 'package:dartotsu/Core/Services/Api/AnimeThemes.dart';
import 'package:dartotsu/Screen/Detail/Components/AppleCatalog.dart';
import 'package:dartotsu/Screen/Detail/Components/ThemeLinks.dart';
import 'package:dartotsu/Screen/Detail/Components/ThemesSection.dart';
import 'package:dartotsu/Screen/Player/Engine/EpisodeBuffer.dart';
import 'package:dartotsu/Screen/Player/Engine/PlayerSettings.dart';
import 'package:flutter_test/flutter_test.dart';

Map _recording(int id, String title, String singer) => {
  'kind': 'song', 'trackId': id, 'trackName': title,
  'artistName': singer, 'collectionId': 700,
};

void bufferCatalogTests() {
  const gib = 1 << 30;
  test('existing installs default to unmetered and never increase RAM settings', () {
    final settings = PlayerSettings({'bufferMb': 16});
    expect(settings.episodeBuffer, 'unmetered');
    settings.episodeBuffer = 'any';
    expect(settings.copy().episodeBuffer, 'any');
    expect(settings.bufferMb, 16);
    bool allowed(String mode, bool metered, int free, int used, {bool active = false}) =>
        allowEpisodeBuffer(mode: mode, metered: metered, free: free,
            written: used, active: active);
    expect(allowed('unmetered', false, 4 * gib, 0), isTrue);
    expect(allowed('unmetered', true, 8 * gib, 0), isFalse);
    expect(allowed('any', true, 8 * gib, 0), isTrue);
    expect(allowed('off', false, 8 * gib, 0), isFalse);
    expect(allowed('any', false, 3 * gib, 0), isFalse);
    expect(allowed('any', false, 3 * gib, gib, active: true), isTrue);
    expect(allowed('any', false, gib, gib, active: true), isFalse);
    expect(allowed('any', false, 6 * gib, 2 * gib, active: true), isFalse);
  });

  group('mpv cache lifecycle', () {
    late Map<String, String> props;
    late EpisodeBuffer buffer;
    var metered = false;
    var playing = false;
    var unsupported = false;
    setUp(() {
      props = {'cache': 'auto', 'cache-on-disk': 'no', 'cache-secs': '300',
        'demuxer-max-bytes': '${16 << 20}', 'demuxer-max-back-bytes': '${16 << 20}'};
      metered = false;
      playing = false;
      unsupported = false;
      buffer = EpisodeBuffer(
        budget: () async => (directory: '/tmp/app', free: 8 * gib, metered: metered),
        mode: () => 'unmetered', memoryMb: () => 16, ready: () => playing,
        read: (key) async => props[key] ?? '0',
        write: (key, value) async {
          if (unsupported && key == 'cache-secs') throw UnsupportedError(key);
          props[key] = value;
        },
      );
    });
    tearDown(() => buffer.stop());
    test('waits for playback then restores on a metered handoff', () async {
      await buffer.check();
      expect(buffer.active, isFalse);
      playing = true;
      await buffer.check();
      expect(props['cache-on-disk'], 'yes');
      expect(props['demuxer-cache-unlink-files'], 'immediate');
      expect(props['cache-secs'], '7200');
      expect(props['demuxer-max-bytes'], '${16 << 20}');
      metered = true;
      await buffer.check();
      expect(props['cache-on-disk'], 'no');
      expect(props['cache-secs'], '300');
      expect(props['cache'], 'auto');
    });
    test('backs off after repeated frame drops', () async {
      playing = true;
      await buffer.check();
      props['frame-drop-count'] = '10';
      await buffer.check();
      expect(buffer.active, isTrue);
      props['frame-drop-count'] = '20';
      await buffer.check();
      expect(buffer.active, isFalse);
      expect(props['cache-on-disk'], 'no');
    });
    test('append-only disk usage ends extended buffering', () async {
      playing = true;
      await buffer.check();
      props['demuxer-cache-state/file-cache-bytes'] = '${2 * gib}';
      await buffer.check();
      expect(buffer.active, isFalse);
      expect(props['demuxer-max-back-bytes'], '${16 << 20}');
    });
    test('partial option failures leave ordinary playback enabled', () async {
      playing = true;
      unsupported = true;
      await buffer.check();
      expect(buffer.active, isFalse);
      expect(props['cache-on-disk'], 'no');
      expect(props['cache'], 'auto');
    });
    test('a stopped stream cannot enable caching on a replacement', () async {
      final wait = Completer<EpisodeBudget?>();
      final stale = EpisodeBuffer(budget: () => wait.future, ready: () => true,
        mode: () => 'any', memoryMb: () => 64, read: (k) async => '0',
        write: (k, v) async { props[k] = v; });
      final pending = stale.check();
      await stale.stop();
      wait.complete((directory: '/tmp/app', free: 8 * gib, metered: false));
      await pending;
      expect(props['cache-on-disk'], 'no');
    });
  });

  test('the native title and artist survive a combined MAL and AnimeThemes card', () {
    final theme = parseAnimeThemes({'data': {'findAnimeByExternalSite': [
      {'animethemes': [{'type': 'OP', 'slug': 'OP1', 'song': {
        'title': {'romaji': 'Umi', 'native': '海'},
        'performances': [{'artist': {'name': {'main': 'Star', 'native': '星'}}}],
      }}]},
    ]}})!.themes.single;
    final card = combineSongs('Show', const [
      ThemeTrack(title: 'Sea', artist: 'Star', anime: 'Show', opening: true, number: '1'),
    ], [theme], (s) => s).single.$1;
    expect(card.title, 'Umi');
    expect(card.alternateTitles, containsAll(['海', 'Sea']));
    expect(card.alternateArtists, contains('星'));
  });

  for (final jp in [true, false]) {
    test('searches the displayed spelling first, Japanese first = $jp', () async {
      final seen = <String>[];
      final result = await findAppleSongs(
        title: jp ? '空（Sky）' : 'Sky (空)',
        artist: jp ? '星 (Star)' : 'Star (星)', query: jp ? '空 星' : 'Sky Star',
        request: (uri) async {
          seen.add(uri.queryParameters['term']!);
          return {'results': [
            if (seen.length == 1) _recording(1, jp ? '空' : 'Sky', 'Wrong')
            else _recording(2, jp ? 'Sky' : '空', jp ? 'Star' : '星'),
          ]};
        });
      expect(seen, jp ? ['空 星', 'Sky Star'] : ['Sky Star', '空 星']);
      expect(result.match?.id, 2);
    });
  }
  test('a preferred match stops all fallback requests', () async {
    var calls = 0;
    final result = await findAppleSongs(title: 'Rain', artist: 'A',
      alternateTitles: ['雨'], query: 'Rain A',
      resourceLookup: () async { calls++; return null; },
      request: (uri) async {
        calls++;
        return {'results': [_recording(3, 'Rain', 'A')]};
      });
    expect(result.match?.id, 3);
    expect(calls, 1);
  });
  test('a single Japanese title can resolve a differently named US recording', () async {
    final result = await findAppleSongs(title: '海', artist: 'Band', query: '海 Band',
      request: (uri) async {
        if (uri.path == '/lookup') return {'results': [_recording(8, 'Ocean', 'Band')]};
        return {'results': [
          if (uri.queryParameters['country'] == 'JP') _recording(8, '海', 'Band'),
        ]};
      });
    expect(result.match?.title, 'Ocean');
    expect(result.match?.link.queryParameters['i'], '8');
  });
}
