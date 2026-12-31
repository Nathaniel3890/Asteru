import 'package:flutter/material.dart';
import '../../Core/Preferences/Pref.dart';
import '../../Core/Services/MediaService.dart';
import '../../Core/Services/SectionTitles.dart';
import '../Detail/Watch/Data/WatchPrefs.dart';

enum HomeDensity {
  compact('Compact', 92, 12),
  comfortable('Comfortable', 108, 16),
  spacious('Spacious', 132, 22);

  final String label;
  final double width;
  final double gap;
  const HomeDensity(this.label, this.width, this.gap);
}

const upNext = 'Up Next';
const friends = 'Friend Stories';
const airing = 'Airing Today';
const catchUp = 'Catch Up';
const spotlight = 'Seasonal Spotlight';
const coming = 'Coming Soon';
const similar = 'Because You Watched';
const social = 'Friends Are Watching';
const recent = 'Recently Updated';
const watching = 'Continue Watching';
const reading = 'Continue Reading';

// An ordered list, independent of the provider's query options. A missing
// tracker section can come back when the user re-enables its data source.
Map<String, bool> homeOrder(Iterable<String> defaults, Map<String, bool> saved) {
  final known = defaults.toSet();
  return {
    for (final key in saved.keys)
      if (known.contains(key)) key: saved[key]!,
    for (final key in known)
      if (!saved.containsKey(key)) key: true,
  };
}

class HomeLayout {
  final MediaService service;
  HomeLayout(this.service);

  String get _key => 'home/v2/${service.id}/${service.auth?.user.value?.id ?? "local"}';

  Pref<HomeDensity> get density => enumPref(
    '$_key/density', HomeDensity.comfortable, HomeDensity.values, PrefLocation.OTHER,
  );
  Pref<Map<String, bool>> get sections => Pref<Map<String, bool>>.coded(
    '$_key/sections', const {}, PrefLocation.OTHER,
    encode: (items) => [for (final e in items.entries) [e.key, e.value]],
    decode: (raw) => {
      if (raw is List)
        for (final e in raw)
          if (e is List && e.length == 2 && e.first is String)
            e.first as String: e.last == true,
    },
  );

  bool get stories => service.isLoggedIn && (service.socialView?.hasStories ?? false);
  List<String> defaults(Iterable<String> titles) => <String>{
    upNext,
    if (stories) friends,
    if (service.hasVideo) watching,
    if (service.id == 'anilist') airing,
    if (service.hasReading) reading,
    catchUp,
    if (service.seasonalView != null) ...[spotlight, coming],
    if (service.id == 'anilist' && service.isLoggedIn) similar,
    if (stories) social,
    recent,
    ...titles,
  }.toList();

  Map<String, bool> current(Iterable<String> titles) {
    final values = homeOrder(defaults(titles), sections.rx.value);
    values[upNext] = watchResumeShelfPref.rx.value;
    if (stories) values[friends] = service.homeView.storiesPref?.rx.value ?? values[friends]!;
    return values;
  }

  Future<void> edit(BuildContext context, Iterable<String> titles) async {
    final options = current(titles);
    final original = sections.value;
    final size = density.value;
    final result = await showModalBottomSheet<(Map<String, bool>, HomeDensity)>(
      context: context, useSafeArea: true, isScrollControlled: true,
      showDragHandle: true, backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      builder: (_) => _Editor(options, defaults(titles), size),
    );
    if (result == null || !context.mounted) return;
    final (next, mode) = result;
    if (mode != size) density.rx.value = mode;
    if (next[upNext] != options[upNext]) watchResumeShelfPref.rx.value = next[upNext]!;
    if (stories && next.containsKey(friends) && next[friends] != options[friends]) {
      service.homeView.storiesPref?.rx.value = next[friends]!;
    }
    sections.rx.value = {
      ...next,
      for (final e in original.entries)
        if (!next.containsKey(e.key)) e.key: e.value,
    };
  }
}

class _Editor extends StatefulWidget {
  final Map<String, bool> options;
  final List<String> defaults;
  final HomeDensity size;
  const _Editor(this.options, this.defaults, this.size);
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final keys = widget.options.keys.toList();
  late final enabled = {...widget.options};
  late HomeDensity size = widget.size;

  void move(int from, int to) => setState(() {
    final name = keys.removeAt(from);
    keys.insert(to, name);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(top: false, child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .79,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Customize Home', style: theme.textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800))),
            TextButton(onPressed: () => Navigator.pop(context,
              ({for (final name in keys) name: enabled[name]!}, size)), child: const Text('Done')),
          ]),
          const SizedBox(height: 12),
          Text('Display density', style: theme.textTheme.titleSmall),
          const SizedBox(height: 10),
          SegmentedButton<HomeDensity>(
            expandedInsets: EdgeInsets.zero, showSelectedIcon: false,
            style: SegmentedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
            segments: [for (final d in HomeDensity.values)
              ButtonSegment(value: d, label: FittedBox(child: Text(d.label)))],
            selected: {size}, onSelectionChanged: (v) => setState(() => size = v.single),
          ),
          Row(children: [
            Text('Sections', style: theme.textTheme.titleSmall),
            const Spacer(),
            TextButton(onPressed: () => setState(() {
              keys..clear()..addAll(widget.defaults);
            }), child: const Text('Reset order')),
          ]),
          Expanded(child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            itemCount: keys.length,
            onReorder: (from, to) => move(from, to > from ? to - 1 : to),
            itemBuilder: (context, i) {
              final name = keys[i];
              return Material(
                key: ValueKey(name),
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(i == 0 ? 20 : 3),
                  bottom: Radius.circular(i == keys.length - 1 ? 20 : 3),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsetsDirectional.only(start: 6, end: 12),
                  leading: ReorderableDragStartListener(index: i,
                    child: const SizedBox.square(dimension: 42, child: Icon(Icons.drag_handle_rounded))),
                  title: Text(sectionLabel(name), style: theme.textTheme.titleSmall),
                  onTap: () => setState(() => enabled[name] = !enabled[name]!),
                  trailing: Switch(value: enabled[name]!,
                    onChanged: (v) => setState(() => enabled[name] = v)),
                ),
              );
            },
          )),
        ]),
      ),
    ));
  }
}
