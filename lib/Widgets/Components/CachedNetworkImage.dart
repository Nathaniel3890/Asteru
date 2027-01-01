import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:precached_network_image/precached_network_image.dart';

import '../../Core/Preferences/PrefManager.dart';
import '../../Core/State/State.dart';

const _maxDecode = 1440;

/// Quantize to nearby physical widths so tiny layout differences reuse a
/// decoded image. Avoid allocating a banner-sized bitmap for a small card.
int artworkWidth(double logicalWidth, double ratio, {int limit = _maxDecode}) {
  if (!logicalWidth.isFinite || logicalWidth <= 0) return limit;
  final density = ratio.isFinite ? ratio.clamp(1.0, 3.0) : 2.0;
  final pixels = (logicalWidth * density).clamp(1.0, limit.toDouble());
  return ((pixels / 16).ceil() * 16).clamp(1, limit);
}

/// Small posters share a 2.5x ceiling even on high-density displays.
/// Large layouts, banners, and title covers keep their own decode sizes.
int feedPosterWidth(double logicalWidth, double ratio) => artworkWidth(
  logicalWidth,
  logicalWidth <= 128 && ratio.isFinite && ratio > 2.5 ? 2.5 : ratio,
);

/// Feed banners fill their constraints, including in split-screen mode.
Widget feedBanner({
  required String? imageUrl,
  bool portraitFallback = false,
  required Widget Function(BuildContext, String) placeholder,
  Widget Function(BuildContext, String, dynamic)? errorWidget,
}) => LayoutBuilder(builder: (context, box) => cachedNetworkImage(
  imageUrl: imageUrl,
  fit: BoxFit.cover,
  direct: true,
  cacheWidth: artworkWidth(
    box.maxWidth,
    MediaQuery.devicePixelRatioOf(context),
    limit: portraitFallback ? 864 : 1080,
  ),
  placeholder: placeholder,
  errorWidget: errorWidget,
));

Widget cachedNetworkImage({
  required String? imageUrl,
  BoxFit? fit,
  double? width,
  double? height,
  int? cacheWidth,
  bool direct = false,
  DisposableBuildContext<State<StatefulWidget>>? feedContext,
  Widget Function(BuildContext, String)? placeholder,
  Widget Function(BuildContext, String, dynamic)? errorWidget,
}) {
  if ((imageUrl == null || imageUrl.isEmpty)) {
    if (placeholder != null) {
      return SizedBox(
        width: width,
        height: height,
        child: placeholder.call(appContext!, imageUrl ?? ""),
      );
    }
    return SizedBox(width: width, height: height);
  }
  final ratio = PlatformDispatcher.instance.views.isEmpty
      ? 2.0
      : PlatformDispatcher.instance.views.first.devicePixelRatio.clamp(
          1.0,
          3.0,
        );
  final rawWidth =
      cacheWidth ??
      ((width != null && width.isFinite)
          ? (width * ratio).ceil()
          : (height != null && height.isFinite ? null : _maxDecode));
  final decodeWidth = rawWidth?.clamp(1, _maxDecode);
  final decodeHeight = decodeWidth == null && height != null && height.isFinite
      ? (height * ratio).ceil().clamp(1, _maxDecode) : null;
  if (File(imageUrl).isAbsolute) {
    return Image.file(
      File(imageUrl),
      cacheWidth: decodeWidth,
      cacheHeight: decodeHeight,
      fit: fit,
      width: width,
      height: height,
      errorBuilder: (context, _, _) =>
          errorWidget?.call(context, imageUrl, null) ??
          SizedBox(width: width, height: height),
    );
  }
  if (PrefName.useDifferentCacheManager.value) {
    return PrecachedNetworkImage(
      url: imageUrl,
      width: width ?? 100,
      height: height ?? 100,
      precache: true,
      fit: fit ?? BoxFit.cover,
      placeholder: placeholder ?? (context, url) => const SizedBox.shrink(),
      errorWidget:
          errorWidget ?? (context, url, error) => const SizedBox.shrink(),
    );
  }
  // Dense rows can bring dozens of covers on screen in one fling. Use
  // Flutter's scroll-aware Image without a separate fade per cover. Keep
  // the same disk provider and the same sized keys in the memory cache.
  if (direct) {
    final sized = ResizeImage.resizeIfNeeded(
      decodeWidth, decodeHeight, CachedNetworkImageProvider(imageUrl),
    );
    return Image(
      // Image handles the nearest (horizontal) row. Use the feed context
      // too, so a fast vertical fling needn't decode every passing row.
      // Already cached artwork can resolve immediately on both axes.
      image: feedContext == null ? sized : ScrollAwareImageProvider<Object>(
        context: feedContext,
        imageProvider: sized,
      ),
      width: width,
      height: height,
      fit: fit,
      filterQuality: FilterQuality.low,
      frameBuilder: placeholder == null ? null : (context, child, frame, sync) =>
          sync || frame != null ? child : placeholder(context, imageUrl),
      errorBuilder: (context, error, _) =>
          errorWidget?.call(context, imageUrl, error) ??
          SizedBox(width: width, height: height),
    );
  }
  return CachedNetworkImage(
    fadeInDuration: const Duration(milliseconds: 120),
    fadeOutDuration: const Duration(milliseconds: 80),
    filterQuality: FilterQuality.low,
    imageUrl: imageUrl,
    fit: fit,
    width: width,
    height: height,
    memCacheWidth: decodeWidth,
    memCacheHeight: decodeHeight,
    placeholder: placeholder ?? (context, url) => const SizedBox.shrink(),
    errorWidget:
        errorWidget ?? (context, url, error) => const SizedBox.shrink(),
  );
}
