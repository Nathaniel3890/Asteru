import 'AppleCatalog.dart';
import '../../../Utils/Functions/CopyToClip.dart';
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
  final int? appleResourceId;
  final Future<int?> Function()? resourceLookup;
  final String anime;
  final String title;
  final String artist;
  final bool opening;
  final String number;
  final String episodes;

  const ThemeTrack({required this.anime, required this.title, required this.artist,
      required this.opening, required this.number, this.episodes = '', this.appleResourceId, this.resourceLookup});

  String get kind => opening ? 'Opening' : 'Ending';
  String get index => RegExp(r'\d+').firstMatch(number)?.group(0) ?? '1';
  String get label => number.isEmpty ? kind : '${opening ? 'OP' : 'ED'}$index';
  String get query => [
    if (title.trim().isNotEmpty) _short(title),
    if (artist.trim().isNotEmpty) _short(artist),
    if (anime.isNotEmpty && (title.trim().isEmpty || artist.trim().isEmpty)) anime,
    if (title.trim().isEmpty) label,
  ].join(' ');
  String get videoQuery => [
    if (anime.isNotEmpty) anime, kind, if (number.isNotEmpty) index,
    if (title.isNotEmpty) _short(title), 'creditless',
  ].join(' ');

  Uri search(ThemeService service) => switch (service) {
    ThemeService.apple => Uri.https('music.apple.com', '/us/search', {'term': query}),
    ThemeService.spotify => Uri(scheme: 'https', host: 'open.spotify.com',
        pathSegments: ['search', query]),
    ThemeService.youtube => Uri.https('www.youtube.com', '/results', {'search_query': videoQuery}),
  };

  Future<AppleResults> appleSongs({String? manual}) async {
    Future<AppleResults> queryCatalog(int? resource) => findAppleSongs(
      title: title, artist: artist, query: query, resourceId: resource,
      manual: manual, request: _catalog,
    );
    final results = await queryCatalog(appleResourceId);
    if (manual != null || appleResourceId != null || results.match != null ||
        resourceLookup == null) return results;
    try {
      final id = await resourceLookup!().timeout(const Duration(seconds: 2));
      if (id != null) {
        final retry = await queryCatalog(id);
        if (retry.match != null || retry.songs.length > results.songs.length) return retry;
      }
    } catch (_) {
      // Keep the original search results when the optional lookup is down.
    }
    return results;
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
    final apple = (await appleSongs()).match?.link;
    if (apple == null || service == ThemeService.apple) return apple;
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

typedef ThemeVersions = List<(String, VoidCallback)>;

Future<void> showThemeOptions(BuildContext context, ThemeTrack track, {
  VoidCallback? audio,
  ThemeVersions versions = const [],
  bool youtube = false,
}) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: Theme.of(context).colorScheme.surface.withAlpha(255),
  barrierColor: Colors.black54,
  useSafeArea: true,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => _Services(track, audio, versions, youtube),
);

class ThemeLinks extends StatelessWidget {
  final ThemeTrack track;
  const ThemeLinks({super.key, required this.track});

  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.music_note_rounded, size: 20),
    label: const Text('Open in'),
    onPressed: () => showThemeOptions(context, track),
  );
}

class _Services extends StatefulWidget {
  final ThemeTrack track;
  final VoidCallback? audio;
  final ThemeVersions versions;
  final bool youtube;
  const _Services(this.track, this.audio, this.versions, this.youtube);

  @override
  State<_Services> createState() => _ServicesState();
}

class _ServicesState extends State<_Services> {
  ThemeService? busy;
  AppleResults? results;
  late final TextEditingController searchText;

  @override
  void initState() {
    super.initState();
    searchText = TextEditingController(text: widget.track.query);
    if (widget.youtube) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) open(ThemeService.youtube);
      });
    }
  }

  @override
  void dispose() {
    searchText.dispose();
    super.dispose();
  }

  Future<void> openApple(Uri link, {bool browser = false}) async {
    for (final mode in [
      if (!browser) LaunchMode.externalApplication,
      LaunchMode.inAppBrowserView,
    ]) {
      try {
        if (await launchUrl(link, mode: mode)) return;
      } catch (_) {}
      if (!mounted) return;
    }
    snackString('Couldn’t open Apple Music. Try copying the song link.');
  }

  Future<void> lookupApple({bool autoOpen = false}) async {
    if (busy != null) return;
    final term = searchText.text.trim();
    if (!autoOpen && term.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => busy = ThemeService.apple);
    final found = await widget.track.appleSongs(manual: autoOpen ? null : term)
        .timeout(const Duration(seconds: 8),
            onTimeout: () => const AppleResults(null, [], failed: true));
    if (!mounted) return;
    setState(() {
      busy = null;
      results = found;
    });
    // Keep the link available on return, even when Android reports a
    // successful launch but Apple Music only displays its home tab.
    final match = found.match;
    if (autoOpen && match != null) await openApple(match.link);
  }

  Widget applePanel(AppleResults found) {
    return SafeArea(child: SingleChildScrollView(child: Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          BackButton(onPressed: busy == null ? () => setState(() => results = null) : () {}),
          Text('Apple Music', style: Theme.of(context).textTheme.titleLarge),
        ]),
        Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: TextField(
          controller: searchText,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => lookupApple(),
          decoration: InputDecoration(
            labelText: 'Search songs and artists',
            suffixIcon: IconButton(tooltip: 'Search songs', icon: const Icon(Icons.search),
                onPressed: busy == null ? () => lookupApple() : null),
          ),
        )),
        if (busy != null)
          const LinearProgressIndicator()
        else if (found.songs.isEmpty)
          Text(found.failed ? 'Apple Music couldn’t load. Try again or search in the browser.'
              : 'No songs found. Try another title or artist.')
        else if (found.match == null)
          const Text('Choose a recording to open in Apple Music.'),
        if (busy == null)
          for (final song in found.songs)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: Text(song.title),
              subtitle: Text([song.artist, if (song.album.isNotEmpty) song.album].join(' · ')),
              onTap: () => openApple(song.link),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Open song in browser', icon: const Icon(Icons.open_in_browser),
                    onPressed: () => openApple(song.link, browser: true)),
                IconButton(tooltip: 'Copy song link', icon: const Icon(Icons.copy_rounded),
                    onPressed: () => copyToClipboard(song.link.toString())),
              ]),
            ),
        TextButton.icon(
          icon: const Icon(Icons.public),
          label: const Text('Search Apple Music in browser'),
          onPressed: () => openApple(Uri.https('music.apple.com', '/us/search',
              {'term': searchText.text.trim()}), browser: true),
        ),
      ]),
    )));
  }

  Future<void> open(ThemeService service, {bool searchOnly = false}) async {
    if (busy != null) return;
    if (service == ThemeService.apple) {
      await lookupApple(autoOpen: !searchOnly);
      return;
    }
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
    final found = results;
    if (found != null) return applePanel(found);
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
        Align(alignment: AlignmentDirectional.centerStart, child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 4),
          child: Text('Open in', style: Theme.of(context).textTheme.titleMedium),
        )),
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
        if (widget.audio != null || widget.versions.isNotEmpty) const Divider(),
        if (widget.audio != null)
          ListTile(
            enabled: busy == null,
            leading: const Icon(Icons.headphones_rounded),
            title: const Text('Play audio in Asteru'),
            onTap: () {
              Navigator.pop(context);
              widget.audio!();
            },
          ),
        if (widget.versions.isNotEmpty)
          ExpansionTile(
            leading: const Icon(Icons.video_library_outlined),
            title: const Text('Playback options'),
            children: [
              for (final (label, play) in widget.versions)
                ListTile(
                  enabled: busy == null,
                  title: Text(label),
                  trailing: const Icon(Icons.play_arrow_rounded),
                  onTap: () {
                    Navigator.pop(context);
                    play();
                  },
                ),
            ],
          ),
        const Padding(padding: EdgeInsets.all(14),
          child: Text('Tap the search icon to choose a different recording.')),
      ]),
    )));
  }
}
