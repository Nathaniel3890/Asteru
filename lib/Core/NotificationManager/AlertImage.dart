import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// The headless worker has no foreground network controller or storage UI.
/// Use a separate anonymous client for public AniList artwork only.
bool allowedArtwork(Uri uri) =>
    uri.scheme == 'https' && uri.userInfo.isEmpty && uri.port == 443 &&
    (uri.host == 'anilist.co' || uri.host.endsWith('.anilist.co'));

Future<Uint8List?> resizeArtwork(Uint8List bytes, int maxSide) async {
  if (bytes.isEmpty || bytes.length > 3 * 1024 * 1024) return null;
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width;
    final h = descriptor.height;
    if (w * h > 16000000 || w == 0 || h == 0) return null;
    codec = await descriptor.instantiateCodec(
      targetWidth: w >= h && w > maxSide ? maxSide : null,
      targetHeight: h > w && h > maxSide ? maxSide : null,
    );
    image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return png?.buffer.asUint8List();
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

Future<ByteArrayAndroidBitmap?> loadArtwork(String? url, {int maxSide = 192}) async {
  final uri = Uri.tryParse(url ?? '');
  if (uri == null || !allowedArtwork(uri)) return null;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  Future<Uint8List?> fetch() async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    const limit = 3 * 1024 * 1024;
    if (response.statusCode != 200 || response.contentLength > limit ||
        response.headers.contentType?.primaryType != 'image') return null;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > limit) return null;
      bytes.add(chunk);
    }
    return resizeArtwork(bytes.takeBytes(), maxSide);
  }
  try {
    final bytes = await fetch().timeout(const Duration(seconds: 3));
    return bytes == null ? null : ByteArrayAndroidBitmap(bytes);
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}
