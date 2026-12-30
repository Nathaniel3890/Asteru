import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../Core/Preferences/PrefManager.dart';
import 'DirectoryGuides.dart';
import 'RepositoryCatalog.dart';

enum DirectorySource {
  hub('Extensions Hub', 'https://extension-download-rho.vercel.app/', 'catalog/hub.html'),
  community('Community', 'https://raw.githubusercontent.com/Nathaniel3890/Asteru/main/catalog/repositories.json',
      'catalog/repositories.json'),
  wotakuAnime.wotaku('aniyomi'),
  wotakuManga.wotaku('mihon'),
  wotakuIReader.wotaku('ireader'),
  wotakuLNReader.wotaku('lnreader'),
  wotakuTsundoku.wotaku('tsundoku'),
  wotakuShosetsu.wotaku('shosetsu'),
  moeAnime.moe('aniyomirepo'),
  moeManga.moe('mihonguide'),
  moeMangayomi.moe('mangayomirepo');

  final String label;
  final String url;
  final String asset;
  final String guide;
  const DirectorySource(this.label, this.url, this.asset) : guide = '';
  const DirectorySource.wotaku(String page) :
      label = 'Wotaku', guide = page,
      url = 'https://raw.githubusercontent.com/wotakumoe/wotaku/main/src/content/ext/$page.md',
      asset = 'catalog/wotaku/$page.md';
  const DirectorySource.moe(String page) :
      label = 'EverythingMoe', guide = page,
      url = 'https://everythingmoe.com/post/$page.html',
      asset = 'catalog/everythingmoe/$page.html';

  String get cacheKey => 'repositoryDirectory/v1/$name';
  List<RepositoryListing> decode(String body) => switch (this) {
    hub => decodeHub(body, label),
    community => decodeDirectory(body, label),
    _ => label == 'Wotaku' ? decodeWotaku(body, guide) : decodeEverythingMoe(body, guide),
  };
}

Future<String> _download(HttpClient client, DirectorySource source) async {
  final request = await client.getUrl(Uri.parse(source.url));
  request.followRedirects = false;
  request.headers.set('Cache-Control', 'no-cache');
  final response = await request.close();
  if (response.statusCode != 200) throw const HttpException('Directory unavailable');
  final bytes = BytesBuilder(copy: false);
  final limit = source.guide.isEmpty ? 384 * 1024 : 96 * 1024;
  await for (final chunk in response) {
    if (bytes.length + chunk.length > limit) {
      throw const FormatException('Directory too large');
    }
    bytes.add(chunk);
  }
  return utf8.decode(bytes.takeBytes());
}

// One background isolate per refresh, even with several guides on each site.
Map<DirectorySource, List<RepositoryListing>> _parse(Map<DirectorySource, String> pages) {
  final result = <DirectorySource, List<RepositoryListing>>{};
  for (final entry in pages.entries) {
    try {
      result[entry.key] = entry.key.decode(entry.value);
    } catch (_) {
      // A changed or malformed page must not replace its last usable snapshot.
    }
  }
  return result;
}

/// One independent snapshot per directory. Only the index of repositories
/// is cached here. Extension downloads and selection belong to the bridge.
class RepositoryDirectory {
  final Future<String> Function(DirectorySource)? fetch;
  final Future<String> Function(String) bundled;
  final String? Function(String) read;
  final void Function(String, String) write;
  final _entries = <DirectorySource, List<RepositoryListing>>{};
  final _fresh = <DirectorySource>{};
  final failed = <DirectorySource>{};

  RepositoryDirectory({
    this.fetch,
    Future<String> Function(String)? bundled,
    String? Function(String)? read,
    void Function(String, String)? write,
  }) : bundled = bundled ?? ((path) => rootBundle.loadString(path)),
       read = read ?? ((key) => loadCustomData<String>(key, location: PrefLocation.CACHE)),
       write = write ?? ((key, value) => saveCustomData<String>(
           key, value, location: PrefLocation.CACHE));

  List<RepositoryListing> get listings => distinctRepositories(
      DirectorySource.values.expand((s) => _entries[s] ?? const <RepositoryListing>[]));

  Future<void> restore() async {
    await Future.wait(DirectorySource.values.map((source) async {
      try {
        final raw = read(source.cacheKey);
        if (raw != null) {
          final data = jsonDecode(raw) as Map;
          final age = DateTime.now().millisecondsSinceEpoch - (data['time'] as int);
          _entries[source] = decodeDirectory(jsonEncode(data['items']), source.label);
          if (age >= 0 && age < const Duration(hours: 12).inMilliseconds) {
            _fresh.add(source);
          }
          return;
        }
      } catch (_) {
        // Recover from a corrupt cache using the packaged snapshot.
      }
      try {
        _entries[source] = source.decode(await bundled(source.asset));
      } catch (_) {
        failed.add(source);
      }
    }));
  }

  Future<void> refresh({bool force = false}) async {
    final due = DirectorySource.values.where((s) => force || !_fresh.contains(s)).toList();
    if (due.isEmpty) return;
    final client = fetch == null ? (HttpClient()..maxConnectionsPerHost = 3) : null;
    final pages = <DirectorySource, String>{};
    try {
      await Future.wait(due.map((source) async {
        try {
          final response = fetch?.call(source) ?? _download(client!, source);
          pages[source] = await response.timeout(const Duration(seconds: 12));
        } catch (_) {
          // Unavailable pages are handled independently below.
        }
      }));
    } finally {
      client?.close(force: true);
    }
    final parsed = pages.isEmpty
        ? <DirectorySource, List<RepositoryListing>>{}
        : await compute(_parse, pages);
    for (final source in due) {
      final items = parsed[source];
      if (items == null) {
        _fresh.remove(source);
        failed.add(source);
        continue;
      }
      _entries[source] = items;
      failed.remove(source);
      _fresh.add(source);
      try {
        write(source.cacheKey, jsonEncode({
          'time': DateTime.now().millisecondsSinceEpoch,
          'items': items.map((e) => e.toJson()).toList(),
        }));
      } catch (_) {
        _fresh.remove(source);
      }
    }
  }
}
