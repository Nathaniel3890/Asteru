/// AniList groups premieres by calendar quarter, including partial dates.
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
