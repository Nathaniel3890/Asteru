import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../../../Api/Services/MyAnimeList/Auth.dart';
import '../../../Api/Services/MyAnimeList/Data/TitleStats.dart';
import '../../../Core/Offline/OfflineGate.dart';

class MalStatisticsButton extends StatefulWidget {
  final String path;
  final String title;
  final bool anime;
  final double? initialScore;

  const MalStatisticsButton({
    super.key,
    required this.path,
    required this.title,
    required this.anime,
    required this.initialScore,
  });

  @override
  State<MalStatisticsButton> createState() => _MalStatisticsButtonState();
}

class _MalStatisticsButtonState extends State<MalStatisticsButton> {
  double? _fetched;
  DateTime? _updated;
  int _request = 0;

  double? get _score => _updated == null ? widget.initialScore : _fetched;

  // Reuse MAL detail data. For AniList, request only the linked title's
  // mean when the sheet opens, without delaying the charts or the Info tab.
  Future<double?> _loadScore(bool refresh) async {
    if (!refresh && (_updated == null
        ? widget.initialScore != null
        : DateTime.now().difference(_updated!) < const Duration(minutes: 10))) {
      return _score;
    }
    if (OfflineGate.on) throw StateError('Offline');
    final request = ++_request;
    final value = await fetchMalScore(widget.path, (path) =>
        malAuth.client.get(path, query: const {'fields': 'mean'})
            .timeout(const Duration(seconds: 8)));
    if (mounted && request == _request) {
      _fetched = value;
      _updated = DateTime.now();
    }
    return value;
  }

  void _open() {
    final path = widget.path;
    final title = widget.title;
    final anime = widget.anime;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface.withAlpha(255),
      builder: (context) => MalStatisticsSheet(
        title: title,
        loadScore: _loadScore,
        load: (refresh) async {
          if (OfflineGate.on) throw StateError('Offline');
          final result = await malAuth.tenrai.get(path,
            cache: refresh ? Duration.zero : const Duration(minutes: 10));
          return MalTitleStats.parse(result, anime: anime);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: _open,
      icon: const Icon(Icons.bar_chart_rounded, size: 20),
      label: const Text('MAL statistics'),
    );
  }
}

class MalStatisticsSheet extends StatefulWidget {
  final String title;
  final Future<MalTitleStats> Function(bool refresh) load;
  final Future<double?> Function(bool refresh) loadScore;
  const MalStatisticsSheet({
    super.key,
    required this.title,
    required this.load,
    required this.loadScore,
  });

  @override
  State<MalStatisticsSheet> createState() => _MalStatisticsSheetState();
}

class _MalStatisticsSheetState extends State<MalStatisticsSheet> {
  late Future<MalTitleStats> _result = widget.load(false);
  late Future<double?> _score = widget.loadScore(false);

  void _reload() {
    final next = widget.load(true);
    setState(() {
      _result = next;
      _score = widget.loadScore(true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(top: false, child: FractionallySizedBox(
      heightFactor: .86,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: FutureBuilder<MalTitleStats>(
          future: _result,
          builder: (context, snapshot) {
            final waiting = snapshot.connectionState != ConnectionState.done;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('MAL statistics', style: theme.textTheme.titleLarge),
                  Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant)),
                ])),
                IconButton(tooltip: 'Refresh', onPressed: waiting ? null : _reload,
                  icon: const Icon(Icons.refresh_rounded)),
                IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded)),
              ]),
              const SizedBox(height: 8),
              FutureBuilder<double?>(
                future: _score,
                builder: (context, rating) {
                  final score = rating.data;
                  if (score == null) {
                    return Text(
                      rating.hasError
                          ? 'MAL score unavailable'
                          : rating.connectionState == ConnectionState.done
                              ? 'Not yet rated on MAL'
                              : 'Loading MAL score…',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    );
                  }
                  final value = score.toStringAsFixed(2);
                  final ink = theme.colorScheme.primary;
                  return Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Semantics(
                      container: true,
                      label: 'MyAnimeList score, $value out of 10',
                      excludeSemantics: true,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: ink.withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.star_rounded, color: ink, size: 26),
                            const SizedBox(width: 7),
                            Text(value, style: theme.textTheme.headlineSmall?.copyWith(
                              fontSize: 26, fontWeight: FontWeight.w800,
                              height: 1.2, letterSpacing: -.6, color: ink,
                            )),
                          ]),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              if (waiting) const LinearProgressIndicator(),
              if (snapshot.hasError)
                Expanded(child: Center(child: TextButton.icon(
                  onPressed: _reload, icon: const Icon(Icons.refresh),
                  label: Text(OfflineGate.on
                    ? 'Go online to see MAL statistics'
                    : 'Couldn’t load MAL statistics • Retry'),
                )))
              else if (snapshot.hasData)
                Expanded(child: _StatsBody(snapshot.requireData)),
            ]);
          },
        ),
      ),
    ));
  }
}

class _StatsBody extends StatelessWidget {
  final MalTitleStats stats;
  const _StatsBody(this.stats);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = NumberFormat.decimalPattern('en_US');
    final total = stats.total;
    final votes = stats.votes;
    Widget heading(String title, String label) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 10),
      child: Wrap(alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center, spacing: 12,
        children: [
          Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          Text(label, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
        ]),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 30),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        heading('List status', total == null ? '' : '${number.format(total)} members'),
        if (stats.statuses.isEmpty) const Text('List counts unavailable.'),
        for (final status in stats.statuses.entries)
          _Bar(label: status.key, count: status.value, total: total, number: number),
        const SizedBox(height: 8),
        const Divider(),
        heading('Score distribution', stats.scores.isEmpty ? '' : '${number.format(votes)} votes'),
        if (stats.scores.isEmpty)
          const Text('Score breakdown unavailable.')
        else if (votes == 0)
          const Text('No scores yet.')
        else
          for (var score = 10; score >= 1; score--)
            _Bar(label: '$score', count: stats.scores[score] ?? 0,
              total: votes, number: number, score: true),
      ]),
    );
  }
}

class _Bar extends StatelessWidget {
  final String label;
  final int count;
  final int? total;
  final NumberFormat number;
  final bool score;
  const _Bar({required this.label, required this.count, required this.total,
      required this.number, this.score = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fraction = (total ?? 0) > 0 ? count / total! : null;
    final percent = fraction == null ? '' : fraction > 0 && fraction < .001
        ? '<0.1%' : '${(100 * fraction).toStringAsFixed(1)}%';
    final value = number.format(count);
    final ink = theme.colorScheme.primary;
    final meter = LinearProgressIndicator(
      value: (fraction ?? 0.0).clamp(0.0, 1.0).toDouble(),
      minHeight: score ? 9 : 6, borderRadius: BorderRadius.circular(8),
      color: ink, backgroundColor: ink.withValues(alpha: .12),
    );
    final compact = score && MediaQuery.textScalerOf(context).scale(14) <= 17
        && MediaQuery.sizeOf(context).width >= 340;
    return Semantics(
      label: '${score ? 'Score $label' : label}, $value ${score ? 'votes' : 'members'} $percent',
      excludeSemantics: true,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 7),
        child: compact
            ? Row(children: [
                SizedBox(width: 29, child: Text(label, style: theme.textTheme.labelLarge)),
                Expanded(child: meter),
                SizedBox(width: 62, child: Text(percent, textAlign: TextAlign.right,
                  style: theme.textTheme.bodySmall)),
                SizedBox(width: 84, child: Text(value, textAlign: TextAlign.right,
                  style: theme.textTheme.labelMedium)),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
                  Text(label, style: theme.textTheme.labelLarge),
                  Text([value, if (percent.isNotEmpty) percent].join(' · '),
                    style: theme.textTheme.bodySmall),
                ]),
                if (fraction != null) ...[const SizedBox(height: 6), meter],
              ]),
      ),
    );
  }
}
