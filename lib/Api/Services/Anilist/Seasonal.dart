import '../../../Core/Services/Model/Media.dart';
import '../../../Utils/Extensions/StringExtensions.dart';
import 'Client.dart';
import 'Data/Mapper.dart';
import 'Data/Season.dart';

enum SeasonFormat {
  all('All', null),
  tv('TV', ['TV', 'TV_SHORT']),
  continuing('Continuing TV', ['TV', 'TV_SHORT']),
  movies('Movies', ['MOVIE']),
  ona('ONA', ['ONA']),
  ova('OVA', ['OVA']),
  specials('Specials', ['SPECIAL']);

  final String label;
  final List<String>? formats;
  const SeasonFormat(this.label, this.formats);
}

enum SeasonOrder {
  popular('Most popular', 'POPULARITY_DESC'),
  date('Premiere date', 'START_DATE'),
  score('Highest rated', 'SCORE_DESC'),
  trending('Trending', 'TRENDING_DESC'),
  name('Title', 'TITLE_ROMAJI');

  final String label;
  final String field;
  const SeasonOrder(this.label, this.field);
}

class SeasonRequest {
  // A null season deliberately includes announcements with no season or year.
  final AnimeSeason? season;
  final SeasonFormat format;
  final SeasonOrder order;
  final String? genre;
  final bool? onList;
  final bool allowAdult;
  final int page;

  const SeasonRequest({
    required this.season,
    required this.allowAdult,
    this.format = SeasonFormat.all,
    this.order = SeasonOrder.popular,
    this.genre,
    this.onList,
    this.page = 1,
  });

  Map<String, dynamic> variables(DateTime now) {
    final period = season;
    final continuing = format == SeasonFormat.continuing && period != null;
    final past = period != null &&
        period.ordinal < AnimeSeason.fromDate(now).ordinal;
    return {
      'page': page,
      'sort': [order.field, 'ID'],
      if (!allowAdult) 'adult': false,
      if (genre != null) 'genre': genre,
      if (onList != null) 'onList': onList,
      if (format.formats != null) 'formats': format.formats,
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

class SeasonEntry {
  final Media media;
  final String studio;
  final String summary;

  SeasonEntry(this.media, this.studio)
      : summary = (media.description ?? '').stripHtml
            .replaceAll(RegExp(r'\s+'), ' ').trim();

  String get premiere {
    final date = media.startDate?.getFormattedDate();
    if (date != null && date.isNotEmpty) return date;
    final season = media.anime?.season;
    final year = media.anime?.seasonYear;
    if (season != null && season.isNotEmpty && year != null) {
      return '${season[0]}${season.substring(1).toLowerCase()} $year';
    }
    return 'Date TBA';
  }
}

typedef SeasonPage = ({List<SeasonEntry> entries, bool more});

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
