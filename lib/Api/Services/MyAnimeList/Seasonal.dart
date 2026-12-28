import 'dart:async';

import '../../../Core/Services/Model/Media.dart';
import '../../../Core/Services/Model/MediaListEntry.dart';
import '../../../Core/Services/Model/Season.dart';
import '../../../Core/Services/Screens/SeasonalView.dart';
import 'Auth.dart';
import 'Data/Mapper.dart';
import 'Prefs.dart';
import 'Queries.dart';

class MalSeasonalView extends SeasonalView {
  const MalSeasonalView();

  @override
  bool get allowAdult => !MalPref.hideNsfw.rx.value;

  @override
  List<String> get genres => malGenres(anime: true)
      .where((g) => allowAdult || (g != 'Hentai' && g != 'Erotica'))
      .toList()..sort();

  @override
  Stream<SeasonListChange> get changes => malAuth.mutations.listChanges;

  @override
  Future<SeasonPage> load(SeasonRequest request, bool refresh) async {
    final auth = malAuth;
    final query = malSeasonQuery(request, malGenreIds(anime: true));
    // Only public catalog parameters go to Tenrai. Get the private library
    // directly from MAL in parallel, reusing the account's cached anime list.
    final (catalog, library) = await (
      auth.tenrai.get(query.path, query: query.params,
        cache: refresh ? Duration.zero : const Duration(minutes: 10)),
      auth.queries.library(anime: true, refresh: refresh && request.page == 1),
    ).wait;
    return parseMalSeasonPage(catalog, request, library);
  }
}

({String path, Map<String, String> params}) malSeasonQuery(
  SeasonRequest request,
  Map<String, int> genreIds,
) {
  final period = request.season;
  final path = period == null
      ? '/seasons/upcoming'
      : '/seasons/${period.year}/${period.name.toLowerCase()}';
  final genre = request.genre;
  final genreId = genreIds[genre];
  if (genre != null && genreId == null) {
    throw ArgumentError.value(genre, 'genre', 'Unknown MAL genre');
  }
  final (order, direction) = switch (request.order) {
    SeasonOrder.popular => ('members', 'desc'),
    SeasonOrder.date => ('start_date', 'asc'),
    SeasonOrder.score => ('score', 'desc'),
    SeasonOrder.trending => ('members_gained_7d', 'desc'),
    SeasonOrder.name => ('title', 'asc'),
  };
  final type = switch (request.format) {
    SeasonFormat.all => null,
    SeasonFormat.tv || SeasonFormat.continuing => 'tv',
    SeasonFormat.movies => 'movie',
    SeasonFormat.ona => 'ona',
    SeasonFormat.ova => 'ova',
    SeasonFormat.specials => 'special,tv_special',
  };
  return (path: path, params: {
    'page': '${request.page}',
    'limit': '50',
    'order_by': order,
    'sort': direction,
    if (!request.allowAdult) 'sfw': 'true',
    if (period != null)
      'continuing': request.format == SeasonFormat.continuing ? 'only' : 'false',
    'filter': ?type,
    if (genreId != null) 'genres': '$genreId',
  });
}

SeasonPage parseMalSeasonPage(
  Map<String, dynamic> data,
  SeasonRequest request,
  Iterable<Media> library,
) {
  final rows = data['data'];
  final pagination = data['pagination'];
  if (rows is! List || pagination is! Map ||
      pagination['has_next_page'] is! bool ||
      (pagination['current_page'] ?? request.page) != request.page) {
    throw const FormatException('Incomplete MyAnimeList season');
  }
  final mine = {for (final item in library) item.id: item};
  final seen = <int>{};
  final entries = <SeasonEntry>[];
  for (final node in rows.whereType<Map<String, dynamic>>()) {
    final id = node['mal_id'];
    if (id is! int || id < 1 || !seen.add(id)) continue;
    final media = mapTenraiMedia(node, anime: true);
    if (!request.allowAdult && (media.isAdult ||
        media.genres.contains('Hentai') || media.genres.contains('Erotica'))) {
      continue;
    }
    final saved = mine[media.id];
    if (saved != null) media.takeListEntry(saved);
    final studios = (node['studios'] as List?)?.whereType<Map>()
        .map((s) => s['name']).whereType<String>().join(' • ') ?? '';
    final score = node['score'] as num?;
    entries.add(SeasonEntry(media, studios, score: score?.toStringAsFixed(2)));
  }
  // Filter membership in the widget so an acknowledged edit can immediately
  // change which titles are visible without discarding the loaded catalog.
  return (entries: entries, more: pagination['has_next_page'] == true);
}
