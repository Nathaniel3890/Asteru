import 'dart:async';

import 'package:dartotsu/Api/Services/Anilist/Queries.dart';
import 'package:dartotsu/Core/Services/Model/Anime.dart';
import 'package:dartotsu/Core/Services/Model/Manga.dart';
import 'package:dartotsu/Core/Services/Model/Media.dart';
import 'package:dartotsu/Core/Services/Screens/ServiceScreens.dart';
import 'package:dartotsu/Model/SearchResults.dart';
import 'package:dartotsu/Screen/Calendar/CalendarState.dart';
import 'package:dartotsu/Screen/Feed/ScreenWidgetListState.dart';
import 'package:dartotsu/Screen/MediaList/CatchUp.dart';
import 'package:dartotsu/Screen/Search/SavedSearch.dart';
import 'package:dartotsu/Screen/Search/SearchState.dart';
import 'package:flutter_test/flutter_test.dart';

class _Search extends SearchScreenView {
  final requests = <SearchResults>[];
  final replies = <Completer<SearchResults?>>[];

  @override
  Future<SearchResults?> search(SearchResults query) {
    requests.add(query);
    final result = Completer<SearchResults?>();
    replies.add(result);
    return result.future;
  }
}

class _Feed extends ScreenWidgetListState {
  _Feed(List<Completer<List<Media>?>> replies)
      : super(
          loader: () => const Stream<List<ScreenWidget>>.empty(),
          cacheId: null,
          reloadOn: null,
          sectionTypeOf: null,
          isHiddenFn: null,
          chips: const [FeedChip('a', 'A'), FeedChip('b', 'B')],
          onChipFn: (_) {
            final result = Completer<List<Media>?>();
            replies.add(result);
            return result.future;
          },
          isVisible: () => true,
          verticalTail: false,
        );

  @override
  bool get mounted => true;
}

void discoveryTests() {
  test('a deferred feed update cannot request multiple pages from one footer', () async {
    final feed = _Feed([]);
    addTearDown(feed.onClose);
    const title = 'Popular Anime';
    final pages = <int>[];
    feed.order.add(title);
    feed.mediaByTitle[title] = [Media(shareLink: '', id: 'first')];
    feed.loadMoreFns[title] = (page) async {
      pages.add(page);
      return [Media(shareLink: '', id: 'card-$page')];
    };
    feed.compose([]);
    await feed.loadTail(title);
    await feed.loadTail(title);
    expect(pages, [2]);
    feed.compose([]);
    await feed.loadTail(title);
    expect(pages, [2, 3]);
  });

  test('switching feed filters A to B to A keeps only the newest A', () async {
    final replies = <Completer<List<Media>?>>[];
    final feed = _Feed(replies);
    addTearDown(feed.onClose);
    final first = feed.selectChip('a');
    final second = feed.selectChip('b');
    final last = feed.selectChip('a');
    replies[0].complete([Media(shareLink: '', id: 'old')]);
    replies[1].complete([]);
    await Future.wait([first, second]);
    expect(feed.chipLoading.value, isTrue);
    expect(feed.chipMedia.value, isNull);
    replies[2].complete([Media(shareLink: '', id: 'new')]);
    await last;
    expect(feed.chipMedia.value?.single.id, 'new');
    await feed.selectChip('a');
    expect(feed.chipLoading.value, isFalse);
    expect(feed.chipMedia.value, isNull);
  });

  test('saved searches restore exclusions, sort and list filters on page one', () {
    for (final type in SearchType.values) {
      final q = SearchResults(
        type: type, search: ' Sky ', onList: false, seasonYear: 2026,
        sort: 'SCORE_DESC', genres: ['Romance', 'Comedy'], page: 3,
        excludedTags: ['War'], excludedGenres: ['Action'],
      );
      final signature = searchSignature(q);
      final snapshot = searchRequest(q);
      snapshot.genres!.clear();
      expect(snapshot.page, 3);
      q.genres = ['Comedy', 'Romance', 'Comedy'];
      expect(searchSignature(q), signature);
      final saved = SavedSearch('Weekend', signature);
      final restored = SavedSearch.read(['bad', saved.encode()], type).single.restore();
      expect(restored.search, 'Sky');
      expect(restored.type, type);
      expect(restored.onList, false);
      expect(restored.page, 1);
      expect(restored.sort, 'SCORE_DESC');
      expect(restored.seasonYear, 2026);
      for (final chip in restored.toChipList()) {
        if (chip.type.startsWith('EXCLUDED')) restored.removeChip(chip);
      }
      expect(restored.excludedGenres, isEmpty);
      expect(restored.excludedTags, isEmpty);
      expect(saved.restore().excludedTags, ['War']);
    }
  });

  test('shortcuts are scoped to each account, tracker and search type', () {
    expect({
      savedSearchKey('mal', 1, SearchType.ANIME),
      savedSearchKey('mal', 2, SearchType.ANIME),
      savedSearchKey('mal', null, SearchType.ANIME),
      savedSearchKey('anilist', 1, SearchType.ANIME),
      savedSearchKey('mal', 1, SearchType.MANGA),
    }, hasLength(5));
    final q = SearchResults(type: SearchType.MANGA, onList: true);
    final rows = [SavedSearch('Mine', searchSignature(q)).encode()];
    expect(SavedSearch.read(rows, SearchType.ANIME), isEmpty);
    expect(SavedSearch.read(rows, SearchType.MANGA), hasLength(1));
  });

  testWidgets('typing rejects old results and a failed page retries in place', (tester) async {
    final view = _Search();
    final state = SearchState(initialType: MediaType.anime, view: view);
    addTearDown(state.onClose);
    state.useTerm('first');
    state.controller.text = 'second';
    state.onTermChanged('second');
    view.replies.first.complete(SearchResults(results: [Media(shareLink: '', id: 'stale')]));
    await tester.pump();
    expect(state.items, isEmpty);
    state.useTerm('second');
    await tester.pump(const Duration(milliseconds: 500));
    expect(view.requests.map((q) => q.search), ['first', 'second']);
    final media = Media(shareLink: '', id: 'latest');
    view.replies.last.complete(SearchResults(results: [media], hasNextPage: true));
    await tester.pump();
    expect(state.items.single, media);
    final pending = state.search();
    view.replies.last.complete(null);
    await pending;
    expect(state.failed.value, isTrue);
    state.retryPage();
    expect(view.requests.last.page, 2);
    view.replies.last.complete(SearchResults(results: [Media(shareLink: '', id: 'next')]));
    await tester.pump();
    expect(state.items.length, 2);
    expect(state.failed.value, isFalse);
  });

  test('catch up ignores future episodes and duplicate custom list entries', () {
    final a = Media(shareLink: '', id: '7', status: 'RELEASING', userStatus: 'CURRENT',
        userProgress: 2, anime: Anime(totalEpisodes: 12, nextAiringEpisode: 5));
    expect(catchUpGap(a), 2);
    expect(catchUpItems([a, a]), [a]);
    a.userProgress = 4;
    expect(catchUpGap(a), 0);
    a.anime!.nextAiringEpisode = null;
    expect(availableThrough(a), isNull);
    a.status = 'FINISHED';
    expect(catchUpGap(a), 8);
    for (final status in ['DROPPED', 'PLANNING', 'COMPLETED', 'PAUSED']) {
      a.userStatus = status;
      expect(catchUpGap(a), 0);
    }
  });

  test('finished manga use chapter counts and require known progress', () {
    final book = Media(shareLink: '', id: '8', status: 'FINISHED', userStatus: 'REPEATING',
        manga: Manga(totalChapters: 85));
    expect(catchUpGap(book), 0);
    book.userProgress = 79;
    expect(catchUpGap(book), 6);
    book.status = 'RELEASING';
    expect(catchUpGap(book), 0);
  });

  test('calendar covers whole local dates, including a year boundary', () {
    final now = DateTime(2026, 12, 29, 22, 45);
    int seconds(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
    final doc = calendarSelection(1, seconds(now));
    expect(doc, contains('airingAt_greater: ${seconds(DateTime(2026, 12, 28)) - 1}'));
    expect(doc, contains('airingAt_lesser: ${seconds(DateTime(2027, 1, 4))}'));
    expect(calendarUpcoming(now.subtract(const Duration(seconds: 1)), now), isFalse);
    expect(calendarUpcoming(now, now), isTrue);
    expect(calendarUpcoming(DateTime(2027, 1, 3, 23, 59), now), isTrue);
    expect(calendarUpcoming(DateTime(2027, 1, 4), now), isFalse);
  });

  test('a calendar checkmark needs actual progress and a confirmed number', () {
    CalendarEntry entry(int? number, {bool expected = false}) => CalendarEntry(
      media: Media(shareLink: '', id: '3', userProgress: 6), episode: number,
      expected: expected, airingAt: DateTime(2026),
    );
    expect(calendarCompleted(entry(6)), isTrue);
    expect(calendarCompleted(entry(7)), isFalse);
    expect(calendarCompleted(entry(3, expected: true)), isFalse);
    expect(calendarCompleted(entry(null)), isFalse);
  });
}
