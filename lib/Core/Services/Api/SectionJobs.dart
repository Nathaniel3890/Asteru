import 'dart:async';

import '../LayoutPref.dart';
import '../Model/Media.dart';
import '../Screens/ScreenWidget.dart';
import '../../../Logger.dart';

const kHiddenMediaTitle = 'Hidden Media';

typedef SectionMap = Map<String, List<Media>>;

typedef SectionJob = Future<SectionMap> Function();

SectionMap titledSection(String title, List<Media> items) =>
    items.isEmpty ? <String, List<Media>>{} : {title: items};

List<SectionJob> layoutJobs(
  Map<String, SectionJob> jobs,
  Map<String, bool> layout,
) => [
  for (final e in applyLayout(jobs.entries.toList(), (e) => e.key, layout))
    e.value,
];

/// Carry pull-to-refresh intent and cancellation with this load, including
/// work queued behind other requests. Other tabs have independent lifetimes.
class SectionReload {
  SectionReload({this.force = false});

  final bool force;
  bool _cancelled = false;
  void cancel() => _cancelled = true;

  static final _key = Object();
  static SectionReload? get current => Zone.current[_key] as SectionReload?;
  static bool get manual => current?.force ?? false;

  T run<T>(T Function() action) => runZoned(action, zoneValues: {_key: this});
}

/// Runs [jobs] and yields `(jobIndex, patch)` as each one finishes — in
/// completion order when [parallel], so a slow source never blocks the fast
/// ones behind it.
Stream<(int, SectionMap)> runSectionJobsIndexed(
  List<SectionJob> jobs, {
  bool parallel = true,
}) async* {
  final scope = SectionReload.current;
  if (jobs.isEmpty || scope?._cancelled == true) return;

  Object? failure;
  StackTrace? failureStack;
  var delivered = false;

  Future<SectionMap> guarded(SectionJob job) async {
    try {
      return await job();
    } catch (e, s) {
      failure ??= e;
      failureStack ??= s;
      logger('Section job failed: $e', logLevel: LogLevel.error);
      return const {};
    }
  }

  if (parallel) {
    // Large schedules used to start every request and parser at once.
    // Give the first rows priority and refill a slot as each one completes.
    const limit = 4;
    final controller = StreamController<(int, SectionMap)>();
    var next = 0;
    var stopped = false;
    Future<void> worker() async {
      while (!stopped && scope?._cancelled != true && next < jobs.length) {
        final index = next++;
        final patch = await guarded(jobs[index]);
        if (stopped || scope?._cancelled == true) return;
        if (patch.isNotEmpty) {
          delivered = true;
          controller.add((index, patch));
        }
      }
    }
    controller.onCancel = () {
      stopped = true;
    };
    controller.onListen = () {
      unawaited(Future.wait([
        for (var i = 0; i < limit && i < jobs.length; i++) worker(),
      ]).then((_) => controller.close()));
    };
    yield* controller.stream;
  } else {
    for (var i = 0; i < jobs.length; i++) {
      if (scope?._cancelled == true) return;
      final patch = await guarded(jobs[i]);
      if (scope?._cancelled == true) return;
      if (patch.isEmpty) continue;
      delivered = true;
      yield (i, patch);
    }
  }

  if (scope?._cancelled == true) return;
  if (!delivered && failure != null) {
    Error.throwWithStackTrace(failure!, failureStack!);
  }
}

Stream<List<ScreenWidget>> sectionWidgets(
  List<SectionJob> jobs, {
  bool parallel = true,
  required ScreenWidget Function(String title, List<Media> media) build,
}) async* {
  final slots = List<SectionMap?>.filled(jobs.length, null);
  final rows = <String, ScreenWidget>{};
  await for (final (index, patch) in runSectionJobsIndexed(
    jobs,
    parallel: parallel,
  )) {
    slots[index] = patch;
    yield _built(slots, rows, build);
  }
  if (slots.every((slot) => slot == null)) yield <ScreenWidget>[];
}

List<ScreenWidget> _built(
  List<SectionMap?> slots,
  Map<String, ScreenWidget> rows,
  ScreenWidget Function(String title, List<Media> media) build,
) {
  final merged = <String, List<Media>>{};
  for (final slot in slots) {
    if (slot == null) continue;
    for (final e in slot.entries) {
      final known = merged[e.key];
      if (known == null || known.length < e.value.length) {
        merged[e.key] = e.value;
      }
    }
  }
  // Keep earlier shelf descriptors and paging callbacks when another
  // result arrives. A longer duplicate or replacement still gets rebuilt.
  rows.removeWhere((title, _) => !merged.containsKey(title));
  for (final e in merged.entries) {
    if (!identical(rows[e.key]?.media, e.value)) {
      rows[e.key] = build(e.key, e.value);
    }
  }
  return [for (final title in merged.keys) rows[title]!];
}
