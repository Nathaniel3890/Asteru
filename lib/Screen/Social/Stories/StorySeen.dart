import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../Core/Preferences/Incognito.dart';
import '../../../Core/Preferences/PrefManager.dart';
import '../../../Core/Services/MediaService.dart';

class StorySeen {
  StorySeen._();

  static String _key(MediaService service) => 'storiesSeen/${service.id}';

  static final _writes = StorySeenWrites((key, ids) =>
      PrefManager.setCustomVal<List<String>>(key, ids));

  static void flush() => _writes.flush();

  static Set<String> read(MediaService service) => {
    for (final id in _writes.pending(_key(service)) ??
        PrefManager.getCustomVal<List<dynamic>>(_key(service)) ??
            const <dynamic>[])
      id.toString(),
  };

  static void mark(MediaService service, String id) {
    if (isIncognito) return;
    final seen = read(service);
    if (!seen.add(id)) return;
    _writes.queue(_key(service), newest(seen));
  }

  // The common case only needs a copy. At capacity find the one oldest
  // activity in a single pass instead of parsing IDs in a sort on every tap.
  static List<String> newest(Set<String> seen) {
    if (seen.length <= 300) return seen.toList();
    int number(String id) => int.tryParse(id) ?? 0;
    if (seen.length > 301) {
      final sorted = seen.toList()..sort((a, b) => number(a).compareTo(number(b)));
      return sorted.sublist(sorted.length - 300);
    }
    var oldest = seen.first;
    var minimum = number(oldest);
    for (final id in seen) {
      final value = number(id);
      if (value < minimum) {
        oldest = id;
        minimum = value;
      }
    }
    return [for (final id in seen) if (id != oldest) id];
  }
}

/// A burst of taps updates the viewer immediately but needs just one
/// preferences transaction. Flush before leaving the app or viewer.
class StorySeenWrites with WidgetsBindingObserver {
  StorySeenWrites(this.save);
  final void Function(String, List<String>) save;
  final _pending = <String, List<String>>{};
  Timer? _timer;

  List<String>? pending(String key) => _pending[key];

  void queue(String key, List<String> ids) {
    if (_pending.isEmpty) WidgetsBinding.instance.addObserver(this);
    _pending[key] = ids;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 400), flush);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) flush();
  }

  void flush() {
    if (_pending.isEmpty) return;
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.removeObserver(this);
    _pending.forEach(save);
    _pending.clear();
  }
}
