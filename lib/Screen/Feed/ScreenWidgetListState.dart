import '../../Core/Performance/PerformanceMonitor.dart';
import '../../Widgets/Components/TabSwipe.dart' show FeedViewport;
import '../Home/HomeHides.dart';
import '../../Model/SectionLayout.dart';

import 'dart:async';

import 'package:collection/collection.dart';

import '../../Logger.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../Core/Services/Model/Media.dart';
import '../../Core/Services/Screens/ServiceScreens.dart';
import '../../Core/Services/SectionCache.dart';
import '../../Core/State/State.dart';
import '../../Utils/Functions/RefreshController.dart' show RefreshController;
import '../../Widgets/Components/ScreenState.dart';
import '../../Widgets/Shelf/MediaSection.dart';

class ScreenWidgetListState extends ScreenState {
  final Stream<List<ScreenWidget>> Function() loader;
  final String? cacheId;
  final String? cacheScope;
  final Stream<Object?>? reloadOn;
  final SectionLayout Function(String title)? sectionTypeOf;
  final bool Function(String title)? isHiddenFn;
  final List<FeedChip> chips;
  final Future<List<Media>?> Function(FeedChip chip)? onChipFn;
  final bool Function() isVisible;
  final bool verticalTail;

  ScreenWidgetListState({
    required this.loader,
    required this.cacheId,
    this.cacheScope,
    required this.reloadOn,
    required this.sectionTypeOf,
    required this.isHiddenFn,
    required this.chips,
    required this.onChipFn,
    required this.isVisible,
    required this.verticalTail,
  });

  bool dirty = false;
  bool tailReady = false;

  SectionLayout typeFor(String title) {
    final raw = types[title] ?? SectionLayout.shelf;
    if (raw == SectionLayout.carousel) return raw;
    if (!verticalTail || !tailReady) return SectionLayout.shelf;
    final last = order.lastWhereOrNull(
      (t) => (types[t] ?? SectionLayout.shelf) != SectionLayout.carousel,
    );
    if (title != last) return SectionLayout.shelf;
    return raw == SectionLayout.banner
        ? SectionLayout.banner
        : SectionLayout.rows;
  }

  late final SectionCache? cache = cacheId == null
      ? null
      : SectionCache(cacheScope == null ? cacheId! : '$cacheId/$cacheScope');

  @override
  void onInit() {
    unawaited(paintCached());
    _requestWhenStill();
    reloadSub = reloadOn?.listen((_) {
      _requestWhenStill();
    });

    final key = cacheId;
    if (key != null) {
      final flag = find<RefreshController>().getOrPut(key, false);
      signalSub = onChange(flag, (v) {
        if (!v) return;
        flag.value = false;
        _requestWhenStill();
      });
    }
  }

  Timer? _startTimer;
  bool get _moving => (FeedViewport.of(context)?.isMoving() ?? false) ||
      scroll.positions.any((p) => p.isScrollingNotifier.value);

  void _requestWhenStill() {
    _startTimer?.cancel();
    if (!mounted) return;
    if (!isVisible()) {
      dirty = true;
    } else if (_moving) {
      _startTimer = Timer(const Duration(milliseconds: 65), _requestWhenStill);
    } else {
      unawaited(refresh());
    }
  }

  void flushDirty() {
    if (!isVisible()) return;
    final pending = pendingCompose;
    if (pending != null) composeThrottled(pending);
    if (!dirty) return;
    dirty = false;
    _requestWhenStill();
  }

  @override
  void onClose() {
    _startTimer?.cancel();
    _scope?.cancel();
    final active = _active;
    _active = null;
    if (active != null) unawaited(active.cancel());
    pendingCompose = null;
    composeTimer?.cancel();
    cacheTimer?.cancel();
    reloadSub?.cancel();
    signalSub?.dispose();
    scroll.dispose();
  }

  final current = <ScreenWidget>[].liveList;
  final error = Live<String?>(null);
  final scroll = ScrollController();
  final chip = Live<String?>(null);
  final chipMedia = Live<List<Media>?>(null);
  final chipLoading = false.live;
  final _visibilityChanged = Trigger();
  String? _revealAt;
  bool _hasHidden = false;
  String? firstTitle;

  final mediaByTitle = <String, List<Media>>{};
  final pages = <String, int>{};
  final sectionBuilders = <String, MediaSection Function(MediaSectionData)>{};
  final types = <String, SectionLayout>{};
  final loadMoreFns = <String, Future<List<Media>?> Function(int)>{};
  final tailDone = <String>{};
  bool tailLoading = false;
  String? _tailAwaitingPaint;
  String? tailTitle;

  StreamSubscription<Object?>? reloadSub;
  Disposer? signalSub;
  bool refreshing = false;
  bool queued = false;
  final loaded = false.live;

  final order = <String>[];
  Timer? cacheTimer;
  Timer? composeTimer;
  List<ScreenWidget>? pendingCompose;

  Map<String, List<Media>> get _ordered => {
    for (final title in order)
      if (mediaByTitle[title] != null) title: mediaByTitle[title]!,
  };

  Future<void> paintCached() async {
    final finish = PerformanceMonitor.instance.measure(LoadStep.saved);
    final cached = await cache?.read();
    if (!mounted || cached == null || cached.isEmpty || loaded.value) return;
    tailReady = true;
    finish?.call();
    mediaByTitle.addAll(cached);
    order.addAll(cached.keys);
    for (final title in cached.keys) {
      types[title] = sectionTypeOf?.call(title) ?? SectionLayout.shelf;
    }
    current.value = [
      for (final e in cached.entries)
        ScreenWidget.media(e.key, e.value, sectionType: typeFor(e.key)),
    ];
  }

  Future<void> pull() async {
    final running = _running;
    if (running != null) {
      queued = false;
      await running;
      if (!mounted) return;
    }
    await refresh(manual: true);
  }

  SectionReload? _scope;
  Future<void>? _running;
  StreamIterator<List<ScreenWidget>>? _active;

  Future<void> refresh({bool manual = false}) {
    _startTimer?.cancel();
    final running = _running;
    if (running != null) {
      queued = true;
      return running;
    }
    final scope = SectionReload(force: manual);
    _scope = scope;
    final next = scope.run<Future<void>>(() => Future<void>.microtask(_refresh));
    _running = next;
    return next;
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    refreshing = true;
    error.value = null;
    List<ScreenWidget>? last;
    try {
      final finish = PerformanceMonitor.instance.measureFeed();
      final stream = StreamIterator(loader());
      _active = stream;
      final applied = <String, ScreenWidget>{};
      while (await stream.moveNext()) {
        if (!mounted) return;
        final list = stream.current;
        if (list.isNotEmpty) finish?.call(current.isNotEmpty);
        last = list;
        patch(list, applied);
        loaded.value = true;
      }
      if (mounted && last != null) prune(last);
    } catch (e, st) {
      logger(
        'Feed ${cacheId ?? ''} load failed: $e\n$st',
        logLevel: LogLevel.error,
      );
      if (mounted && current.isEmpty) error.value = e.toString();
    } finally {
      final active = _active;
      _active = null;
      if (active != null) unawaited(active.cancel());
      refreshing = false;
      _running = null;
      _scope = null;
      if (queued && mounted) {
        queued = false;
        if (isVisible()) {
          unawaited(refresh());
        } else {
          dirty = true;
        }
      }
    }
  }

  void patch(List<ScreenWidget> list, Map<String, ScreenWidget> applied) {
    String? previous;
    for (final item in list) {
      if (!item.isMedia) continue;
      final title = item.title!;
      if (!order.contains(title)) {
        final at = previous == null ? -1 : order.indexOf(previous);
        order.insert(at < 0 ? 0 : at + 1, title);
      }
      previous = title;
      if (identical(applied[title], item)) continue;
      applied[title] = item;
      final incoming = item.media!;
      mediaByTitle[title] = incoming;
      pages.remove(title);
      tailDone.remove(title);
      remember(loadMoreFns, title, item.onLoadMore);
      remember(sectionBuilders, title, item.section);
      types[title] = item.sectionType;
    }
    composeThrottled(list);
    if (cache == null) return;
    _saveLater(900);
  }

  void _saveLater(int delay) {
    cacheTimer?.cancel();
    cacheTimer = Timer(Duration(milliseconds: delay), () {
      if (!mounted || mediaByTitle.isEmpty) return;
      if (_moving) {
        _saveLater(250);
      } else {
        unawaited(cache?.write(_ordered));
      }
    });
  }

  void remember<T>(Map<String, T> map, String title, T? value) {
    if (value == null) {
      map.remove(title);
    } else {
      map[title] = value;
    }
  }

  void prune(List<ScreenWidget> finalList) {
    tailReady = true;
    final keep = {
      for (final item in finalList)
        if (item.isMedia) item.title!,
    };
    order
      ..clear()
      ..addAll([
        for (final item in finalList)
          if (item.isMedia) item.title!,
      ]);
    mediaByTitle.removeWhere((t, _) => !keep.contains(t));
    loadMoreFns.removeWhere((t, _) => !keep.contains(t));
    sectionBuilders.removeWhere((t, _) => !keep.contains(t));
    types.removeWhere((t, _) => !keep.contains(t));
    composeThrottled(finalList);
    if (cache == null) return;
    _saveLater(350);
  }

  // Paint the first rows immediately. Keep only the latest refresh while
  // offstage or during a fling so shelves cannot move under a finger.
  void composeThrottled(List<ScreenWidget> latest) {
    if (current.isEmpty && isVisible()) {
      pendingCompose = null;
      compose(latest);
      return;
    }
    pendingCompose = latest;
    if (!isVisible()) return;
    composeTimer ??= Timer(const Duration(milliseconds: 140), () {
      composeTimer = null;
      final pending = pendingCompose;
      if (!mounted || pending == null || !isVisible()) return;
      if (_moving) {
        composeThrottled(pending);
        return;
      }
      pendingCompose = null;
      compose(pending);
    });
  }

  void compose(List<ScreenWidget> latest) {
    _tailAwaitingPaint = null;
    current.value = [
      for (final item in latest)
        if (!item.isMedia) item,
      for (final title in order)
        ScreenWidget.media(
          title,
          mediaByTitle[title]!,
          sectionType: typeFor(title),
        ),
    ];
  }

  Future<void> loadTail(String title) async {
    // While a fling defers composition the old footer is still in view.
    // Do not fetch another page against that same stale scroll extent.
    if (tailLoading || _tailAwaitingPaint == title || tailDone.contains(title) || !isVisible() ||
        loadMoreFns[title] == null) {
      return;
    }
    final initial = mediaByTitle[title];
    tailLoading = true;
    try {
      final more = await loadMoreSection(title);
      // A refresh may have replaced or removed this section in flight.
      if (!mounted || !identical(initial, mediaByTitle[title])) return;
      final known = {
        for (final m in mediaByTitle[title] ?? const <Media>[]) m.id,
      };
      final fresh = [
        for (final m in more ?? const <Media>[])
          if (known.add(m.id)) m,
      ];
      if (fresh.isEmpty) {
        tailDone.add(title);
      } else {
        mediaByTitle[title] = [...?mediaByTitle[title], ...fresh];
        _tailAwaitingPaint = title;
      }
      composeThrottled(pendingCompose ?? current.toList());
    } catch (_) {
      // loadMoreSection logged the error and rolled the page back for retry.
    } finally {
      tailLoading = false;
    }
  }

  Future<List<Media>?> loadMoreSection(String title) async {
    final fn = loadMoreFns[title];
    if (fn == null) return null;
    final page = (pages[title] ?? 1) + 1;
    pages[title] = page;
    try {
      final more = await fn(page);
      return more == null || more.isEmpty ? null : more;
    } catch (e, st) {
      logError('ScreenWidgetListState', e, st);
      if (pages[title] == page) pages[title] = page - 1;
      rethrow;
    }
  }

  List<ScreenWidget> visible(List<ScreenWidget> list) {
    _visibilityChanged.track();
    final hidden = <ScreenWidget>[];
    final shown = <ScreenWidget>[];
    for (final item in list) {
      if (item.isCarousel) continue;
      (isHidden(item.title) ? hidden : shown).add(item);
    }
    firstTitle = shown.firstWhereOrNull((e) => e.isMedia)?.title;
    _hasHidden = hidden.isNotEmpty;
    if (!_hasHidden) _revealAt = null;
    final anchor = _revealAt;
    if (anchor != null) {
      final index = shown.indexWhere((item) => item.title == anchor);
      shown.insertAll(index + 1, hidden);
    }
    return shown;
  }

  bool isPaged(ScreenWidget item) =>
      loaded.value &&
      item.isMedia &&
      item.isRows &&
      loadMoreFns[item.title] != null;

  bool isHidden(String? title) =>
      title != null && (isHiddenFn?.call(title) ?? false);

  void concealHidden() {
    if (_revealAt == null) return;
    _revealAt = null;
    _visibilityChanged.fire();
  }

  VoidCallback? titleLongPress(String title) {
    if (!_hasHidden) return null;
    if (title != firstTitle && !isHidden(title) && !isContinueTitle(title)) {
      return null;
    }
    return () {
      _revealAt = _revealAt == null && !isHidden(title) ? title : null;
      _visibilityChanged.fire();
      unawaited(HapticFeedback.mediumImpact());
    };
  }

  int _chipRequest = 0;

  Future<void> selectChip(String? id) async {
    final onChip = onChipFn;
    if (onChip == null) return;
    final request = ++_chipRequest;
    if (id == null || id == chip.value) {
      chip.value = null;
      chipLoading.value = false;
      chipMedia.value = null;
      return;
    }
    chip.value = id;
    chipLoading.value = true;
    try {
      final picked = chips.firstWhere((c) => c.id == id);
      final media = await onChip(picked);
      if (mounted && request == _chipRequest) chipMedia.value = media;
    } catch (e, st) {
      logError('ScreenWidgetListState', e, st);
      if (mounted && request == _chipRequest) chipMedia.value = null;
    } finally {
      if (mounted && request == _chipRequest) chipLoading.value = false;
    }
  }

  bool _scrollingDown = true;

  bool onScroll(ScrollNotification n) {
    if (n is ScrollUpdateNotification && n.depth == 0) {
      final delta = n.scrollDelta ?? 0;
      if (delta != 0) _scrollingDown = delta > 0;
    }
    final title = tailTitle;
    if (title != null &&
        _scrollingDown &&
        n.depth == 0 &&
        n.metrics.extentAfter < 600 &&
        (n is ScrollUpdateNotification || n is ScrollEndNotification)) {
      unawaited(loadTail(title));
    }
    return false;
  }
}
