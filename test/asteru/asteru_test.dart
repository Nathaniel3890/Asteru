import "title_and_stories.dart";
import 'performance.dart';
import 'feed_motion.dart';
import 'main_tabs.dart';
import 'resume_053.dart';
import 'home_and_back.dart';
import 'home_050.dart';
import 'swipes_051.dart';
import 'phase_one.dart';
import 'repository_catalog.dart';
import 'buffer_catalog.dart';
import 'discovery.dart';
import 'trailer_player.dart';
import 'extension_alerts.dart';
import 'back_navigation.dart';
import 'mal_seasonal.dart';
import 'seasonal.dart';
import 'memory.dart';
import 'release38.dart';
import 'alpha.dart';
import 'loading.dart';
import 'package:dartotsu/Screen/Detail/Components/AppleCatalog.dart';
import 'package:dartotsu/Core/NotificationManager/NotificationManager.dart';
import 'package:dartotsu/Core/Services/ServiceNotification.dart';
import 'package:flutter/material.dart' as material;
import 'package:dartotsu/Screen/Detail/Components/ThemeLinks.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:dartotsu/Core/NotificationManager/AlertImage.dart';
import 'package:dartotsu/Screen/Detail/Trailer/TrailerCatalog.dart';
import 'package:dartotsu/Api/Updater/AppUpdater.dart';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/widgets.dart' show Locale;
import 'package:dartotsu/l10n/app_localizations.dart';
import 'package:dartotsu/Core/Services/Api/AniTrendz.dart';
import 'package:dartotsu/Core/Services/AniListBackground.dart';
import 'package:dartotsu/Api/Services/Anilist/Queries.dart' show anilistUnreadQuery;
import 'package:dartotsu/Api/Services/Anilist/ProgressMirror.dart';
import 'package:dartotsu/Screen/Calendar/CalendarState.dart';
import 'package:dartotsu/Screen/Detail/Watch/Components/StreamGroups.dart';
import 'package:dartotsu/Screen/Player/Engine/AdaptiveShader.dart';
import 'package:dartotsu/Core/Services/Api/AnimeThemes.dart';
import 'package:dartotsu/Screen/Detail/Components/ThemesState.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingManager extends Fake implements NotificationManager {
  final cards = <(int?, String, String?, String?, dynamic)>[];

  @override
  Future<void> show({
    required String title, required String body, String? subtitle, String? imageUrl,
    int? id, String? payload, bool aniList = false, String? bannerUrl,
    bool mediaPreview = false, bool Function()? stillActive,
  }) async {
    cards.add((id, body, imageUrl, bannerUrl,
        jsonDecode(payload!.substring('notif:'.length))['m']));
  }
}

class _AmbiguousTrack extends ThemeTrack {
  const _AmbiguousTrack() : super(anime: 'Show', title: 'Sky', artist: 'Artist',
      opening: true, number: 'OP1');

  @override
  Future<AppleResults> appleSongs({String? manual}) async => AppleResults(null, [
    AppleSong(2, 'Other recording', 'Performer', 'Single',
        Uri.parse('https://music.apple.com/us/album/test/1?i=2')),
  ]);
}

void main() {
  group('Performance', performanceTests);
  group('Feed motion', feedMotionTests);
  group('Title and story motion', titleAndStoryTests);
  group('Home and title navigation', homeAndBackTests);
  group('Personal Home', home050Tests);
  group('Home, notifications and stories', swipe051Tests);
  group('Main navigation', mainTabTests);
  group('Resume and tab flicks', resume053Tests);
  group('Phase one', phaseOneTests);
  group("Repository directory", repositoryCatalogTests);
  group("Episode buffer and theme matching", bufferCatalogTests);
  group("Discovery", discoveryTests);
  group("Trailer player", trailerPlayerTests);
  group("Extension alerts", extensionAlertTests);
  group("Back navigation", backNavigationTests);
  group("MyAnimeList seasons", malSeasonalTests);
  group("Seasons and discussions", seasonalTests);
  group("Loading", loadingTests);
  group("Detail", alphaTests);
  group("Playback and layout", release38Tests);
  group("Playback memory", memoryTests);
  test('six simultaneous alerts retain separate images and destinations', () async {
    final manager = _RecordingManager();
    final alerts = [
      for (var i = 6; i > 0; i--)
        ServiceNotification(id: '$i', text: 'Episode $i', mediaId: 'm$i',
            imageUrl: 'cover$i', bannerUrl: 'banner$i', createdAt: DateTime.utc(2026)),
    ];
    final pending = alerts.map((n) => n.id).toSet();
    await AniListBackground.postClaimed(manager, alerts, pending, () => true);
    expect(pending, isEmpty);
    expect(manager.cards, [
      for (var i = 1; i <= 6; i++) (i, 'Episode $i', 'cover$i', 'banner$i', 'm$i'),
    ]);
  });

  test('only adjacent episodes and same-user same-kind likes combine', () async {
    Map<String, dynamic> episode(int id, int media, int number) => {
      '__typename': 'AiringNotification', 'id': id, 'episode': number,
      'media': {'id': media, 'coverImage': {'large': 'show$media'}},
    };
    Map<String, dynamic> like(int id, int user, {bool reply = false}) => {
      '__typename': reply ? 'ActivityReplyLikeNotification' : 'ActivityLikeNotification',
      'id': id, 'userId': user, 'activityId': id + 100, 'createdAt': id,
      'user': {'avatar': {'large': 'person$user'}},
    };
    final alerts = unreadAniList({
      'Viewer': {'unreadNotificationCount': 8},
      'Page': {'notifications': [
        like(8, 7), episode(7, 1, 6), like(6, 8), episode(5, 1, 4),
        like(4, 7, reply: true), episode(3, 2, 5), like(2, 7), episode(1, 1, 3),
      ]},
    }, lookupAppLocalizations(const Locale('en')));
    final cards = notificationCards(alerts);
    expect(cards.length, 6);
    expect(cards.last.first.activityId, '108');
    expect(cardBody(cards.last), 'Liked 2 of your activities');
    final manager = _RecordingManager();
    final pending = alerts.map((n) => n.id).toSet();
    await AniListBackground.postClaimed(manager, alerts, pending, () => true);
    expect(pending, isEmpty);
    expect(manager.cards.map((c) => c.$1), unorderedEquals([8, 7, 6, 5, 4, 3]));
    expect(manager.cards, contains((5, 'Episodes 3–4 aired', 'show1', null, '1')));
    expect(manager.cards.last.$3, 'person7');
  });
  const song = ThemeTrack(anime: 'Sky & Sea', title: 'Wave (波)', artist: 'A+B',
      opening: true, number: 'OP2');
  for (final dark in [false, true]) {
    testWidgets('Open in uses a solid surface (dark = $dark)', (tester) async {
      final theme = dark ? material.ThemeData.dark() : material.ThemeData.light();
      await tester.pumpWidget(material.MaterialApp(
        theme: theme.copyWith(bottomSheetTheme: theme.bottomSheetTheme.copyWith(
          modalBackgroundColor: material.Colors.transparent,
        )),
        home: const material.Scaffold(body: ThemeLinks(track: song)),
      ));
      await tester.tap(find.text('Open in'));
      await tester.pumpAndSettle();
      final sheet = tester.widget<material.BottomSheet>(find.byType(material.BottomSheet));
      expect(sheet.backgroundColor, theme.colorScheme.surface.withAlpha(255));
      expect(find.text('Spotify'), findsOneWidget);
    });
  }
  test('theme links encode titles, artist punctuation and opening number', () {
    expect(song.search(ThemeService.apple).queryParameters['term'], 'Wave A+B');
    expect(song.search(ThemeService.spotify).pathSegments.last, 'Wave A+B');
    expect(song.search(ThemeService.youtube).queryParameters['search_query'],
        'Sky & Sea Opening 2 Wave creditless');
    const ending = ThemeTrack(anime: '青い空', title: '月', artist: '', opening: false, number: '3');
    expect(ending.videoQuery, contains('青い空 Ending 3 月'));
  });
  Map<String, dynamic> catalogRow(int id, String name, String singer) => {
    'kind': 'song', 'trackId': id, 'trackName': name, 'artistName': singer,
    'collectionId': 123, 'trackViewUrl': 'https://music.apple.com/us/album/test-album/123?i=$id&uo=4',
  };

  test('Apple preserves the album slug and selected song, rejecting covers and remixes', () async {
    final results = await findAppleSongs(title: song.title, artist: song.artist,
        query: song.query, request: (uri) async {
      expect(uri.queryParameters['term'], 'Wave A+B');
      return {'results': [
        catalogRow(1, 'Wave', 'Other'),
        catalogRow(2, 'Wave (Remix)', 'A+B'),
        catalogRow(3, 'Wave', 'A+B'),
      ]};
    });
    expect(results.match!.link.toString(), 'https://music.apple.com/us/album/test-album/123?i=3');
  });

  test('Apple never forwards an unrelated host, album only or wrong song ID', () {
    final row = catalogRow(4, 'Wave', 'A+B');
    for (final url in [
      'https://music.apple.com.evil.example/us/album/name/123?i=4',
      'https://music.apple.com/us/album/name/123?i=2',
      'https://music.apple.com/us/album/name/123',
    ]) {
      row['trackViewUrl'] = url;
      expect(AppleSong.parse(row)?.link.toString(), 'https://music.apple.com/us/album/123?i=4');
    }
    row.remove('collectionId');
    expect(AppleSong.parse(row), isNull);
    expect(AppleSong.parse({'kind': 'song', 'trackId': 123}), isNull);
  });

  test('the four localized themes resolve to specific US recordings', () async {
    for (final (name, artist, id) in [
      ('Saku (咲く)', 'Cidergirl (サイダーガール)', '6806963628'),
      ('Doko ni mo Ikenai Mama (どこにもいけないまま)', 'aruma', '6815485144'),
      ('Sugar Salt (シュガーソルト)', 'Masayoshi Ooishi', '6810886177'),
      ('Hatsukoi Reply (初恋リプライ)', 'HoneyWorks feat. Sara Hoshikawa', '6810162494'),
    ]) {
      final track = ThemeTrack(anime: '', title: name, artist: artist, opening: false, number: '1');
      final link = await track.resolve(ThemeService.apple);
      expect(link?.host, 'music.apple.com');
      expect(link?.path, startsWith('/us/album/'));
      expect(link?.queryParameters['i'], id);
    }
  });

  test('only choose a confirmed song, otherwise return choices or an error', () async {
    final results = await findAppleSongs(title: 'Saku', artist: 'Other', query: 'Saku Other',
      request: (_) async => {'results': [catalogRow(8, 'Saku', 'Cover band')]});
    expect(results.match, isNull);
    expect(results.songs.single.id, 8);
    final manual = await findAppleSongs(title: 'Saku', artist: 'Cidergirl', query: 'Saku Cidergirl',
      manual: 'test', request: (_) async => {'results': [catalogRow(9, 'Saku', 'Cidergirl')]});
    expect(manual.match, isNull);
    expect(manual.songs.single.id, 9);
    final failed = await findAppleSongs(title: 'unavailable', artist: '', query: 'test',
      request: (_) async => throw const SocketException('offline'));
    expect(failed.failed, isTrue);
    expect(failed.match, isNull);
  });

  test('localized names and linked album metadata still select a single track', () async {
    final result = await findAppleSongs(title: 'Sky (空)', artist: 'Star (星)', query: 'Sky Star',
      resourceId: 123, request: (uri) async {
        expect(uri.path, '/lookup');
        return {'results': [catalogRow(11, 'Moon', 'Star'), catalogRow(12, '空', '星')]};
      });
    expect(result.match?.id, 12);
  });

  test('translated tracks require a matching US catalog ID', () async {
    final result = await findAppleSongs(title: 'Sky (空)', artist: 'Star (星)', query: 'Sky Star',
        request: (uri) async {
      if (uri.queryParameters['country'] == 'JP') {
        return {'results': [catalogRow(15, '空', '星')]};
      }
      if (uri.path == '/lookup') {
        expect(uri.queryParameters['id'], '15');
        return {'results': [catalogRow(20, 'Wrong', 'Wrong'), catalogRow(15, 'Firmament', 'Star')]};
      }
      return {'results': []};
    });
    expect(result.match?.title, 'Firmament');
  });

  testWidgets('uncertain Apple matches stay in Asteru with copy and browser actions', (tester) async {
    await tester.pumpWidget(const material.MaterialApp(
      home: material.Scaffold(body: ThemeLinks(track: _AmbiguousTrack())),
    ));
    await tester.tap(find.text('Open in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apple Music'));
    await tester.pumpAndSettle();
    expect(find.text('Other recording'), findsOneWidget);
    expect(find.byTooltip('Copy song link'), findsOneWidget);
    expect(find.byTooltip('Open song in browser'), findsOneWidget);
  });
  test('Spotify uses only a valid track URL', () {
    expect(spotifyTrack('https://open.spotify.com/track/1234567890123456789012?si=test')?.query, '');
    expect(spotifyTrack('https://example.org/track/1234567890123456789012'), isNull);
    expect(spotifyTrack('https://open.spotify.com/album/1234567890123456789012'), isNull);
  });
  test('theme videos prefer the matching TV cut', () {
    const length = Duration(seconds: 90);
    expect(song.matchesCut('Sky & Sea | OP2 | Wave', length), isTrue);
    expect(song.matchesCut('Sky & Sea | ED2 | Wave', length), isFalse);
    expect(song.matchesCut('Sky & Sea | OP1 | Wave', length), isFalse);
    expect(song.matchesCut('Sky & Sea | OP2 | Wave Cover', length), isFalse);
    expect(song.matchesCut('Sky & Sea | OP2 | Wave', const Duration(minutes: 4)), isFalse);
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  test('headless alerts retain the right artwork for media and activity', () {
    final events = unreadAniList({
      'Viewer': {'unreadNotificationCount': 3},
      'Page': {'notifications': [
        {'__typename':'AiringNotification', 'id': 1, 'episode': 5,
          'media': {'id': 2, 'coverImage': {'large': 'poster', 'medium': 'small'},
                    'bannerImage': 'banner'}},
        {'__typename':'RelatedMediaAdditionNotification', 'id': 2,
          'media': {'id': 3, 'coverImage': {'medium': 'fallback'}}},
        {'__typename':'ActivityReplyNotification', 'id': 3,
          'user': {'avatar': {'large': 'profile'}}},
      ]},
    }, lookupAppLocalizations(const Locale('en')));
    expect(events.map((n) => n.imageUrl), ['poster', 'fallback', 'profile']);
    expect(events.first.bannerUrl, 'banner');
    expect(events.last.bannerUrl, isNull);
    expect(anilistUnreadQuery, contains('bannerImage'));
  });
  test('image decoding works without the foreground UI and caps bitmap size', () async {
    final bytes = await File('assets/images/logo.png').readAsBytes();
    final thumb = await resizeArtwork(bytes, 96);
    expect(thumb, isNotNull);
    final codec = await ui.instantiateImageCodec(thumb!);
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 96);
    expect(frame.image.height, 96);
    frame.image.dispose();
    codec.dispose();
  });
  test('missing, malformed and oversized artwork fall back to text', () async {
    expect(allowedArtwork(Uri.parse('https://s4.anilist.co/file/avatar.jpg')), isTrue);
    expect(allowedArtwork(Uri.parse('https://anilist.co.example.com/foo')), isFalse);
    expect(await loadArtwork(null), isNull);
    expect(await loadArtwork('http://s4.anilist.co/image.jpg'), isNull);
    expect(await resizeArtwork(Uint8List.fromList([1, 2, 3]), 192), isNull);
    expect(await resizeArtwork(Uint8List(4 * 1024 * 1024), 192), isNull);
  });
  test('trailers use publication date, deduplicate and exclude unrelated videos', () {
    final clips = animePromos({
      'promo': [
        {'title':'PV 1','trailer':{'youtube_id':'a1234567890','published_at':'2025-01-01'}},
        {'title':'PV 2','trailer':{'url':'https://youtu.be/b1234567890','published_at':'2026-01-01'}},
        {'title':'Private','trailer':{'youtube_id':'c1234567890','privacy_status':'private'}},
        null, {'trailer':{}},
      ],
      'music_videos': [{'title':'not a preview'}],
    });
    final result = newestPromos(clips, 'https://www.youtube.com/watch?v=a1234567890');
    expect(result.map((p) => p.title), ['PV 2', 'PV 1']);
    expect(newestPromos([], 'https://youtu.be/b1234567890').single.id, 'b1234567890');
  });
  test('manga trailers require a matching title, manga label and publisher', () {
    expect(mangaMatch('Example', 'Example | Official Manga Trailer', 'VIZ Media'), isTrue);
    expect(mangaMatch('Example', 'Example Anime Trailer', 'VIZ Media'), isFalse);
    expect(mangaMatch('Example', 'Examples Manga Trailer', 'VIZ Media'), isFalse);
    expect(mangaMatch('Example', 'Example Manga Trailer', 'Fans'), isFalse);
  });
  test('compare numeric release versions without Git commit ancestry', () {
    expect(newerRelease('0.3.0', 'v0.3.0'), isFalse);
    expect(newerRelease('0.3.0+100', 'v0.3.1'), isTrue);
    expect(newerRelease('0.9.8', 'v0.10.0'), isTrue);
    expect(newerRelease('1.0.0', 'v0.99.0'), isFalse);
    expect(() => newerRelease('0.3.0', 'nightly'), throwsFormatException);
  });
  test('only select a versioned Asteru ARM64 release APK', () {
    expect(isAsteruApk('Asteru-0.3.1-arm64.apk'), isTrue);
    expect(isAsteruApk('Asteru-0.3.1-arm64.apk.zip'), isFalse);
    expect(isAsteruApk('Asteru-0.3.1-x86.apk'), isFalse);
    expect(isAsteruApk('other.apk'), isFalse);
  });
  test('all chart tabs decode split records and tolerate malformed rows', () {
    for (final chart in TrendzChart.values) {
      final key = switch (chart) {
        TrendzChart.anime => 'anime',
        TrendzChart.couple => 'ship',
        TrendzChart.opening || TrendzChart.ending => 'music',
        _ => 'character',
      };
      final payload = jsonEncode({
        'data': [
          null,
          {'rank_current': 1, key: {'name': 'A } "title"', 'subtext': 'Studio'},
           'last_position': '4', 'peak_position': 1, 'top10_count': 5},
          {'rank_current': 2, 'unranked': true, key: {'name': 'Skip'}},
        ],
        'slug': chart.slug, 'week': 5, 'chartDate': '2026-12-20',
      });
      String chunk(String s) => '<script>self.__next_f.push(${jsonEncode([1,s])})</script>';
      final html = chunk(payload.substring(0, 37)) + chunk(payload.substring(37));
      final result = parseTrendzPage((chart, html))!;
      expect(result.entries.single.name, 'A } "title"');
      expect(result.entries.single.change, 3);
      expect(result.week, '5');
      expect(parseTrendzPage((chart, '<html>Unavailable</html>')), isNull);
    }
  });
  final live = Platform.environment['ASTERU_CHARTS'];
  if (live != null) {
    for (final chart in TrendzChart.values) {
      test('published ${chart.slug} chart contains real rankings', () {
        final html = File('$live/${chart.slug}.html').readAsStringSync();
        final result = parseTrendzPage((chart, html))!;
        expect(result.entries.first.position, 1);
        expect(result.entries.length, greaterThan(1));
        expect(result.date, isNotEmpty);
        print('${chart.slug} ${result.date} - ${result.entries.length} ranked entries');
      });
    }
  }
  test('background timing and read-only unread query', () {
    expect(backgroundInterval(4).inMinutes, 15);
    expect(backgroundInterval(30).inMinutes, 30);
    expect(anilistUnreadQuery, contains('resetNotificationCount: false'));
    expect(anilistUnreadQuery, isNot(contains(r'$reset')));
    expect(anilistUnreadQuery, contains('Viewer { id unreadNotificationCount }'));
  });
  test('alerts work without a widget tree and respect unread count, mutes and IDs', () {
    final strings = lookupAppLocalizations(const Locale('en'));
    final events = unreadAniList({
      'Viewer': {'unreadNotificationCount': 3},
      'Page': {'notifications': [
        {'__typename':'AiringNotification', 'id': 51, 'episode': 6,
          'createdAt': 200, 'media': {'id': 8, 'title': {'userPreferred':'Example'}}},
        {'__typename':'ActivityLikeNotification', 'id': 52, 'createdAt': 200},
        {'__typename':'FollowingNotification', 'id': 53, 'createdAt': 200},
        {'__typename':'FollowingNotification', 'id': 54, 'createdAt': 100},
      ]},
    }, strings);
    expect(events.length, 3);
    expect(events.first.title, 'Example');
    expect(events.first.mediaId, '8');
    expect(events.first.detail, contains('6'));
    expect(newAlerts([...events,...events], {'53'}, {'like'}).single.id, '51');
    expect(newAlerts(events, {'51','52','53'}, {}), isEmpty);
    expect(newAlerts(events, {}, {}).length, 3);
  });
  test('only explicit hard-sub labels disable automatic subtitles', () {
    for (final s in ['[HardSub]', '1080p HARD-SUBBED', 'Hard subs', 'HSub',
        'burned-in subtitles', '720p_hard_sub', 'Burnt in captions']) {
      expect(hasBurnedSubs(s), isTrue, reason: s);
    }
    for (final s in ['Sub', 'SoftSubs', 'Dub', '1080p', 'Raw', 'English subtitles']) {
      expect(hasBurnedSubs(s), isFalse, reason: s);
    }
  });
  test('theme metadata survives missing video entries', () {
    final result = parseAnimeThemes({
      'anime': [
        {'animethemes': [
          {'type': 'ED', 'slug': 'ED1', 'song': {'title': 'Outro'}},
          {'type': 'OP', 'slug': 'OP1', 'song': {'title': 'Intro',
             'resources': [{'link': 'https://music.apple.com/jp/album/123'}]},
           'animethemeentries': [{'episodes': '1-8', 'videos': []}]},
        ]},
      ],
    });
    expect(result!.themes.map((e) => e.title), ['Intro', 'Outro']);
    expect(result.themes.first.best, isNull);
    expect(result.themes.first.appleResourceId, 123);
    expect(result.themes.first.episodes, '1-8');
    expect(songText([{'text': ' Song '}, null, '', 'Song', 'Next']), ['Song', 'Next']);
  });
  test('calendar accepts tracked entries and local and MAL library IDs', () {
    expect(calendarMember('12', 15, null, {}), isTrue);
    expect(calendarMember('12', null, 'PLANNING', {}), isTrue);
    expect(calendarMember('12', null, null, {'12'}), isTrue);
    expect(calendarMember('12', 0, 'NONE', {'120'}), isFalse);
    expect(calendarMember('12', null, null, {}), isFalse);
  });
  Map<String, dynamic> saved({String type = 'ANIME', String status = 'CURRENT',
      int count = 5, bool hidden = false, int? total}) => {
    'media': {'type': type, 'episodes': total, 'chapters': total},
    'status': status, 'progress': count, 'private': hidden, 'score': 95, 'notes': 'personal',
  };
  test('MAL changes only progress and viewing or reading status', () {
    expect(progressForm(saved(), {}), {'status': 'watching', 'num_watched_episodes': '5'});
    expect(progressForm(saved(type: 'MANGA'), {}), {'status': 'reading', 'num_chapters_read': '5'});
    expect(progressForm(saved(status: 'COMPLETED', total: 12), {}),
        {'status': 'completed', 'num_watched_episodes': '12'});
    expect(progressForm(saved(type: 'MANGA', status: 'COMPLETED'), {}),
        {'status': 'completed', 'num_chapters_read': '5'});
  });
  test('MAL progress cannot go backward or reveal private entries', () {
    expect(progressForm(saved(hidden: true), {}), isEmpty);
    expect(progressForm(saved(status: 'DROPPED'), {}), isEmpty);
    expect(progressForm(saved(), {'status': 'completed'}), isEmpty);
    expect(progressForm(saved(), {'num_episodes_watched': 6}), isEmpty);
    expect(progressForm(saved(), {'status': 'watching', 'num_episodes_watched': 5}), isEmpty);
    expect(progressForm(saved(status: 'COMPLETED'), {'num_episodes_watched': 6}),
        {'status': 'completed'});
  });
  test('repeated drops reduce processing in two stages', () {
    final s = AdaptiveShader();
    for (final n in [0, 4, 4, 7]) {
      expect(s.sample(n), isFalse);
    }
    expect(s.sample(11), isTrue);
    expect(s.level, 1);
    for (final n in [15, 19, 25, 30, 40, 50]) {
      s.sample(n);
    }
    expect(s.level, 2);
    expect(AdaptiveShader.levels[s.level].length, 1);
  });
  test('seeks, missing readings and counter resets break a drop streak', () {
    final s = AdaptiveShader();
    for (final n in <int?>[1, 9, null, 17, 26, 0, 8]) {
      expect(s.sample(n), isFalse);
    }
    s.pause();
    expect(s.sample(99), isFalse);
    expect(s.sample(102), isFalse);
    expect(s.level, 0);
  });
  test('audio can come from a different version than the best video', () {
    const t = AnimeTheme(type: 'ED', slug: 'ED1', title: 'Song', entries: [
      ThemeEntry(episodes: '1-2', videos: [
        ThemeVideo(link: 'high', resolution: 1080),
        ThemeVideo(link: 'low', resolution: 720, audio: 'audio'),
      ]),
      ThemeEntry(episodes: '3-4'),
    ]);
    expect(t.best?.link, 'high');
    expect(t.audioTrack, 'audio');
    expect(t.episodes, '1-2, 3-4');
  });
  test('opening-heavy series still show endings before expansion', () {
    final songs = <AnimeTheme>[
      for (var i = 1; i <= 6; i++)
        AnimeTheme(type: 'OP', slug: 'OP$i', title: 'Track'),
      const AnimeTheme(type: 'ED', slug: 'ED1', title: 'Closing'),
    ];
    expect(previewThemes(songs, true, false).length, 2);
    expect(previewThemes(songs, false, false).single.title, 'Closing');
    expect(previewThemes(songs, true, true).length, 6);
  });
}
