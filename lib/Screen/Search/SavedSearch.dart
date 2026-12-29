import 'dart:convert';

import '../../Model/SearchResults.dart';

/// The fields that define a search. Never persist result objects, request
/// pagination or personal data from the provider's response.
Map<String, dynamic> searchCriteria(SearchResults q) => {
  'type': q.type.name,
  if (q.search?.trim().isNotEmpty == true) 'search': q.search!.trim(),
  if (q.onList != null) 'onList': q.onList,
  if (q.isAdult == true) 'isAdult': true,
  'countryOfOrigin': ?q.countryOfOrigin,
  'sort': ?q.sort,
  'status': ?q.status,
  'source': ?q.source,
  'format': ?q.format,
  'seasonYear': ?q.seasonYear,
  'startYear': ?q.startYear,
  'season': ?q.season,
  for (final pair in [
    ('genres', q.genres), ('excludedGenres', q.excludedGenres),
    ('tags', q.tags), ('excludedTags', q.excludedTags),
  ])
    if (pair.$2?.isNotEmpty == true)
      pair.$1: (pair.$2!.toSet().toList()..sort()),
};

SearchResults _fromCriteria(Map<String, dynamic> map) => SearchResults(
  type: SearchType.values.byName(map['type'] as String),
  perPage: 30,
  search: map['search'] as String?,
  onList: map['onList'] as bool?,
  isAdult: map['isAdult'] as bool?,
  countryOfOrigin: map['countryOfOrigin'] as String?,
  sort: map['sort'] as String?,
  status: map['status'] as String?,
  source: map['source'] as String?,
  format: map['format'] as String?,
  seasonYear: map['seasonYear'] as int?,
  startYear: map['startYear'] as int?,
  season: map['season'] as String?,
  genres: (map['genres'] as List?)?.cast<String>().toList(),
  excludedGenres: (map['excludedGenres'] as List?)?.cast<String>().toList(),
  tags: (map['tags'] as List?)?.cast<String>().toList(),
  excludedTags: (map['excludedTags'] as List?)?.cast<String>().toList(),
);

SearchResults searchRequest(SearchResults q) =>
    _fromCriteria(searchCriteria(q))
      ..perPage = q.perPage ?? 30
      ..page = q.page ?? 1
      ..search = q.search
      ..isAdult = q.isAdult
      ..hdCover = q.hdCover
      ..id = q.id;

String savedSearchKey(String service, Object? user, SearchType type) =>
    'savedSearches/$service/${user ?? 'guest'}/${type.name}';

class SavedSearch {
  final String name;
  final String criteria;
  const SavedSearch(this.name, this.criteria);

  SearchResults restore() => _fromCriteria(
    jsonDecode(criteria) as Map<String, dynamic>,
  );

  String encode() => jsonEncode([name, criteria]);

  static List<SavedSearch> read(List<String> rows, SearchType type) {
    final result = <SavedSearch>[];
    for (final row in rows) {
      try {
        final parts = jsonDecode(row) as List;
        final item = SavedSearch(parts[0] as String, parts[1] as String);
        final query = item.restore();
        if (item.name.trim().isNotEmpty && query.type == type &&
            searchCriteria(query).length > 1) {
          result.add(item);
        }
      } catch (_) {
        // A corrupt shortcut must not block other searches.
      }
    }
    return result;
  }
}

String searchSummary(SearchResults q) => [
  if (q.search?.trim().isNotEmpty == true) q.search!.trim(),
  for (final chip in q.toChipList()) chip.text.replaceAll('_', ' '),
  if (q.onList != null) q.onList! ? 'On my list' : 'Not on my list',
  if (q.isAdult == true) 'Adult',
].join(' · ');

String searchSignature(SearchResults q) => jsonEncode(searchCriteria(q));
