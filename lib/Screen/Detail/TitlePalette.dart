import 'dart:async';

import 'package:flutter/material.dart';

typedef CoverLoader = Future<ColorScheme> Function(String, Brightness);

/// Keep only color values here. A title must not retain images, routes or a
/// complete theme when it leaves the stack.
class TitleColors {
  TitleColors(this.load);

  final CoverLoader load;
  final _recent = <(String, Brightness), ColorScheme>{};

  Future<ColorScheme> resolve(String url, Brightness brightness) async {
    final key = (url, brightness);
    final cached = _recent.remove(key);
    final colors = cached ?? await load(url, brightness);
    if (_recent.length >= 12) _recent.remove(_recent.keys.first);
    _recent[key] = colors;
    return colors;
  }
}

/// Keep the feed's theme in place, even behind a stack of related titles.
/// The Theme widget is present from the first build so the page, Hero and
/// scroll state are never remounted when colors arrive.
class TitlePalette extends StatefulWidget {
  const TitlePalette({
    super.key,
    required this.cover,
    required this.enabled,
    required this.load,
    required this.decorate,
    required this.child,
  });

  final String? cover;
  final bool enabled;
  final CoverLoader load;
  final ThemeData Function(ColorScheme) decorate;
  final Widget child;

  // A feed preview may have no poster until its full detail response arrives.
  static void update(BuildContext context, String? url) {
    if (url == null || url.isEmpty) return;
    context.findAncestorStateOfType<_TitlePaletteState>()?._update(url);
  }

  @override
  State<TitlePalette> createState() => _TitlePaletteState();
}

class _TitlePaletteState extends State<TitlePalette> {
  late String? _image = widget.cover;
  late Brightness _brightness;
  bool _current = false;
  Timer? _timer;
  Object? _request;
  (String, Brightness)? _pending;
  (String, Brightness)? _applied;
  ColorScheme? _colors;
  ThemeData? _base;
  ThemeData? _theme;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _brightness = Theme.of(context).brightness;
    _current = ModalRoute.isCurrentOf(context) ?? true;
    _schedule();
  }

  @override
  void didUpdateWidget(TitlePalette oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cover != oldWidget.cover) _image = widget.cover;
    _schedule();
  }

  void _update(String url) {
    if (_image == url) return;
    _image = url;
    _schedule();
  }

  void _schedule() {
    final url = _image;
    final brightness = _brightness;
    final next = widget.enabled && _current && url != null && url.isNotEmpty
        ? (url, brightness) : null;
    if (next == _pending) return;
    _timer?.cancel();
    _request = null;
    _pending = next;
    if (next == null || next == _applied) return;
    final token = _request = Object();
    // Leave quick previews and the shared-poster entrance alone.
    _timer = Timer(const Duration(milliseconds: 450), () async {
      try {
        final scheme = await widget.load(next.$1, brightness);
        if (!mounted || !identical(token, _request)) return;
        setState(() {
          _colors = scheme;
          _applied = next;
          _theme = null;
        });
      } catch (_) {
        // A missing or offline cover leaves the current colors intact.
        if (mounted && identical(token, _request)) _pending = null;
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _request = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final colors = _colors;
    if (!identical(base, _base)) {
      _base = base;
      _theme = null;
    }
    final data = widget.enabled && colors != null && colors.brightness == base.brightness
        ? (_theme ??= widget.decorate(colors))
        : base;
    return Theme(data: data, child: widget.child);
  }
}
