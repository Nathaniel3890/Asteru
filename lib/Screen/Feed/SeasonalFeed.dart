import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../Api/Services/MyAnimeList/SeasonDefault.dart';
import '../../Core/Performance/PerformanceMonitor.dart';
import '../../Core/Services/Model/Season.dart';
import '../../Core/Services/Screens/SeasonalView.dart';
import '../../Core/Offline/OfflineMode.dart';
import '../../Core/Services/MediaService.dart';
import '../../Core/Services/Model/Media.dart';
import '../../Core/State/State.dart';
import '../../Widgets/Components/CachedNetworkImage.dart';
import '../../Widgets/Components/PagedShelf.dart';
import '../../Widgets/Components/FeedCardMotion.dart';
import '../Detail/ListEditorSheet.dart';
import 'FeedHeader.dart';
import 'FeedNavigation.dart';

class SeasonalFeed extends StatelessWidget {
  final MediaService service;
  const SeasonalFeed({super.key, required this.service});

  @override
  Widget build(BuildContext context) => Watch(() {
    final loggedIn = service.isLoggedIn;
    final view = service.seasonalView!;
    final adult = view.allowAdult;
    final exclude = loggedIn && view.excludeList;
    final scope = service.feedScope ?? service.auth?.user.value?.id;
    final offline = find<OfflineMode>().isOffline.value;
    return Column(children: [
      FeedHeader(title: 'Seasonal',
        onCalendar: offline ? null : () => openCalendar(context, service)),
      Expanded(child: offline
          ? const Center(child: Text('Go online to browse seasons.'))
          : SeasonBrowser(
              key: ValueKey((service.id, scope, loggedIn, adult, exclude)),
              defaults: SeasonDefaults.shared,
              allowAdult: adult, signedIn: loggedIn, excludeList: exclude,
              trackerName: service.name, genres: view.genres,
              changes: loggedIn ? view.changes : null, load: view.load,
              onOpen: (media) => openDetail(context, service, media),
              onEdit: (media) => showQuickListEditor(context, service, media),
              hidden: service.isHiddenMedia,
            )),
    ]);
  });
}

class SeasonBrowser extends StatefulWidget {
  final String trackerName;
  final List<String> genres;
  final Stream<SeasonListChange>? changes;
  final SeasonDefaults defaults;
  final bool allowAdult;
  final bool signedIn;
  final bool excludeList;
  final Future<SeasonPage> Function(SeasonRequest, bool) load;
  final ValueChanged<Media> onOpen;
  final ValueChanged<Media> onEdit;
  final bool Function(Media) hidden;

  const SeasonBrowser({
    super.key, required this.defaults, required this.allowAdult,
    required this.trackerName, required this.genres, this.changes,
    required this.signedIn, required this.excludeList, required this.load,
    required this.onOpen, required this.onEdit, required this.hidden,
  });

  @override
  State<SeasonBrowser> createState() => _SeasonBrowserState();
}

class _SeasonBrowserState extends State<SeasonBrowser> {
  late var _seasons = widget.defaults.value;
  AnimeSeason? _chosen;
  AnimeSeason get _period => _chosen ?? AnimeSeason(_seasons.preferred);
  bool _upcoming = false;
  ValueListenable<bool>? _visible;
  late final AppLifecycleListener _lifecycle;
  Timer? _check;
  SeasonFormat _format = SeasonFormat.all;
  SeasonOrder _order = SeasonOrder.popular;
  String? _genre;
  late bool? _onList = widget.excludeList ? false : null;
  final _changes = <String, String?>{};
  int _revision = 0;
  StreamSubscription<SeasonListChange>? _updates;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _schedule());
    if (widget.signedIn) {
      _updates = widget.changes?.listen((change) {
        if (!mounted) return;
        setState(() {
          _revision++;
          _changes[change.id] = change.status;
        });
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.getNotifier(context);
    if (!identical(visible, _visible)) {
      _visible?.removeListener(_schedule);
      _visible = visible..addListener(_schedule);
      _schedule();
    }
  }

  bool get _active {
    final state = WidgetsBinding.instance.lifecycleState;
    return mounted && _visible?.value == true &&
        (state == null || state == AppLifecycleState.resumed);
  }

  // Main tabs stay mounted. Check on return and at the quarter boundary,
  // without rebuilding the shelf on every tab change or starting hidden work.
  void _schedule() {
    _check?.cancel();
    if (!_active) return;
    _check = Timer(Duration.zero, _refreshDefault);
  }

  void _applyDefault() {
    final next = widget.defaults.value;
    if (next != _seasons) setState(() => _seasons = next);
  }

  Future<void> _refreshDefault() async {
    if (!_active) return;
    _applyDefault();
    await widget.defaults.refresh();
    if (!_active) return;
    _applyDefault();
    _check?.cancel();
    _check = Timer(widget.defaults.untilCheck, _refreshDefault);
  }

  @override
  void dispose() {
    _check?.cancel();
    _visible?.removeListener(_schedule);
    _lifecycle.dispose();
    _updates?.cancel();
    super.dispose();
  }

  void _jump(AnimeSeason? period) => setState(() {
    _upcoming = period == null;
    if (period != null) _chosen = period;
    if (_upcoming && _format == SeasonFormat.continuing) _format = SeasonFormat.tv;
  });

  Future<void> _chooseSeason() async {
    var year = _period.year;
    final picked = await showDialog<AnimeSeason>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, update) => SimpleDialog(
        title: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          IconButton(icon: const Icon(Icons.chevron_left), tooltip: 'Previous year',
            onPressed: year <= 1900 ? null : () => update(() => year--)),
          Text('$year'),
          IconButton(icon: const Icon(Icons.chevron_right), tooltip: 'Next year',
            onPressed: year >= 2100 ? null : () => update(() => year++)),
        ]),
        children: [
          for (final (index, name) in AnimeSeason.names.indexed)
            ListTile(
              leading: Icon(_symbols[index]), title: Text(name),
              subtitle: Text(_months[index]),
              selected: !_upcoming && _period.ordinal == year * 4 + index,
              onTap: () => Navigator.pop(context, AnimeSeason(year * 4 + index)),
            ),
        ],
      )),
    );
    if (mounted && picked != null) _jump(picked);
  }

  static const _symbols = [Icons.ac_unit, Icons.local_florist_outlined,
    Icons.wb_sunny_outlined, Icons.eco_outlined];
  static const _months = ['January – March', 'April – June',
    'July – September', 'October – December'];

  Future<void> _filters() async {
    var order = _order;
    var genre = _genre;
    var onList = _onList;
    final apply = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true, useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface.withAlpha(255),
      builder: (context) => StatefulBuilder(builder: (context, update) {
        Widget section(String label, List<Widget> chips) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 14),
            Text(label, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Wrap(spacing: 7, runSpacing: 3, children: chips),
          ],
        );
        return SafeArea(child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('Seasonal filters', style: Theme.of(context).textTheme.titleLarge)),
              TextButton(onPressed: () => update(() {
                order = SeasonOrder.popular;
                genre = null;
                onList = null;
              }), child: const Text('Reset')),
            ]),
            section('Sort by', [
              for (final value in SeasonOrder.values)
                ChoiceChip(label: Text(value.label), selected: order == value,
                    onSelected: (_) => update(() => order = value)),
            ]),
            if (widget.signedIn) section(widget.trackerName, [
              for (final (value, label) in const [(null, 'All anime'), (true, 'On my list'), (false, 'Not on my list')])
                ChoiceChip(label: Text(label), selected: onList == value,
                    onSelected: (_) => update(() => onList = value)),
            ]),
            section('Genre', [
              for (final value in widget.genres)
                FilterChip(label: Text(value), selected: genre == value,
                    onSelected: (yes) => update(() => genre = yes ? value : null)),
            ]),
            const SizedBox(height: 18),
            FilledButton(onPressed: () => Navigator.pop(context, true),
              child: const Text('Show anime')),
          ]),
        ));
      }),
    );
    if (!mounted || apply != true) return;
    setState(() {
      _order = order;
      _genre = genre;
      _onList = onList;
    });
  }

  Widget _strip(List<Widget> choices) => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    scrollDirection: Axis.horizontal,
    child: Row(children: [
      for (final choice in choices) Padding(
        padding: const EdgeInsets.only(right: 7), child: choice),
    ]),
  );

  String? _status(Media m) => _changes.containsKey(m.id) ? _changes[m.id] : m.userStatus;

  @override
  Widget build(BuildContext context) {
    final current = AnimeSeason(_seasons.current);
    final season = _upcoming ? null : _period;
    final filters = [_order.label, ?_genre,
      if (_onList != null) _onList! ? 'On my list' : 'Not on my list'];
    final selector = Column(children: [
      Row(children: [
        const SizedBox(width: 5),
        IconButton(tooltip: 'Previous season', icon: const Icon(Icons.chevron_left),
          onPressed: _period.ordinal <= 7600 ? null : () => _jump(_period.shift(-1))),
        Expanded(child: TextButton(
          onPressed: _chooseSeason,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(_upcoming ? Icons.event_available : _symbols[_period.index], size: 21),
            const SizedBox(width: 8),
            Flexible(child: Text(season?.label ?? 'All upcoming',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              maxLines: 1, overflow: TextOverflow.ellipsis)),
            const Icon(Icons.arrow_drop_down),
          ]),
        )),
        IconButton(tooltip: 'Next season', icon: const Icon(Icons.chevron_right),
          onPressed: _period.ordinal >= 8403 ? null : () => _jump(_period.shift(1))),
        const SizedBox(width: 5),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(3, 2, 3, 7),
        child: SegmentedButton<int>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
            textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          segments: [
            for (final (value, label) in const [
              (0, 'This season'), (1, 'Next season'), (-1, 'All upcoming'),
            ]) ButtonSegment<int>(
              value: value, label: Text(label, textAlign: TextAlign.center),
            ),
          ],
          emptySelectionAllowed: true,
          selected: {
            if (_upcoming) -1
            else if (_period.ordinal == current.ordinal) 0
            else if (_period.ordinal == current.ordinal + 1) 1,
          },
          onSelectionChanged: (choice) {
            if (choice.isNotEmpty) {
              _jump(choice.first < 0 ? null : current.shift(choice.first));
            } else if (!_upcoming) {
              // Explicitly tapping the already selected segment also pins it.
              _chosen = _period;
            }
          },
        ),
      ),
      _strip([
        for (final value in SeasonFormat.values)
          if (!_upcoming || value != SeasonFormat.continuing)
            ChoiceChip(label: Text(value.label), selected: value == _format,
              showCheckmark: false, onSelected: (_) => setState(() => _format = value)),
      ]),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Align(alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: _filters, icon: const Icon(Icons.tune, size: 19),
            label: Text(filters.join(' • '), maxLines: 1, overflow: TextOverflow.ellipsis)))),
      if (_format == SeasonFormat.continuing && _period.ordinal > current.ordinal)
        const Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 5),
          child: Text('Ongoing series may continue into this season. End dates can change.')),
    ]);
    return PagedShelf<SeasonEntry>(
      key: ValueKey((season?.ordinal, _format, _order, _genre, _onList)),
      skipEmptyPages: _onList != null,
      header: selector, columns: true, bottom: 140 + MediaQuery.paddingOf(context).bottom,
      id: (entry) => entry.media.id,
      load: (page, refresh) async {
        final revision = _revision;
        final finish = PerformanceMonitor.instance.measure(LoadStep.season);
        final result = await widget.load(SeasonRequest(
          season: season, format: _format, order: _order, page: page,
          allowAdult: widget.allowAdult, genre: _genre, onList: _onList,
        ), refresh);
        finish?.call();
        // Pull-to-refresh reconciles edits made on another device. Keep any
        // local edits that were acknowledged while the refresh was in flight.
        if (mounted && refresh && revision == _revision) {
          for (final entry in result.entries) {
            _changes.remove(entry.media.id);
          }
        }
        return result;
      },
      visible: (entry) => !widget.hidden(entry.media) &&
          (_onList == null || _onList == (_status(entry.media) != null)),
      empty: Column(children: [
        const Text('No anime match this selection.'),
        TextButton(onPressed: () => _jump(null), child: const Text('Browse all upcoming')),
        TextButton(onPressed: _filters, child: const Text('Edit filters')),
      ]),
      card: (entry) => FeedCardMotion(
        child: _SeasonCard(entry, status: _status(entry.media),
            open: () => widget.onOpen(entry.media),
            edit: () => widget.onEdit(entry.media)),
      ),
    );
  }
}

class _SeasonCard extends StatelessWidget {
  final SeasonEntry entry;
  final String? status;
  final VoidCallback open;
  final VoidCallback edit;
  const _SeasonCard(this.entry, {required this.status, required this.open, required this.edit});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final m = entry.media;
    final votes = m.popularity ?? 0;
    final details = [
      if (m.format != null) m.format!.replaceAll('_', ' '),
      if (m.totalUnits != null) '${m.totalUnits} ep',
      if (entry.studio.isNotEmpty) entry.studio,
    ];
    final label = switch (status) {
      'CURRENT' => 'Watching', 'PLANNING' => 'Planning',
      'COMPLETED' => 'Completed', 'PAUSED' => 'Paused',
      'DROPPED' => 'Dropped', 'REPEATING' => 'Rewatching',
      _ => 'Add to list',
    };
    final small = theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    return Card(
      // Use a tonal surface without a moving physical shadow and outer mask.
      elevation: 0,
      margin: const EdgeInsets.fromLTRB(3, 3, 3, 11),
      clipBehavior: Clip.none,
      child: InkWell(onTap: open, onLongPress: edit,
        borderRadius: BorderRadius.circular(12),
        child: Padding(padding: const EdgeInsets.all(12), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(m.mainName, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 9),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 94, height: 137, child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(color: colors.surfaceContainerHigh,
                  child: cachedNetworkImage(direct: true, imageUrl: m.cover,
                      cacheWidth: artworkWidth(94, MediaQuery.devicePixelRatioOf(context)),
                      width: 94, height: 137, fit: BoxFit.cover),
                ),
              )),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(entry.premiere, style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.primary, fontWeight: FontWeight.bold)),
                if (details.isNotEmpty) Text(details.join(' • '), style: small,
                  maxLines: 2, overflow: TextOverflow.ellipsis),
                if (m.genres.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5),
                  child: Text(m.genres.take(4).join(' · '), maxLines: 2,
                    overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall)),
                if (entry.summary.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6),
                  child: Text(entry.summary, style: small, maxLines: 3, overflow: TextOverflow.ellipsis)),
              ])),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              if (entry.scoreLabel != null) ...[
                Icon(Icons.star_rounded, size: 18, color: colors.primary),
                Text(' ${entry.scoreLabel}  ', style: small),
              ],
              if (votes > 0) ...[
                Icon(Icons.people_outline, size: 17, color: colors.onSurfaceVariant),
                Flexible(child: Text(votes < 1000 ? ' $votes' : ' ${(votes / 1000).toStringAsFixed(1)}k',
                  style: small, overflow: TextOverflow.ellipsis)),
              ],
              const Spacer(),
              Flexible(flex: 3, child: TextButton.icon(
                icon: Icon(status == null ? Icons.playlist_add : Icons.playlist_add_check),
                label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                onPressed: edit,
              )),
            ]),
          ],
        )),
      ),
    );
  }
}
