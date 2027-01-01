import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../Preferences/PrefManager.dart';
import 'Model/Media.dart';
import '../../Logger.dart';

typedef FeedSnapshot = Map<String, List<Media>>;

/// Share a pending decode with its first reader. Raw object identity prevents
/// reuse after a write or preference reset, even with the same account key.
class WarmSnapshots {
  final _items = <String, ({Object raw, Future<FeedSnapshot?> value})>{};

  int get length => _items.length;

  Future<void> warm(String id, String raw, Future<FeedSnapshot?> Function() decode) async {
    if (raw.isEmpty || raw.length > 1536 * 1024) return;
    if (identical(_items[id]?.raw, raw)) return;
    _items.remove(id);
    if (_items.length >= 2) _items.remove(_items.keys.first);
    final value = decode();
    _items[id] = (raw: raw, value: value);
    await value;
  }

  Future<FeedSnapshot?>? take(String id, Object raw) {
    final item = _items.remove(id);
    return item != null && identical(raw, item.raw) ? item.value : null;
  }

  void invalidate(String id) => _items.remove(id);
  void clear() => _items.clear();
}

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

  static final _prepared = WarmSnapshots();

  static void trim() => _prepared.clear();

  Object? _stored() => loadCustomData<Object>(_key, location: PrefLocation.CACHE);

  static Future<void> warm(String id) async {
    try {
      final cache = SectionCache(id);
      final raw = cache._stored();
      if (raw is String) {
        await _prepared.warm(cache._key, raw, () => cache._decode(raw));
      }
    } catch (_) {
      // Warming is optional. The foreground read is always authoritative.
    }
  }

  Future<FeedSnapshot?> read() async {
    final raw = _stored();
    if (raw == null) return null;
    return _prepared.take(_key, raw) ?? _decode(raw);
  }

  Future<FeedSnapshot?> _decode(Object raw) async {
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
      _prepared.invalidate(_key);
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
