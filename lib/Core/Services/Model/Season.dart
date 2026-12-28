import '../../../Utils/Extensions/StringExtensions.dart';
import 'Media.dart';

/// Calendar quarters shared by the seasonal catalogs.
class AnimeSeason {
  final int ordinal;
  const AnimeSeason(this.ordinal);
  AnimeSeason.fromDate(DateTime date)
      : ordinal = date.year * 4 + (date.month - 1) ~/ 3;

  static const names = ['Winter', 'Spring', 'Summer', 'Fall'];

  int get index => ordinal % 4;
  int get year => ordinal ~/ 4;
  String get name => names[index];
  String get label => '$name $year';
  int get firstDay => year * 10000 + (index * 3 + 1) * 100 + 1;
  AnimeSeason shift(int quarters) => AnimeSeason(ordinal + quarters);
}

enum SeasonFormat {
  all('All'),
  tv('TV'),
  continuing('Continuing TV'),
  movies('Movies'),
  ona('ONA'),
  ova('OVA'),
  specials('Specials');

  final String label;
  const SeasonFormat(this.label);
}

enum SeasonOrder {
  popular('Most popular'),
  date('Premiere date'),
  score('Highest rated'),
  trending('Trending'),
  name('Title');

  final String label;
  const SeasonOrder(this.label);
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
}

class SeasonEntry {
  final Media media;
  final String studio;
  final String summary;
  final String? scoreLabel;

  SeasonEntry(this.media, this.studio, {String? score})
      : scoreLabel = score ?? (media.meanScore == null ? null : '${media.meanScore}%'),
        summary = (media.description ?? '').stripHtml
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
