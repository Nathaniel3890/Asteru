import 'package:flutter/material.dart';

/// A static preview while profile data loads or the avatar is in flight.
class ProfileSkeleton extends StatelessWidget {
  final int blocks;
  final bool chart;

  const ProfileSkeleton({super.key, this.blocks = 3, this.chart = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget bar(double fraction, double height) => FractionallySizedBox(
      widthFactor: fraction,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.onSurface.withValues(alpha: .085),
          borderRadius: BorderRadius.circular(8),
        ),
        child: SizedBox(height: height),
      ),
    );
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: blocks,
      itemBuilder: (_, i) => Container(
        padding: const EdgeInsets.all(18),
        margin: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            bar(.38, 16),
            const SizedBox(height: 18),
            if (chart && i == 0)
              bar(1, 120)
            else ...[
              bar(1, 10),
              const SizedBox(height: 8),
              bar(.92, 10),
              const SizedBox(height: 8),
              bar(.64, 10),
            ],
          ],
        ),
      ),
    );
  }
}
