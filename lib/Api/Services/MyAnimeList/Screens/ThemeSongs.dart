import '../../../../Screen/Detail/Components/ThemeLinks.dart';
import 'package:flutter/material.dart';

import '../../../../Core/State/State.dart';
import '../../../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../../../Screen/Detail/Components/ThemeSongCard.dart';
import '../../../../Utils/Extensions/Responsive.dart';
import '../../../../Widgets/Components/SectionCard.dart';

final _songPattern = RegExp(
  r'^(?:#?(\d+):\s*)?"(.+?)"(?:\s+by\s+(.+?))?(?:\s*\((eps?\s[^)]*)\))?\s*$',
);

List<ThemeTrack> textThemeTracks(String anime, List<String> songs, bool opening) {
  return [
    for (final (i, text) in songs.indexed)
      _textTrack(anime, text.trim(), opening, i + 1),
  ];
}

ThemeTrack _textTrack(String anime, String text, bool opening, int index) {
  final match = _songPattern.firstMatch(text);
  return ThemeTrack(
    anime: anime, opening: opening, number: match?[1] ?? '$index',
    title: match?[2] ?? text, artist: match?[3] ?? '', episodes: match?[4] ?? '',
  );
}

class ThemeSongs extends StatelessWidget {
  final String title;
  final List<String> songs;
  final String anime;
  final bool opening;
  final _expanded = false.live;

  ThemeSongs({super.key, required this.title, required this.songs, required this.anime, required this.opening});

  static const _limit = 4;

  @override
  Widget build(BuildContext context) => Watch(() => _build(context));

  Widget _build(BuildContext context) {
    final all = textThemeTracks(anime, songs, opening);
    final visible = _expanded.value ? all : all.take(_limit);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: Dimens.pagePad),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionHeader(title: title),
        const SizedBox(height: 8),
        for (final track in visible) ThemeSongCard(track: track),
        if (all.length > _limit)
          TextButton(onPressed: () => _expanded.value = !_expanded.value,
              child: Text(_expanded.value ? getString.showLess : getString.showAll)),
      ]),
    );
  }
}
