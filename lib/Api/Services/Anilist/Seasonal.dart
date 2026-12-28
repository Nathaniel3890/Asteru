import '../../../Core/Services/Model/Season.dart';
import '../../../Core/Services/Screens/SeasonalView.dart';
import 'Auth.dart';
import 'Client.dart';
import 'Data/Mapper.dart';
import 'Mutations.dart';
import 'Prefs.dart';

class AnilistSeasonalView extends SeasonalView {
  const AnilistSeasonalView();

  @override
  bool get allowAdult => AnilistPref.displayAdult.rx.value;
  @override
  bool get excludeList => AnilistPref.excludeList.rx.value;
  @override
  List<String> get genres => const ['Action', 'Adventure', 'Comedy', 'Drama', 'Ecchi',
    'Fantasy', 'Horror', 'Mahou Shoujo', 'Mecha', 'Music', 'Mystery',
    'Psychological', 'Romance', 'Sci-Fi', 'Slice of Life', 'Sports',
    'Supernatural', 'Thriller'];
  @override
  Stream<SeasonListChange> get changes => AnilistMutations.listChanges;
  @override
  Future<SeasonPage> load(SeasonRequest request, bool refresh) =>
      request.fetch(anilistAuth.client, refresh: refresh);
}

extension AnilistSeasonRequest on SeasonRequest {
  List<String>? get _formats => switch (format) {
    SeasonFormat.all => null,
    SeasonFormat.tv || SeasonFormat.continuing => const ['TV', 'TV_SHORT'],
    SeasonFormat.movies => const ['MOVIE'],
    SeasonFormat.ona => const ['ONA'],
    SeasonFormat.ova => const ['OVA'],
    SeasonFormat.specials => const ['SPECIAL'],
  };

  String get _sort => switch (order) {
    SeasonOrder.popular => 'POPULARITY_DESC',
    SeasonOrder.date => 'START_DATE',
    SeasonOrder.score => 'SCORE_DESC',
    SeasonOrder.trending => 'TRENDING_DESC',
    SeasonOrder.name => 'TITLE_ROMAJI',
  };

  Map<String, dynamic> variables(DateTime now) {
    final period = season;
    final continuing = format == SeasonFormat.continuing && period != null;
    final past = period != null &&
        period.ordinal < AnimeSeason.fromDate(now).ordinal;
    return {
      'page': page,
      'sort': [_sort, 'ID'],
      if (!allowAdult) 'adult': false,
      if (genre != null) 'genre': genre,
      if (onList != null) 'onList': onList,
      'formats': ?_formats,
      if (period == null)
        'status': 'NOT_YET_RELEASED'
      else if (continuing) ...{
        'before': period.firstDay,
        if (past) 'after': period.firstDay - 1 else 'status': 'RELEASING',
      } else ...{
        'season': period.name.toUpperCase(),
        'year': period.year,
      },
    };
  }

  Future<SeasonPage> fetch(AnilistClient client, {bool refresh = false}) async {
    final data = await client.query(
      seasonalQuery,
      variables: variables(DateTime.now()),
      reuse: !refresh,
      showErrors: false,
    );
    return parseSeasonPage(data, this);
  }
}

const seasonalQuery = r'''
query Seasonal($page: Int!, $sort: [MediaSort], $season: MediaSeason,
  $year: Int, $formats: [MediaFormat], $status: MediaStatus,
  $before: FuzzyDateInt, $after: FuzzyDateInt, $adult: Boolean,
  $genre: String, $onList: Boolean) {
  Page(page: $page, perPage: 50) {
    pageInfo { currentPage hasNextPage }
    media(type: ANIME, format_not: MUSIC, sort: $sort, season: $season,
      seasonYear: $year, format_in: $formats, status: $status,
      startDate_lesser: $before, endDate_greater: $after, isAdult: $adult,
      genre: $genre, onList: $onList) {
      id idMal type isAdult format status episodes season seasonYear
      title { userPreferred romaji english }
      coverImage { large }
      startDate { year month day }
      endDate { year month day }
      studios(isMain: true) { nodes { name } }
      description genres averageScore popularity
      nextAiringEpisode { episode timeUntilAiring }
      mediaListEntry { id status progress score(format: POINT_100) private repeat }
    }
  }
}
''';

SeasonPage parseSeasonPage(Map<String, dynamic> data, SeasonRequest request) {
  final page = data['Page'];
  if (page is! Map || page['media'] is! List || page['pageInfo'] is! Map) {
    throw const FormatException('Incomplete AniList season');
  }
  final entries = <SeasonEntry>[];
  for (final node in (page['media'] as List).whereType<Map<String, dynamic>>()) {
    if (node['id'] == null || (!request.allowAdult && node['isAdult'] == true)) {
      continue;
    }
    final media = mapAnilistMedia(node);
    if (request.format == SeasonFormat.continuing && request.season != null) {
      // Do not suggest a currently airing show that ends before this season.
      final end = media.endDate;
      if (end?.year != null &&
          end!.year! * 10000 + (end.month ?? 12) * 100 + (end.day ?? 31) <
              request.season!.firstDay) {
        continue;
      }
    }
    final studios = node['studios']?['nodes'] as List?;
    entries.add(SeasonEntry(media, studios?.whereType<Map>()
        .map((s) => s['name']).whereType<String>().join(' • ') ?? ''));
  }
  return (entries: entries, more: page['pageInfo']['hasNextPage'] == true);
}
