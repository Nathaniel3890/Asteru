import '../../../../Core/Services/Model/Media.dart';
import 'Mapper.dart';

/// Numeric AniList IDs and MAL IDs occupy different namespaces. Never guess
/// from the title or send an AniList primary key to a MAL endpoint.
String? malStatsPath(String service, Media media) {
  final int? id;
  if (service == 'mal') {
    final ref = parseMalMediaId(media.id);
    if (ref == null || ref.$1 != media.isAnime) return null;
    id = ref.$2;
  } else if (service == 'anilist') {
    id = media.malId;
  } else {
    return null;
  }
  if (id == null || id <= 0) return null;
  return '/${media.isAnime ? 'anime' : 'manga'}/$id/statistics';
}

// Only use the published MAL title mean. Vote bins, list scores and
// AniList's mean are different measurements.
double? malTitleScore(Object? raw) {
  final value = raw is num ? raw.toDouble() : double.tryParse('$raw');
  return value != null && value >= 1 && value <= 10 ? value : null;
}

double? knownMalScore(String service, Media media) =>
    service == 'mal' ? malTitleScore(malExtras[media]?.mean) : null;

Future<double?> fetchMalScore(
  String statsPath,
  Future<Map<String, dynamic>> Function(String path) getTitle,
) async {
  final match = RegExp(r'^(/(?:anime|manga)/([1-9][0-9]*))/statistics$')
      .firstMatch(statsPath);
  if (match == null) throw const FormatException('Invalid MAL statistics path');
  final title = await getTitle(match[1]!);
  if ('${title['id']}' != match[2]) {
    throw const FormatException('Unexpected MAL title');
  }
  return malTitleScore(title['mean']);
}

class MalTitleStats {
  final int? total;
  final Map<String, int> statuses;
  final Map<int, int> scores;
  int get votes => scores.values.fold(0, (sum, n) => sum + n);
  const MalTitleStats(this.total, this.statuses, this.scores);

  static int? _count(Object? item) {
    final parsed = int.tryParse('$item');
    return parsed == null || parsed < 0 ? null : parsed;
  }

  factory MalTitleStats.parse(Map<String, dynamic> response, {required bool anime}) {
    final data = response['data'];
    if (data is! Map) throw const FormatException('Missing MAL statistics');
    final statuses = <String, int>{};
    final labels = {
      if (anime) 'watching': 'Watching' else 'reading': 'Reading',
      'completed': 'Completed',
      'on_hold': 'On hold',
      'dropped': 'Dropped',
      if (anime) 'plan_to_watch': 'Plan to watch' else 'plan_to_read': 'Plan to read',
    };
    for (final entry in labels.entries) {
      final count = _count(data[entry.key]);
      if (count != null) statuses[entry.value] = count;
    }
    final scores = <int, int>{};
    final rows = data['scores'];
    if (rows is List) {
      for (final row in rows.whereType<Map>()) {
        final score = _count(row['score']);
        final votes = _count(row['votes']);
        if (score == null || score < 1 || score > 10 || votes == null) continue;
        scores[score] = votes;
      }
    }
    final total = _count(data['total']);
    if (total == null && statuses.isEmpty && scores.isEmpty) {
      throw const FormatException('Empty MAL statistics');
    }
    return MalTitleStats(total, statuses, scores);
  }
}
