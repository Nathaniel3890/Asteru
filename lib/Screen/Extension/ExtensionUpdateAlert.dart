import 'dart:async';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:flutter/material.dart';

import '../../Core/Offline/OfflineGate.dart';
import '../../Core/Preferences/PrefManager.dart';
import '../../Core/Security/AppLock.dart';
import '../../Core/State/State.dart';
import '../../Logger.dart';
import '../../Utils/Functions/NavigateToScreen.dart';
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
        final choice = await showDialog<ItemType>(
          context: context,
          builder: (_) => ExtensionUpdateDialog(groups: groups),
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

class ExtensionUpdateDialog extends StatelessWidget {
  final Map<ItemType, List<Source>> groups;
  const ExtensionUpdateDialog({super.key, required this.groups});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      scrollable: true,
      backgroundColor: colors.surface.withAlpha(255),
      icon: Icon(Icons.system_update_alt_rounded, color: colors.primary),
      title: const Text('Extension updates available'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final entry in groups.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${entry.key} (${entry.value.length})'),
              subtitle: Text(entry.value.map((s) => s.name ?? s.id ?? '').join(', '),
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).pop(entry.key),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(),
            child: const Text('Later')),
      ],
    );
  }
}
