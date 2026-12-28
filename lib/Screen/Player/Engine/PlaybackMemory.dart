import 'dart:math';

/// Respect configured buffers. Only an active Android low-memory warning
/// can reduce them for the current player. Past crash reports are diagnostics.
({int ahead, int back}) playbackBuffers(int requested, {required bool reduced}) {
  if (!reduced) return (ahead: requested, back: requested);
  return (ahead: min(requested, 16), back: min(requested, 4));
}
