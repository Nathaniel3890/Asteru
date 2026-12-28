import 'dart:convert';

import 'package:dartotsu/Logger.dart';
import 'package:dartotsu/Screen/Player/Engine/PlaybackMemory.dart';
import 'package:dartotsu/Screen/Player/Engine/SeekPreview.dart';
import 'package:dartotsu/Screen/Player/Engine/StreamProxy.dart';
import 'package:flutter_test/flutter_test.dart';

void memoryTests() {
  final now = DateTime(2025, 1, 10, 3);
  const low = '2025-01-10 01:40:00 · LOW_MEMORY (status 0) · 86 MB RSS';
  const crash = '2025-01-10 02:00:10 · CRASH_NATIVE (status 6) · 888 MB RSS';
  test('both older exit formats enable temporary recovery', () {
    expect(recentPlaybackExit(low, now), isTrue);
    expect(recentPlaybackExit(crash, now), isTrue);
    expect(recentPlaybackExit(crash, DateTime(2025, 1, 11, 2, 0, 10)), isFalse);
    expect(recentPlaybackExit(crash, DateTime(2025, 1, 9)), isFalse);
  });

  test('ignore unrelated exits, helpers, closed players and invalid dates', () {
    for (final value in [
      '', '$crash · helper process', '$low · player closed',
      'bad date · CRASH_NATIVE (status 6)', low.replaceFirst('LOW_MEMORY', 'ANR'),
    ]) {
      expect(recentPlaybackExit(value, now), isFalse);
    }
  });

  test('only allowlisted trace categories are displayed', () {
    final label = summarizeExit('reason=CRASH_NATIVE status=6 time=2025-01-10 02:00:10 '
        'rssKb=909312 pssKb=24 importance=100 process=main phase=reduced\n'
        'trace=allocator,mpv,secret,codec')!;
    expect(label, contains('888 MB RSS sampled'));
    expect(label, contains('main process · player open, reduced buffers'));
    expect(label, endsWith('native trace allocator, mpv, codec'));
    expect(label, isNot(contains('secret')));
    expect(recentPlaybackExit(label, now), isTrue);
  });

  test('ahead and rewind limits are independent and do not inflate small buffers', () {
    expect(playbackBuffers(64, reduced: false), (ahead: 32, back: 8));
    expect(playbackBuffers(64, reduced: true), (ahead: 16, back: 4));
    expect(playbackBuffers(2, reduced: true), (ahead: 2, back: 2));
  });

  test('manual budgets work normally and are capped during recovery', () {
    expect(playbackBuffers(96, reduced: false, custom: true), (ahead: 96, back: 96));
    expect(playbackBuffers(96, reduced: true, custom: true), (ahead: 16, back: 4));
  });

  test('manifest limit applies across chunks without breaking unicode', () async {
    final data = utf8.encode('#EXTM3U\n猫');
    Stream<List<int>> pieces() => Stream.fromIterable([
      data.sublist(0, data.length - 1), [data.last],
    ]);
    expect(await readPlaylist(pieces(), limit: data.length), '#EXTM3U\n猫');
    await expectLater(readPlaylist(pieces(), limit: data.length - 1), throwsFormatException);
  });

  testWidgets('closing immediately cancels any pending preview', (tester) async {
    var opens = 0;
    final preview = SeekPreview(() => throw StateError('main player used'), () {
      opens++;
      return null;
    }, () => {});
    preview.seek(const Duration(seconds: 7));
    await preview.releaseNow();
    await tester.pump(const Duration(milliseconds: 100));
    expect(opens, 0);
    preview.seek(const Duration(seconds: 8));
    await tester.pump(const Duration(milliseconds: 100));
    expect(opens, 1);
    preview.seek(const Duration(seconds: 9));
    await preview.dispose();
    await preview.dispose();
    await tester.pump(const Duration(milliseconds: 100));
    expect(opens, 1);
    expect(preview.covered.value, isFalse);
  });
}
