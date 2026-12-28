import 'package:flutter/material.dart';

import '../../../Api/Services/Anilist/Widgets/FollowersShelf.dart';
import '../../../Core/Preferences/Pref.dart';
import '../../../Core/Services/Screens/ScreenWidget.dart';
import '../../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../Review/ReviewsShelf.dart';
import 'DetailRelated.dart';
import 'DetailStats.dart';
import 'MediaThreads.dart';
import 'StaleNotice.dart';

enum InfoBlock {
  stats('Statistics'), synopsis('Synopsis'), trailers('Trailers'),
  details('Details'), community('Community'), names('Names'),
  synonyms('Synonyms'), following('Following'), genres('Genres'), tags('Tags'),
  related('Related titles and news'), background('Background'), themes('Themes'),
  reviews('Reviews'), threads('Threads'), links('External links'), rankings('Rankings'),
  characters('Characters'), staff('Staff'), relations('Relations'),
  recommendations('Recommendations'), other('Other sections');

  final String label;
  const InfoBlock(this.label);
}

Pref<String> infoPreference(bool anime) => anime
    ? const Pref('animeInfoLayout', '', PrefLocation.COMMON)
    : const Pref('mangaInfoLayout', '', PrefLocation.COMMON);

class InfoLayout {
  final List<InfoBlock> order;
  final Set<InfoBlock> hidden;

  InfoLayout(this.order, this.hidden);

  factory InfoLayout.decode(String raw, {required bool anime}) {
    final byName = {for (final block in InfoBlock.values)
      if (anime || block != InfoBlock.themes) block.name: block};
    final hidden = <InfoBlock>{};
    final order = <InfoBlock>[];
    for (final item in raw.split(',')) {
      final off = item.startsWith('-');
      final block = byName.remove(off ? item.substring(1) : item);
      if (block == null) continue;
      order.add(block);
      if (off) hidden.add(block);
    }
    return InfoLayout([...order, ...byName.values], hidden);
  }

  String encode() => order.map((b) => hidden.contains(b) ? '-${b.name}' : b.name).join(',');

  List<T> arrange<T>(List<(InfoBlock?, T)> entries, {bool original = false}) {
    if (original) return [for (final (_, value) in entries) value];
    return [
      // System notices (e.g. cached data) always stay visible.
      for (final (block, value) in entries) if (block == null) value,
      for (final key in order)
        if (!hidden.contains(key))
          for (final (block, value) in entries) if (block == key) value,
    ];
  }
}

InfoBlock? infoBlock(ScreenWidget item) {
  final extra = item.widget;
  if (extra is StaleNotice) return null;
  if (extra is DetailStats) return InfoBlock.stats;
  if (extra is DetailRelated) return InfoBlock.related;
  if (extra is MediaThreads) return InfoBlock.threads;
  if (extra is ReviewsShelf) return InfoBlock.reviews;
  if (extra is FollowersShelf) return InfoBlock.following;
  final title = item.title;
  if (title == getString.synopsis || title == 'Synopsis') return InfoBlock.synopsis;
  if (title == getString.details) return InfoBlock.details;
  if (title == getString.community) return InfoBlock.community;
  if (title == getString.background) return InfoBlock.background;
  if (title == getString.genres || title == 'Genres') return InfoBlock.genres;
  if (title == getString.tags) return InfoBlock.tags;
  if (title == getString.links || title == 'External Links') return InfoBlock.links;
  if (title == getString.characters) return InfoBlock.characters;
  if (title == getString.staff) return InfoBlock.staff;
  if (title == getString.relations) return InfoBlock.relations;
  if (title == getString.recommendations) return InfoBlock.recommendations;
  return switch (title) {
    'Names' => InfoBlock.names,
    'Synonyms' => InfoBlock.synonyms,
    'Rankings' => InfoBlock.rankings,
    _ => InfoBlock.other,
  };
}

Future<String?> editInfoLayout(BuildContext context, bool anime, String original) {
  var draft = InfoLayout.decode(original, anime: anime);
  var reset = original.isEmpty;
  return showModalBottomSheet<String>(
    context: context, useSafeArea: true, isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface.withAlpha(255),
    showDragHandle: true,
    builder: (_) => StatefulBuilder(builder: (ctx, update) {
      final order = draft.order;
      return SafeArea(child: FractionallySizedBox(heightFactor: .86, child: Column(children: [
        ListTile(
          title: Text(anime ? 'Anime Info layout' : 'Manga Info layout',
              style: Theme.of(ctx).textTheme.titleLarge),
          subtitle: const Text('Drag to reorder. Tap the eye to hide a section. Sections appear when data is available.'),
        ),
        const Divider(),
        Expanded(child: ReorderableListView.builder(
          buildDefaultDragHandles: false,
          itemCount: order.length,
          onReorder: (from, to) => update(() {
            final block = order.removeAt(from);
            order.insert(to > from ? to - 1 : to, block);
            reset = false;
          }),
          itemBuilder: (_, i) {
            final block = order[i];
            final off = draft.hidden.contains(block);
            void toggle() => update(() {
              if (off) {
                draft.hidden.remove(block);
              } else {
                draft.hidden.add(block);
              }
              reset = false;
            });
            return ListTile(
              key: ValueKey(block),
              leading: IconButton(tooltip: off ? 'Show ${block.label}' : 'Hide ${block.label}',
                icon: Icon(off ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                onPressed: toggle),
              title: Text(block.label, style: TextStyle(
                  color: off ? Theme.of(ctx).disabledColor : null)),
              onTap: toggle,
              trailing: ReorderableDragStartListener(index: i, child: const SizedBox.square(
                  dimension: 48, child: Icon(Icons.drag_handle_rounded))),
            );
          },
        )),
        const Divider(),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(children: [
            TextButton(onPressed: () => update(() {
              draft = InfoLayout.decode('', anime: anime);
              reset = true;
            }), child: const Text('Reset')),
            const Spacer(),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: draft.hidden.length == order.length ? null :
                  () => Navigator.pop(ctx, reset ? '' : draft.encode()),
              child: const Text('Save')),
          ])),
      ])));
    }),
  );
}
