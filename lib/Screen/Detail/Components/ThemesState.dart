import '../../../Api/Services/MyAnimeList/Auth.dart' show malAuth;
import '../../../Api/Services/Anilist/Data/Media.dart' show AnilistMedia;
import '../../../Core/Services/Api/IdMapper.dart';
import 'dart:async';

import 'package:dartotsu_extension_bridge/Models/Video.dart' as v;

import '../../../Core/Services/Api/AnimeThemes.dart';
import '../../../Core/Services/MediaService.dart';
import '../../../Core/Services/Model/Media.dart';
import '../../../Core/State/State.dart';
import '../../../Logger.dart';
import '../../../Utils/Function.dart';
import '../../../Core/Preferences/PrefManager.dart';
import '../../Player/Engine/PlayRequest.dart';
import '../../Player/PlayerLauncher.dart';
import '../Comments/Data/CommentsTarget.dart';

// The detail page owns this lookup so the theme cards never have to be
// scrolled into view to start fetching. No playback media is prefetched.
class ThemesState {
  final MediaService service;
  final Media media;
  void Function()? stopAudio;

  ThemesState(this.service, this.media);

  final result = Live<AnimeThemesResult?>(null);
  final loading = true.live;
  final expanded = false.live;

  final fallbackOp = <String>[].live;
  final fallbackEd = <String>[].live;
  final failed = false.live;

  Future<void> retry() async {
    if (!loading.value) await load(force: true);
  }

  Future<void> load({bool force = false}) async {
    loading.value = true;
    failed.value = false;
    try {
      final known = CommentsTarget.cached(service, media);
      result.value = AnimeThemes.cached(known, _malId);
      await Future.wait([_clips(known, force), _titles(force)]);
    } catch (e) {
      failed.value = true;
      logger('Theme lookup failed: $e', tag: 'THEMES');
    } finally {
      loading.value = false;
    }
  }

  int? get _malId => media.malId ??
      (media is AnilistMedia ? (media as AnilistMedia).idMal : null) ??
      (service.id == 'mal' ? int.tryParse(media.id.split('/').last) : null);

  Future<void> _clips(int? known, bool force) async {
    try {
      final mal = _malId;
      final id = known ?? (mal != null ? null : await CommentsTarget.resolve(service, media)
          .timeout(const Duration(seconds: 8)));
      if (id == null && mal == null) return;
      final clips = await AnimeThemes.load(id, mal, force: force);
      if (clips != null) result.value = clips;
    } catch (e) {
      failed.value = true;
      logger('Theme clips unavailable: $e', tag: 'THEMES');
    }
  }

  static final _pending = <int, Future<SongNames>>{};

  Future<void> _titles(bool force) async {
    try {
      bool present(bool op) =>
          (result.value?.themes.any((e) => e.isOpening == op) ?? false) ||
          ((op ? media.anime?.op : media.anime?.ed)?.isNotEmpty ?? false);
      // Reuse cached bilingual credits even when both clips are already warm.
      if (_malId == null && present(true) && present(false)) return;
      final mal = _malId ??
          (await IdMapper.resolve(service, media).timeout(const Duration(seconds: 8))).mal;
      if (mal == null || mal <= 0) return;
      void show(SongNames names) {
        if (names.op.isNotEmpty) fallbackOp.value = names.op;
        if (names.ed.isNotEmpty) fallbackEd.value = names.ed;
      }
      final key = 'themeNames/${mal % 128}';
      final saved = readSongNames(
          PrefManager.getCustomVal<Object>(key, location: PrefLocation.CACHE), mal);
      if (saved != null) {
        show(saved);
        if (!force && DateTime.now().difference(saved.time) < const Duration(hours: 6)) return;
      }
      if (present(true) && present(false)) return;
      final names = await (_pending[mal] ??= _fetchNames(mal, key).whenComplete(() {
        _pending.remove(mal);
      }));
      show(names);
    } catch (e) {
      failed.value = true;
      logger('Theme song metadata unavailable: $e', tag: 'THEMES');
    }
  }

  static Future<SongNames> _fetchNames(int mal, String key) async {
    final data = await malAuth.client.get('/anime/$mal',
        query: {'fields': 'opening_themes,ending_themes'})
        .timeout(const Duration(seconds: 8));
    final names = (op: songText(data['opening_themes']),
        ed: songText(data['ending_themes']), time: DateTime.now());
    if (names.op.isNotEmpty || names.ed.isNotEmpty) {
      // Only cache the small text response. Check the ID on read because
      // the fixed set of 128 slots is shared by all titles.
      PrefManager.setCustomVal(key, {
        'id': mal, 'op': names.op, 'ed': names.ed, 'at': names.time.millisecondsSinceEpoch,
      }, location: PrefLocation.CACHE);
    }
    return names;
  }

  String label(AnimeTheme t) => t.slug.isEmpty ? t.type : t.slug;

  Future<void> play(AnimeTheme theme, {ThemeVideo? video, bool audio = false}) {
    final pick = video ?? theme.best;
    final url = audio ? theme.audioTrack : pick?.link;
    if (url == null || url.isEmpty) return Future.value();
    final name = [
      label(theme),
      theme.title,
    ].where((e) => e.isNotEmpty).join(' · ');
    return openPlayer(
      PlayRequest(
        items: [
          PlayItem(
            key: url,
            title: name,
            subtitle: media.mainName,
            fixed: [v.Video(name, url, audio ? 'Audio' : (pick?.label ?? ''))],
          ),
        ],
      ),
    );
  }

  void openSite() {
    final page = result.value?.page;
    if (page != null) unawaited(openLinkInBrowser(page));
  }
}

List<AnimeTheme> previewThemes(List<AnimeTheme> themes, bool opening, bool expanded) {
  final all = themes.where((t) => t.isOpening == opening);
  return (expanded ? all : all.take(2)).toList();
}

List<String> songText(Object? items) {
  if (items is! List) return const [];
  return items.map((e) => e is Map ? e['text'] : e).whereType<String>()
      .map((s) => s.trim()).where((s) => s.isNotEmpty).toSet().toList();
}

typedef SongNames = ({List<String> op, List<String> ed, DateTime time});

SongNames? readSongNames(Object? raw, int mal) {
  if (raw is! Map || raw['id'] != mal || raw['at'] is! int) return null;
  final at = raw['at'] as int;
  if (at <= 0 || at > DateTime.now().millisecondsSinceEpoch) return null;
  final op = songText(raw['op']);
  final ed = songText(raw['ed']);
  if (op.isEmpty && ed.isEmpty) return null;
  return (op: op, ed: ed, time: DateTime.fromMillisecondsSinceEpoch(at));
}
