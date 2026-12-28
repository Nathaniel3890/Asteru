import 'dart:convert';
import 'package:flutter/foundation.dart';

import '../../NetworkManager/NetworkManager.dart';
import '../../State/State.dart';

enum TrendzChart {
  anime('top-anime'),
  female('best-girl'),
  male('best-boy'),
  couple('couple-ship'),
  opening('op-theme-songs'),
  ending('ed-theme-songs');

  bool get music => this == TrendzChart.opening || this == TrendzChart.ending;

  final String slug;

  const TrendzChart(this.slug);

  String get url => 'https://www.animetrending.com/charts/$slug';
}

class TrendzEntry {
  final int position;
  final int previously;
  final int peak;
  final int weeks;
  final int votes;
  final String name;
  final String sub;
  final String artist;
  final String anime;
  final String? image;

  const TrendzEntry({
    required this.position,
    this.previously = 0,
    this.peak = 0,
    this.weeks = 0,
    this.votes = 0,
    required this.name,
    this.sub = '',
    this.artist = '',
    this.anime = '',
    this.image,
  });

  int? get change => previously > 0 ? previously - position : null;

  bool get isNew => previously == 0 && weeks <= 1;
}

class TrendzWeek {
  final String name;
  final String season;
  final String week;
  final String date;
  final int votes;
  final List<TrendzEntry> entries;

  const TrendzWeek({
    required this.name,
    this.season = '',
    this.week = '',
    this.date = '',
    this.votes = 0,
    this.entries = const [],
  });
}

// The published pages contain streamed JSON. Decode only the text records,
// then the matching chart object. Never evaluate page scripts.
TrendzWeek? parseTrendzPage((TrendzChart, String) input) {
  final (chart, html) = input;
  final stream = StringBuffer();
  final chunks = RegExp(r'self\.__next_f\.push\((\[1,".*?"\])\)\s*;?\s*</script>', dotAll: true);
  for (final m in chunks.allMatches(html)) {
    try {
      final record = jsonDecode(m[1]!) as List;
      stream.write(record[1]);
    } on FormatException {
      continue;
    }
  }
  final data = stream.toString();
  for (final start in RegExp(r'\{"data":\s*\[').allMatches(data)) {
    final end = _objectEnd(data, start.start);
    if (end == null) continue;
    final Map block;
    try {
      block = jsonDecode(data.substring(start.start, end)) as Map;
    } on FormatException {
      continue;
    }
    if (block['slug'] != chart.slug || block['data'] is! List) continue;
    final week = _parseRows(chart, block, block['data'] as List);
    if (week != null) return week;
  }
  return null;
}

TrendzWeek? parseTrendzApi(TrendzChart chart, Object? payload) {
  final blocks = payload is List ? payload : [payload];
  for (final block in blocks.whereType<Map>()) {
    if (block['chart_slug'] != chart.slug || block['entries'] is! List) continue;
    final week = _parseRows(chart, block, block['entries'] as List);
    if (week != null) return week;
  }
  return null;
}

String _credit(Object? raw) {
  final value = _string(raw);
  return const {'unknown artist', 'unknown anime', 'unknown'}.contains(value.toLowerCase())
      ? '' : value;
}

TrendzWeek? _parseRows(TrendzChart chart, Map block, List rows) {
    final entries = <TrendzEntry>[];
    final key = switch (chart) {
      TrendzChart.anime => 'anime',
      TrendzChart.couple => 'ship',
      TrendzChart.opening || TrendzChart.ending => 'music',
      _ => 'character',
    };
    for (final row in rows) {
      if (row is! Map || row['unranked'] == true) continue;
      final item = row[key];
      final rank = _number(row['rank_current']);
      if (item is! Map || rank < 1) continue;
      final name = _string(item['name']);
      if (name.isEmpty) continue;
      final images = [
        for (final size in ['medium', 'large', 'small', 'full'])
          _string(item['image_${size}_url']),
      ];
      final artist = _credit(item['subtext']);
      final anime = _credit(item['anime_name']);
      entries.add(TrendzEntry(
        position: rank,
        previously: _number(row['last_position']),
        peak: _number(row['peak_position']),
        weeks: _number(row['top10_count']),
        name: name,
        artist: artist, anime: anime,
        sub: chart.music
            ? {artist, anime}.where((s) => s.isNotEmpty).join(' • ')
            : artist.isEmpty ? anime : artist,
        image: images.where((s) => s.startsWith('https://')).firstOrNull,
      ));
    }
    if (entries.isEmpty) return null;
    entries.sort((a, b) => a.position.compareTo(b.position));
    return TrendzWeek(
      name: chart.slug,
      date: _string(block['display_date'] ?? block['chartDate']),
      week: _string(block['week_number'] ?? block['week']),
      entries: entries,
    );
}

String _string(Object? value) => value?.toString().trim() ?? '';
int _number(Object? value) => int.tryParse(_string(value)) ?? 0;

int? _objectEnd(String data, int start) {
  var depth = 0;
  var quoted = false;
  for (var i = start; i < data.length; i++) {
    final code = data.codeUnitAt(i);
    if (quoted && code == 92) {
      i++;
    } else if (code == 34) {
      quoted = !quoted;
    } else if (!quoted && code == 123) {
      depth++;
    } else if (!quoted && code == 125 && --depth == 0) {
      return i + 1;
    }
  }
  return null;
}

class AniTrendz {
  AniTrendz._();
  static final _cache = <TrendzChart, (DateTime, TrendzWeek)>{};
  static TrendzWeek? cached(TrendzChart chart) => _cache[chart]?.$2;

  static Future<TrendzWeek> chart(
    TrendzChart chart, {
    bool force = false,
  }) async {
    final last = _cache[chart];
    if (!force && last != null &&
        DateTime.now().difference(last.$1) < const Duration(hours: 1)) {
      return last.$2;
    }
    try {
      final api = await find<NetworkManager>().get(
        'https://www.animetrending.com/api/charts/${chart.slug}',
        headers: const {'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 7));
      if (api.isOk) {
        final payload = api.data;
        final parsed = parseTrendzApi(chart, payload is String ? jsonDecode(payload) : payload);
        if (parsed != null) {
          _cache[chart] = (DateTime.now(), parsed);
          return parsed;
        }
      }
    } catch (_) {
      // Keep Asteru's published-page reader as a second source.
    }
    final res = await find<NetworkManager>()
        .get(chart.url, decodeJson: false, headers: const {'Accept': 'text/html'})
        .timeout(const Duration(seconds: 12));
    if (!res.isOk) throw StateError('Anime Trending HTTP ${res.statusCode}');
    final week = await compute(parseTrendzPage, (chart, res.data as String));
    if (week == null) throw StateError('No matching chart entries');
    _cache[chart] = (DateTime.now(), week);
    return week;
  }
}
