import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:flutter/widgets.dart';

import '../../Api/Services/Extension/Services.dart';
import '../../Core/Downloads/DownloadEngine.dart';
import '../../Core/Services/MediaService.dart';
import '../../Core/State/State.dart';
import '../../Core/Services/Model/Media.dart';
import '../Detail/Watch/Data/Media/MediaRecord.dart';
import '../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../Utils/Functions/SnackBar.dart';
import '../Detail/Watch/Data/EpisodeUnits.dart';
import '../Detail/Watch/Data/Media/ResumeStore.dart';
import '../Detail/Watch/Data/UnitLoader.dart';
import '../Player/Engine/PlayRequest.dart';
import '../Player/PlayerLauncher.dart';
import '../Reader/Engine/ReaderRequest.dart';
import '../Reader/ReaderLauncher.dart';
import 'FeedNavigation.dart';

/// Reuse the existing title/source match. Never guess between seasons, or
/// make requests for the entire carousel while Home is being built.
Future<void> openHomeEpisode(BuildContext context, MediaService service,
    Media media, {ResumeEntry? saved}) async {
  final record = MediaRecords.of(service, media);
  final sourceId = saved?.sourceId ?? media.sourceData?.id ??
      record.watch.sourceId ?? (record.matches.length == 1 ? record.matches.keys.first : null);
  bool active() => context.mounted && (ModalRoute.of(context)?.isCurrent ?? true);
  void fallback() {
    if (active()) openDetail(context, service, media);
  }
  if (sourceId == null) {
    fallback();
    return;
  }
  var source = installedSourceById(sourceId);
  if (source == null) {
    await ensureSourcesReady(ItemType.anime);
    source = installedSourceById(sourceId);
  }
  if (!active()) return;
  if (source == null) {
    fallback();
    return;
  }
  if (service.id == extensionServiceId) media.sourceData = source;
  final units = await loadUnits(service: service, media: media, source: source,
      season: record.watch.season).timeout(const Duration(seconds: 12), onTimeout: () => null);
  if (!active()) return;
  if (units == null || units.isEmpty) {
    fallback();
    return;
  }
  final number = (media.userProgress ?? 0) + 1;
  final candidates = [
    for (final (i, u) in units.indexed)
      if (saved != null ? u.slot == saved.unitKey : u.value == number) i,
  ];
  if (candidates.length != 1) {
    fallback();
    return;
  }
  await openPlayer(PlayRequest(
    service: service, media: media, source: source,
    index: candidates.single, resume: true, resumeSeconds: saved?.startSeconds,
    items: [
      for (final u in units)
        PlayItem(key: u.slot, title: playTitleOf(u), number: u.value, episode: u.raw, unit: u),
    ],
  ), context: context);
  ResumeStore.endSession(service, media);
}

Future<void> openResume(
  BuildContext context,
  MediaService service,
  ResumeEntry entry,
) async {
  final media = entry.buildMedia();
  final raw = entry.episode;
  final sourceId = entry.sourceId;
  if (entry.isWatch && (raw == null || sourceId == null) &&
      !find<DownloadEngine>().hasLocalUnit(service.id, media.id, entry.unitKey)) {
    await openHomeEpisode(context, service, media, saved: entry);
    return;
  }
  if (!entry.isWatch && (raw == null || sourceId == null)) {
    openDetail(context, service, media);
    return;
  }
  final type = entry.isWatch
      ? ItemType.anime
      : media.format?.toLowerCase() == 'novel'
      ? ItemType.novel
      : ItemType.manga;
  final saved = find<DownloadEngine>().hasLocalUnit(
    service.id,
    media.id,
    entry.unitKey,
  );
  var source = sourceId == null ? null : installedSourceById(sourceId);
  if (source == null && !saved && sourceId != null) {
    await ensureSourcesReady(type);
    source = installedSourceById(sourceId);
  }
  if (!context.mounted) return;
  if (source == null && !saved) {
    snackString(getString.resumeSourceMissing);
    openDetail(context, service, media);
    return;
  }
  if (source != null && service.id == extensionServiceId) {
    media.sourceData = source;
  }
  final episode = raw == null ? null : DEpisode.fromJson(Map<String, dynamic>.from(raw));
  final src = source;
  openDetail(context, service, media, instant: true);
  if (entry.isWatch) {
    await openPlayer(
      PlayRequest(
        service: service,
        media: media,
        source: src,
        items: [
          PlayItem(
            key: entry.unitKey,
            title: entry.title,
            number: entry.number,
            episode: episode,
          ),
        ],
        resume: true,
        resumeSeconds: entry.startSeconds,
        loadItems: src == null || episode == null
            ? null
            : () async {
                final units = await loadUnits(
                  service: service,
                  media: media,
                  source: src,
                  season: seasonOf(episode!),
                );
                if (units == null) return null;
                return [
                  for (final u in units)
                    PlayItem(
                      key: u.slot,
                      title: playTitleOf(u),
                      number: u.value,
                      episode: u.raw,
                      unit: u,
                    ),
                ];
              },
      ),
      context: context,
    );
  } else {
    await openReader(
      ReaderRequest(
        service: service,
        media: media,
        source: src,
        units: [
          WatchUnit(
            raw: episode!,
            number: entry.unitKey,
            key: entry.unitKey,
            value: entry.number,
            title: entry.title,
          ),
        ],
        index: 0,
        loadUnits: src == null
            ? null
            : () => loadUnits(service: service, media: media, source: src),
      ),
      context: context,
    );
  }
  ResumeStore.endSession(service, media);
}
