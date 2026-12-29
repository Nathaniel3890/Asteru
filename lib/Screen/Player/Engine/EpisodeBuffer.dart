import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';

const _gib = 1 << 30;

/// A soft disk budget, separate from mpv's packet metadata limit. The
/// temporary file is append-only, even when a user repeatedly seeks.
bool allowEpisodeBuffer({
  required String mode,
  required bool metered,
  required int free,
  required int written,
  required bool active,
}) =>
    (mode == 'any' || (mode == 'unmetered' && !metered)) &&
    free >= (active ? 2 : 4) * _gib && written < 2 * _gib;

typedef EpisodeBudget = ({String directory, int free, bool metered});

Future<EpisodeBudget?> androidEpisodeBudget() async {
  const channel = MethodChannel('asteru/episode-cache');
  final data = await channel.invokeMapMethod<String, dynamic>('budget')
      .timeout(const Duration(seconds: 2));
  if (data == null || data['directory'] is! String ||
      data['free'] is! int || data['metered'] is! bool) return null;
  final dir = data['directory'] as String;
  if (!dir.startsWith('/') || dir == '/') return null;
  return (directory: dir, free: data['free'] as int, metered: data['metered'] as bool);
}

/// One controller per engine. Use the same demuxer and stream as playback.
/// No second download, network credentials, or segment queue in Dart.
class EpisodeBuffer {
  final Future<EpisodeBudget?> Function() budget;
  final Future<String> Function(String) read;
  final Future<void> Function(String, String) write;
  final String Function() mode;
  final bool Function() ready;
  final int Function() memoryMb;
  final Map<String, String> _original = {};
  int _generation = 0;
  int? _initialFree;
  int? _drops;
  int _lastFileBytes = 0;
  int _slowSamples = 0;
  Timer? _timer;
  Future<void>? _pending;

  EpisodeBuffer({
    required this.read, required this.write, required this.mode,
    required this.ready, required this.memoryMb,
    this.budget = androidEpisodeBudget,
  });

  bool get active => _original.isNotEmpty;

  void start() {
    final generation = ++_generation;
    _timer?.cancel();
    void schedule() {
      _timer = Timer(const Duration(seconds: 3), () async {
        if (_generation != generation) return;
        final task = _pending = check();
        await task;
        if (_generation == generation) schedule();
      });
    }
    schedule();
  }

  Future<void> stop() async {
    ++_generation;
    _timer?.cancel();
    _timer = null;
    await _pending;
    _pending = null;
    await _restore();
  }

  Future<int?> _number(String key) async {
    try {
      return int.tryParse(await read(key));
    } catch (_) {
      return null;
    }
  }

  Future<void> _restore() async {
    // Disabling on-disk writes leaves already buffered packets usable.
    // mpv releases the unlinked file on close or when the stream changes.
    for (final e in _original.entries.toList().reversed) {
      try {
        await write(e.key, e.value);
      } catch (_) {
        // One unavailable property should not prevent the other resets.
      }
    }
    _original.clear();
    _initialFree = null;
    _drops = null;
    _slowSamples = 0;
  }

  Future<void> check() async {
    final id = _generation;
    try {
      if (mode() == 'off') {
        if (active) await _restore();
        ++_generation;
        return;
      }
      if (!active && !ready()) return;
      final info = await budget();
      if (id != _generation) return;
      final written = active
          ? await _number('demuxer-cache-state/file-cache-bytes') : 0;
      if (id != _generation) return;
      if (info == null) {
        ++_generation;
        await _restore();
        return;
      }
      _lastFileBytes = max(_lastFileBytes, written ?? 0);
      final used = max(_lastFileBytes, (_initialFree ?? info.free) - info.free);
      if (!allowEpisodeBuffer(
        mode: mode(), metered: info.metered, free: info.free,
        written: used,
        active: active,
      )) {
        if (active) {
          await _restore();
          if (used >= 2 * _gib || info.free < 2 * _gib) {
            ++_generation;
          }
        }
        return;
      }
      final count = await _number('frame-drop-count');
      if (id != _generation) return;
      _slowSamples = ready() && count != null && _drops != null &&
          count - _drops! >= 6 ? _slowSamples + 1 : 0;
      _drops = count;
      if (_slowSamples >= 2) {
        ++_generation;
        await _restore();
        return;
      }
      if (active || !ready()) return;
      _initialFree = info.free;
      // mpv limits packet metadata, not file bytes, in disk mode. Leave
      // the RAM ceiling at or below the user's existing buffer setting.
      // These two properties have no effect outside disk mode. An unset
      // directory can be unreadable on older native players.
      await write('demuxer-cache-dir', info.directory);
      if (id != _generation) return;
      await write('demuxer-cache-unlink-files', 'immediate');
      final options = {
        'cache-on-disk': 'yes',
        'demuxer-max-bytes': '${min(memoryMb(), 64) << 20}',
        'demuxer-max-back-bytes': '${min(memoryMb(), 8) << 20}',
        'cache': 'yes',
        'cache-secs': '7200',
      };
      for (final e in options.entries) {
        if (id != _generation) return;
        final old = await read(e.key);
        if (id != _generation) return;
        _original[e.key] = old;
        await write(e.key, e.value);
      }
    } catch (_) {
      // Unsupported mpv builds and missing platform channels should keep
      // ordinary playback working and not retry on every sample.
      if (id == _generation) ++_generation;
      await _restore();
    }
  }
}
