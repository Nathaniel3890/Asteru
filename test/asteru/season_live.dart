// Optional external check. The offline suite uses fixed dates and local HTML.
import 'package:dartotsu/Api/Services/MyAnimeList/SeasonDefault.dart';
import 'package:dartotsu/Core/Services/Model/Season.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('read the selected season from the public MyAnimeList page', () async {
    final season = await fetchMalSeasonDefault();
    debugPrint('MAL selected season = ${season?.label}');
    final calendar = AnimeSeason.fromDate(DateTime.now());
    expect(season?.ordinal, anyOf(calendar.ordinal, calendar.ordinal + 1));
  });
}
