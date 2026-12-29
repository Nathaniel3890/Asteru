import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;
import 'package:dartotsu_extension_bridge/player.dart';
import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart'
    show Mpv;

import 'dart:async';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../../Core/State/State.dart';
import '../../../Logger.dart';
import '../../../Utils/Function.dart';
import '../Watch/Data/WatchPrefs.dart';
import '../../../Widgets/Components/ScreenState.dart';
import '../../Player/Engine/PlayerEngine.dart';
import '../../Player/Engine/StreamProxy.dart';

const _agent =
    'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';

final _youtubeVideoId = RegExp(r'^[A-Za-z0-9_-]{11}$');

String? youtubeId(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !const {'https', 'http'}.contains(uri.scheme)) return null;
  final host = uri.host.toLowerCase();
  String? id;
  if (host == 'youtu.be' || host == 'www.youtu.be') {
    id = uri.pathSegments.firstOrNull;
  } else if (host == 'youtube.com' || host.endsWith('.youtube.com') ||
      host == 'youtube-nocookie.com' || host.endsWith('.youtube-nocookie.com')) {
    final segments = uri.pathSegments;
    if (segments.length >= 2 &&
        const {'embed', 'shorts', 'v', 'live'}.contains(segments.first)) {
      id = segments[1];
    } else if (uri.path == '/watch') {
      id = uri.queryParameters['v'];
    }
  }
  return id != null && _youtubeVideoId.hasMatch(id) ? id : null;
}

/// Android passes only a validated video ID and a display title to the
/// private player screen. No stream extraction or external intent is needed.
class AndroidTrailer {
  static const channel = MethodChannel('asteru/youtube');
  static bool get supported => defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> open(String id, String title, {bool external = false}) async {
    if (!_youtubeVideoId.hasMatch(id)) return false;
    try {
      await channel.invokeMethod<void>(
        external ? 'openExternal' : 'play',
        {'id': id, 'title': title},
      );
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

class TrailerQuality {
  final int height;
  final String url;
  final String? audio;

  const TrailerQuality(this.height, this.url, [this.audio]);

  String get label => '${height}p';
}

List<TrailerQuality> trailerQualities(StreamManifest manifest) {
  final audio =
      (manifest.hls.whereType<AudioStreamInfo>().toList()
            ..sort((a, b) => b.bitrate.compareTo(a.bitrate)))
          .firstOrNull;
  final byHeight = <int, VideoStreamInfo>{};
  for (final s in manifest.hls.whereType<VideoStreamInfo>()) {
    final h = s.videoResolution.height;
    final current = byHeight[h];
    if (current == null ||
        (!current.videoCodec.startsWith('avc1') &&
            s.videoCodec.startsWith('avc1'))) {
      byHeight[h] = s;
    }
  }
  final heights = byHeight.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final h in heights)
      TrailerQuality(h, byHeight[h]!.url.toString(), audio?.url.toString()),
  ];
}

class TrailerState extends ScreenState {
  final String url;
  final String videoId;

  TrailerState(this.url) : videoId = youtubeId(url) ?? '';

  final started = false.live;
  final loading = false.live;
  final failed = false.live;
  final playing = false.live;
  final position = Duration.zero.live;
  final duration = Duration.zero.live;
  final qualities = <TrailerQuality>[].liveList;
  final quality = 0.live;
  final controlsVisible = true.live;
  Timer? _hide;

  Player? player;
  VideoController? video;
  final _proxy = StreamProxy();

  final _subs = <StreamSubscription<Object?>>[];

  String get thumbnail =>
      'https://img.youtube.com/vi/$videoId/maxresdefault.jpg';

  String get fallbackThumbnail =>
      'https://img.youtube.com/vi/$videoId/hqdefault.jpg';

  Future<void> start() async {
    if (started.value) return;
    started.value = true;
    loading.value = true;
    failed.value = false;
    if (!await Mpv.ensureIfInstalled()) {
      loading.value = false;
      failed.value = true;
      return;
    }
    final yt = YoutubeExplode();
    try {
      final found = trailerQualities(
        await yt.videos.streamsClient.getManifest(
          videoId,
          ytClients: [YoutubeApiClient.ios],
        ),
      );
      if (found.isEmpty) throw StateError('No playable stream');
      qualities
        ..clear()
        ..addAll(found);
      if (!mounted) return;
      final p = player = Player();
      video = PlayerEngine.previewController(p);
      _subs
        ..add(
          p.stream.playing.listen((v) {
            playing.value = v;
            reveal();
          }),
        )
        ..add(p.stream.position.listen((v) => position.value = v))
        ..add(p.stream.duration.listen((v) => duration.value = v))
        ..add(
          p.stream.error.listen((e) => logger('Trailer: $e', tag: 'PLAYER')),
        );
      final wanted = trailerQualityPref.value;
      final start = found.indexWhere((q) => q.height <= wanted);
      quality.value = start < 0 ? found.length - 1 : start;
      await _open(found[quality.value]);
      loading.value = false;
    } catch (e, st) {
      logError('Trailer', e, st);
      loading.value = false;
      failed.value = true;
    } finally {
      yt.close();
    }
  }

  Future<void> setQuality(int index) async {
    final p = player;
    if (p == null || index == quality.value) return;
    final at = p.state.position;
    final wasPlaying = p.state.playing;
    quality.value = index;
    trailerQualityPref.rx.value = qualities[index].height;
    await _open(qualities[index], start: at, play: wasPlaying);
  }

  Future<void> _open(
    TrailerQuality q, {
    Duration? start,
    bool play = true,
  }) async {
    final p = player;
    if (p == null) return;
    const headers = {'User-Agent': _agent};
    await p.open(
      Media(await _proxy.wrap(q.url, headers), start: start),
      play: false,
    );
    final audio = q.audio;
    if (audio != null) {
      await p.setAudioTrack(AudioTrack.uri(await _proxy.wrap(audio, headers)));
    }
    if (play) await p.play();
  }

  void toggle() {
    player?.playOrPause();
    reveal();
  }

  void reveal() {
    _hide?.cancel();
    controlsVisible.value = true;
    if (!playing.value) return;
    _hide = Timer(const Duration(seconds: 3), () {
      if (playing.value) controlsVisible.value = false;
    });
  }

  void tapSurface() {
    if (!playing.value) return toggle();
    if (controlsVisible.value) {
      _hide?.cancel();
      controlsVisible.value = false;
    } else {
      reveal();
    }
  }

  void seek(Duration to) {
    player?.seek(to);
    reveal();
  }

  Future<void> openBrowser() => openLinkInBrowser(url);

  @override
  void onClose() {
    _hide?.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(player?.dispose());
    unawaited(_proxy.stop());
  }
}
