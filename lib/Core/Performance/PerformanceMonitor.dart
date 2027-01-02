import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FrameTiming, PlatformDispatcher;

import 'package:flutter/widgets.dart';

/// Fixed labels only. A report never records titles, URLs, queries or accounts.
enum LoadStep {
  tap('Tab tap to layout'),
  firstTap('First tab layout'),
  returnTap('Repeat tab layout'),
  swipe('Tab selection to layout'),
  saved('Saved feed'),
  feed('First feed response'),
  refresh('Feed refresh with content'),
  apiQueue('AniList request queue'),
  apiLimit('AniList rate-limit wait'),
  season('Season page'),
  detail('Title details');

  const LoadStep(this.label);
  final String label;
}

// Anonymous marker only. Do not store route names, objects or arguments.
const titleRouteSettings = RouteSettings(name: '/title');
const storiesRouteSettings = RouteSettings(name: '/stories');

/// First matching activity owns the frame when animations overlap.
enum FrameActivity {
  titleBack('Closing title'),
  titleOpen('Opening title'),
  storyGroup('Changing friends'),
  storySkip('Skipping stories'),
  storyOpen('Opening Stories'),
  storyBack('Closing Stories · Back'),
  storySwipeBack('Closing Stories · swipe down'),
  storyButtonBack('Closing Stories · button'),
  storyFinished('Closing Stories · last slide'),
  storyPull('Pulling Stories down'),
  profileOpen('Opening profile'),
  profileBack('Closing profile'),
  navigation('Other page transitions'),
  titleTab('Title section change'),
  titleScroll('Title scroll'),
  swipe('Tab swipes'),
  tap('Tab changes'),
  row('Card rows'),
  scroll('Feed drag'),
  coast('Feed coast'),
  entry('Card settling'),
  afterOpen('After opening'),
  afterBack('After closing'),
  storyView('Story on screen'),
  titleView('Title on screen'),
  mainView('Main tabs on screen'),
  other('Other');

  const FrameActivity(this.label);
  final String label;
}

/// Fixed IDs only. Never put a custom shelf name or account in a report.
enum FeedPanel {
  home('Home'), anime('Anime'), manga('Manga'), seasonal('Seasonal'),
  novel('Novels'), movie('Movies'), series('Series');

  const FeedPanel(this.label);
  final String label;

  static FeedPanel? forTab(String id) {
    for (final panel in values) {
      if (panel.name == id) return panel;
    }
    return null;
  }
}

class _FrameCounts {
  int total = 0;
  int slow = 0;
  int ui = 0;
  int raster = 0;

  int longFrames = 0;
  int worstUs = 0;
  int peakBuildUs = 0;
  int peakRasterUs = 0;

  void record(int buildUs, int rasterUs, int budget) {
    total++;
    if (buildUs > budget) ui++;
    if (rasterUs > budget) raster++;
    if (buildUs > budget || rasterUs > budget) slow++;
    final longest = math.max(buildUs, rasterUs);
    if (longest >= 50000) {
      longFrames++;
      worstUs = math.max(worstUs, longest);
      peakBuildUs = math.max(peakBuildUs, buildUs);
      peakRasterUs = math.max(peakRasterUs, rasterUs);
    }
  }

  String get summary {
    final counts = '$slow/$total · UI $ui · raster $raster';
    if (longFrames == 0) return counts;
    String ms(int us) => '${(us / 1000).toStringAsFixed(1)} ms';
    return '$counts · ≥50 ms $longFrames · peak ${ms(worstUs)}'
        ' (UI ${ms(peakBuildUs)}, raster ${ms(peakRasterUs)})';
  }
}

class FrameSamples {
  static const int capacity = 12000;
  final _build = <int>[];
  final _raster = <int>[];
  final _loads = <LoadStep, List<int>>{};
  final rates = <int>{};
  final _labels = <int, (FrameActivity, FeedPanel?)>{};
  final _byPanel = <FeedPanel, _FrameCounts>{};
  final _counts = <FrameActivity, _FrameCounts>{};
  final _zoomFrames = <int>{};
  final _coastZoom = _FrameCounts();
  final _coastPlain = _FrameCounts();
  int slow = 0;
  int buildSlow = 0;
  int rasterSlow = 0;
  int longFrames = 0;
  int peakRss = 0;
  int peakImages = 0;
  int pressure = 0;

  int get count => _build.length;
  double get overBudget => count == 0 ? 0 : slow * 100 / count;

  // Timings arrive in batches. Match by engine frame number, never by the
  // gesture active when an earlier frame's timing happens to be delivered.
  void markFrame(int number, FrameActivity activity, {FeedPanel? panel}) {
    if (number < 0 || _labels.length >= capacity || count >= capacity) return;
    final previous = _labels[number];
    if (previous == null || activity.index < previous.$1.index) {
      _labels[number] = (activity, panel);
    }
  }

  void markZoom(int number) {
    if (number >= 0 && _zoomFrames.length < capacity && count < capacity) {
      _zoomFrames.add(number);
    }
  }

  void frame(int buildUs, int rasterUs, double hz, {int? frameNumber}) {
    if (count >= capacity || buildUs < 0 || rasterUs < 0) return;
    final rate = hz.isFinite && hz > 0 ? hz : 60.0;
    final budget = (1000000 / rate).ceil();
    _build.add(buildUs);
    _raster.add(rasterUs);
    rates.add(rate.round());
    // The UI and raster threads are pipelined. Count each slow frame once.
    final label = _labels.remove(frameNumber);
    final activity = label?.$1 ?? FrameActivity.other;
    final panel = label?.$2;
    final zoom = _zoomFrames.remove(frameNumber);
    if (activity == FrameActivity.coast) {
      (zoom ? _coastZoom : _coastPlain).record(buildUs, rasterUs, budget);
    }
    if (panel != null && (activity == FrameActivity.scroll || activity == FrameActivity.coast)) {
      _byPanel.putIfAbsent(panel, _FrameCounts.new).record(buildUs, rasterUs, budget);
    }
    _counts.putIfAbsent(activity, _FrameCounts.new).record(buildUs, rasterUs, budget);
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
    if (_counts.keys.any((a) => a != FrameActivity.other))
      for (final activity in FrameActivity.values)
        if (_counts[activity] case final group?)
          ('${activity.label} · slow/total', group.summary),
    for (final panel in FeedPanel.values)
      if (_byPanel[panel] case final group?)
        ('Vertical · ${panel.label}', group.summary),
    if (_coastZoom.total > 0)
      ('Of feed coast · zoom moving', _coastZoom.summary),
    if (_coastPlain.total > 0)
      ('Of feed coast · no zoom change', _coastPlain.summary),
    for (final item in _loads.entries)
      ('${item.key.label} · median', '${_percentile(item.value, 50)} (n=${item.value.length})'),
  ];
}

/// One optional, foreground-only capture. No per-frame widget updates,
/// screenshots, file writes or telemetry. Sort only when viewing the report.
class PerformanceMonitor extends NavigatorObserver with WidgetsBindingObserver {
  PerformanceMonitor._();
  static final instance = PerformanceMonitor._();
  static const duration = Duration(seconds: 60);
  final running = ValueNotifier(false);
  final _elapsed = Stopwatch();
  Timer? _limit;
  Timer? _memoryTimer;
  FrameSamples? _sample;
  FrameActivity? _queued;
  FeedPanel? _queuedPanel;

  void markCardZoom() {
    if (running.value) {
      _sample!.markZoom(PlatformDispatcher.instance.frameData.frameNumber);
    }
  }
  FrameActivity _surface = FrameActivity.other;
  FrameActivity? _after;
  int _untilUs = 0;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    final settings = topRoute.settings;
    if (identical(settings, titleRouteSettings)) {
      _surface = FrameActivity.titleView;
    } else if (identical(settings, storiesRouteSettings)) {
      _surface = FrameActivity.storyView;
    } else {
      _surface = settings.name == Navigator.defaultRouteName
          ? FrameActivity.mainView : FrameActivity.other;
    }
    _after = null;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (identical(route.settings, titleRouteSettings)) mark(FrameActivity.titleOpen);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (identical(route.settings, titleRouteSettings)) mark(FrameActivity.titleBack);
  }

  FrameSamples? get sample => _sample;
  int get elapsedSeconds => _elapsed.elapsed.inSeconds;
  String get summary => [
    'Asteru performance · ${elapsedSeconds}s',
    for (final pair in _sample?.rows ?? const <(String, String)>[]) '${pair.$1}  ${pair.$2}',
    'Slow frame = UI build or raster longer than the display budget.',
    'After opening/closing covers the next 400 ms without another tracked gesture.',
    'Memory is sampled. Only reported Flutter frames are included.',
  ].join('\n');

  void start() {
    if (running.value) return;
    _sample = FrameSamples();
    _elapsed..reset()..start();
    running.value = true;
    _followFrames(_sample!);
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
    _queued = null;
    _queuedPanel = null;
    _after = null;
    _untilUs = 0;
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
      _sample!.frame(f.buildDuration.inMicroseconds, f.rasterDuration.inMicroseconds,
          hz, frameNumber: f.frameNumber);
    }
  }

  // Cache only one activity per frame. A title transition takes priority
  // over a list that happens to be settling behind it.
  void mark(FrameActivity activity, {FeedPanel? panel}) {
    if (!running.value) return;
    final previous = _queued;
    if (previous == null || activity.index < previous.index) {
      _queued = activity;
      _queuedPanel = panel;
    }
  }

  /// Post-frame callbacks do not schedule frames. While recording, label the
  /// frames Flutter actually paints, including quiet frames with no gesture.
  void _followFrames(FrameSamples owner) {
    void capture(Duration _) {
      if (!running.value || !identical(owner, _sample)) return;
      final now = _elapsed.elapsedMicroseconds;
      final activity = _queued;
      final panel = _queuedPanel;
      _queued = null;
      _queuedPanel = null;
      if (activity == FrameActivity.titleOpen || activity == FrameActivity.titleBack) {
        _after = activity == FrameActivity.titleOpen
            ? FrameActivity.afterOpen : FrameActivity.afterBack;
        _untilUs = now + 400000;
      } else if (activity != null || now >= _untilUs) {
        _after = null;
      }
      final label = activity ?? _after ?? _surface;
      if (label != FrameActivity.other) {
        owner.markFrame(PlatformDispatcher.instance.frameData.frameNumber, label, panel: panel);
      }
      if (owner.count < FrameSamples.capacity) {
        WidgetsBinding.instance.addPostFrameCallback(capture);
      }
    }
    WidgetsBinding.instance.addPostFrameCallback(capture);
  }

  VoidCallback? measure(LoadStep step) {
    final finish = _startLoad();
    return finish == null ? null : () => finish(step);
  }

  /// A restored snapshot can reach the feed while the request is in flight.
  /// Classify at the first response, before applying it to the visible list.
  ValueChanged<bool>? measureFeed() {
    final finish = _startLoad();
    return finish == null ? null : (hasRows) =>
        finish(hasRows ? LoadStep.refresh : LoadStep.feed);
  }

  /// In-flight operations cannot spill into a later recording.
  ValueChanged<LoadStep>? _startLoad() {
    if (!running.value) return null;
    final owner = _sample!;
    final start = _elapsed.elapsedMicroseconds;
    var ended = false;
    return (step) {
      if (ended || !running.value || !identical(_sample, owner)) return;
      ended = true;
      owner.load(step, _elapsed.elapsedMicroseconds - start);
    };
  }
}
