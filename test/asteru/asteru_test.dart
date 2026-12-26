import 'package:dartotsu/Api/Services/Anilist/ProgressMirror.dart';
import 'package:dartotsu/Screen/Calendar/CalendarState.dart';
import 'package:dartotsu/Screen/Detail/Watch/Components/StreamGroups.dart';
import 'package:dartotsu/Screen/Player/Engine/AdaptiveShader.dart';
import 'package:dartotsu/Core/Services/Api/AnimeThemes.dart';
import 'package:dartotsu/Screen/Detail/Components/ThemesState.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
          {'type': 'OP', 'slug': 'OP1', 'song': {'title': 'Intro'},
           'animethemeentries': [{'episodes': '1-8', 'videos': []}]},
        ]},
      ],
    });
    expect(result!.themes.map((e) => e.title), ['Intro', 'Outro']);
    expect(result.themes.first.best, isNull);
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
