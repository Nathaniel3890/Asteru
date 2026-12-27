import 'dart:async';
import 'dart:collection';
import 'dart:convert';

/// Share immutable response bodies. Consumers decode independent models.
/// Only successfully parsed, explicitly opted-in reads can be reused.
class AniListReads {
  final _pending = <String, Future<String>>{};
  final _recent = LinkedHashMap<String, ({DateTime at, String body})>();
  final DateTime Function() _clock;
  String? _session;
  int _size = 0;
  int _generation = 0;
  static const _units = 2 * 1024 * 1024;
  static const _ttl = Duration(seconds: 45);

  AniListReads({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  void clear() {
    _generation++;
    _recent.clear();
    _pending.clear();
    _size = 0;
    _session = null;
  }

  Future<T> run<T>({
    required String session,
    required String gql,
    required Map<String, dynamic> variables,
    required bool authenticated,
    required Future<String> Function() load,
    required FutureOr<T> Function(String) decode,
    bool reuse = false,
    bool fresh = false,
  }) async {
    final doc = gql.trim();
    if (!doc.startsWith('{') && !doc.startsWith('query')) {
      // A read started during a write must not cache outdated progress.
      clear();
      try {
        return await decode(await load());
      } finally {
        clear();
      }
    }
    if (doc.contains('resetNotificationCount') || doc.contains('notifications(')) {
      return decode(await load());
    }
    if (_session != session) {
      clear();
      _session = session;
    }
    final key = jsonEncode([authenticated, doc, variables]);
    if (fresh) {
      _generation++;
      _pending.remove(key);
    }
    final generation = _generation;
    final cached = _recent.remove(key);
    if (cached != null) {
      _size -= cached.body.length;
      final age = _clock().difference(cached.at);
      if (reuse && !fresh && !age.isNegative && age < _ttl) {
        _recent[key] = cached;
        _size += cached.body.length;
        return decode(cached.body);
      }
    }
    final request = _pending[key] ??= Future.sync(load);
    final String body;
    try {
      body = await request;
    } finally {
      if (identical(_pending[key], request)) _pending.remove(key);
    }
    final parsed = await decode(body);
    if (reuse && generation == _generation && body.length <= _units &&
        !_recent.containsKey(key) && !body.contains('"errors"')) {
      while (_recent.length >= 24 || _size + body.length > _units) {
        _size -= _recent.remove(_recent.keys.first)!.body.length;
      }
      _recent[key] = (at: _clock(), body: body);
      _size += body.length;
    }
    return parsed;
  }
}
