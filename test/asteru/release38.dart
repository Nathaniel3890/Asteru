import 'dart:convert';
import 'dart:io';

import 'package:dartotsu/Core/Services/Api/AnimeThemes.dart';
import 'package:dartotsu/Logger.dart';
import 'package:dartotsu/Screen/Detail/Components/InfoLayout.dart';
import 'package:dartotsu/Screen/Detail/Components/ThemeLinks.dart';
import 'package:dartotsu/Screen/Detail/Components/ThemesSection.dart';
import 'package:dartotsu/Screen/Detail/Watch/Data/Media/MediaRecord.dart';
import 'package:dartotsu/Screen/Player/Engine/PlaybackChecks.dart';
import 'package:dartotsu/Screen/Player/Engine/StreamProxy.dart';
import 'package:dartotsu/Widgets/Components/ListEditorFields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void release38Tests() {
  test('GraphQL nested song metadata, basename audio, video versions and spoilers', () {
    final parsed = parseAnimeThemes({'data': {'findAnimeByExternalSite': [
      {'slug': 'example', 'animethemes': [
        {'type': 'OP', 'sequence': 2, 'song': {
          'title': {'romaji': 'North'}, 'performances': [
            {'artist': {'name': {'main': 'Group'}}}
          ]
        }, 'animethemeentries': [
          {'version': 2, 'spoiler': true, 'videos': {'nodes': [
            {'basename': 'end.webm', 'resolution': 1080},
          ]}},
          {'version': 1, 'episodes': '1-7', 'videos': {'nodes': [
            {'basename': 'start.webm', 'resolution': 720, 'audio': {'basename': 'start.ogg'}},
            {'link': 'file:///fake'},
          ]}},
        ]}
      ]}
    ]}})!;
    final op = parsed.themes.single;
    expect(op.title, 'North');
    expect(op.slug, 'OP2');
    expect(op.artists, ['Group']);
    expect(op.videos.length, 2);
    expect(op.best?.link, 'https://v.animethemes.moe/start.webm');
    expect(op.audioTrack, 'https://a.animethemes.moe/start.ogg');
    expect(op.best?.label, contains('v1'));
    expect(op.videos.last.label, contains('Spoiler'));
  });

  test('metadata only is not terminal and provider failures allow REST', () async {
    final calls = <String>[];
    final found = await lookupThemeClips(2, 4, (site, id, graph) async {
      calls.add('$site/$id');
      if (site == 'MAL') throw StateError('Unavailable');
      if (site == 'MyAnimeList') return null;
      return AnimeThemesResult(name: 'A', slug: 'a', themes: [
        AnimeTheme(type: 'ED', slug: 'ED1', title: 'New',
            entries: graph ? const [] : const [ThemeEntry(videos: [ThemeVideo(link: 'video')])]),
      ]);
    });
    expect(calls, ['MAL/2', 'ANILIST/4', 'MyAnimeList/2', 'AniList/4']);
    expect(found?.themes.single.best?.link, 'video');
  });

  test('missing MAL opening is retained even when clips have different numbering', () {
    final rows = combineSongs('Show', const [
      ThemeTrack(anime: 'Show', opening: true, number: '1', title: 'One', artist: 'Artist'),
      ThemeTrack(anime: 'Show', opening: true, number: '2', title: 'North (北)', artist: 'Band'),
    ], const [AnimeTheme(type: 'OP', slug: 'OP1', title: 'North')], (s) => s);
    expect(rows.first.$2, isNull);
    expect(rows.last.$1.artist, 'Band');
    expect(rows.last.$1.label, 'OP2');
    expect(rows.last.$2?.title, 'North');
  });

  test('editor saves order, visibility and handles new and missing sections', () {
    final draft = InfoLayout.decode('themes,-reviews,stats,unknown,themes', anime: true);
    final layout = InfoLayout.decode(draft.encode(), anime: true);
    expect(layout.arrange<String>([
      (InfoBlock.stats, 'A'), (InfoBlock.themes, 'B'),
      (InfoBlock.reviews, 'C'), (null, 'Notice'), (InfoBlock.tags, 'D'),
    ]), ['Notice', 'B', 'A', 'D']);
    expect(InfoLayout.decode(draft.encode(), anime: false).order, isNot(contains(InfoBlock.themes)));
    expect(infoPreference(false).storageKey, isNot(infoPreference(true).storageKey));
    expect(InfoLayout.decode('', anime: true).hidden, isEmpty);
  });

  testWidgets('Info sheet allows hiding and saving', (tester) async {
    String? saved;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (ctx) => TextButton(onPressed: () async {
        saved = await editInfoLayout(ctx, true, '');
      }, child: const Text('Edit')),
    ))));
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Hide Synopsis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(InfoLayout.decode(saved!, anime: true).hidden, contains(InfoBlock.synopsis));
  });

  test('one-step progress works with an unknown total and stops at zero', () {
    expect(stepListProgress(6, -1, 11), 5);
    expect(stepListProgress(0, -1, 11), 0);
    expect(stepListProgress(10, -1, null), 9);
    expect(stepListProgress(11, 1, 11), 11);
  });

  test('20:50 of a longer episode cannot auto-advance on EOF', () {
    const at = Duration(minutes: 20, seconds: 50);
    expect(classifyEnd(at, const Duration(minutes: 24)), EndReason.interrupted);
    expect(classifyEnd(at, at, minutes: 24), EndReason.shortSource);
    expect(classifyEnd(at, at, minutes: 21), EndReason.finished);
    expect(classifyEnd(const Duration(seconds: 1438), const Duration(minutes: 24)), EndReason.finished);
    expect(safeAutoSkip(1250, 1440, 1440, ending: true), isFalse);
    expect(safeAutoSkip(1320, 1410, 1440, ending: true), isTrue);
    expect(safeAutoSkip(1250, 1440000, 1440, ending: true), isFalse);
  });

  test('interrupted playback remains resumable after closing the app', () {
    final saved = Playback(position: 1250, duration: 1250, interrupted: true);
    expect(Playback.fromJson(saved.toJson())!.finished, isFalse);
    expect(Playback.fromJson({'position': 1250, 'duration': 1250})!.finished, isTrue);
  });

  test('split audio selection and playlist type', () {
    expect(audioReady({'aid': 'no'}), isFalse);
    expect(audioReady({'aid': '2', 'current-ao': 'android', 'audio-params/format': 'float'}), isTrue);
    expect(audioUrl('https://example.org/video/media.m3u8', '../audio/a.m3u8'),
        'https://example.org/audio/a.m3u8');
    expect(hlsAttributeExtension('#EXT-X-MEDIA:TYPE=AUDIO'), '.m3u8');
    expect(hlsAttributeExtension('#EXT-X-KEY:METHOD=NONE'), '.key');
  });

  test('separate audio and video can share one local HLS timeline', () async {
    const video = 'http://127.0.0.1:9000/proxy?url=video';
    const audio = 'http://127.0.0.1:9000/proxy?url=audio';
    expect(pairedPlaylist(video, 'http://127.0.0.1:8000/a.m3u8'), isNull);
    expect(pairedPlaylist(video, 'file:///path'), isNull);
    final body = pairedPlaylist(video, audio)!;
    final local = LocalRendition();
    Socket? socket;
    try {
      final uri = Uri.parse((await local.open(body))!);
      final client = socket = await Socket.connect(uri.host, uri.port);
      client.write('GET ${uri.path} HTTP/1.1\r\nHost: ${uri.authority}\r\nConnection: close\r\n\r\n');
      await client.flush();
      final text = await client.cast<List<int>>().transform(utf8.decoder).join().timeout(const Duration(seconds: 5));
      expect(text, contains('URI="$audio"'));
      expect(text, contains('AUDIO="sound"'));
      expect(text, endsWith('$video\n'));
    } finally {
      socket?.destroy();
      await local.stop();
    }
  });

  test('exit summary excludes potentially sensitive Android descriptions', () {
    final value = summarizeExit('reason=LOW_MEMORY status=9 time=2026-12-27 12:10:25 rssKb=102400 pssKb=50\ndescription=private');
    expect(value, contains('LOW_MEMORY'));
    expect(value, contains('100 MB'));
    expect(value, isNot(contains('private')));
    expect(summarizeExit(''), isNull);
  });
}
