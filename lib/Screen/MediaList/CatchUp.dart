import '../../Core/Services/Model/Media.dart';

/// Only count published units. An airing show's announced episode total
/// is not evidence that those episodes can already be watched.
int? availableThrough(Media media) {
  if (media.status == 'NOT_YET_RELEASED') return null;
  if (media.status == 'FINISHED') {
    final total = media.totalUnits;
    return total != null && total > 0 ? total : null;
  }
  final next = media.anime?.nextAiringEpisode;
  if (next == null || next < 1) return null;
  return next - 1;
}

int catchUpGap(Media media) {
  if (media.userStatus != 'CURRENT' && media.userStatus != 'REPEATING') return 0;
  final progress = media.userProgress;
  final last = availableThrough(media);
  if (progress == null || progress < 0 || last == null || progress >= last) return 0;
  return last - progress;
}

List<Media> catchUpItems(Iterable<Media> items) {
  final seen = <String>{};
  return [
    for (final m in items)
      if (catchUpGap(m) > 0 && seen.add(m.id)) m,
  ];
}
