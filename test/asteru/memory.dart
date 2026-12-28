import 'package:dartotsu/Screen/Settings/Categories/CrashReport.dart';
import 'dart:convert';

import 'package:dartotsu/Logger.dart';
import 'package:dartotsu/Screen/Player/Engine/PlaybackMemory.dart';
import 'package:dartotsu/Screen/Player/Engine/SeekPreview.dart';
import 'package:dartotsu/Screen/Player/Engine/StreamProxy.dart';
import 'package:flutter_test/flutter_test.dart';

void memoryTests() {
  test('an idle network abort does not change playback defaults', () {
    final summary = summarizeExit('reason=CRASH_NATIVE status=6 time=2025-01-10 02:00:10 '
        'rssKb=740000 pssKb=24 importance=100 process=main phase=idle\n'
        'trace=assertion,network,art')!;
    expect(summary, contains('player closed'));
    expect(playbackBuffers(64, reduced: false), (ahead: 64, back: 64));
  });

  test('report identifies the known Android context assertion without leaking log text', () {
    const raw = 'reason=CRASH_NATIVE status=6 time=2025-01-10 02:00:10 '
        'rssKb=740000 pssKb=24 importance=100 process=main phase=unknown\n'
        'trace=assertion,network,art,networkinit,previousnone,private\n'
        'frames=network+1ca2ff,private+8123,art+27,https://private.example\n'
        'description=private token\nbuild=earlier';
    final report = formatCrashReport([raw], '0.3.10+110', 37)!;
    expect(report, contains('assertion failed: previous.is_none()'));
    expect(report, contains('RhttpPlugin.initAndroid'));
    expect(report, contains('before the current update'));
    expect(report, contains('network+1ca2ff  art+27'));
    expect(report, isNot(contains('private')));
    expect(report, isNot(contains('token')));
  });

  test('reports cap history, handle missing traces and reject raw log text', () {
    const event = 'reason=LOW_MEMORY status=0 time=2025-01-10 02:00:10 rssKb=0';
    expect(formatCrashReport([], '1', 29), isNull);
    expect(formatCrashReport(['https://private', 'invalid'], '1', 31), isNull);
    final report = formatCrashReport(List.filled(9, event), '1', 31)!;
    expect(RegExp('LOW_MEMORY').allMatches(report).length, 5);
    expect(report, isNot(contains('Module offsets')));
  });

  test('only allowlisted trace categories are displayed', () {
    final label = summarizeExit('reason=CRASH_NATIVE status=6 time=2025-01-10 02:00:10 '
        'rssKb=909312 pssKb=24 importance=100 process=main phase=reduced\n'
        'trace=allocator,mpv,secret,codec')!;
    expect(label, contains('888 MB RSS sampled'));
    expect(label, contains('main process · player open, reduced buffers'));
    expect(label, endsWith('native trace allocator, mpv, codec'));
    expect(label, isNot(contains('secret')));
  });

  test('ahead and rewind limits are independent and do not inflate small buffers', () {
    expect(playbackBuffers(64, reduced: true), (ahead: 16, back: 4));
    expect(playbackBuffers(2, reduced: true), (ahead: 2, back: 2));
  });

  test('memory pressure leaves the next playback session unaffected', () {
    expect(playbackBuffers(96, reduced: true), (ahead: 16, back: 4));
    expect(playbackBuffers(96, reduced: false), (ahead: 96, back: 96));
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
