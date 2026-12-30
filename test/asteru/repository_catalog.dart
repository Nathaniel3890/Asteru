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
    final combined = distinctRepositories(entries);
    expect(combined.map((e) => e.key).toSet(), hasLength(combined.length));
    expect(combined.length, lessThan(entries.length));
    expect(combined.where((e) => e.type == ItemType.anime), hasLength(7));
    expect(combined.where((e) => e.type == ItemType.manga), hasLength(8));
    expect(combined.where((e) => e.type == ItemType.novel), hasLength(9));
    final keiyoushi = combined.singleWhere((e) => e.matches('keiyoushi'));
    for (final label in ['Wotaku', 'EverythingMoe', 'Extensions Hub']) {
      expect(keiyoushi.fromDirectory(label), isTrue);
    }
    expect(keiyoushi.fromDirectory('Community'), isFalse);
    expect(combined.where((e) => e.matches('wotaku ireader')), hasLength(1));
    expect(combined.where((e) => e.matches('Swakshan EverythingMoe')), hasLength(3));
    expect(combined.where((e) => e.matches('Mallyd11 Community EverythingMoe')), hasLength(3));
    expect(combined.any((e) => e.matches('m2k3a')), isFalse);
  });

  test('Wotaku reads new raw indexes in repository blocks only', () {
    final data = '''
== Unrelated
- raw: $raw/other/index.min.json
::: extrepo {scheme=aniyomi}

== New provider
- url: https://github.com/Tester/Library
- raw: $raw/index.min.json
- data: $raw/unrelated/index.pb

== Unsupported
- raw: https://127.0.0.1/path/index.pb
:::
== Not a repo
- raw: $raw/after/index.pb
''';
    final entry = DirectorySource.wotakuAnime.decode(data).single;
    expect(entry.type, ItemType.anime);
    expect(entry.name, 'New provider');
    expect(entry.url, '$raw/index.min.json');
    expect(() => DirectorySource.wotakuLNReader.decode(data), throwsFormatException);
    expect(() => DirectorySource.wotakuManga.decode('<p>offline</p>'), throwsFormatException);
  });

  test('EverythingMoe accepts new direct links and ignores unrelated intents', () {
    final encoded = Uri.encodeComponent('$raw/anime_index.json');
    final rows = DirectorySource.moeMangayomi.decode('''
<a class="repo-btn" href="mangayomi://add-repo?anime_url=$encoded">add</a>
<div class="code-block">$raw/index.json</div>
<a class="repo-btn" href="other://add-repo?url=$raw/novel_index.json">unexpected</a>
<a href="https://github.com/unknown/untested">unverified project</a>
<div class="code-block">https://other.invalid/index.json</div>
''');
    expect(rows.map((r) => r.type), unorderedEquals([ItemType.manga, ItemType.anime]));
    expect(rows.every((r) => r.manager == 'mangayomi'), isTrue);
    expect(() => DirectorySource.moeAnime.decode('<script>$raw/index.pb</script>'),
        throwsFormatException);
  });

  test('Shosetsu takes the parent directory and recognizes a saved mirror', () {
    const source = DirectorySource.wotakuShosetsu;
    final rows = source.decode(asset(source.asset));
    expect(rows, hasLength(4));
    final main = rows.singleWhere((r) => r.name == 'ShosetsuOrg');
    expect('${main.installUrl}index.json', main.url);
    const mirror = 'https://repo.shosetsu.app/universe/';
    expect(savedDirectoryUrl(main, [mirror]), mirror);
    expect(rows.every((r) => r.type == ItemType.novel && r.manager == 'shosetsu'), isTrue);
    expect(RepositoryListing.parse({...main.toJson(), 'manager': 'mangayomi',
        'type': 'manga'}, 'Hub'), isNull);
  });

  test('novel guide routes supported listings to their own manager', () {
    for (final s in [DirectorySource.wotakuIReader, DirectorySource.wotakuLNReader,
        DirectorySource.wotakuTsundoku]) {
      final entry = s.decode(asset(s.asset)).single;
      expect(entry.manager, s.guide);
      expect(entry.type, ItemType.novel);
      expect(entry.installUrl, entry.url);
    }
  });

  test('a failed Wotaku page preserves its cache without freezing the rest', () async {
    final cache = <String, String>{};
    var pass = 1;
    RepositoryDirectory create() => RepositoryDirectory(
      bundled: (path) async => asset(path),
      read: (key) => cache[key],
      write: (key, value) => cache[key] = value,
      fetch: (s) async {
        if (s == DirectorySource.wotakuManga) {
          return pass == 1 ? '::: extrepo\n== Sample manga\n- raw: $raw/index.pb\n:::'
              : 'Guide is unavailable';
        }
        if (pass == 2 && s == DirectorySource.wotakuAnime) {
          return '::: extrepo\n== New anime\n- raw: $raw/index.pb\n:::';
        }
        return asset(s.asset);
      },
    );
    final c = create();
    await c.restore();
    await c.refresh();
    expect(c.failed, isEmpty);
    pass = 2;
    await c.refresh(force: true);
    expect(c.failed, {DirectorySource.wotakuManga});
    final restored = create();
    await restored.restore();
    expect(restored.listings.any((r) => r.name == 'Sample manga'), isTrue);
    expect(restored.listings.any((r) => r.name == 'New anime'), isTrue);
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
        if (source != DirectorySource.community) return asset(source.asset);
        final rows = jsonDecode(asset(source.asset)) as List;
        return jsonEncode(online ? rows : rows.take(1).toList());
      },
    );
    final count = DirectorySource.values.length;
    final first = create();
    await first.restore();
    expect(requests, isEmpty);
    await first.refresh();
    expect(first.failed, isEmpty);
    expect(first.listings.first.name, 'Example');
    expect(requests, hasLength(count));
    final next = create();
    await next.restore();
    await next.refresh();
    expect(requests, hasLength(count));
    online = false;
    await next.refresh(force: true);
    expect(requests, hasLength(count * 2));
    expect(next.failed, {DirectorySource.hub});
    expect(next.listings.where((e) => e.fromDirectory('Community')).map((e) => e.name), ['IReader']);
    final recovered = create();
    await recovered.restore();
    expect(recovered.listings.map((e) => e.name), containsAll(['Example', 'IReader']));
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
    expect(c.failed, hasLength(DirectorySource.values.length));
    expect(c.listings.first.name, 'Example');
    expect(c.listings.any((r) => r.name == 'IReader'), isTrue);
  });
}
