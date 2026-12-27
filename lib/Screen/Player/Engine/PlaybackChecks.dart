// A player EOF can mean either the end of a file or an interrupted HLS
// connection. The longest observed duration survives a reset at EOF.
enum EndReason { finished, interrupted, shortSource }

EndReason classifyEnd(Duration position, Duration duration, {int? minutes}) {
  if (duration > Duration.zero && duration - position > const Duration(seconds: 6)) {
    return EndReason.interrupted;
  }
  // Runtime metadata is rounded and can include credits omitted by some
  // releases. Use it only as a warning for regular TV-length episodes.
  if (minutes != null && minutes >= 15 && minutes <= 35 &&
      position >= const Duration(minutes: 5) &&
      minutes * 60 - position.inSeconds >= 120) {
    return EndReason.shortSource;
  }
  if (duration <= Duration.zero && position < const Duration(seconds: 3)) {
    return EndReason.interrupted;
  }
  return EndReason.finished;
}

bool safeAutoSkip(double start, double end, int seconds, {required bool ending}) {
  if (!start.isFinite || !end.isFinite || start < 0 || end <= start || seconds <= 0) {
    return false;
  }
  if (end > seconds + 1) return false;
  return !ending || (end < seconds - 5 || seconds - start <= 105);
}

bool audioReady(Map<String, String> probe) =>
    !const {'', 'no', 'false', '0'}.contains(probe['aid'] ?? '') &&
    (probe['current-ao'] ?? '').isNotEmpty && (probe['audio-params/format'] ?? '').isNotEmpty;

String? audioUrl(String base, String? value) {
  if (value == null || value.trim().isEmpty) return null;
  final uri = Uri.tryParse(value.trim());
  if (uri == null) return null;
  if (uri.hasScheme) return value.trim();
  final parent = Uri.tryParse(base);
  if (parent == null || !{'https', 'http'}.contains(parent.scheme)) return value.trim();
  return parent.resolveUri(uri).toString();
}
