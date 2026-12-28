import 'dart:async';

class LibraryCache<T> {
  final Duration ttl;
  final Future<T> Function(T? previous) load;

  LibraryCache({required this.load, this.ttl = const Duration(minutes: 5)});

  T? _value;
  DateTime? _at;
  Future<T>? _loading;
  int _generation = 0;

  T? get value => _value;

  bool get isFresh =>
      _value != null && _at != null && DateTime.now().difference(_at!) < ttl;

  Future<T> get() {
    if (isFresh) return Future.value(_value as T);
    return _loading ??= _run(_generation);
  }

  Future<T> _run(int generation) async {
    try {
      final next = await load(_value);
      // A request started before logout or a list edit cannot repopulate
      // the new account's cache or replace a newer in-flight request.
      if (generation != _generation) return next;
      _value = next;
      _at = DateTime.now();
      return next;
    } finally {
      if (generation == _generation) _loading = null;
    }
  }

  void expire() {
    _generation++;
    _at = null;
    _loading = null;
  }

  void clear() {
    expire();
    _value = null;
  }
}
