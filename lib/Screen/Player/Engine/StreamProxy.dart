import 'dart:typed_data';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io';

import '../../../Core/NetworkManager/NetworkManager.dart';
import '../../../Core/State/State.dart';
import '../../../Logger.dart';

// A mislabeled media stream must never be buffered as an unlimited manifest.
Future<String> readPlaylist(Stream<List<int>> body, {int limit = 4 << 20}) async {
  final bytes = BytesBuilder();
  await for (final chunk in body) {
    if (bytes.length + chunk.length > limit) {
      throw const FormatException('Oversized streaming playlist');
    }
    bytes.add(chunk);
  }
  return utf8.decode(bytes.takeBytes(), allowMalformed: true);
}

class StreamProxy {
  HttpServer? _server;
  Map<String, String> _headers = const {};

  bool get running => _server != null;

  Future<String> wrap(String url, Map<String, String> headers) async {
    _headers = {...headers};
    final server = _server ??= await _bind();
    return _local(
      server,
      url,
      Uri.parse(url).path.toLowerCase().endsWith('.m3u8') ? '.m3u8' : '',
    );
  }

  Future<HttpServer> _bind() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_handle);
    return server;
  }

  String _local(HttpServer server, String url, [String extension = '']) =>
      'http://127.0.0.1:${server.port}/p$extension?u=${Uri.encodeQueryComponent(url)}';

  Future<void> stop() async {
    final server = _server;
    _server = null;
    try {
      await server?.close(force: true);
    } catch (_) {}
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    final target = request.uri.queryParameters['u'];
    if (target == null) {
      response.statusCode = HttpStatus.badRequest;
      await response.close();
      return;
    }
    try {
      final uri = Uri.parse(target);
      if (uri.host.endsWith('googlevideo.com') &&
          uri.path == '/videoplayback' &&
          uri.queryParameters.containsKey('clen')) {
        await _chunked(request, target);
        return;
      }
      final out = {..._headers};
      final range = request.headers.value('range');
      if (range != null) out['Range'] = range;
      final reply = await find<NetworkManager>().stream(target, headers: out);
      final type = reply.headerMap['content-type'] ?? '';
      final playlist =
          type.toLowerCase().contains('mpegurl') ||
          Uri.parse(target).path.toLowerCase().endsWith('.m3u8');
      response.statusCode = reply.statusCode;
      if (playlist && reply.statusCode == HttpStatus.ok) {
        final body = await readPlaylist(reply.body);
        final text = body.trimLeft().startsWith('#EXTM3U')
            ? _rewrite(body, Uri.parse(target))
            : body;
        response.headers.contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
          charset: 'utf-8',
        );
        response.write(text);
        await response.close();
        return;
      }
      for (final name in const [
        'content-type',
        'content-length',
        'content-range',
        'accept-ranges',
      ]) {
        final value = reply.headerMap[name];
        if (value != null) response.headers.set(name, value);
      }
      // Forward socket backpressure instead of queueing a whole episode.
      await response.addStream(reply.body);
      await response.close();
    } catch (e) {
      logger('Stream proxy failed: ${e.runtimeType}', tag: 'PLAYER');
      try {
        response.statusCode = HttpStatus.badGateway;
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> _chunked(HttpRequest request, String target) async {
    final response = request.response;
    final range = request.headers.value('range');
    final match = RegExp(r'bytes=(\d*)-(\d*)').firstMatch(range ?? '');
    final start = int.tryParse(match?.group(1) ?? '') ?? 0;
    final wanted = int.tryParse(match?.group(2) ?? '');
    const size = 4 << 20;
    final network = find<NetworkManager>();
    final length = int.tryParse(
      Uri.parse(target).queryParameters['clen'] ?? '',
    );
    var gone = false;
    unawaited(
      response.done
          .then((_) {}, onError: (_) {})
          .whenComplete(() => gone = true),
    );
    var position = start;
    int? last;
    while (!gone) {
      var stop = wanted == null
          ? position + size - 1
          : min(wanted, position + size - 1);
      if (length != null) stop = min(stop, length - 1);
      final reply = await network.stream(
        target,
        headers: {..._headers, 'Range': 'bytes=$position-$stop'},
      );
      if (last == null) {
        final total = int.tryParse(
          RegExp(r'/(\d+)')
                  .firstMatch(reply.headerMap['content-range'] ?? '')
                  ?.group(1) ??
              '',
        );
        if (reply.statusCode != HttpStatus.partialContent || total == null) {
          response.statusCode = reply.statusCode;
          final type = reply.headerMap['content-type'];
          if (type != null) response.headers.set('content-type', type);
          await response.addStream(reply.body);
          await response.close();
          return;
        }
        last = wanted == null ? total - 1 : min(wanted, total - 1);
        response.statusCode = range == null
            ? HttpStatus.ok
            : HttpStatus.partialContent;
        response.headers
          ..set('content-type', reply.headerMap['content-type'] ?? 'video/mp4')
          ..set('accept-ranges', 'bytes')
          ..set('content-length', '${last - start + 1}');
        if (range != null) {
          response.headers.set('content-range', 'bytes $start-$last/$total');
        }
      }
      await response.addStream(reply.body);
      await response.flush();
      position = stop + 1;
      if (position > last) break;
    }
    if (!gone) await response.close();
  }

  String _rewrite(String manifest, Uri base) {
    final server = _server;
    if (server == null) return manifest;
    String proxied(String url, String extension) =>
        _local(server, base.resolve(url).toString(), extension);
    final out = <String>[];
    for (final raw in manifest.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#')) {
        final uri = RegExp(r'URI="([^"]+)"').firstMatch(line)?.group(1);
        // Alternate audio and subtitle renditions are playlists, not keys.
        final extension = hlsAttributeExtension(line);
        out.add(
          uri == null
              ? line
              : line.replaceFirst(
                  'URI="$uri"',
                  'URI="${proxied(uri, extension)}"',
                ),
        );
      } else {
        out.add(
          proxied(
            line,
            Uri.parse(line).path.toLowerCase().endsWith('.m3u8')
                ? '.m3u8'
                : '.ts',
          ),
        );
      }
    }
    return out.join('\n');
  }
}

String hlsAttributeExtension(String line) {
  if (line.startsWith('#EXT-X-MEDIA:') || line.startsWith('#EXT-X-I-FRAME-STREAM-INF:')) {
    return '.m3u8';
  }
  if (line.startsWith('#EXT-X-MAP:')) return '.mp4';
  return '.key';
}

// Some extensions supply the video and audio rendition separately via
// their local HLS server. Give the decoder one timeline when audio-add
// cannot open the separate file. Only pair URLs from the very same proxy.
String? pairedPlaylist(String video, String audio) {
  final v = Uri.tryParse(video);
  final a = Uri.tryParse(audio);
  if (v == null || a == null || v.scheme != 'http' || v.host != '127.0.0.1' ||
      !v.hasPort || v.userInfo.isNotEmpty || a.scheme != v.scheme ||
      a.host != v.host || a.port != v.port ||
      a.userInfo.isNotEmpty || v == a) return null;
  bool playlist(Uri uri) => uri.path.endsWith('.m3u8') ||
      uri.path == '/proxy' && uri.queryParameters['url']?.isNotEmpty == true;
  if (!playlist(v) || !playlist(a)) return null;
  return '#EXTM3U\n#EXT-X-VERSION:4\n'
      '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="sound",NAME="Audio",DEFAULT=YES,AUTOSELECT=YES,URI="$a"\n'
      '#EXT-X-STREAM-INF:BANDWIDTH=5000000,AUDIO="sound"\n$v\n';
}

class LocalRendition {
  HttpServer? _server;
  int _serial = 0;

  Future<String?> open(String playlist) async {
    await stop();
    final serial = _serial;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_serial != serial) {
      await server.close(force: true);
      return null;
    }
    _server = server;
    final path = '/${Random.secure().nextInt(1 << 31)}.m3u8';
    server.listen((request) async {
      final res = request.response;
      try {
        if (request.uri.path != path || !{'GET', 'HEAD'}.contains(request.method)) {
          res.statusCode = HttpStatus.notFound;
        } else {
          res.headers.contentType = ContentType('application', 'vnd.apple.mpegurl');
          res.headers.set('Cache-Control', 'no-store');
          res.contentLength = utf8.encode(playlist).length;
          if (request.method == 'GET') res.add(utf8.encode(playlist));
        }
        await res.close();
      } catch (_) {
        // The player may have switched sources and closed this request.
      }
    });
    return 'http://127.0.0.1:${server.port}$path';
  }

  Future<void> stop() async {
    _serial++;
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }
}
