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

List<String> _names(String text) {
  final match = RegExp(r'^(.+?)\s*[（(]([^()（）]+)[）)]$').firstMatch(text.trim());
  if (match == null || !RegExp(r'[\u3040-\u30ff\u3400-\u9fff]').hasMatch(match[2]!)) {
    return [text.trim()];
  }
  return [match[1]!.trim(), match[2]!.trim()];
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
}) async {
  final titles = _names(title);
  final artists = _names(artist);
  final names = titles.map(_key).where((s) => s.isNotEmpty).toSet();
  final performers = artists.map(_key).where((s) => s.isNotEmpty).toSet();
  if (manual == null) {
    final known = _localizedSong(names, performers);
    if (known != null) return AppleResults(known, [known]);
  }
  final songs = <int, AppleSong>{};
  var failed = false;
  Uri search(String term) => Uri.https('itunes.apple.com', '/search', {
    'term': term, 'media': 'music', 'entity': 'song', 'country': 'US', 'limit': '25',
  });
  // AnimeThemes sometimes supplies a Japanese album ID. Resolve against
  // the US storefront and still check the track, never just open the album.
  final requests = [
    if (manual != null)
      search(manual)
    else ...[
      if (resourceId != null)
        Uri.https('itunes.apple.com', '/lookup',
            {'id': '$resourceId', 'entity': 'song', 'country': 'US'}),
      search(query),
      if (titles.length > 1 || artists.length > 1)
        search([titles.last, artists.last].join(' ').trim())
      else if (artists.first.isNotEmpty && titles.first.isNotEmpty)
        search(titles.first),
    ],
  ];
  for (final uri in requests.toSet()) {
    try {
      final rows = (await request(uri))['results'];
      if (rows is! List) {
        failed = true;
        continue;
      }
      for (final row in rows.whereType<Map>()) {
        final song = AppleSong.parse(row);
        if (song == null) continue;
        songs[song.id] = song;
        if (manual != null) continue;
        final sameTitle = names.contains(_key(song.title));
        final sameArtist = performers.contains(_key(song.artist));
        final linked = uri.path == '/lookup' &&
            (song.id == resourceId || row['collectionId'] == resourceId);
        if ((sameTitle && (sameArtist || linked)) || (linked && song.id == resourceId)) {
          return AppleResults(song, [song]);
        }
      }
    } catch (_) {
      failed = true;
      if (uri.path == '/search') break;
    }
  }
  // Check the Japanese recording ID against the US catalog when the
  // storefront uses an English translation absent from the anime credits.
  if (manual == null && !failed && performers.isNotEmpty &&
      RegExp(r'[\u3040-\u30ff\u3400-\u9fff]').hasMatch(titles.last)) {
    final source = search([titles.last, artists.last].join(' ').trim());
    try {
      final jp = await request(source.replace(queryParameters: {
        ...source.queryParameters, 'country': 'JP', 'lang': 'ja_jp',
      }));
      final rows = jp['results'];
      if (rows is List) {
        for (final row in rows.whereType<Map>()) {
          final id = row['trackId'];
          if (row['kind'] != 'song' || id is! int || id <= 0 ||
              !names.contains(_key(row['trackName']?.toString() ?? '')) ||
              !performers.contains(_key(row['artistName']?.toString() ?? ''))) continue;
          final us = await request(Uri.https('itunes.apple.com', '/lookup',
              {'id': '$id', 'country': 'US'}));
          final matches = us['results'];
          if (matches is List) {
            for (final item in matches.whereType<Map>()) {
              final song = AppleSong.parse(item);
              if (song != null && song.id == id) return AppleResults(song, [song]);
            }
          }
          break;
        }
      }
    } catch (_) {
      failed = true;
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
