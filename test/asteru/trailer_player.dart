import 'package:dartotsu/Screen/Detail/Trailer/TrailerState.dart'
    show AndroidTrailer, youtubeId;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void trailerPlayerTests() {
  const id = 'aB1_2-34567';
  test('linked YouTube URLs preserve the exact video ID', () {
    for (final url in [
      'https://www.youtube.com/watch?v=$id&t=6',
      'https://m.youtube.com/watch?v=$id',
      'https://youtu.be/$id?si=ABC',
      'https://www.youtube-nocookie.com/embed/$id?rel=0',
      'https://youtube.com/shorts/$id',
      'https://youtube.com/live/$id',
    ]) {
      expect(youtubeId(url), id);
    }
    for (final url in [
      'https://notyoutube.com/watch?v=$id',
      'https://www.youtube.com.example.com/watch?v=$id',
      'https://youtube.com/watch?v=tooShort',
      'https://youtube.com/watch?v=$id%26x',
      'file://youtube.com/watch?v=$id',
    ]) {
      expect(youtubeId(url), isNull);
    }
  });

  testWidgets('only a separate explicit action opens an external app', (tester) async {
    final calls = <MethodCall>[];
    final bus = tester.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(AndroidTrailer.channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => bus.setMockMethodCallHandler(AndroidTrailer.channel, null));
    expect(await AndroidTrailer.open('bad-id#', 'PV'), isFalse);
    expect(calls, isEmpty);
    expect(await AndroidTrailer.open(id, 'Example · PV 1'), isTrue);
    expect(calls.single.method, 'play');
    expect(calls.single.arguments, {'id': id, 'title': 'Example · PV 1'});
    expect(await AndroidTrailer.open(id, 'PV', external: true), isTrue);
    expect(calls.last.method, 'openExternal');
    expect(calls.last.arguments['id'], id);
  });

  testWidgets('failed player launch never redirects to the browser', (tester) async {
    final bus = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    bus.setMockMethodCallHandler(AndroidTrailer.channel, (call) async {
      calls.add(call.method);
      throw PlatformException(code: 'trailer');
    });
    addTearDown(() => bus.setMockMethodCallHandler(AndroidTrailer.channel, null));
    expect(await AndroidTrailer.open(id, 'PV 1'), isFalse);
    expect(calls, ['play']);
  });
}
