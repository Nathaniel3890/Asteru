import 'dart:convert';

import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart' show ItemType;
import 'package:html/parser.dart' as html;

const repositoryKinds = [ItemType.anime, ItemType.manga, ItemType.novel];

String repositoryKindName(ItemType type) => switch (type) {
  ItemType.anime => 'Anime',
  ItemType.manga => 'Manga',
  ItemType.novel => 'Novels',
};

/// Use the same identity for GitHub's raw URLs, branch references and
/// index representations. Preserve case-sensitive branch and subfolder names.
String repositoryIdentity(String input) {
  final raw = input.trim().replaceAll(RegExp(r'/+$'), '');
  if (raw == 'https://repo.shosetsu.app/universe') {
    return 'https://gitlab.com/shosetsuorg/extensions/-/raw/dev';
  }
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.hasQuery || uri.hasFragment) return raw;
  final parts = uri.pathSegments.toList();
  if (uri.host == 'github.com' && parts.length >= 4 &&
      const {'raw', 'blob'}.contains(parts[2])) {
    parts.removeAt(2);
  } else if (uri.host != 'raw.githubusercontent.com') {
    return raw.replaceFirst(RegExp(r'/(index\.min\.json|index\.pb|repo\.json)$'), '');
  }
  if (parts.length < 3) return raw;
  if (parts.length >= 5 && parts[2] == 'refs' && parts[3] == 'heads') {
    parts.removeRange(2, 4);
  }
  if (const {'index.min.json', 'index.pb', 'repo.json'}.contains(parts.last)) {
    parts.removeLast();
  }
  return ['github', parts[0].toLowerCase(), parts[1].toLowerCase(),
    ...parts.skip(2)].join('/');
}

class RepositoryListing {
  final String name;
  final String url;
  final ItemType type;
  final String manager;
  final String origin;
  const RepositoryListing(this.name, this.url, this.type, this.manager, this.origin);

  // Shosetsu's bridge appends index.json itself and stores the directory.
  String get installUrl => manager == 'shosetsu'
      ? url.substring(0, url.length - 'index.json'.length) : url;

  String get key => '${type.name}/$manager/${repositoryIdentity(installUrl)}';

  String get project {
    final uri = Uri.parse(url);
    if (uri.host.endsWith('.github.io')) {
      return '${uri.host}/${uri.pathSegments.first}';
    }
    return uri.pathSegments.take(2).join('/');
  }

  bool fromDirectory(String label) => origin.split(' · ').contains(label);

  String get managerLabel => switch (manager) {
    'aniyomi' => type == ItemType.manga ? 'Aniyomi · Mihon' : 'Aniyomi',
    'ireader' => 'IReader',
    'lnreader' => 'LNReader',
    'shosetsu' => 'Shosetsu',
    'tsundoku' => 'Tsundoku',
    'mangayomi' => 'Mangayomi',
    _ => manager,
  };

  bool matches(String search) {
    final text = '$name $project $managerLabel $origin ${repositoryKindName(type)}'
        .toLowerCase();
    return search.toLowerCase().trim().split(RegExp(r'\s+')).every(text.contains);
  }

  Map<String, String> toJson() => {
    'name': name, 'url': url, 'type': type.name, 'manager': manager,
  };

  // Directory results are suggestions. Restrict them to explicit public
  // index URLs. Other providers can still be added with the manual dialog.
  static RepositoryListing? parse(Object? data, String origin) {
    if (data is! Map) return null;
    final type = repositoryKinds.where((t) => data['type'] == t.name).firstOrNull;
    final name = data['name'];
    final manager = data['manager'];
    final url = data['url'];
    if (type == null || manager is! String || url is! String || name is! String ||
        name.trim().isEmpty || name.length > 70 || url.length > 380 ||
        RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(name)) {
      return null;
    }
    const shosetsuIndexes = {
      'https://gitlab.com/shosetsuorg/extensions/-/raw/dev/index.json',
      'https://repo.shosetsu.app/universe/index.json',
      'https://jobobby04.github.io/ShosetsuExtensions/master/index.json',
    };
    if (!(manager == 'shosetsu' && shosetsuIndexes.contains(url)) &&
        !RegExp(r'^https://raw\.githubusercontent\.com/[a-zA-Z0-9-]+/[a-zA-Z0-9_.-]+/([a-zA-Z0-9_.-]+/)+[a-zA-Z0-9_.-]+$').hasMatch(url) &&
        !RegExp(r'^https://codeberg\.org/[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+/raw/branch/([a-zA-Z0-9_.-]+/)+[a-zA-Z0-9_.-]+$').hasMatch(url)) {
      return null;
    }
    if (url.split('/').any((p) => p == '.' || p == '..')) return null;
    final file = url.split('/').last;
    if (manager == 'lnreader' || manager == 'shosetsu') {
      final expected = manager == 'lnreader' ? 'plugins.min.json' : 'index.json';
      if (type != ItemType.novel || file != expected) return null;
    } else if (manager == 'mangayomi') {
      final expected = switch (type) {
        ItemType.anime => 'anime_index.json',
        ItemType.manga => 'index.json',
        ItemType.novel => 'novel_index.json',
      };
      if (file != expected) return null;
    } else {
      final allowed = type == ItemType.novel
          ? const {'ireader', 'tsundoku'}
          : const {'aniyomi'};
      if (!allowed.contains(manager) ||
          !const {'index.min.json', 'index.pb'}.contains(file)) {
        return null;
      }
    }
    return RepositoryListing(name.trim(), url, type, manager, origin);
  }
}

List<RepositoryListing> distinctRepositories(Iterable<RepositoryListing> input) {
  final byKey = <String, RepositoryListing>{};
  for (final item in input) {
    final key = item.key;
    final existing = byKey[key];
    if (existing == null) {
      byKey[key] = item;
      continue;
    }
    final origins = {...existing.origin.split(' · '), ...item.origin.split(' · ')};
    // Keep the current protobuf endpoint if another directory still lists JSON.
    final chosen = item.url.endsWith('/index.pb') ? item : existing;
    byKey[key] = RepositoryListing(existing.name, chosen.url, item.type,
        item.manager, origins.join(' · '));
  }
  return byKey.values.toList();
}

List<RepositoryListing> decodeDirectory(String body, String origin) {
  final data = jsonDecode(body);
  if (data is! List || data.isEmpty || data.length > 200) {
    throw const FormatException('Unexpected repository directory');
  }
  final entries = distinctRepositories(
      data.map((r) => RepositoryListing.parse(r, origin)).whereType<RepositoryListing>());
  if (entries.isEmpty) throw const FormatException('No supported indexes');
  return entries;
}

// Only read data from the Hub's repository picker. No scripts, frames or
// extension files are loaded while browsing the directory.
List<RepositoryListing> decodeHub(String body, String origin) {
  final options = html.parse(body).querySelectorAll('select#repoSelector option[data-url]');
  if (options.isEmpty || options.length > 200) {
    throw const FormatException('Unexpected repository selector');
  }
  final label = RegExp(r'^(.+?)\s*\((anime|manga|novels?)\)$', caseSensitive: false);
  final entries = <RepositoryListing>[];
  for (final option in options) {
    final parts = label.firstMatch(option.text.trim());
    if (parts == null) continue;
    var url = option.attributes['data-url']!.trim();
    final category = parts[2]!.toLowerCase();
    final type = category == 'novels' ? 'novel' : category;
    final identity = repositoryIdentity(url);
    if (url.endsWith('/index.min.json')) {
      // The old JSON indexes are retired or use a different package format.
      if (const {
        'github/almightyhak/extensions/main',
        'github/ni3x/aniyomi-extensions/repo',
        'github/yuzono/manga-repo/repo',
        'github/dannovels/novel-extensions/repo',
      }.contains(identity)) {
        continue;
      }
      if (const {
        'github/secozzi/aniyomi-extensions/repo',
        'github/keiyoushi/extensions/repo',
        'github/suwayomi/tachiyomi-extension/repo',
      }.contains(identity)) {
        url = url.replaceFirst(RegExp(r'index\.min\.json$'), 'index.pb');
      }
    }
    final manager = const {'anime_index.json', 'novel_index.json', 'index.json'}
            .contains(url.split('/').last)
        ? 'mangayomi'
        : type != 'novel'
            ? 'aniyomi'
            : identity.contains('ireader') ? 'ireader' : 'tsundoku';
    final item = RepositoryListing.parse({
      'name': parts[1], 'url': url, 'type': type, 'manager': manager,
    }, origin);
    if (item != null) entries.add(item);
  }
  if (entries.isEmpty) throw const FormatException('No supported indexes');
  return distinctRepositories(entries);
}

String? savedDirectoryUrl(RepositoryListing item, Iterable<String> urls) {
  if (urls.contains(item.installUrl)) return item.installUrl;
  final identity = repositoryIdentity(item.installUrl);
  return urls.where((url) {
    // An obsolete JSON-only endpoint cannot substitute for its replacement.
    if (item.url.endsWith('/index.pb') && url.endsWith('/index.min.json')) return false;
    return repositoryIdentity(url) == identity;
  }).firstOrNull;
}
