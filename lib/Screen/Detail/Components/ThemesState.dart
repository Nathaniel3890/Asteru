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
import '../../../Widgets/Components/ScreenState.dart';
import '../../Player/Engine/PlayRequest.dart';
import '../../Player/PlayerLauncher.dart';
import '../Comments/Data/CommentsTarget.dart';

class ThemesState extends ScreenState {
  final MediaService service;
  final Media media;

  ThemesState(this.service, this.media);

  final result = Live<AnimeThemesResult?>(null);
  final loading = true.live;
  final expanded = false.live;

  @override
  void onInit() => unawaited(_load());

  final fallbackOp = <String>[].live;
  final fallbackEd = <String>[].live;
  final failed = false.live;

  Future<void> retry() async {
    if (!loading.value) await _load();
  }

  Future<void> _load() async {
    loading.value = true;
    failed.value = false;
    try {
      final id = await CommentsTarget.resolve(service, media)
          .timeout(const Duration(seconds: 6));
      if (id != null) {
        result.value = await AnimeThemes.forAnilist(id)
            .timeout(const Duration(seconds: 7));
      }
    } catch (e) {
      failed.value = true;
      logger('Theme clips unavailable: $e', tag: 'THEMES');
    }
    try {
      if (!mounted) return;
      final needOp = group(true).isEmpty && (media.anime?.op?.isEmpty ?? true);
      final needEd = group(false).isEmpty && (media.anime?.ed?.isEmpty ?? true);
      if (!needOp && !needEd) return;
      final direct = media is AnilistMedia ? (media as AnilistMedia).idMal : null;
      final mal = media.malId ?? direct ??
          (service.id == 'mal' ? int.tryParse(media.id.split('/').last) : null) ??
          (await IdMapper.resolve(service, media).timeout(const Duration(seconds: 6))).mal;
      if (mal == null || mal <= 0 || !mounted) return;
      final data = await malAuth.client.get('/anime/$mal',
          query: {'fields': 'opening_themes,ending_themes'})
          .timeout(const Duration(seconds: 8));
      if (!mounted) return;
      fallbackOp.value = songText(data['opening_themes']);
      fallbackEd.value = songText(data['ending_themes']);
    } catch (e) {
      failed.value = true;
      logger('Theme song metadata unavailable: $e', tag: 'THEMES');
    } finally {
      if (mounted) loading.value = false;
    }
  }

  List<AnimeTheme> group(bool opening) => previewThemes(
      result.value?.themes ?? const <AnimeTheme>[], opening, expanded.value);

  bool get hasMore {
    final themes = result.value?.themes ?? const <AnimeTheme>[];
    return themes.where((t) => t.isOpening).length > 2 ||
        themes.where((t) => !t.isOpening).length > 2;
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
