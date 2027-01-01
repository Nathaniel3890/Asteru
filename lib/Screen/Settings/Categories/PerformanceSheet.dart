import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../Core/Performance/PerformanceMonitor.dart';

Future<void> showPerformanceSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => const PerformanceSheet(),
    );

class PerformanceSheet extends StatefulWidget {
  const PerformanceSheet({super.key});

  @override
  State<PerformanceSheet> createState() => _PerformanceSheetState();
}

class _PerformanceSheetState extends State<PerformanceSheet> {
  final monitor = PerformanceMonitor.instance;
  bool copied = false;

  Future<void> _copy() async {
    final report = monitor.summary;
    var version = '';
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version}+${info.buildNumber}\n';
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: '$version$report'));
    if (mounted) setState(() => copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SafeArea(top: false, child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
      child: ValueListenableBuilder<bool>(
        valueListenable: monitor.running,
        builder: (context, active, _) {
          final sample = monitor.sample;
          final ready = !active && sample != null;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Performance monitor', style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Text(active
              ? 'Recording for up to 60 seconds. Close this sheet to keep testing, or stop now to see the results.'
              : ready
                  ? 'Last session · ${monitor.elapsedSeconds} seconds'
                  : 'Start a test, then go back to Home. Switch tabs, scroll through cards and open a title. Come back here for your results.'),
            const SizedBox(height: 16),
            if (ready) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
                  for (final pair in sample.rows)
                    Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(
                      children: [
                        Expanded(flex: 5, child: Text(pair.$1, style: theme.textTheme.bodyMedium)),
                        const SizedBox(width: 10),
                        Expanded(flex: 4, child: Text(pair.$2, textAlign: TextAlign.end,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.primary, fontWeight: FontWeight.bold))),
                      ],
                    )),
                ])),
              ),
              const SizedBox(height: 12),
              Text('Aim for fewer than 2% of frames over budget. A slow build or raster stage can cause stutter. The p95 time covers 95% of frames. Each frame counts once, even when both stages run late. After opening and closing covers the next 400 ms until another gesture. Peak is the longest UI or raster stage. Memory is sampled every five seconds.',
                style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: _copy, icon: Icon(copied ? Icons.check : Icons.copy),
                label: Text(copied ? 'Report copied' : 'Copy report')),
              Center(child: TextButton(onPressed: () => setState(() {
                monitor.clear();
                copied = false;
              }), child: const Text('Clear report'))),
            ],
            if (active)
              FilledButton.icon(onPressed: monitor.stop, icon: const Icon(Icons.stop_rounded),
                label: const Text('Stop and view results'))
            else
              OutlinedButton.icon(
                onPressed: () {
                  monitor.start();
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.speed_rounded),
                label: Text(ready ? 'Run another test' : 'Start 60-second test'),
              ),
            const SizedBox(height: 10),
            Text('The test stops in the background. Results stay in memory until cleared, replaced or the app closes. Nothing is uploaded.',
              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
          ]);
        },
      ),
    ));
  }
}
