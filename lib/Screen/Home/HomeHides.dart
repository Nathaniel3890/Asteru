import 'package:flutter/material.dart';

import '../../Core/Preferences/Pref.dart';
import '../../Core/Services/MediaService.dart';
import '../../Core/Services/Model/Media.dart';
import '../../Utils/Functions/SnackBar.dart';
import '../Detail/Watch/Data/Media/ResumeStore.dart';

/// A Home preference only. Neither tracker privacy nor resume data is edited.
class HomeHides {
  final Pref<Set<String>> pref;

  HomeHides(String service, int? user)
      : pref = Pref<Set<String>>.coded(
          'homeHidden/v1/$service/${user ?? "local"}',
          const <String>{},
          PrefLocation.OTHER,
          encode: (keys) => keys.toList(),
          decode: (raw) => raw is List ? raw.whereType<String>().toSet() : <String>{},
        );

  factory HomeHides.forService(MediaService service) =>
      HomeHides(service.id, service.auth?.user.value?.id);

  static String key(Media m) => '${m.isAnime ? "video" : "read"}/${m.id}';

  static String resumeKey(ResumeEntry e) =>
      '${e.kind == ResumeKind.watch ? "video" : "read"}/${e.mediaId}';

  // An item can disappear from seasonal or social results before it is
  // restored. Keep only enough public metadata to render its reveal card.
  Pref<Map<String, Media>> get snapshots => Pref<Map<String, Media>>.coded(
    '${pref.key}/cards', const {}, PrefLocation.OTHER,
    encode: (map) => [for (final m in map.values) {
      'id': m.id, 'shareLink': m.shareLink, 'name': m.mainName, 'cover': m.cover,
      'format': m.format, 'isAdult': m.isAdult, if (m.isAnime) 'anime': <String, dynamic>{} else 'manga': <String, dynamic>{},
    }],
    decode: (raw) {
      final cards = <String, Media>{};
      if (raw is List) {
        for (final row in raw.whereType<Map>()) {
          if (row['id'] is! String || row['shareLink'] is! String) continue;
          final m = Media.fromJson(Map<String, dynamic>.from(row));
          cards[key(m)] = m;
        }
      }
      return cards;
    },
  );

  bool contains(Media m) => pref.rx.value.contains(key(m));

  void setHidden(Media m, bool hide) {
    final next = {...pref.rx.value};
    if (hide) {
      next.add(key(m));
    } else {
      next.remove(key(m));
    }
    final cards = {...snapshots.rx.value};
    if (hide && !m.isListPrivate) {
      cards[key(m)] = m;
    } else {
      cards.remove(key(m));
    }
    snapshots.rx.value = cards;
    pref.rx.value = next;
  }
}

const hiddenHomeTitle = 'Hidden from Home';

bool isContinueTitle(String title) {
  final name = title.startsWith(localSectionPrefix)
      ? title.substring(localSectionPrefix.length)
      : title;
  final base = name.split(' · ').first;
  return base == 'Continue Watching' || base == 'Continue Reading';
}

/// Filter *after* cache or network delivery so an old snapshot can never
/// briefly reintroduce a hidden card. Keep the source lists for instant undo.
List<ScreenWidget> homeRows(
  List<ScreenWidget> source,
  Set<String> keys, {
  Iterable<Media> resume = const [],
  bool mergePrivate = false,
}) {
  if (keys.isEmpty && !mergePrivate) return source;
  final hidden = <String, Media>{};
  final rows = <ScreenWidget>[];
  for (final item in source) {
    if (!item.isMedia) {
      rows.add(item);
      continue;
    }
    final title = item.title!;
    final private = mergePrivate && title == kHiddenMediaTitle;
    final media = item.media!;
    if (!private && (keys.isEmpty || !media.any((m) => keys.contains(HomeHides.key(m))))) {
      rows.add(item);
      continue;
    }
    final visible = <Media>[];
    for (final m in media) {
      final id = HomeHides.key(m);
      if (private || keys.contains(id)) {
        hidden[id] = m;
      } else {
        visible.add(m);
      }
    }
    if (!private && (visible.isNotEmpty || isContinueTitle(title))) {
      rows.add(ScreenWidget.media(title, visible, sectionType: item.sectionType));
    }
  }
  for (final m in resume) {
    final id = HomeHides.key(m);
    if (keys.contains(id)) hidden.putIfAbsent(id, () => m);
  }
  if (hidden.isEmpty) return source;
  // Keep an accessible heading even when the last visible title was hidden.
  if (!rows.any((r) => r.isMedia && !r.isCarousel)) {
    rows.add(ScreenWidget.media(
      hidden.values.any((m) => m.isAnime) ? 'Continue Watching' : 'Continue Reading',
      const [],
    ));
  }
  rows.add(ScreenWidget.media(
    mergePrivate ? kHiddenMediaTitle : hiddenHomeTitle,
    hidden.values.toList(),
  ));
  return rows;
}

class HomeHideAction extends StatelessWidget {
  final HomeHides hides;
  final Media media;
  const HomeHideAction({super.key, required this.hides, required this.media});

  @override
  Widget build(BuildContext context) {
    final hidden = hides.contains(media);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
        label: Text(hidden ? 'Show on Home' : 'Hide from Home'),
        onPressed: () {
          hides.setHidden(media, !hidden);
          Navigator.of(context).pop();
          snackString(hidden
              ? 'Shown on Home'
              : 'Hidden. Hold Continue Watching or Continue Reading to reveal.');
        },
      ),
    );
  }
}
