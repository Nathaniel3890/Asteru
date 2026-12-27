import 'ThemeLinks.dart';
import 'ThemeSongCard.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../Core/Services/Api/AnimeThemes.dart';
import '../../../Core/Services/Model/Media.dart';
import '../../../Core/State/State.dart';
import '../../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../../Utils/Extensions/ContextExtensions.dart';
import '../../../Utils/Extensions/Responsive.dart';
import '../../../Widgets/Components/SectionCard.dart';
import 'ThemesState.dart';
import '../../../Api/Services/MyAnimeList/Screens/ThemeSongs.dart';

class ThemesSection extends StatefulWidget {
  final ThemesState state;
  final Media media;

  const ThemesSection({super.key, required this.state, required this.media});

  @override
  State<ThemesSection> createState() => _ThemesSectionState();
}

class _ThemesSectionState extends State<ThemesSection> {
  ThemesState get state => widget.state;

  @override
  Widget build(BuildContext context) => Watch(() => _build(context));

  ThemeSongCard _card(AnimeTheme theme) {
    final videos = theme.videos;
    final track = ThemeTrack(
      anime: widget.media.mainName,
      title: theme.title,
      artist: theme.artists.join(', '),
      opening: theme.isOpening,
      number: state.label(theme),
      appleResourceId: theme.appleResourceId,
      episodes: theme.episodes.isEmpty ? '' : getString.themesEpisodes(theme.episodes),
    );
    return ThemeSongCard(
      track: track,
      play: videos.isEmpty ? null : () => unawaited(state.play(theme, video: videos.first)),
      audio: theme.audioTrack == null ? null : () => unawaited(state.play(theme, audio: true)),
      versions: [
        for (final (i, video) in videos.indexed)
          ('Version ${i + 1}  ${video.label}'.trim(),
              () => unawaited(state.play(theme, video: video))),
      ],
    );
  }

  List<ThemeSongCard> _songs(bool opening) {
    final clips = state.result.value?.themes.where((e) => e.isOpening == opening);
    if (clips != null && clips.isNotEmpty) return clips.map(_card).toList();
    final anime = widget.media.anime;
    final local = opening ? anime?.op : anime?.ed;
    final raw = (local != null && local.isNotEmpty) ? local :
        (opening ? state.fallbackOp.value : state.fallbackEd.value);
    return [
      for (final track in textThemeTracks(widget.media.mainName, raw, opening))
        ThemeSongCard(track: track),
    ];
  }

  Future<void> _choose(List<ThemeSongCard> cards) async {
    final picked = cards.length == 1 ? cards.single : await showModalBottomSheet<ThemeSongCard>(
      context: context, useSafeArea: true, showDragHandle: true,
      backgroundColor: context.colorScheme.surface.withAlpha(255),
      builder: (sheet) => SafeArea(child: ListView.builder(
        shrinkWrap: true, itemCount: cards.length,
        itemBuilder: (_, i) {
          final song = cards[i].track;
          return ListTile(
            leading: Text(song.label, style: Theme.of(sheet).textTheme.labelLarge),
            title: Text(song.title.isEmpty ? song.kind : song.title),
            subtitle: song.artist.isEmpty ? null : Text(song.artist),
            trailing: const Icon(Icons.music_note_rounded),
            onTap: () => Navigator.pop(sheet, cards[i]),
          );
        },
      )),
    );
    if (mounted && picked != null) picked.open(context);
  }

  Widget _build(BuildContext context) {
    final op = _songs(true);
    final ed = _songs(false);
    final songs = [...op, ...ed];
    final hasPage = state.result.value?.slug.isNotEmpty == true;
    final more = op.length > 2 || ed.length > 2;
    final english = Localizations.localeOf(context).languageCode == 'en';
    final expanded = state.expanded.value;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: Dimens.pagePad),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionHeader(
          title: english ? 'Themes' : getString.themesTitle,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (songs.isNotEmpty)
              IconButton(tooltip: 'Choose a theme', onPressed: () => _choose(songs),
                  icon: const Icon(Icons.music_note_rounded)),
            if (hasPage)
              IconButton(tooltip: getString.themesOpenSite, onPressed: state.openSite,
                  icon: const Icon(Icons.open_in_new_rounded)),
          ]),
        ),
        if (songs.isEmpty)
          if (state.loading.value)
            const LinearProgressIndicator()
          else
            Row(children: [
              Expanded(child: Text(state.failed.value
                  ? 'Couldn’t load opening and ending songs.'
                  : 'No theme songs listed for this title.')),
              IconButton(onPressed: state.retry, tooltip: 'Retry theme songs',
                  icon: const Icon(Icons.refresh_rounded)),
            ]),
        for (final (label, group) in [
          (english ? 'Opening' : getString.openings, op),
          (english ? 'Ending' : getString.endings, ed),
        ])
          if (group.isNotEmpty) ...[
            Padding(padding: const EdgeInsets.only(top: 12, bottom: 9),
              child: Text(label, style: context.textTheme.titleSmall?.copyWith(
                  color: context.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w700))),
            ...(expanded ? group : group.take(2)),
          ],
        if (hasPage || more)
          Row(children: [
            Expanded(child: Text(hasPage ? getString.themesCredit : '',
                style: context.textTheme.labelSmall?.copyWith(color: context.colorScheme.onSurfaceVariant))),
            if (more) TextButton(
              onPressed: () => state.expanded.value = !expanded,
              child: Text(expanded ? getString.showLess : getString.showAll),
            ),
          ]),
      ]),
    );
  }
}
