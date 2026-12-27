import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../Preferences/PrefManager.dart';
import 'Model/Media.dart';
import '../../Logger.dart';

/// Disk-backed last-known result for a `Map<String, List<Media>>` screen
/// (home / anime / manga). Decoding and encoding run on a worker isolate so
/// painting cached content and persisting fresh content never janks a frame.
class SectionCache {
  final String id;
  static final _writes = <String, Object>{};

  /// Only the first [_cap] media per section are persisted — enough to fill
  /// the visible rail; the fresh fetch restores the rest.
  static const _cap = 30;

  const SectionCache(this.id);

  String get _key => 'sections/$id';

  Future<Map<String, List<Media>>?> read() async {
    final raw = loadCustomData<Object>(
      _key,
      location: PrefLocation.CACHE,
    );
    if (raw == null) return null;
    try {
      return await compute(decodeSections, raw);
    } catch (e) {
      logger('SectionCache($id) read failed: $e', logLevel: LogLevel.error);
      return null;
    }
  }

  Future<void> write(Map<String, List<Media>> data) async {
    final token = Object();
    _writes[_key] = token;
    try {
      final capped = {
        for (final e in data.entries) e.key: e.value.take(_cap).toList(),
      };
      final json = await compute(encodeSections, capped);
      if (_writes[_key] != token) return;
      saveCustomData<String>(
        _key,
        json,
        location: PrefLocation.CACHE,
      );
    } catch (e) {
      logger('SectionCache($id) write failed: $e', logLevel: LogLevel.error);
    } finally {
      if (_writes[_key] == token) _writes.remove(_key);
    }
  }
}

// A string passes through the preference store unchanged. Storing a map
// made it encode and decode the whole feed a second time on the UI thread.
String encodeSections(Map<String, List<Media>> data) => jsonEncode({
  for (final e in data.entries) e.key: [for (final m in e.value) m.toJson()],
});

Map<String, List<Media>> decodeSections(Object input) {
  // Read older map snapshots until a refresh replaces them.
  final raw = (input is String ? jsonDecode(input) : input) as Map;
  return {
    for (final e in raw.entries)
      e.key as String: [
        for (final item in e.value as List)
          Media.fromJson(Map<String, dynamic>.from(item as Map)),
      ],
  };
}
