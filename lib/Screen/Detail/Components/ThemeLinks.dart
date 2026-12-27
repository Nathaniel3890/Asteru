import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' show YoutubeExplode;

import '../../../Core/NetworkManager/NetworkManager.dart';
import '../../../Core/State/State.dart' show find;
import '../../../Utils/Functions/SnackBar.dart';

enum ThemeService { apple, spotify, youtube }

String _plain(String s) => s.toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();

String _short(String s) => s.replaceFirst(RegExp(r'\s+[（(][^()（）]+[）)]$'), '').trim();

class ThemeTrack {
  final String anime;
  final String title;
  final String artist;
  final bool opening;
  final String number;

  const ThemeTrack({required this.anime, required this.title, required this.artist,
      required this.opening, required this.number});

  String get kind => opening ? 'Opening' : 'Ending';
  String get index => RegExp(r'\d+').firstMatch(number)?.group(0) ?? '';
  String get label => '${opening ? 'OP' : 'ED'}$index';
  String get query => [
    if (title.trim().isNotEmpty) _short(title),
    if (artist.trim().isNotEmpty) _short(artist),
    if (title.trim().isEmpty || artist.trim().isEmpty) anime,
    if (title.trim().isEmpty) label,
  ].join(' ');
  String get videoQuery => '$anime $kind $index ${_short(title)} creditless'.trim();

  Uri search(ThemeService service) => switch (service) {
    ThemeService.apple => Uri.https('music.apple.com', '/us/search', {'term': query}),
    ThemeService.spotify => Uri(scheme: 'https', host: 'open.spotify.com',
        pathSegments: ['search', query]),
    ThemeService.youtube => Uri.https('www.youtube.com', '/results', {'search_query': videoQuery}),
  };

  int? appleId(Object? data) {
    final rows = data is Map ? data['results'] : null;
    final song = _plain(_short(title));
    final singer = _plain(_short(artist));
    if (rows is! List || song.isEmpty || singer.isEmpty) return null;
    for (final row in rows.whereType<Map>()) {
      final id = row['trackId'];
      if (id is int && id > 0 && row['kind'] == 'song' &&
          _plain('${row['trackName']}') == song &&
          _plain('${row['artistName']}') == singer) return id;
    }
    return null;
  }

  bool matchesCut(String candidate, Duration? length) {
    if (length == null || length.inSeconds < 30 || length.inSeconds > 155) return false;
    final text = ' ${_plain(candidate)} ';
    final show = _plain(anime);
    if (show.isEmpty || !text.contains(' $show ')) return false;
    if (RegExp(r'\b(full|cover|reaction|remix|piano|karaoke|amv|nightcore|lyrics|fanmade|extended)\b').hasMatch(text)) return false;
    final match = RegExp(r'\b(opening|ending|op|ed|ncop|nced)\s*(\d*)\b').firstMatch(text);
    if (match == null || opening != const {'opening','op','ncop'}.contains(match[1])) return false;
    final n = match[2]!;
    if (n.isNotEmpty && index.isNotEmpty && n != index) return false;
    final song = _plain(_short(title));
    return song.isNotEmpty && text.contains(' $song ');
  }

  Future<Map> _catalog(Uri uri) async {
    final res = await find<NetworkManager>().get(uri.toString())
        .timeout(const Duration(seconds: 4));
    if (!res.isOk) return const {};
    final data = res.data is String ? jsonDecode(res.data as String) : res.data;
    return data is Map ? data : const {};
  }

  Future<Uri?> resolve(ThemeService service) async {
    if (service == ThemeService.youtube) {
      final yt = YoutubeExplode();
      try {
        final results = await yt.search.search(videoQuery).timeout(const Duration(seconds: 5));
        for (final video in results) {
          if (!video.isLive && matchesCut(video.title, video.duration)) {
            return Uri.https('www.youtube.com', '/watch', {'v': video.id.value});
          }
        }
        return null;
      } finally {
        yt.close();
      }
    }
    if (title.trim().isEmpty || artist.trim().isEmpty) return null;
    final id = appleId(await _catalog(Uri.https('itunes.apple.com', '/search', {
      'term': query, 'entity': 'song', 'country': 'US', 'limit': '12',
    })));
    if (id == null) return null;
    final apple = Uri.https('music.apple.com', '/us/song/$id');
    if (service == ThemeService.apple) return apple;
    final mapping = await _catalog(Uri.https('api.song.link', '/v1-alpha.1/links',
        {'url': apple.toString(), 'userCountry': 'US'}));
    return spotifyTrack(mapping['linksByPlatform']?['spotify']?['url']);
  }
}

Uri? spotifyTrack(Object? value) {
  if (value is! String) return null;
  final uri = Uri.tryParse(value);
  if (uri == null || uri.scheme != 'https' || uri.host != 'open.spotify.com' ||
      uri.userInfo.isNotEmpty || uri.port != 443 ||
      !RegExp(r'^/track/[a-zA-Z0-9]{22}$').hasMatch(uri.path)) return null;
  return Uri.https('open.spotify.com', uri.path);
}

class ThemeLinks extends StatelessWidget {
  final ThemeTrack track;
  const ThemeLinks({super.key, required this.track});

  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.link_rounded, size: 20),
    label: const Text('Open in'),
    onPressed: () => showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface.withAlpha(255),
      barrierColor: Colors.black54,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _Services(track),
    ),
  );
}

class _Services extends StatefulWidget {
  final ThemeTrack track;
  const _Services(this.track);

  @override
  State<_Services> createState() => _ServicesState();
}

class _ServicesState extends State<_Services> {
  ThemeService? busy;

  Future<void> open(ThemeService service, {bool searchOnly = false}) async {
    if (busy != null) return;
    setState(() => busy = service);
    final search = widget.track.search(service);
    Uri? match;
    if (!searchOnly) {
      try {
        match = await widget.track.resolve(service);
      } catch (_) {
        // Catalog lookup is optional. The provider's search always remains available.
      }
    }
    if (!mounted) return;
    for (final uri in [if (match != null) match, search]) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          if (mounted) Navigator.pop(context);
          return;
        }
      } catch (_) {}
      if (!mounted) return;
    }
    setState(() => busy = null);
    snackString('Couldn’t open this link. Check your browser or app.');
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.track;
    return SafeArea(child: SingleChildScrollView(child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          title: Text(t.title.isEmpty ? t.anime : t.title,
              style: Theme.of(context).textTheme.titleLarge),
          subtitle: Text([t.label, if (t.artist.isNotEmpty) t.artist].join(' · ')),
        ),
        const Divider(),
        for (final (service, name, icon, color) in const [
          (ThemeService.apple, 'Apple Music', Icons.music_note_rounded, Color(0xffeb3356)),
          (ThemeService.spotify, 'Spotify', Icons.graphic_eq_rounded, Color(0xff158447)),
          (ThemeService.youtube, 'YouTube', Icons.smart_display_rounded, Color(0xffda2222)),
        ])
          ListTile(
            enabled: busy == null,
            leading: CircleAvatar(backgroundColor: color, child: Icon(icon, color: Colors.white)),
            title: Text(name),
            subtitle: Text(service == ThemeService.youtube
                ? 'Watch the anime ${t.kind.toLowerCase()}'
                : 'Open the song to save it in $name'),
            onTap: () => open(service),
            trailing: busy == service
                ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : IconButton(icon: const Icon(Icons.search_rounded),
                    tooltip: 'Search $name', onPressed: busy == null
                        ? () => open(service, searchOnly: true) : null),
          ),
        const Padding(padding: EdgeInsets.all(14),
          child: Text('If a match isn’t available, the service opens search results.')),
      ]),
    )));
  }
}
