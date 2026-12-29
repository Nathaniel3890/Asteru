import 'package:dartotsu_extension_bridge/player.dart' as mp;
import '../../../Core/Preferences/Pref.dart';
import 'ThemeLinks.dart';
import 'AppleCatalog.dart' show catalogNames;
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

const _audioOnly = Pref<bool>('themeAudioOnly', false, PrefLocation.COMMON);

String _matchName(String s) => s.toLowerCase().replaceFirst(RegExp(r'\s*[（(].*?[）)]$'), '')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

/// Keep the tracker order and missing songs. A matching title beats a
/// sequence number because the two catalogues can disagree about OP1.
List<(ThemeTrack, AnimeTheme?)> combineSongs(
    String anime, List<ThemeTrack> names, List<AnimeTheme> clips,
    String Function(String) episodes, {String animeSlug = ''}) {
  final unmatched = [...clips];
  final matches = <ThemeTrack, AnimeTheme>{};
  for (final song in names) {
    final titles = catalogNames(song.title).map(_matchName).where((s) => s.isNotEmpty).toSet();
    if (titles.isEmpty) continue;
    final i = unmatched.indexWhere((t) =>
        titles.contains(_matchName(t.title)) || titles.contains(_matchName(t.nativeTitle)));
    if (i >= 0) matches[song] = unmatched.removeAt(i);
  }
  final result = <(ThemeTrack, AnimeTheme?)>[];
  ThemeTrack describe(AnimeTheme clip, ThemeTrack? saved) => ThemeTrack(
    anime: anime, opening: clip.isOpening, number: saved?.number ?? clip.slug,
    title: clip.title.isEmpty ? saved?.title ?? '' : clip.title,
    artist: clip.artists.isEmpty ? saved?.artist ?? '' : clip.artists.join(', '),
    episodes: clip.episodes.isEmpty ? saved?.episodes ?? '' : episodes(clip.episodes),
    alternateTitles: [
      clip.nativeTitle,
      if (saved != null && (matches.containsKey(saved) || clip.title.isEmpty ||
          _matchName(clip.artists.join(', ')) == _matchName(saved.artist) &&
              saved.artist.isNotEmpty)) saved.title,
    ],
    alternateArtists: [
      clip.nativeArtist,
      if (saved != null && matches.containsKey(saved)) saved.artist,
    ],
    appleResourceId: clip.appleResourceId,
    resourceLookup: animeSlug.isEmpty ? null : () => AnimeThemes.appleId(animeSlug, clip),
  );
  for (final song in names) {
    final clip = matches[song];
    if (clip != null) {
      result.add((describe(clip, song), clip));
      continue;
    }
    final i = unmatched.indexWhere((t) =>
        (RegExp(r'\d+').firstMatch(t.slug)?.group(0) ?? '1') == song.index);
    if (i < 0) {
      result.add((song, null));
    } else {
      final match = unmatched.removeAt(i);
      result.add((describe(match, song), match));
    }
  }
  for (final clip in unmatched) {
    result.add((describe(clip, null), clip));
  }
  result.sort((a, b) => (int.tryParse(a.$1.index) ?? 0).compareTo(int.tryParse(b.$1.index) ?? 0));
  return result;
}

class ThemesSection extends StatefulWidget {
  final ThemesState state;
  final Media media;

  const ThemesSection({super.key, required this.state, required this.media});

  @override
  State<ThemesSection> createState() => _ThemesSectionState();
}

class _ThemesSectionState extends State<ThemesSection> with WidgetsBindingObserver {
  ThemesState get state => widget.state;

  @override
  Widget build(BuildContext context) => Watch(() => _build(context));

  mp.Player? _player;
  final _subs = <StreamSubscription<dynamic>>[];
  ThemeTrack? _now;
  bool _playing = false;
  bool _busy = false;
  VoidCallback? _switchVideo;
  String? _audioFailure;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    state.stopAudio = _stop;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState appState) {
    if (appState == AppLifecycleState.paused) _stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.of(context) && _now != null) _stop();
  }

  void _release() {
    _run++;
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    final player = _player;
    _player = null;
    if (player != null) unawaited(player.dispose().catchError((Object _) {}));
    _now = null;
    _switchVideo = null;
    _playing = false;
    _busy = false;
    _audioFailure = null;
  }

  void _stop() {
    if (mounted && _now != null) setState(_release);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (state.stopAudio == _stop) state.stopAudio = null;
    _release();
    super.dispose();
  }

  Future<void> _listen(ThemeTrack song, String url, VoidCallback video) async {
    if (!mounted) return;
    _release();
    final run = _run;
    setState(() {
      _busy = true;
      _now = song;
      _switchVideo = video;
    });
    bool active() => mounted && _run == run;
    void failed() {
      if (!active()) return;
      setState(() {
        _release();
        _now = song;
        _switchVideo = video;
        _audioFailure = 'Audio unavailable. Try video.';
      });
    }
    try {
      final player = _player = mp.Player();
      _subs.addAll([
        player.stream.playing.listen((v) {
          if (active()) setState(() => _playing = v);
        }),
        player.stream.completed.listen((done) {
          if (done && active()) _stop();
        }),
        player.stream.error.listen((_) => failed()),
      ]);
      await player.open(mp.Media(url)).timeout(const Duration(seconds: 10));
      if (active()) setState(() => _busy = false);
    } catch (_) {
      failed();
    }
  }

  Widget _bar(ThemeTrack song) => Card(
    child: Row(children: [
      const SizedBox(width: 14),
      Expanded(child: Text(_audioFailure ?? '${song.label} · ${song.title}',
          maxLines: 2, overflow: TextOverflow.ellipsis)),
      if (_busy) const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
      else if (_audioFailure == null)
        IconButton(tooltip: _playing ? 'Pause' : 'Resume',
            onPressed: () => _player?.playOrPause(),
            icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded)),
      IconButton(tooltip: 'Watch video', icon: const Icon(Icons.ondemand_video_rounded),
          onPressed: _switchVideo),
      IconButton(tooltip: 'Stop', icon: const Icon(Icons.close_rounded), onPressed: _stop),
    ]),
  );

  ThemeSongCard _card(ThemeTrack track, AnimeTheme? theme) {
    if (theme == null || theme.best == null) return ThemeSongCard(track: track);
    final videos = theme.videos;
    void watch(ThemeVideo clip) {
      if (!mounted) return;
      _stop();
      unawaited(state.play(theme, video: clip));
    }
    final audioVersion = videos.where((v) => v.audio?.isNotEmpty == true).firstOrNull;
    void listen(ThemeVideo clip) =>
        unawaited(_listen(track, clip.audio!, () => watch(clip)));
    final audioMode = _audioOnly.rx.value && audioVersion != null;
    return ThemeSongCard(
      track: track, audioMode: audioMode,
      play: () => audioVersion != null && _audioOnly.value ? listen(audioVersion) : watch(videos.first),
      audio: audioVersion == null ? null : () => listen(audioVersion),
      versions: [
        for (final (i, video) in videos.indexed) ...[
          (video.label.isEmpty ? 'Video ${i + 1}' : video.label, () => watch(video)),
          if (video.audio?.isNotEmpty == true && videos.length > 1)
            ('Audio · ${video.label}', () => listen(video)),
        ],
      ],
    );
  }

  List<ThemeSongCard> _songs(bool opening) {
    final clips = state.result.value?.themes.where((e) => e.isOpening == opening).toList();
    final anime = widget.media.anime;
    final local = opening ? anime?.op : anime?.ed;
    final raw = (local != null && local.isNotEmpty) ? local :
        (opening ? state.fallbackOp.value : state.fallbackEd.value);
    final names = textThemeTracks(widget.media.mainName, raw, opening);
    final merged = combineSongs(widget.media.mainName, names, clips ?? const [],
        (range) => getString.themesEpisodes(range), animeSlug: state.result.value?.slug ?? '');
    return [for (final (song, clip) in merged) _card(song, clip)];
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
    final audioMode = _audioOnly.rx.value;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: Dimens.pagePad),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionHeader(
          title: english ? 'Themes' : getString.themesTitle,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (songs.isNotEmpty)
              IconButton(tooltip: 'Choose a theme', onPressed: () => _choose(songs),
                  icon: const Icon(Icons.queue_music_rounded)),
            IconButton(
              tooltip: audioMode ? 'Play videos by default' : 'Play audio only by default',
              isSelected: audioMode,
              onPressed: () => _audioOnly.rx.value = !audioMode,
              icon: const Icon(Icons.headphones_outlined),
              selectedIcon: Icon(Icons.headphones_rounded, color: context.colorScheme.primary),
            ),
            if (hasPage)
              IconButton(tooltip: getString.themesOpenSite, onPressed: state.openSite,
                  icon: const Icon(Icons.open_in_new_rounded)),
          ]),
        ),
        if (_now != null) _bar(_now!),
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
