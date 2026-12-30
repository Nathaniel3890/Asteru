import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../Core/Preferences/PrefManager.dart';
import 'RepositoryCatalog.dart';

enum DirectorySource {
  hub('Extensions Hub', 'https://extension-download-rho.vercel.app/', 'catalog/hub.html'),
  community('Community', 'https://raw.githubusercontent.com/Nathaniel3890/Asteru/main/catalog/repositories.json',
      'catalog/repositories.json');

  final String label;
  final String url;
  final String asset;
  const DirectorySource(this.label, this.url, this.asset);

  String get cacheKey => 'repositoryDirectory/v1/$name';
  List<RepositoryListing> decode(String body) => this == hub
      ? decodeHub(body, label)
      : decodeDirectory(body, label);
}

Future<String> _download(DirectorySource source) async {
  final client = HttpClient();
  Future<String> read() async {
    final request = await client.getUrl(Uri.parse(source.url));
    request.followRedirects = false;
    request.headers.set('Cache-Control', 'no-cache');
    final response = await request.close();
    if (response.statusCode != 200) throw const HttpException('Directory unavailable');
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 384 * 1024) {
        throw const FormatException('Directory too large');
      }
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }

  try {
    return await read().timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}

List<RepositoryListing> _parse((DirectorySource, String) input) =>
    input.$1.decode(input.$2);

/// One independent snapshot per directory. Only the index of repositories
/// is cached here. Extension downloads and selection belong to the bridge.
class RepositoryDirectory {
  final Future<String> Function(DirectorySource) fetch;
  final Future<String> Function(String) bundled;
  final String? Function(String) read;
  final void Function(String, String) write;
  final _entries = <DirectorySource, List<RepositoryListing>>{};
  final _fresh = <DirectorySource>{};
  final failed = <DirectorySource>{};

  RepositoryDirectory({
    this.fetch = _download,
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
    await Future.wait(DirectorySource.values.map((source) async {
      if (!force && _fresh.contains(source)) return;
      try {
        final body = await fetch(source);
        final items = await compute(_parse, (source, body));
        _entries[source] = items;
        failed.remove(source);
        _fresh.add(source);
        write(source.cacheKey, jsonEncode({
          'time': DateTime.now().millisecondsSinceEpoch,
          'items': items.map((e) => e.toJson()).toList(),
        }));
      } catch (_) {
        _fresh.remove(source);
        failed.add(source);
      }
    }));
  }
}
