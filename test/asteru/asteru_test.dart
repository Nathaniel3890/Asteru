import 'package:dartotsu/Screen/Player/Engine/AdaptiveShader.dart';
import 'package:dartotsu/Core/Services/Api/AnimeThemes.dart';
import 'package:dartotsu/Screen/Detail/Components/ThemesState.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
