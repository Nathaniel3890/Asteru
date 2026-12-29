import '../../../Utils/Lru.dart';
import '../../NetworkManager/NetworkManager.dart';
import '../../State/State.dart';

class ThemeVideo {
  final String link;
  final int resolution;
  final bool subbed;
  final int? version;
  final bool spoiler;
  final bool clean;
  final String? source;
  final String? tags;
  final String? audio;

  const ThemeVideo({
    required this.link,
    this.resolution = 0,
    this.subbed = false,
    this.version,
    this.spoiler = false,
    this.clean = false,
    this.source,
    this.tags,
    this.audio,
  });

  String get label {
    final parts = <String>[
      if (version != null) 'v$version',
      if (subbed) 'Subbed',
      if (spoiler) 'Spoiler',
      if (resolution > 0) '${resolution}p',
      if (clean) 'NC',
      if (source != null && source!.isNotEmpty) source!,
    ];
    return parts.join(' · ');
  }
}

class ThemeEntry {
  final String? episodes;
  final bool nsfw;
  final bool spoiler;
  final List<ThemeVideo> videos;

  const ThemeEntry({
    this.episodes,
    this.nsfw = false,
    this.spoiler = false,
    this.videos = const [],
  });
}

class AnimeTheme {
  final String type;
  final String slug;
  final String title;
  final List<String> artists;
  final String nativeTitle;
  final String nativeArtist;
  final int? appleResourceId;
  final List<ThemeEntry> entries;

  const AnimeTheme({
    required this.type,
    required this.slug,
    required this.title,
    this.artists = const [],
    this.nativeTitle = '',
    this.nativeArtist = '',
    this.appleResourceId,
    this.entries = const [],
  });

  bool get isOpening => type.toUpperCase() == 'OP';

  String? get audioTrack => videos.map((v) => v.audio)
      .whereType<String>().where((url) => url.trim().isNotEmpty).firstOrNull;

  String get episodes {
    final all = [
      for (final e in entries)
        if (e.episodes != null && e.episodes!.isNotEmpty) e.episodes!,
    ];
    return all.toSet().join(', ');
  }

  ThemeVideo? get best {
    ThemeVideo? pick;
    for (final entry in entries) {
      for (final v in entry.videos) {
        if (pick == null || _rank(v) > _rank(pick)) pick = v;
      }
    }
    return pick;
  }

  List<ThemeVideo> get videos =>
      [for (final e in entries) ...e.videos]
        ..sort((a, b) => _rank(b).compareTo(_rank(a)));

  static int _rank(ThemeVideo v) => v.resolution + (v.clean ? 5 : 0) -
      (v.spoiler ? 100000 : 0);
}

class AnimeThemesResult {
  final String name;
  final String slug;
  final List<AnimeTheme> themes;

  const AnimeThemesResult({
    required this.name,
    required this.slug,
    required this.themes,
  });

  String get page => 'https://animethemes.moe/anime/$slug';
}

int? _appleId(Object? resources) {
  if (resources is! List) return null;
  for (final row in resources.whereType<Map>()) {
    final link = Uri.tryParse(row['link']?.toString() ?? '');
    if (link == null || link.scheme != 'https' || link.host != 'music.apple.com') continue;
    final path = link.pathSegments;
    if (path.length < 3 || !const {'album', 'song'}.contains(path[1])) continue;
    final id = int.tryParse(link.queryParameters['i'] ?? path.last);
    if (id != null && id > 0) return id;
  }
  return null;
}

String _text(Object? v) => v is String ? v.trim() : '';

String? _mediaLink(Map row, String host) {
  final value = _text(row['link']);
  final uri = Uri.tryParse(value);
  if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty &&
      uri.userInfo.isEmpty) return uri.toString();
  final file = _text(row['basename']);
  if (file.isEmpty || file.contains('/') || file == '..' || file == '.') return null;
  return Uri.https(host, '/$file').toString();
}

List _rows(Object? v) => v is List ? v : const [];

AnimeThemesResult? parseAnimeThemes(Map<String, dynamic> json) {
  final data = json['data'];
  final list = _rows(data is Map ? data['findAnimeByExternalSite'] : json['anime']);
  if (list.isEmpty || list.first is! Map) return null;
  final anime = list.first as Map;
  final themes = <AnimeTheme>[];
  for (final t in _rows(anime['animethemes']).whereType<Map>()) {
    final kind = _text(t['type']).toUpperCase();
    if (kind != 'OP' && kind != 'ED') continue;
    final song = t['song'] is Map ? t['song'] as Map : const {};
    final name = song['title'];
    final primary = _text(name is Map ? name['romaji'] : name);
    final native = _text(name is Map ? name['native'] : song['title_native']);
    final title = primary.isEmpty ? native : primary;
    final artists = <String>{};
    final nativeArtists = <String>{};
    for (final row in [..._rows(song['artists']), ..._rows(song['performances'])].whereType<Map>()) {
      final artist = row['artist'] is Map ? row['artist'] as Map : row;
      final n = artist['name'];
      final label = _text(n is Map ? n['main'] : n);
      final local = _text(n is Map ? n['native'] : artist['name_native']);
      if (label.isNotEmpty || local.isNotEmpty) {
        artists.add(label.isEmpty ? local : label);
        nativeArtists.add(local.isEmpty ? label : local);
      }
    }
    final entries = <ThemeEntry>[];
    final seen = <String>{};
    for (final e in _rows(t['animethemeentries']).whereType<Map>()) {
      final videos = <ThemeVideo>[];
      final rows = e['videos'];
      for (final v in _rows(rows is Map ? rows['nodes'] : rows).whereType<Map>()) {
        final link = _mediaLink(v, 'v.animethemes.moe');
        if (link == null || !seen.add(link)) continue;
        final audio = v['audio'];
        videos.add(ThemeVideo(
          link: link,
          resolution: int.tryParse('${v['resolution']}') ?? 0,
          clean: v['nc'] == true,
          version: int.tryParse('${e['version']}'),
          spoiler: e['spoiler'] == true || e['nsfw'] == true,
          subbed: v['subbed'] == true,
          source: _text(v['source']),
          tags: _text(v['tags']),
          audio: audio is Map ? _mediaLink(audio, 'a.animethemes.moe') : null,
        ));
      }
      entries.add(ThemeEntry(episodes: e['episodes']?.toString(),
          nsfw: e['nsfw'] == true, spoiler: e['spoiler'] == true, videos: videos));
    }
    if (entries.isEmpty && title.isEmpty) continue;
    final slug = _text(t['slug']);
    final sequence = t['sequence'] ?? themes.where((a) => a.type == kind).length + 1;
    themes.add(AnimeTheme(
      type: kind, slug: slug.isEmpty ? '$kind$sequence' : slug, title: title,
      nativeTitle: native, nativeArtist: nativeArtists.join(', '),
      appleResourceId: _appleId(song['resources']),
      artists: artists.toList(), entries: entries,
    ));
  }
  themes.sort((a, b) {
    if (a.isOpening != b.isOpening) return a.isOpening ? -1 : 1;
    return _order(a.slug).compareTo(_order(b.slug));
  });
  return AnimeThemesResult(name: _text(anime['name']), slug: _text(anime['slug']), themes: themes);
}

int _order(String slug) =>
    int.tryParse(RegExp(r'\d+').firstMatch(slug)?.group(0) ?? '') ?? 1;

const _query = r'''
query Themes($site: ResourceSite!, $ids: [Int!]) {
  findAnimeByExternalSite(site: $site, id: $ids) {
    slug
    animethemes {
      type sequence slug
      song { title { romaji native } performances { artist { name { main native } } } }
      animethemeentries {
        version episodes spoiler nsfw
        videos { nodes {
          link basename source resolution nc subbed tags
          audio { link basename }
        } }
      }
    }
  }
}
''';

typedef ThemeRead = Future<AnimeThemesResult?> Function(String site, int id, bool graph);

/// The MAL ID often has the most complete mapping. Fall back on empty
/// matches as well as failures, retaining usable text if no clips exist.
Future<AnimeThemesResult?> lookupThemeClips(int? mal, int? ani, ThemeRead read) async {
  AnimeThemesResult? partial;
  Object? failure;
  for (final graph in [true, false]) {
    for (final (site, id) in [
      (graph ? 'MAL' : 'MyAnimeList', mal),
      (graph ? 'ANILIST' : 'AniList', ani),
    ]) {
      if (id == null || id <= 0) continue;
      try {
        final r = await read(site, id, graph).timeout(const Duration(seconds: 3));
        if (r == null || r.themes.isEmpty) continue;
        if (r.themes.any((t) => t.best != null)) return r;
        partial ??= r;
      } catch (e) {
        failure = e;
        if (e is _Throttled) break;
      }
    }
  }
  if (partial == null && failure != null) throw failure;
  return partial;
}

class _Throttled implements Exception {}

class AnimeThemes {
  AnimeThemes._();

  static final _cache = Lru<String, (DateTime, AnimeThemesResult)>(64);
  static final _pending = <String, Future<AnimeThemesResult?>>{};

  static void trim() => _cache.clear();

  // GraphQL has no Apple IDs in the clip query. Request resource metadata
  // only if the user asks for a song and the normal catalog match fails.
  static Future<int?> appleId(String animeSlug, AnimeTheme clip) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(animeSlug)) return null;
    final response = await find<NetworkManager>().get(
      'https://api.animethemes.moe/anime/$animeSlug',
      query: {'include': 'animethemes.song.resources'},
    );
    if (!response.isOk || response.data is! Map) return null;
    final anime = (response.data as Map)['anime'];
    for (final row in _rows(anime is List ? anime : [anime]).whereType<Map>()) {
      for (final theme in _rows(row['animethemes']).whereType<Map>()) {
        final song = theme['song'];
        if (theme['slug'] == clip.slug && song is Map) return _appleId(song['resources']);
      }
    }
    return null;
  }

  static String _key(int? ani, int? mal) => '$ani/$mal';

  static AnimeThemesResult? cached(int? ani, int? mal) {
    final hit = _cache[_key(ani, mal)];
    if (hit == null || DateTime.now().difference(hit.$1) >= const Duration(hours: 6)) {
      return null;
    }
    return hit.$2;
  }

  static Future<AnimeThemesResult?> load(int? ani, int? mal, {bool force = false}) {
    final key = _key(ani, mal);
    final hit = cached(ani, mal);
    if (!force && hit != null) return Future.value(hit);
    return _pending[key] ??= lookupThemeClips(mal, ani, _fetch).then((r) {
      if (r != null && r.themes.isNotEmpty) _cache[key] = (DateTime.now(), r);
      return r;
    }).whenComplete(() {
      _pending.remove(key);
    });
  }

  static Future<AnimeThemesResult?> _fetch(String site, int id, bool graph) async {
    final net = find<NetworkManager>();
    final res = graph
        ? await net.post('https://graphql.animethemes.moe/',
            headers: {'Accept': 'application/json'},
            data: {'query': _query, 'variables': {'site': site, 'ids': [id]}})
        : await net.get('https://api.animethemes.moe/anime', query: {
            'filter[has]': 'resources', 'filter[site]': site, 'filter[external_id]': '$id',
            'include': 'animethemes.song.artists,animethemes.animethemeentries.videos.audio',
          });
    if (res.statusCode == 429) throw _Throttled();
    if (!res.isOk) throw StateError('AnimeThemes HTTP ${res.statusCode}');
    final data = res.data;
    if (data is! Map) return null;
    return parseAnimeThemes(Map<String, dynamic>.from(data));
  }
}
