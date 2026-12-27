import '../../../../Core/Services/Api/IdMapper.dart';
import '../../../../Core/Services/MediaService.dart' show MediaService;
import '../../../../Core/Services/Model/Media.dart';
import 'dart:async';

import '../../../../Logger.dart';
import '../../../../Utils/Lru.dart';
import '../../../../Core/Preferences/PrefManager.dart';
import 'EpisodeMeta.dart';
import 'Providers/AniListEpisodes.dart';
import 'Providers/AniZip.dart';
import 'Providers/Kitsu.dart';
import 'Providers/Simkl.dart';
import 'Providers/Tenrai.dart';

const watchMetaOrderPref = Pref<List<String>>('watchMetaOrder', [
  'anizip',
  'kitsu',
  'simkl',
  'anilist',
  'tenrai',
], PrefLocation.OTHER);

const watchMetaDisabledPref = Pref<List<String>>(
  'watchMetaDisabled',
  [],
  PrefLocation.OTHER,
);

class EpisodeMetaService {
  EpisodeMetaService._();

  static final providers = <EpisodeMetaProvider>[
    AniZipProvider(),
    KitsuEpisodesProvider(),
    SimklEpisodesProvider(),
    AniListEpisodesProvider(),
    TenraiProvider(),
  ];

  static final _cache = Lru<String, (DateTime, Map<String, EpisodeMeta>)>(90);
  static final _pending = <String, Future<Map<String, EpisodeMeta>>>{};
  static int _generation = 0;

  static List<EpisodeMetaProvider> ordered() {
    final order = watchMetaOrderPref.rx.value;
    final rank = {for (final (i, id) in order.indexed) id: i};
    return [
      ...providers,
    ]..sort((a, b) => (rank[a.id] ?? 1 << 20).compareTo(rank[b.id] ?? 1 << 20));
  }

  static bool enabled(String id) =>
      !watchMetaDisabledPref.rx.value.contains(id);

  static void setEnabled(String id, bool on) {
    final off = watchMetaDisabledPref.rx.value.toSet();
    on ? off.remove(id) : off.add(id);
    watchMetaDisabledPref.rx.value = off.toList();
  }

  static void setOrder(List<String> ids) => watchMetaOrderPref.rx.value = ids;

  static void clearCache() {
    _generation++;
    _pending.clear();
    _cache.clear();
  }

  static Stream<Map<String, EpisodeMeta>> forTitle(
    MediaService service, Media title, {String? only}
  ) {
    if (only == 'auto') only = null;
    final active = ordered()
        .where((p) => only == null ? enabled(p.id) : p.id == only)
        .toList();
    return loadProviders(
      IdMapper.available(service, title), active,
      expand: () => IdMapper.resolve(service, title),
    );
  }

  static Future<Map<String, EpisodeMeta>> _fetch(
    EpisodeMetaProvider provider, MetaIds ids,
  ) {
    final key = '${provider.id}/${ids.anilist}/${ids.mal}/${ids.kitsu}/${ids.simkl}';
    final hit = _cache[key];
    if (hit != null &&
        DateTime.now().difference(hit.$1) < const Duration(minutes: 30)) {
      return Future.value(hit.$2);
    }
    final epoch = _generation;
    return _pending[key] ??= Future.sync(() => provider.fetch(ids.copy()))
        .timeout(const Duration(seconds: 18)).then((found) {
          if (epoch == _generation && found.isNotEmpty) {
            _cache[key] = (DateTime.now(), found);
          }
          return found;
        }).whenComplete(() {
          if (epoch == _generation) _pending.remove(key);
        });
  }

  // Start supported sources immediately. Only providers missing an ID wait
  // for mapping. Coalesce completions before rebuilding long episode lists.
  static Stream<Map<String, EpisodeMeta>> loadProviders(
    MetaIds initial, List<EpisodeMetaProvider> active, {
    required Future<MetaIds> Function() expand,
    Duration window = const Duration(milliseconds: 90),
  }) {
    if (!initial.anime || active.isEmpty) return const Stream.empty();
    final results = <String, Map<String, EpisodeMeta>>{};
    final order = active.map((p) => p.id).toList();
    Future<MetaIds>? mapped;
    Timer? timer;
    var cancelled = false;
    var dirty = false;
    late final StreamController<Map<String, EpisodeMeta>> controller;
    void flush() {
      timer?.cancel();
      timer = null;
      if (cancelled || !dirty) return;
      dirty = false;
      controller.add(merge(results, order));
    }

    Future<void> load(EpisodeMetaProvider provider) async {
      try {
        final ids = provider.supports(initial) ? initial :
            await (mapped ??= expand().timeout(const Duration(seconds: 12)));
        if (cancelled || !provider.supports(ids)) return;
        final found = await _fetch(provider, ids);
        if (cancelled || found.isEmpty) return;
        results[provider.id] = found;
        dirty = true;
        timer ??= Timer(window, flush);
      } catch (e) {
        logger('Watch ${provider.id} failed: $e',
            logLevel: LogLevel.error, tag: 'WATCH');
      }
    }

    controller = StreamController<Map<String, EpisodeMeta>>(
      onListen: () {
        unawaited(Future.wait(active.map(load)).then((_) {
          flush();
          unawaited(controller.close());
        }));
      },
      onCancel: () {
        cancelled = true;
        timer?.cancel();
      },
    );
    return controller.stream;
  }

  static Map<String, EpisodeMeta> merge(
    Map<String, Map<String, EpisodeMeta>> results, List<String> order,
  ) {
    final out = <String, EpisodeMeta>{};
    String? clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    for (final id in order) {
      final source = results[id];
      if (source == null) continue;
      for (final entry in source.entries) {
        final key = episodeKey(entry.key);
        final ep = entry.value;
        final meta = out.putIfAbsent(key, () => EpisodeMeta(number: key));
        meta
          ..title ??= clean(ep.title)
          ..description ??= clean(ep.description)
          ..thumbnail ??= clean(ep.thumbnail)
          ..filler ??= ep.filler
          ..recap ??= ep.recap
          ..aired ??= ep.aired
          ..runtime ??= ep.runtime
          ..rating ??= ep.rating;
      }
    }
    return out;
  }
}
