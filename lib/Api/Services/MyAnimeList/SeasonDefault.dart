import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/parser.dart' show parseFragment;

import '../../../Core/Preferences/PrefManager.dart';
import '../../../Core/Services/Model/Season.dart';

final _seasonName = RegExp(
  r'^(Winter|Spring|Summer|Fall)\s+(\d{4})$',
  caseSensitive: false,
);
final _navigation = RegExp(r'<div\b[^>]*\bnavi-seasonal\b[^>]*>', caseSensitive: false);
final _title = RegExp(
  r'<title>\s*((?:Winter|Spring|Summer|Fall)\s+\d{4})(?:\s*-\s*|\s+)Anime\s*-\s*MyAnimeList\.net\s*</title>',
  caseSensitive: false,
);

AnimeSeason? _fromLabel(String? text) {
  final match = _seasonName.firstMatch(text?.trim() ?? '');
  if (match == null) return null;
  final index = AnimeSeason.names.indexWhere(
    (name) => name.toLowerCase() == match[1]!.toLowerCase(),
  );
  return AnimeSeason(int.parse(match[2]!) * 4 + index);
}

/// Only the selected link describes MAL's default. The other links include
/// several future seasons, and individual shows can be continuing series.
AnimeSeason? parseMalSeasonDefault(String html) {
  final nav = _navigation.firstMatch(html);
  if (nav != null) {
    final end = html.indexOf('</div>', nav.end);
    final fragment = parseFragment(html.substring(nav.start, end < 0 ? null : end + 6));
    final active = fragment.querySelectorAll('div.navi-seasonal a.on');
    if (active.length == 1) return _fromLabel(active.single.text);
  }
  return _fromLabel(_title.firstMatch(html)?[1]);
}

/// Stream just the start of the public page, without tracker credentials or
/// cookies. Stop before the poster catalog and dispose even on a timeout.
Future<AnimeSeason?> fetchMalSeasonDefault() async {
  final client = HttpClient()
    ..userAgent = 'Asteru (https://github.com/Nathaniel3890/Asteru)'
    ..connectionTimeout = const Duration(seconds: 4);
  Future<AnimeSeason?> read() async {
    final url = Uri.https('myanimelist.net', '/anime/season');
    final request = await client.getUrl(url);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'text/html');
    final response = await request.close();
    if (response.isRedirect) {
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (location == null) return null;
      final target = url.resolve(location);
      if (target.origin != url.origin) return null;
      final path = RegExp(r'^/anime/season/(\d{4})/([a-z]+)/?$').firstMatch(target.path);
      return path == null ? null : _fromLabel([path[2], path[1]].join(' '));
    }
    if (response.statusCode != HttpStatus.ok) return null;
    const limit = 96 * 1024;
    var header = '';
    var start = -1;
    await for (final chunk in response.transform(const Utf8Decoder(allowMalformed: true))) {
      final remaining = limit - header.length;
      header += chunk.length > remaining ? chunk.substring(0, remaining) : chunk;
      if (start < 0) start = header.indexOf('navi-seasonal');
      if (header.length == limit || (start >= 0 && header.contains('</div>', start))) break;
    }
    return parseMalSeasonDefault(header);
  }

  try {
    return await read().timeout(const Duration(seconds: 6));
  } finally {
    client.close(force: true);
  }
}

/// Shared by both trackers. The calendar is always available synchronously.
/// Remember only an early switch, never any account or list data.
class SeasonDefaults {
  static const _key = 'seasonal/malDefault/v1';
  static final shared = SeasonDefaults(
    confirmed: loadCustomData<int>(_key),
    remember: (value) => saveCustomData<int>(_key, value),
    fetch: fetchMalSeasonDefault,
    now: DateTime.now,
  );

  SeasonDefaults({
    required this.now,
    required this.fetch,
    this.remember,
    int? confirmed,
  }) : _confirmed = confirmed;

  final DateTime Function() now;
  final Future<AnimeSeason?> Function() fetch;
  final void Function(int)? remember;
  int? _confirmed;
  DateTime? _retry;
  Future<void>? _pending;

  ({int current, int preferred}) get value {
    final current = AnimeSeason.fromDate(now()).ordinal;
    return (current: current, preferred: _confirmed == current + 1 ? current + 1 : current);
  }

  Duration get untilCheck {
    final time = now();
    final boundary = DateTime(time.year, (time.month - 1) ~/ 3 * 3 + 4);
    final retry = _retry;
    return (retry != null && retry.isAfter(time) && retry.isBefore(boundary)
        ? retry : boundary).difference(time);
  }

  Future<void> refresh() {
    final retry = _retry;
    if (retry != null && now().isBefore(retry)) return Future.value();
    return _pending ??= _check().whenComplete(() { _pending = null; });
  }

  Future<void> _check() async {
    var delay = const Duration(minutes: 15);
    try {
      final site = await fetch();
      final current = AnimeSeason.fromDate(now()).ordinal;
      if (site == null || site.ordinal < current || site.ordinal > current + 1) return;
      delay = const Duration(hours: 1);
      if (_confirmed != site.ordinal && (site.ordinal > current || _confirmed == current + 1)) {
        _confirmed = site.ordinal;
        remember?.call(site.ordinal);
      }
    } catch (_) {
      // Offline, timeout or unrecognized page. Never block the catalog.
    } finally {
      _retry = now().add(delay);
    }
  }
}
