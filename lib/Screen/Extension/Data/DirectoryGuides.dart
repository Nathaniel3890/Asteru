import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart' show ItemType;
import 'package:html/parser.dart' as html;

import 'RepositoryCatalog.dart';

List<RepositoryListing> _checked(List<RepositoryListing> rows) {
  if (rows.isEmpty || rows.length > 200) {
    throw const FormatException('Unexpected guide or no supported indexes');
  }
  return distinctRepositories(rows);
}

/// Read only the repository blocks in Wotaku's public Markdown. The page
/// determines the manager. A "data" URL may be just a website preview.
List<RepositoryListing> decodeWotaku(String body, String guide) {
  final (type, manager) = switch (guide) {
    'aniyomi' => (ItemType.anime, 'aniyomi'),
    'mihon' => (ItemType.manga, 'aniyomi'),
    'ireader' || 'lnreader' || 'tsundoku' || 'shosetsu' => (ItemType.novel, guide),
    _ => throw const FormatException('Unknown Wotaku guide'),
  };
  final rows = <RepositoryListing>[];
  var inBlock = false;
  String? name;
  for (final line in body.split('\n').map((s) => s.trim())) {
    if (line.startsWith(':::')) {
      inBlock = RegExp(r'^:::\s+extrepo\b').hasMatch(line);
      name = null;
    } else if (inBlock && line.startsWith('== ')) {
      name = line.substring(3).trim();
    } else if (inBlock && name != null && line.startsWith('- raw:')) {
      final url = line.substring(6).trim();
      // This compatibility pack uses unprefixed names that the Tsundoku
      // JSON reader cannot import. A future .pb URL can still be discovered.
      if (manager == 'tsundoku' && url.endsWith('/index.min.json') &&
          repositoryIdentity(url) == 'github/wasu-code/novel-compat-shosetsu/repo') {
        continue;
      }
      final item = RepositoryListing.parse({
        'name': name == 'Official' ? (guide == 'lnreader' ? 'LNReader' : 'IReader') : name,
        'url': url, 'type': type.name, 'manager': manager,
      }, 'Wotaku');
      if (item != null) rows.add(item);
    }
  }
  return _checked(rows);
}

// EverythingMoe also links to project pages. Resolve only projects whose
// actual index paths and supported media have been checked. Never follow
// arbitrary links or app intents in the guide.
const _mangayomiProjects = {
  'Mallyd11/mangayomi-anime-extensions': 'main',
  'Swakshan/mangayomi-swak-extensions': 'refs/heads/main',
};
const _indexes = {
  'index.json': ItemType.manga,
  'anime_index.json': ItemType.anime,
  'novel_index.json': ItemType.novel,
};

List<RepositoryListing> decodeEverythingMoe(String body, String guide) {
  final page = html.parse(body);
  final urls = <String>{};
  for (final block in page.querySelectorAll('.code-block')) {
    urls.add(block.text.trim());
  }
  for (final link in page.querySelectorAll('a.repo-btn[href]')) {
    final uri = Uri.tryParse(link.attributes['href']!);
    if (uri == null || uri.host != 'add-repo' ||
        !const {'aniyomi', 'tachiyomi', 'mihon', 'mangayomi'}.contains(uri.scheme)) {
      continue;
    }
    for (final key in const ['url', 'anime_url', 'manga_url', 'novel_url']) {
      final url = uri.queryParameters[key];
      if (url != null) urls.add(url);
    }
  }
  if (guide == 'mangayomirepo') {
    final projects = page.querySelectorAll('a[href]')
        .map((a) => a.attributes['href']!.replaceFirst(RegExp(r'/$'), '').toLowerCase())
        .toSet();
    for (final entry in _mangayomiProjects.entries) {
      if (!projects.contains('https://github.com/${entry.key.toLowerCase()}')) continue;
      for (final file in _indexes.keys) {
        urls.add('https://raw.githubusercontent.com/${entry.key}/${entry.value}/$file');
      }
    }
  }
  final rows = <RepositoryListing>[];
  for (final raw in urls) {
    final url = raw.replaceFirstMapped(
      RegExp(r'^https://github\.com/([\w.-]+/[\w.-]+)/(?:raw|blob)/'),
      (m) => 'https://raw.githubusercontent.com/${m[1]}/',
    );
    if (!url.startsWith('https://raw.githubusercontent.com/')) continue;
    final path = url.split('/');
    if (path.length < 7) continue;
    final type = switch (guide) {
      'aniyomirepo' => ItemType.anime,
      'mihonguide' => ItemType.manga,
      'mangayomirepo' => _indexes[path.last],
      _ => null,
    };
    if (type == null) continue;
    final item = RepositoryListing.parse({
      'name': path[3], 'url': url, 'type': type.name,
      'manager': guide == 'mangayomirepo' ? 'mangayomi' : 'aniyomi',
    }, 'EverythingMoe');
    if (item != null) rows.add(item);
  }
  return _checked(rows);
}
