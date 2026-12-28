import 'dart:math';

/// Includes the short exit summaries stored by 0.3.8, before phase tracking.
bool recentPlaybackExit(String summary, DateTime now) {
  if (summary.contains('helper process') || summary.contains('player closed')) {
    return false;
  }
  if (!summary.contains(' · LOW_MEMORY ') &&
      !summary.contains(' · CRASH_NATIVE ')) return false;
  final when = DateTime.tryParse(summary.split(' · ').first);
  if (when == null) return false;
  final age = now.difference(when);
  return !age.isNegative && age < const Duration(hours: 24);
}

/// Demuxer budgets in MiB. These are separate from decoded frames and textures.
({int ahead, int back}) playbackBuffers(
  int requested, {
  required bool reduced,
  bool custom = false,
}) {
  if (custom && !reduced) return (ahead: requested, back: requested);
  return (
    ahead: min(requested, reduced ? 16 : 32),
    back: min(requested, reduced ? 4 : 8),
  );
}
