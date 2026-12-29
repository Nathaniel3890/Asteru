// Only store song metadata and HTTPS links. Catalog responses can also
// contain albums, music videos, previews and third-party redirects.
class AppleSong {
  final int id;
  final String title;
  final String artist;
  final String album;
  final Uri link;

  const AppleSong(this.id, this.title, this.artist, this.album, this.link);

  static AppleSong? parse(Map row) {
    final id = row['trackId'];
    final name = row['trackName'];
    final artist = row['artistName'];
    if (row['kind'] != 'song' || id is! int || id <= 0 ||
        name is! String || name.trim().isEmpty ||
        artist is! String || artist.trim().isEmpty) return null;
    final album = row['collectionName'];
    final collection = row['collectionId'];
    final url = Uri.tryParse(row['trackViewUrl']?.toString() ?? '');
    Uri? link;
    // Keep the catalog's album slug and track selector. Do not send bare
    // /song/<id> or /search URLs to the Android app.
    if (url != null && url.scheme == 'https' && url.userInfo.isEmpty &&
        url.port == 443 && const {'music.apple.com', 'itunes.apple.com'}.contains(url.host)) {
      final parts = url.pathSegments;
      if ((parts.length == 3 || parts.length == 4) && parts.first == 'us' &&
          parts[1] == 'album' && RegExp(r'^[1-9]\d*$').hasMatch(parts.last) &&
          (collection == null || parts.last == '$collection') &&
          url.queryParameters['i'] == '$id') {
        link = Uri(scheme: 'https', host: 'music.apple.com',
            pathSegments: parts, queryParameters: {'i': '$id'});
      }
    }
    if (link == null && collection is int && collection > 0) {
      link = Uri.https('music.apple.com', '/us/album/$collection', {'i': '$id'});
    }
    if (link == null) return null;
    return AppleSong(id, name, artist, album is String ? album : '', link);
  }
}

String _key(String text) => text.toLowerCase()
    .replaceAll('ō', 'o').replaceAll('ū', 'u').replaceAll('é', 'e')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

bool _japanese(String text) =>
    RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uff66-\uff9f]').hasMatch(text);

/// MAL may put either spelling first. Keep version labels part of the title.
List<String> catalogNames(String text) {
  final match = RegExp(r'^(.+?)\s*[（(\[]([^()（）\[\]]+)[）)\]]$').firstMatch(text.trim());
  if (match == null || _japanese(match[1]!) == _japanese(match[2]!) ||
      RegExp(r'\b(remix|cover|live|instrumental|karaoke|version|ver|size|edit|mix|feat)\b',
          caseSensitive: false).hasMatch(match[2]!)) {
    return [text.trim()];
  }
  return [match[1]!.trim(), match[2]!.trim()];
}

List<String> _variants(String primary, List<String> extra) {
  final unique = <String, String>{};
  for (final source in [primary, ...extra]) {
    for (final alias in catalogNames(source)) {
      final key = _key(alias);
      if (key.isNotEmpty) unique.putIfAbsent(key, () => alias);
    }
  }
  return unique.values.toList();
}

// Localized titles that the US storefront doesn't index by their anime names.
// Pin both title and performer so other artists' recordings stay separate.
AppleSong? _localizedSong(Set<String> names, Set<String> performers) {
  bool titled(Set<String> alternatives) => names.any(alternatives.contains);
  bool by(Set<String> alternatives) => performers.any(alternatives.contains);
  if (titled({'saku', '咲く', 'bloom'}) && by({'cidergirl', 'サイダーガール'})) {
    return AppleSong(6806963628, 'Bloom', 'CIDERGIRL', 'Bloom - Single',
        Uri.parse('https://music.apple.com/us/album/bloom/6806963625?i=6806963628'));
  }
  if (titled({'dokonimoikenaimama', 'どこにもいけないまま', 'stillhere'}) && by({'aruma'})) {
    return AppleSong(6815485144, 'still here', 'aruma', 'still here - Single',
        Uri.parse('https://music.apple.com/us/album/still-here/6815485139?i=6815485144'));
  }
  if (titled({'sugarsalt', 'シュガーソルト', 'shugasoruto', 'shugaasoruto'}) &&
      by({'oishimasayoshi', 'masayoshioishi', 'ooishimasayoshi', 'masayoshiooishi',
          'オーイシマサヨシ', '大石昌良'})) {
    return AppleSong(6810886177, 'Sugar Salt', 'Oishi Masayoshi', 'Sugar Salt - Single',
        Uri.parse('https://music.apple.com/us/album/sugar-salt/6810886176?i=6810886177'));
  }
  if (titled({'hatsukoireply', 'hatsukoiripurai', '初恋リプライ', 'firstlovereply'}) &&
      performers.any((s) => s == 'honeyworks' || s == 'hoshikawasara' ||
          s == 'sarahoshikawa' || s == '星川サラ' ||
          (s.contains('honeyworks') &&
              (s.contains('hoshikawa') || s.contains('星川サラ'))))) {
    return AppleSong(6810162494, 'First Love Reply (feat. Sara Hoshikawa)',
        'MARUMOCHI from HoneyWorks', '',
        Uri.parse('https://music.apple.com/us/album/first-love-reply-feat-sara-hoshikawa/6810162490?i=6810162494'));
  }
  return null;
}

class AppleResults {
  final AppleSong? match;
  final List<AppleSong> songs;
  final bool failed;

  const AppleResults(this.match, this.songs, {this.failed = false});
}

typedef CatalogRequest = Future<Map> Function(Uri);

Future<AppleResults> findAppleSongs({
  required String title,
  required String artist,
  required String query,
  required CatalogRequest request,
  int? resourceId,
  String? manual,
  List<String> alternateTitles = const [],
  List<String> alternateArtists = const [],
  Future<int?> Function()? resourceLookup,
}) async {
  final titles = _variants(title, alternateTitles);
  final artists = _variants(artist, alternateArtists);
  final names = titles.map(_key).toSet();
  final performers = artists.map(_key).toSet();
  final songs = <int, AppleSong>{};
  final visited = <Uri>{};
  var failed = false;
  final clock = Stopwatch()..start();
  const deadline = Duration(milliseconds: 7500);

  Future<List<Map>> rows(Uri uri) async {
    if (!visited.add(uri)) return const [];
    final remaining = deadline - clock.elapsed;
    if (remaining <= Duration.zero) {
      failed = true;
      return const [];
    }
    try {
      final limit = manual == null ? const Duration(milliseconds: 2100) : deadline;
      final data = await request(uri).timeout(remaining < limit ? remaining : limit);
      if (data['results'] is List) {
        return (data['results'] as List).whereType<Map>().toList();
      }
    } catch (_) {
      // A failed region or lookup should not suppress the next spelling.
    }
    failed = true;
    return const [];
  }

  Uri search(String term, {bool japan = false, bool localized = false}) =>
      Uri.https('itunes.apple.com', '/search', {
        'term': term, 'media': 'music', 'entity': 'song',
        'country': japan ? 'JP' : 'US',
        'lang': localized ? 'ja_jp' : 'en_us', 'limit': '25',
      });

  Future<AppleSong?> us(Uri uri, {int? linked, bool exactId = false}) async {
    for (final row in await rows(uri)) {
      final song = AppleSong.parse(row);
      if (song == null || (exactId && song.id != linked)) continue;
      songs.putIfAbsent(song.id, () => song);
      if (manual != null) continue;
      if (linked == song.id || (names.contains(_key(song.title)) &&
          (performers.contains(_key(song.artist)) ||
              (linked != null && row['collectionId'] == linked)))) {
        return song;
      }
    }
    return null;
  }

  Future<AppleSong?> lookup(int id, {bool exact = false}) =>
      us(Uri.https('itunes.apple.com', '/lookup', {
        'id': '$id', 'country': 'US', if (!exact) 'entity': 'song',
      }), linked: id, exactId: exact);

  String term(String name, bool japanese) {
    final performer = artists.where((s) => _japanese(s) == japanese).firstOrNull ??
        artists.firstOrNull ?? '';
    return '$name $performer'.trim();
  }

  AppleResults confirmed(AppleSong song) => AppleResults(song, [song]);
  if (manual != null) {
    await us(search(manual, localized: _japanese(manual)));
  } else {
    final known = _localizedSong(names, performers);
    if (known != null) return confirmed(known);
    if (resourceId != null) {
      final hit = await lookup(resourceId);
      if (hit != null) return confirmed(hit);
    }
    final first = titles.firstOrNull ?? '';
    final jpFirst = _japanese(first);
    final primary = first.isEmpty || artists.isEmpty ? query : term(first, jpFirst);
    final hit = await us(search(primary, localized: jpFirst));
    if (hit != null) return confirmed(hit);

    // Start the optional track-ID lookup only after the first search misses.
    // Never repeat the same search just because the resource ID arrived late.
    Future<int?> resource() async {
      if (resourceId != null || resourceLookup == null || clock.elapsed >= deadline) {
        return null;
      }
      try {
        final left = deadline - clock.elapsed;
        return await resourceLookup().timeout(
            left < const Duration(seconds: 2) ? left : const Duration(seconds: 2));
      } catch (_) {
        return null;
      }
    }
    final pending = resource();
    final other = titles.where((s) => _japanese(s) != jpFirst).firstOrNull;
    final alternate = other ?? titles.skip(1).firstOrNull ?? first;
    if (alternate.isNotEmpty) {
      final second = await us(search(term(alternate, !jpFirst), localized: !jpFirst));
      if (second != null) return confirmed(second);
    }
    final id = await pending;
    if (id != null) {
      final linked = await lookup(id);
      if (linked != null) return confirmed(linked);
    }

    // A storefront may index the same recording under completely different
    // titles. Accept a Japanese match only after checking its US track ID.
    final native = titles.where(_japanese).firstOrNull;
    if (first.isNotEmpty && performers.isNotEmpty) {
      final jp = await rows(search(term(native ?? first, true),
          japan: true, localized: true));
      for (final row in jp) {
        final track = row['trackId'];
        if (row['kind'] != 'song' || track is! int || track <= 0 ||
            !names.contains(_key(row['trackName']?.toString() ?? '')) ||
            !performers.contains(_key(row['artistName']?.toString() ?? ''))) {
          continue;
        }
        final localized = await lookup(track, exact: true);
        if (localized != null) return confirmed(localized);
        break;
      }
    }
    // Cover cases like a romanized name, a Japanese title and an additional
    // English tracker alias, and artist credits differing between services.
    for (final spelling in titles.take(3)) {
      if (clock.elapsed >= deadline) break;
      final found = await us(search(spelling, localized: _japanese(spelling)));
      if (found != null) return confirmed(found);
    }
  }
  int rank(AppleSong song) => (names.contains(_key(song.title)) ? 2 : 0) +
      (performers.contains(_key(song.artist)) ? 1 : 0);
  final ordered = songs.values.indexed.toList()..sort((a, b) {
    final byMatch = rank(b.$2).compareTo(rank(a.$2));
    return byMatch == 0 ? a.$1.compareTo(b.$1) : byMatch;
  });
  return AppleResults(null, [for (final pair in ordered) pair.$2],
      failed: failed && songs.isEmpty);
}
