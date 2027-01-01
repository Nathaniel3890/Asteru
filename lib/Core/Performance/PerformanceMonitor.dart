import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FrameTiming, PlatformDispatcher;

import 'package:flutter/widgets.dart';

/// Fixed labels only. A report never records titles, URLs, queries or accounts.
enum LoadStep {
  tap('Tab tap to layout'),
  swipe('Tab selection to layout'),
  saved('Saved feed'),
  feed('First feed response'),
  season('Season page'),
  detail('Title details');

  const LoadStep(this.label);
  final String label;
}

class FrameSamples {
  static const int capacity = 12000;
  final _build = <int>[];
  final _raster = <int>[];
  final _loads = <LoadStep, List<int>>{};
  final rates = <int>{};
  int slow = 0;
  int buildSlow = 0;
  int rasterSlow = 0;
  int longFrames = 0;
  int peakRss = 0;
  int peakImages = 0;
  int pressure = 0;

  int get count => _build.length;
  double get overBudget => count == 0 ? 0 : slow * 100 / count;

  void frame(int buildUs, int rasterUs, double hz) {
    if (count >= capacity || buildUs < 0 || rasterUs < 0) return;
    final rate = hz.isFinite && hz > 0 ? hz : 60.0;
    final budget = (1000000 / rate).ceil();
    _build.add(buildUs);
    _raster.add(rasterUs);
    rates.add(rate.round());
    // The UI and raster threads are pipelined. Count each slow frame once.
    if (buildUs > budget) buildSlow++;
    if (rasterUs > budget) rasterSlow++;
    if (buildUs > budget || rasterUs > budget) slow++;
    if (math.max(buildUs, rasterUs) >= 50000) longFrames++;
  }

  void memory(int rss, int images) {
    peakRss = math.max(peakRss, rss);
    peakImages = math.max(peakImages, images);
  }

  void load(LoadStep step, int micros) {
    final times = _loads.putIfAbsent(step, () => <int>[]);
    if (times.length < 256) times.add(micros);
  }

  static String _percentile(List<int> times, int percent) {
    if (times.isEmpty) return '—';
    final sorted = List<int>.of(times)..sort();
    final value = sorted[(times.length * percent / 100).ceil() - 1];
    return '${(value / 1000).toStringAsFixed(2)} ms';
  }

  static String _mb(int bytes) => bytes > 0 ? '${(bytes / 1048576).toStringAsFixed(1)} MiB' : '—';

  List<(String, String)> get rows => [
    ('Refresh rate', rates.isEmpty ? '—' : '${rates.join(' / ')} Hz'),
    ('Frame budget', rates.isEmpty ? '—' :
        '${rates.map((r) => (1000 / r).toStringAsFixed(2)).join(' / ')} ms'),
    ('Over budget', count == 0 ? 'No frames yet' :
        '$slow of $count (${overBudget.toStringAsFixed(1)}%)'),
    ('UI build · p95', _percentile(_build, 95)),
    ('Raster · p95', _percentile(_raster, 95)),
    ('Slow UI / raster', '$buildSlow / $rasterSlow'),
    ('50 ms or longer', '$longFrames'),
    ('Peak process memory', _mb(peakRss)),
    ('Peak image cache', _mb(peakImages)),
    ('Memory warnings', '$pressure'),
    for (final item in _loads.entries)
      ('${item.key.label} · median', '${_percentile(item.value, 50)} (n=${item.value.length})'),
  ];
}

/// One optional, foreground-only capture. No per-frame widget updates,
/// screenshots, file writes or telemetry. Sort only when viewing the report.
class PerformanceMonitor with WidgetsBindingObserver {
  PerformanceMonitor._();
  static final instance = PerformanceMonitor._();
  static const duration = Duration(seconds: 60);
  final running = ValueNotifier(false);
  final _elapsed = Stopwatch();
  Timer? _limit;
  Timer? _memoryTimer;
  FrameSamples? _sample;

  FrameSamples? get sample => _sample;
  int get elapsedSeconds => _elapsed.elapsed.inSeconds;
  String get summary => [
    'Asteru performance · ${elapsedSeconds}s',
    for (final pair in _sample?.rows ?? const <(String, String)>[]) '${pair.$1}  ${pair.$2}',
    'Slow frame = UI build or raster longer than the display budget.',
    'Memory is sampled. Only reported Flutter frames are included.',
  ].join('\n');

  void start() {
    if (running.value) return;
    _sample = FrameSamples();
    _elapsed..reset()..start();
    running.value = true;
    WidgetsBinding.instance
      ..addObserver(this)
      ..addTimingsCallback(_frames);
    _readMemory();
    _memoryTimer = Timer.periodic(const Duration(seconds: 5), (_) => _readMemory());
    _limit = Timer(duration, stop);
  }

  void stop() {
    if (!running.value) return;
    _elapsed.stop();
    _memoryTimer?.cancel();
    _limit?.cancel();
    WidgetsBinding.instance
      ..removeTimingsCallback(_frames)
      ..removeObserver(this);
    _readMemory();
    running.value = false;
  }

  void clear() {
    stop();
    _sample = null;
    _elapsed.reset();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) stop();
  }

  @override
  void didHaveMemoryPressure() {
    if (running.value) _sample!.pressure++;
  }

  void _readMemory() {
    int rss = 0;
    try {
      rss = ProcessInfo.currentRss;
    } catch (_) {
      // A platform without RSS reporting can still measure Flutter frames.
    }
    _sample?.memory(rss, PaintingBinding.instance.imageCache.currentSizeBytes);
  }

  void _frames(List<FrameTiming> frames) {
    if (!running.value) return;
    final hz = PlatformDispatcher.instance.implicitView?.display.refreshRate ?? 60.0;
    for (final f in frames) {
      _sample!.frame(f.buildDuration.inMicroseconds, f.rasterDuration.inMicroseconds, hz);
    }
  }

  /// In-flight operations cannot spill into a later recording.
  VoidCallback? measure(LoadStep step) {
    if (!running.value) return null;
    final owner = _sample!;
    final start = _elapsed.elapsedMicroseconds;
    var ended = false;
    return () {
      if (ended || !running.value || !identical(_sample, owner)) return;
      ended = true;
      owner.load(step, _elapsed.elapsedMicroseconds - start);
    };
  }
}
