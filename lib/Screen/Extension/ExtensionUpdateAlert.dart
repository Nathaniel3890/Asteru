import 'dart:async';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:flutter/material.dart';

import '../../Core/Offline/OfflineGate.dart';
import '../../Core/Preferences/PrefManager.dart';
import '../../Core/Security/AppLock.dart';
import '../../Core/State/State.dart';
import '../../Logger.dart';
import '../../Utils/Functions/NavigateToScreen.dart';
import '../../Widgets/Components/AppSheet.dart';
import '../../Widgets/Components/CustomBottomDialog.dart';
import '../../Widgets/Components/SheetTile.dart';
import 'ExtensionBrowserState.dart';
import 'ExtensionListState.dart';
import 'ExtensionScreen.dart';

bool get _enabled => !OfflineGate.on &&
    PrefName.hasCompletedOnboarding.value &&
    PrefName.extensionUpdateAlerts.value;

// Installed sources load asynchronously during bridge startup. Wait for that
// list before running repository detection, otherwise updates can be missed.
Future<void> prepareExtensionUpdates(
  ExtensionState state,
  Future<void> Function() fetch,
) async {
  const tick = Duration(milliseconds: 200);
  for (var i = 0; i < 50 && state.loadingInstalled.value; i++) {
    await Future<void>.delayed(tick);
  }
  if (state.loadingInstalled.value ||
      !state.installed.value.any((source) => !source.isPlaceholder)) return;
  if (state.availableInitialized || state.loadingAvailable.value) {
    for (var i = 0; i < 60 && state.loadingAvailable.value; i++) {
      await Future<void>.delayed(tick);
    }
    return;
  }

  // Share the bridge's one-time catalogue load with the Extensions screen.
  // Await the fetch directly so failures remain local and manually retryable.
  state.availableInitialized = true;
  try {
    await fetch().timeout(const Duration(seconds: 14));
  } catch (_) {
    state.availableInitialized = false;
    state.loadingAvailable.value = false;
    rethrow;
  }
}

/// Called once from main's delayed startup work, never on tab changes/resume.
Future<void> checkExtensionUpdates(Future<void> appCheck) async {
  try {
    if (!_enabled) return;
    final manager = find<ExtensionManager>();
    final checked = <ItemType, ExtensionState>{};
    for (final type in ExtensionBrowserState.tabOrder) {
      if (!_enabled) return;
      try {
        final extension = manager[type];
        final state = extension.state(type);
        await CloudflareSolver.quietly(() async {
          await extension.initializeInstalled(type);
          if (!_enabled || manager[type] != extension) return;
          await prepareExtensionUpdates(state, () => extension.fetchExtension(type));
        }).timeout(const Duration(seconds: 26));
        if (!state.loadingAvailable.value) checked[type] = state;
      } catch (error) {
        logger('Extension check skipped for ${type.name}: ${error.runtimeType}',
            tag: 'EXTENSIONS');
      }
    }

    Map<ItemType, List<Source>> pending() {
      final groups = <ItemType, List<Source>>{};
      for (final entry in checked.entries) {
        final state = entry.value;
        if (manager[entry.key].state(entry.key) != state) continue;
        final updates = extensionUpdates(state.installed.value, state.selectedLanguages);
        if (updates.isNotEmpty) groups[entry.key] = updates;
      }
      return groups;
    }

    if (pending().isEmpty) return;
    await appCheck;
    // Never cover a player, deep link, lock screen or app update dialog.
    // Re-read the installed list before displaying, in case it changed.
    for (var i = 0; i < 120 && _enabled; i++) {
      final nav = appNavigator;
      final context = nav?.overlay?.context;
      if (nav != null && context != null && context.mounted && !nav.canPop() &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          !find<AppLock>().locked.value) {
        final groups = pending();
        if (groups.isEmpty) return;
        final choice = await showCustomBottomDialog<ItemType>(
          context,
          AppSheet(child: ExtensionUpdatePanel(groups: groups)),
        );
        if (choice != null && context.mounted && !nav.canPop()) {
          await navigateToPage<void>(context, ExtensionScreen(initialType: choice));
        }
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  } catch (error) {
    logger('Extension check skipped: ${error.runtimeType}', tag: 'EXTENSIONS');
  }
}

/// Uses the already-checked snapshot. No icons are fetched at launch.
class ExtensionUpdatePanel extends StatelessWidget {
  final Map<ItemType, List<Source>> groups;
  const ExtensionUpdatePanel({super.key, required this.groups});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final entries = ExtensionBrowserState.tabOrder
        .where((type) => groups[type]?.isNotEmpty ?? false)
        .toList();
    final total = entries.fold<int>(0, (sum, type) => sum + groups[type]!.length);
    final heading = total == 1 ? '1 update available' : '$total updates available';
    final accent = _accent(colors);
    return LayoutBuilder(builder: (context, bounds) {
      final compact = bounds.maxWidth < 344 ||
          MediaQuery.textScalerOf(context).scale(16) > 21;
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(compact ? 14 : 20, 0, compact ? 14 : 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(6, 2, 4, 18),
              child: Row(children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    label: 'Extensions, $heading',
                    excludeSemantics: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('EXTENSIONS', style: theme.textTheme.labelMedium?.copyWith(
                          color: accent,
                          fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.6,
                        )),
                        const SizedBox(height: 5),
                        Text(heading, style: theme.textTheme.titleLarge?.copyWith(
                          color: colors.onSurface, height: 1.18, letterSpacing: -0.5,
                          fontWeight: FontWeight.w700, fontSize: compact ? 21 : 23,
                        )),
                      ],
                    ),
                  ),
                ),
                if (!compact) const _UpdateMark(),
              ]),
            ),
            for (var i = 0; i < entries.length; i++)
              _CategoryRow(
                type: entries[i],
                sources: groups[entries[i]]!,
                radius: groupedRadius(i, entries.length),
                compact: compact,
                accent: accent,
              ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 48),
                foregroundColor: colors.onSurface,
                textStyle: theme.textTheme.labelLarge?.copyWith(
                  fontSize: 15, fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('Later'),
            ),
          ],
        ),
      );
    });
  }
}

// A few themes have very bright accents on a pale surface. Bring small
// labels closer to the theme's text color where needed.
Color _accent(ColorScheme colors) {
  final surface = colors.surfaceContainerHigh.computeLuminance();
  final primary = colors.primary.computeLuminance();
  final ratio = (primary + 0.05) / (surface + 0.05);
  return ratio >= 4.5 || ratio <= 1 / 4.5
      ? colors.primary
      : Color.lerp(colors.primary, colors.onSurface, 0.55)!;
}

class _CategoryRow extends StatelessWidget {
  final ItemType type;
  final List<Source> sources;
  final BorderRadius radius;
  final bool compact;
  final Color accent;
  const _CategoryRow({
    required this.type,
    required this.sources,
    required this.radius,
    required this.compact,
    required this.accent,
  });

  static String _name(Source source) {
    final name = source.name?.trim();
    if (name != null && name.isNotEmpty) return name;
    final id = source.id?.trim();
    return id == null || id.isEmpty ? 'Unnamed extension' : id;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (title, icon) = switch (type) {
      ItemType.anime => ('Anime', Icons.movie_filter_rounded),
      ItemType.manga => ('Manga', Icons.view_carousel_rounded),
      ItemType.novel => ('Novels', Icons.auto_stories_rounded),
    };
    final count = sources.length;
    final preview = sources.take(3).map(_name).join(' · ');
    final names = count > 3 ? '$preview · +${count - 3} more' : preview;
    void open() => Navigator.of(context).pop(type);
    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: open,
      label: '$title, $count ${count == 1 ? 'update' : 'updates'}. $names',
      hint: 'Review installed extensions',
      child: SheetTile(
        onTap: open,
        tinted: true,
        radius: radius,
        leading: compact ? null : Container(
          width: 44, height: 44,
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Icon(icon, color: accent, size: 23),
        ),
        title: Text(title, style: theme.textTheme.titleSmall?.copyWith(
          fontSize: 16, fontWeight: FontWeight.w700, color: colors.onSurface,
        )),
        subtitle: Text(names, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 13, height: 1.4,
            color: Color.lerp(colors.surfaceContainerHigh, colors.onSurface, 0.78),
          )),
        trailing: Padding(
          padding: const EdgeInsetsDirectional.only(start: 10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              alignment: Alignment.center,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text('$count', style: theme.textTheme.labelMedium?.copyWith(
                fontSize: 13, fontWeight: FontWeight.w700, color: accent,
              )),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 22,
                color: colors.onSurface.withValues(alpha: 0.64)),
          ]),
        ),
      ),
    );
  }
}

/// The puzzle piece and four-point sparkle echo the extension and app icons.
class _UpdateMark extends StatelessWidget {
  const _UpdateMark();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox(
        width: 78,
        height: 64,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              left: 10, top: 7,
              child: Transform.rotate(
                angle: -0.23,
                child: Icon(Icons.extension_rounded, color: scheme.primary, size: 51),
              ),
            ),
            Positioned(
              right: 5, top: 0,
              child: Icon(Icons.auto_awesome_rounded, color: scheme.primary, size: 19),
            ),
            Positioned(
              right: 9, bottom: 0,
              child: Container(
                width: 29, height: 29,
                decoration: BoxDecoration(
                  color: scheme.onSurface,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.surfaceContainerHigh, width: 2.5),
                ),
                child: Icon(Icons.arrow_downward_rounded,
                    size: 17, color: scheme.surface),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
