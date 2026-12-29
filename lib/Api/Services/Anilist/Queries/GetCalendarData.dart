part of '../Queries.dart';

extension on AnilistQueries {
  Future<List<Media>> _getCalendarData() async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final out = <Media>[];
    // Keep the time window fixed between pages. Two aliased pages share
    // each round trip, with the same 300-entry limit as before.
    for (var page = 1; page <= 6; page += 2) {
      final batch = await client.read<(List<Media>, bool)>(
        calendarSelection(page, now),
        decode: (body) => compute(parseCalendarBatch, body),
      );
      out.addAll(batch.$1);
      if (!batch.$2) break;
    }
    return out.reversed.toList();
  }
}

(List<Media>, bool) parseCalendarBatch(String body) {
  final data = anilistData(body);
  final out = <Media>[];
  for (final field in ['first', 'second']) {
    final node = data[field] as Map<String, dynamic>?;
    for (final s
        in ((node?['airingSchedules'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()) {
      final m = s['media'] as Map<String, dynamic>?;
      if (m == null || m['countryOfOrigin'] != 'JP' || m['isAdult'] == true) {
        continue;
      }
      out.add(
        mapAnilistMedia(m)..relation = '${s['episode']},${s['airingAt']}',
      );
    }
    if (node?['pageInfo']?['hasNextPage'] != true) return (out, false);
  }
  return (out, true);
}

String calendarSelection(int page, int now) {
  // Query the complete seven local dates shown in Calendar. Use local
  // midnights so the first and last day survive daylight saving changes.
  final date = DateTime.fromMillisecondsSinceEpoch(now * 1000);
  final start = DateTime(date.year, date.month, date.day - 1);
  final end = DateTime(date.year, date.month, date.day + 6);
  String block(String alias, int index) => '''
  $alias: Page(page: $index, perPage: 50) {
    pageInfo { hasNextPage }
    airingSchedules(
      airingAt_greater: ${start.millisecondsSinceEpoch ~/ 1000 - 1},
      airingAt_lesser: ${end.millisecondsSinceEpoch ~/ 1000},
      sort: TIME_DESC
    ) {
      episode airingAt
      media { $anilistMediaFragment }
    }
  }''';
  return '{${block('first', page)}${block('second', page + 1)}}';
}
