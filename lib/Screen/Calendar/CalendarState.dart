import '../../Core/Preferences/PrefManager.dart';
import '../../Api/Services/MyAnimeList/Auth.dart' show malAuth;
import 'dart:async';

import '../../Api/Discord/DiscordPresence.dart';
import '../../Core/Services/MediaServiceController.dart';
import '../../Core/SourceAlerts/SubCalendar.dart';
import '../../Core/State/State.dart';
import '../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../Widgets/Components/ScreenState.dart';

enum CalendarFilter { all, anime, manga }

bool calendarUpcoming(DateTime airing, DateTime now) =>
    !airing.isBefore(now) && airing.isBefore(DateTime(now.year, now.month, now.day + 6));

bool calendarCompleted(CalendarEntry entry) {
  final number = entry.episode;
  return !entry.expected && number != null && number > 0 &&
      (entry.media.userProgress ?? -1) >= number;
}

class CalendarState extends ScreenState {
  final CalendarScreenView view;

  CalendarState(this.view);

  final entries = <CalendarEntry>[].liveList;
  final loading = true.live;
  final failed = false.live;
  final day = 0.live;
  final upcoming = false.live;
  Timer? _clock;
  final now = DateTime.now().live;
  int _scheduleRequest = 0;
  Completer<void>? _pending;
  final listOnly = PrefName.listCalendar.rx;
  final listLoading = false.live;
  final listFailed = false.live;
  final membership = Live<Set<String>>(<String>{});
  int _request = 0;

  void toggleList(bool value) {
    listOnly.value = value;
    unawaited(_loadList());
  }

  Future<void> _loadList() async {
    final request = ++_request;
    listFailed.value = false;
    listLoading.value = false;
    membership.value = <String>{};
    if (!listOnly.value) return;
    final active = service;
    if (!active.isLoggedIn) {
      membership.value = {
        for (final anime in [true, false])
          for (final m in active.localStore(anime: anime).read()) m.id,
      };
      return;
    }
    // AniList calendar items carry the viewer's own mediaListEntry.
    // MAL's schedule is public and needs the authenticated library join.
    if (active.id != 'mal') return;
    listLoading.value = true;
    try {
      final library = await malAuth.queries.library(anime: true);
      if (mounted && request == _request) {
        membership.value = {for (final m in library) m.id};
      }
    } catch (_) {
      if (mounted && request == _request) listFailed.value = true;
    } finally {
      if (mounted && request == _request) listLoading.value = false;
    }
  }

  final filter = CalendarFilter.all.live;

  static DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  DateTime get today => dayOf(now.value);

  StreamSubscription<List<CalendarEntry>>? _sub;

  MediaService get service =>
      find<MediaServiceController>().currentService.value;

  DateTime _day(int offset) =>
      DateTime(today.year, today.month, today.day + offset);

  List<DateTime> get days => [for (var i = -1; i <= 5; i++) _day(i)];

  bool get hasBothKinds =>
      entries.any((e) => e.chapter) && entries.any((e) => !e.chapter);

  bool _shown(CalendarEntry e) => switch (filter.value) {
    CalendarFilter.all => true,
    CalendarFilter.manga => e.chapter,
    CalendarFilter.anime => !e.chapter,
  };

  List<CalendarEntry> get selectedEntries {
    final selected = _day(day.value);
    final next = upcoming.value;
    final time = now.value;
    final only = listOnly.value;
    final ids = membership.value;
    return [
      for (final e in entries)
        if ((next ? calendarUpcoming(e.airingAt, time) : dayOf(e.airingAt) == selected) && _shown(e) &&
            (!only || calendarMember(e.media.id, e.media.userListId, e.media.userStatus, ids))) e,
    ];
  }

  DiscordPresence get presence =>
      DiscordPresence.browsing(getString.calendarTitle);

  @override
  void onInit() {
    unawaited(load());
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      final current = DateTime.now();
      final rolledOver = dayOf(current) != today;
      now.value = current;
      if (rolledOver) unawaited(load());
    });
  }

  void _show(List<CalendarEntry> list, List<CalendarEntry> extra) {
    entries.value = [...list, ...extra]
      ..sort((a, b) => a.airingAt.compareTo(b.airingAt));
    if (!hasBothKinds) filter.value = CalendarFilter.all;
    loading.value = false;
  }

  Future<void> load() async {
    final request = ++_scheduleRequest;
    final previous = _pending;
    if (previous != null && !previous.isCompleted) previous.complete();
    final membershipLoad = _loadList();
    await _sub?.cancel();
    if (!mounted || request != _scheduleRequest) return;
    loading.value = true;
    failed.value = false;
    final done = Completer<void>();
    _pending = done;
    final extra = view is SubscriptionCalendarView
        ? const <CalendarEntry>[]
        : subscriptionCalendar(serviceId: service.id, chapters: true);

    _sub = view.schedule().listen(
      (list) {
        if (mounted && request == _scheduleRequest) _show(list, extra);
      },
      onError: (_) {
        if (!mounted || request != _scheduleRequest) return;
        if (entries.isEmpty) _show(const [], extra);
        failed.value = entries.isEmpty;
        loading.value = false;
        if (!done.isCompleted) done.complete();
      },
      onDone: () {
        if (!mounted || request != _scheduleRequest) return;
        if (entries.isEmpty) _show(const [], extra);
        loading.value = false;
        if (!done.isCompleted) done.complete();
      },
    );
    await Future.wait([done.future, membershipLoad]);
  }

  @override
  void onClose() {
    _scheduleRequest++;
    _request++;
    _clock?.cancel();
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.complete();
    unawaited(_sub?.cancel());
  }
}

bool calendarMember(String id, int? entryId, String? status, Set<String> ids) =>
    ids.contains(id) || (entryId ?? 0) > 0 ||
    (status != null && status.isNotEmpty && status != 'NONE');
