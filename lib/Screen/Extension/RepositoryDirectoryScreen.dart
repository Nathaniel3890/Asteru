import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart'
    show Extension, ItemType, Repo, RepoException;
import 'package:flutter/material.dart';

import '../../Core/State/State.dart' show findBuilt;
import '../../Utils/Functions/NavigateToScreen.dart';
import '../../Utils/Functions/RefreshController.dart';
import 'Data/RepositoryCatalog.dart';
import 'Data/RepositoryDirectory.dart';
import 'ExtensionBrowserState.dart';
import 'Widgets/PluginInstallSheet.dart';

Future<void> openRepositoryDirectory(
  BuildContext context, ExtensionBrowserState browser, ItemType initial,
) async {
  final result = await navigateToPage<ItemType>(
    context, RepositoryDirectoryScreen(browser: browser, initial: initial),
  );
  if (result == null || !browser.mounted) return;
  browser.textController.clear();
  browser.onSearchChanged('');
  browser.tabs.animateTo(ExtensionBrowserState.installedIndex(result) + 1);
}

class RepositoryDirectoryScreen extends StatefulWidget {
  final ExtensionBrowserState browser;
  final ItemType initial;
  const RepositoryDirectoryScreen({super.key, required this.browser, required this.initial});

  @override
  State<RepositoryDirectoryScreen> createState() => _DirectoryState();
}

class _DirectoryState extends State<RepositoryDirectoryScreen> {
  final _directory = RepositoryDirectory();
  final _saved = <(String, ItemType), List<Repo>>{};
  late ItemType? _type = widget.initial;
  String _query = '';
  bool _refreshing = false;
  String? _busy;

  @override
  void initState() {
    super.initState();
    _refresh(initial: true);
  }

  Future<void> _refresh({bool initial = false}) async {
    if (_refreshing || _busy != null) return;
    setState(() => _refreshing = true);
    if (initial) {
      await _directory.restore();
      if (!mounted) return;
      setState(() {});
    }
    final previous = _directory.listings.map((e) => e.key).toSet();
    await _directory.refresh(force: !initial);
    if (!mounted) return;
    setState(() => _refreshing = false);
    if (!initial && _directory.failed.isEmpty) {
      final count = _directory.listings.where((e) => !previous.contains(e.key)).length;
      _notice(count == 0 ? 'Directory up to date' : 'New repositories found · $count');
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Extension? _service(RepositoryListing item) => widget.browser.manager.managers
      .where((m) => m.id == item.manager && m.supports(item.type)).firstOrNull;

  Repo? _existing(Extension service, RepositoryListing item) {
    final values = _saved.putIfAbsent(
        (item.manager, item.type), () => service.loadRepos(item.type));
    final url = savedDirectoryUrl(item, values.map((e) => e.url));
    return values.where((e) => e.url == url).firstOrNull;
  }

  Future<void> _open(RepositoryListing item, Extension service, Repo? existing) async {
    if (_busy != null) return;
    final manager = widget.browser.manager;
    final type = item.type;
    final switching = manager[type] != service;
    final plugin = service.plugin;
    final needsPlugin = plugin != null && !plugin.installed.value;
    if (existing == null || switching || needsPlugin) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(existing == null ? 'Add ${item.name}?' : 'Open ${item.name}?'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${repositoryKindName(type)} · ${service.name} · ${item.origin}'),
              const SizedBox(height: 12),
              SelectableText(item.url, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 16),
              if (switching)
                Text('This changes the ${type.name} manager from '
                    '${manager[type].name} to ${service.name}. Your other repositories stay saved.'),
              if (needsPlugin)
                Text('You’ll be asked to install the ${service.name} plugin first.'),
              const SizedBox(height: 8),
              const Text('Only use repositories you trust. You choose which third-party extensions to install separately.'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true),
                child: Text(existing == null ? 'Add & view' : 'Switch & view')),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }
    setState(() => _busy = item.key);
    try {
      if (plugin != null && !plugin.installed.value) {
        await showInstallDialog(context, plugin, service.name, icon: service.icon);
        if (!mounted || !plugin.installed.value) return;
      }
      if (!await service.ensureInitialized()) {
        if (mounted) _notice('Could not start ${service.name}. Check the extension manager.');
        return;
      }
      if (service.state(type).loadingRepo.value) {
        if (mounted) _notice('Another repository is loading. Try again shortly.');
        return;
      }
      await service.initializeInstalled(type);
      if (!mounted) return;
      if (existing == null) {
        await service.addRepo(item.url, type).drain<void>();
      } else {
        await service.selectRepo(existing, type);
      }
      if (!mounted) return;
      if (switching) {
        final error = await manager.switchManager(type, service.id);
        if (error != null) throw StateError(error);
        findBuilt<RefreshController>()?.all();
      }
      if (mounted) Navigator.of(context).pop(type);
    } on RepoException catch (e) {
      if (mounted) _notice(e.toString());
    } catch (_) {
      if (mounted) _notice('Could not open ${item.name}. Check your connection or try another repository.');
    } finally {
      _saved.clear();
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final failed = _directory.failed.map((e) => e.label).join(' and ');
    final results = _directory.listings.where((item) =>
        (_type == null || _type == item.type) && item.matches(_query) && _service(item) != null)
        .toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return PopScope<ItemType>(
      canPop: _busy == null,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Repository directory'),
          actions: [
            IconButton(
              tooltip: 'Refresh repositories',
              onPressed: _refreshing || _busy != null ? null : () => _refresh(),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(children: [
            SizedBox(height: 3, child: _refreshing || _busy != null
                ? const LinearProgressIndicator() : null),
            Expanded(child: RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  TextField(
                    enabled: _busy == null,
                    onChanged: (s) => setState(() => _query = s),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: 'Search name or manager',
                      filled: true,
                      border: OutlineInputBorder(borderSide: BorderSide.none,
                          borderRadius: BorderRadius.circular(22)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(spacing: 6, children: [
                    for (final type in <ItemType?>[null, ...repositoryKinds])
                      ChoiceChip(
                        label: Text(type == null ? 'All' : repositoryKindName(type)),
                        showCheckmark: false,
                        selected: _type == type,
                        onSelected: _busy != null ? null : (_) => setState(() => _type = type),
                      ),
                  ]),
                  const SizedBox(height: 12),
                  Text('Third-party repositories · ${results.length}', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text('Extensions Hub and community listings refresh when you open this page after 12 hours. Pull down to check now.',
                      style: theme.textTheme.bodySmall),
                  if (failed.isNotEmpty && !_refreshing)
                    TextButton.icon(
                      onPressed: _busy != null ? null : () => _refresh(),
                      icon: const Icon(Icons.cloud_off_rounded),
                      label: Text('Couldn’t refresh $failed. Using saved listings. Retry'),
                    ),
                  const SizedBox(height: 12),
                  if (results.isEmpty && !_refreshing)
                    const Padding(padding: EdgeInsets.symmetric(vertical: 40),
                        child: Text('No matches. Try All or clear your search.', textAlign: TextAlign.center)),
                  for (final item in results) _tile(item, theme),
                ],
              ),
            )),
          ]),
        ),
      ),
    );
  }

  Widget _tile(RepositoryListing item, ThemeData theme) {
    final service = _service(item)!;
    final saved = _existing(service, item);
    final open = _busy == null ? () => _open(item, service, saved) : null;
    return Card(
      key: ValueKey(item.key),
      elevation: 0,
      color: theme.colorScheme.surfaceContainer,
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        onTap: open,
        title: Text(item.name, style: theme.textTheme.titleMedium),
        subtitle: Text('${repositoryKindName(item.type)} · ${item.managerLabel}\n${item.project}'),
        trailing: _busy == item.key
            ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
            : saved == null
                ? FilledButton.tonal(onPressed: open, child: const Text('Add'))
                : TextButton.icon(onPressed: open, icon: const Icon(Icons.check_rounded, size: 16),
                    label: const Text('Open')),
      ),
    );
  }
}
