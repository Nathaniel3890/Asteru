import 'dart:convert';
import 'dart:io';

import 'package:dartotsu/Screen/Extension/Data/RepositoryCatalog.dart';
import 'package:dartotsu/Screen/Extension/Data/RepositoryDirectory.dart';
import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart' show ItemType;
import 'package:flutter_test/flutter_test.dart';

void repositoryCatalogTests() {
  const raw = 'https://raw.githubusercontent.com/Tester/Library/repo';
  const hub = '<select id="repoSelector">'
      '<option data-url="$raw/index.min.json">Example (Anime)</option></select>';
  String asset(String file) => File(file).readAsStringSync();

  test('shipped directory covers anime, manga and novels in multiple formats', () {
    final entries = DirectorySource.values.expand((s) => s.decode(asset(s.asset))).toList();
    for (final kind in repositoryKinds) {
      expect(entries.where((e) => e.type == kind).map((e) => e.manager).toSet().length,
          greaterThanOrEqualTo(2));
    }
    expect(entries.any((e) => e.matches('novels ireader')), isTrue);
    expect(entries.any((e) => e.matches('mihon keiyoushi') && e.url.endsWith('.pb')), isTrue);
    expect(entries.any((e) => e.matches('hollow')), isTrue);
    expect(entries.any((e) => e.matches('dannovels')), isFalse);
    expect(distinctRepositories(entries), hasLength(entries.length));
  });

  test('new Hub entries are discovered by type, ignoring unrelated page links', () {
    final list = decodeHub('''<a href="$raw/index.min.json">Ignore</a>
        <select id="repoSelector">
          <option data-url="$raw/index.min.json">One (Manga)</option>
          <option data-url="$raw/novel_index.json">Two (Novels)</option>
          <option data-url="http://localhost/index.min.json">Other (Anime)</option>
          <option data-url="$raw/index.pb">Duplicate (Manga)</option>
          <option data-url="$raw/index.json">Wrong format (Anime)</option>
        </select>''', 'Hub');
    expect(list.map((r) => r.name), ['One', 'Two']);
    expect(list.last.type, ItemType.novel);
    expect(list.last.manager, 'mangayomi');
    expect(() => decodeHub('<p>temporarily unavailable</p>', 'Hub'), throwsFormatException);
  });

  test('directory rejects untrusted link shapes and incompatible managers', () {
    final row = decodeHub(hub, 'Hub').single.toJson();
    for (final url in [
      'https://raw.githubusercontent.com.example.org/o/r/main/index.min.json',
      'https://raw.githubusercontent.com@localhost/o/r/main/index.min.json',
      '$raw/../index.min.json', '$raw/index.min.json?x=1', '$raw/evil.apk',
      '$raw/index.min.json#test', 'javascript:alert(1)', 'file:///index.pb'
    ]) {
      expect(RepositoryListing.parse({...row, 'url': url}, 'Hub'), isNull);
    }
    expect(RepositoryListing.parse({...row, 'manager': 'ireader'}, 'Hub'), isNull);
  });

  test('reuse manual repository links, except obsolete JSON-only URLs', () {
    final entry = decodeHub(hub, 'Hub').single;
    const manual = 'https://github.com/tester/library/raw/refs/heads/repo/repo.json';
    expect(savedDirectoryUrl(entry, [manual]), manual);
    expect(savedDirectoryUrl(entry, ['$raw/subfolder/index.pb']), isNull);
    final replacement = decodeHub(hub.replaceAll('index.min.json', 'index.pb'), 'Hub').single;
    expect(savedDirectoryUrl(replacement, [entry.url]), isNull);
    expect(savedDirectoryUrl(replacement, [entry.url, replacement.url]), replacement.url);
  });

  test('refresh is independent, cached and reversible on failure', () async {
    final cache = <String, String>{};
    final requests = <DirectorySource>[];
    var online = true;
    RepositoryDirectory create() => RepositoryDirectory(
      bundled: (path) async => asset(path),
      read: (key) => cache[key],
      write: (key, value) => cache[key] = value,
      fetch: (source) async {
        requests.add(source);
        if (source == DirectorySource.hub) return online ? hub : '<html></html>';
        final rows = jsonDecode(asset(source.asset)) as List;
        return jsonEncode(online ? rows : rows.take(1).toList());
      },
    );
    final first = create();
    await first.restore();
    expect(requests, isEmpty);
    await first.refresh();
    expect(first.failed, isEmpty);
    expect(first.listings.first.name, 'Example');
    expect(requests, hasLength(2));
    final next = create();
    await next.restore();
    await next.refresh();
    expect(requests, hasLength(2));
    online = false;
    await next.refresh(force: true);
    expect(requests, hasLength(4));
    expect(next.failed, {DirectorySource.hub});
    expect(next.listings.map((e) => e.name), ['Example', 'IReader']);
    final recovered = create();
    await recovered.restore();
    expect(recovered.listings.map((e) => e.name), ['Example', 'IReader']);
  });

  test('stale snapshots retry and corrupt entries fall back to bundled listings', () async {
    final c = RepositoryDirectory(
      bundled: (path) async => asset(path),
      read: (key) => key == DirectorySource.hub.cacheKey
          ? jsonEncode({'time': 0, 'items': [decodeHub(hub, 'Hub').single.toJson()]})
          : 'invalid',
      write: (_, _) => fail('No new data to store'),
      fetch: (_) async => throw const SocketException('offline'),
    );
    await c.restore();
    await c.refresh();
    expect(c.failed, hasLength(2));
    expect(c.listings.first.name, 'Example');
    expect(c.listings.any((r) => r.name == 'IReader'), isTrue);
  });
}
