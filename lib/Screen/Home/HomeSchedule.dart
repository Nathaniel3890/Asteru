import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../../Core/NotificationManager/NotificationManager.dart';
import '../../Core/Services/MediaService.dart';
import '../../Core/Services/Model/Media.dart';
import '../../Core/State/State.dart';
import '../../Utils/Functions/SnackBar.dart';
import '../Detail/ListEditorSheet.dart';
import '../Feed/FeedNavigation.dart';
import 'HomeShelf.dart';

typedef HomeAiring = ({Media media, int episode, DateTime at});

List<HomeAiring> todayFor(Iterable<Media> titles, DateTime now) {
  final found = <String>{};
  final result = <HomeAiring>[];
  for (final m in titles) {
    final time = m.anime?.nextAiringEpisodeTime;
    final number = m.anime?.nextAiringEpisode;
    // Old snapshots store a relative duration here, never use it as a date.
    if (time == null || time < 1000000000 || number == null ||
        number <= (m.userProgress ?? 0) || m.userStatus == 'DROPPED') continue;
    final at = DateTime.fromMillisecondsSinceEpoch(time * 1000);
    if (!at.isAfter(now) || !DateUtils.isSameDay(at, now) || !found.add(m.id)) continue;
    result.add((media: m, episode: number, at: at));
  }
  return result..sort((a, b) => a.at.compareTo(b.at));
}

class HomeSchedule extends StatefulWidget {
  final MediaService service;
  final List<Media> titles;
  const HomeSchedule(this.service, this.titles, {super.key});
  @override
  State<HomeSchedule> createState() => _ScheduleState();
}

class _ScheduleState extends State<HomeSchedule> {
  Timer? timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && TickerMode.of(context)) setState(() {});
    });
  }
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final list = todayFor(widget.titles, DateTime.now());
    if (list.isEmpty) return const SizedBox.shrink();
    final service = widget.service;
    final theme = Theme.of(context);
    return Column(children: [
      ListTile(title: Text('Airing Today', style: theme.textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w800, fontSize: 19)),
        onTap: service.calendarView == null ? null : () => openCalendar(context, service),
        trailing: const Row(mainAxisSize: MainAxisSize.min,
          children: [Text('My list'), Icon(Icons.chevron_right_rounded)])),
      for (final e in list)
        ListTile(
          leading: HomeThumb(e.media),
          contentPadding: const EdgeInsetsDirectional.only(start: 18, end: 6),
          title: Text(e.media.mainName, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall),
          subtitle: Text('Episode ${e.episode}'),
          onTap: () => openDetail(context, service, e.media),
          onLongPress: () => showQuickListEditor(context, service, e.media, fromHome: true),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(TimeOfDay.fromDateTime(e.at).format(context), style: theme.textTheme.labelLarge),
            _Reminder(e, key: ValueKey((e.media.id, e.episode, e.at))),
          ])),
    ]);
  }
}

class _Reminder extends StatefulWidget {
  final HomeAiring entry;
  const _Reminder(this.entry, {super.key});
  @override
  State<_Reminder> createState() => _ReminderState();
}

class _ReminderState extends State<_Reminder> {
  final manager = find<NotificationManager>();
  bool busy = true;
  bool on = false;
  // Reserve a separate id range for explicit, single-episode reminders.
  int get id => 1500000000 + ((int.tryParse(widget.entry.media.id) ?? widget.entry.media.id.codeUnits.fold<int>(
    0, (a, b) => (31 * a + b) % 500000000)) % 500000000);
  @override
  void initState() {
    super.initState();
    _read();
  }
  Future<void> _read() async {
    try {
      on = await manager.hasAiringReminder(id);
    } catch (_) {
      on = false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  Future<void> toggle() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final e = widget.entry;
      if (on) {
        await manager.cancel(id);
      } else {
        if (!await manager.requestPermission()) {
          snackString('Allow notifications to use airing reminders.');
          return;
        }
        await manager.scheduleAiring(id, e.at, e.media.mainName, e.episode,
          'notif:${jsonEncode({'s': 'anilist', 'm': e.media.id, 'k': true,
            'i': e.media.cover, 't': e.media.mainName})}');
      }
      on = !on;
      if (mounted) snackString(on ? 'Episode reminder set' : 'Reminder removed');
    } catch (_) {
      if (mounted) snackString('Could not update reminder. Check notification settings.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: on ? 'Remove episode reminder' : 'Remind me when this airs',
    onPressed: busy ? null : toggle,
    color: on ? Theme.of(context).colorScheme.primary : null,
    icon: Icon(on ? Icons.notifications_active_rounded : Icons.notifications_none_rounded));
}
