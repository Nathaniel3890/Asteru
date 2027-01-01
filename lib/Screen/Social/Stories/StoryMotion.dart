import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../Core/Performance/PerformanceMonitor.dart';
import '../../../Widgets/Components/BlurredImage.dart';

/// Only the current story is mounted. A fast tap restarts this small slide
/// immediately, without stacking outgoing content, opacity and zoom layers.
class StorySlide extends StatefulWidget {
  const StorySlide({super.key, required this.id, required this.forward,
    required this.duration, required this.child});

  final String id;
  final bool forward;
  final Duration duration;
  final Widget child;

  @override
  State<StorySlide> createState() => _StorySlideState();
}

class _StorySlideState extends State<StorySlide> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, value: 1)
    ..addListener(_mark);

  void _mark() => PerformanceMonitor.instance.mark(FrameActivity.storySkip);

  @override
  void didUpdateWidget(StorySlide old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    if (widget.duration == Duration.zero || MediaQuery.disableAnimationsOf(context)) {
      _clock.value = 1;
      return;
    }
    _clock.duration = widget.duration;
    _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SlideTransition(
    position: _clock.drive(Tween<Offset>(
      begin: Offset(widget.forward ? .055 : -.055, 0),
      end: Offset.zero,
    ).chain(CurveTween(curve: Curves.easeOutCubic))),
    child: RepaintBoundary(
      child: KeyedSubtree(key: ValueKey(widget.id), child: widget.child),
    ),
  );
}

/// Reuse a warm blur immediately. For a cold cover, wait briefly so artwork
/// that was tapped past doesn't start a separate decode and blur job.
class StoryBackdrop extends StatefulWidget {
  const StoryBackdrop({super.key, required this.url, this.fallback, this.placeholder,
      this.load = BlurredImage.load});

  final String url;
  final String? fallback;
  final Widget? placeholder;
  final Future<ui.Image?> Function(String, double) load;

  @override
  State<StoryBackdrop> createState() => _StoryBackdropState();
}

class _StoryBackdropState extends State<StoryBackdrop> {
  static const saturation = 1.2;
  Timer? _delay;
  ui.Image? _image;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(StoryBackdrop old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url || old.fallback != widget.fallback) _update();
  }

  void _update() {
    _delay?.cancel();
    final token = ++_request;
    final cached = BlurredImage.peek(widget.url, saturation);
    if (cached != null) {
      _image = cached;
      return;
    }
    // Keep a blurred backdrop in place between quick taps. Only the
    // foreground identifies the activity, and it switches immediately.
    _delay = Timer(const Duration(milliseconds: 115), () async {
      var image = await widget.load(widget.url, saturation);
      if (!mounted || token != _request) return;
      final fallback = widget.fallback;
      if (image == null && fallback != null && fallback != widget.url) {
        image = await widget.load(fallback, saturation);
      }
      if (mounted && token == _request) {
        setState(() => _image = image);
      }
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_image == null) return widget.placeholder ?? const SizedBox.expand();
    // Multiply RGB by 0.58 in the image draw instead of painting a second
    // full-screen layer of 42% black over the blur.
    return RawImage(
      image: _image,
      color: const Color(0xff949494),
      colorBlendMode: BlendMode.modulate,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.low,
    );
  }
}

/// The timer repaints this four-pixel strip only. It never needs to lay out
/// the header or repaint the entire story on every tick.
class StoryProgress extends StatelessWidget {
  const StoryProgress({super.key, required this.index, required this.count,
      required this.progress});
  final int index;
  final int count;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _Segments(index, count, progress,
          Directionality.of(context) == TextDirection.rtl),
      child: const SizedBox(width: double.infinity, height: 4),
    ),
  );
}

class _Segments extends CustomPainter {
  _Segments(this.index, this.count, this.progress, this.rtl) : super(repaint: progress);

  final int index;
  final int count;
  final Animation<double> progress;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (count <= 0 || size.isEmpty) return;
    final pitch = size.width / count;
    final gap = (pitch * .22).clamp(0.0, 4.0);
    final width = pitch - gap;
    final paint = Paint();
    void bar(int i, double fraction, Color color) {
      if (fraction <= 0) return;
      final start = i * pitch + gap / 2;
      final extent = width * fraction;
      final left = rtl ? size.width - start - extent : start;
      paint.color = color;
      canvas.drawRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(left, 0, extent, size.height),
        Radius.circular(size.height / 2),
      ), paint);
    }
    for (var i = 0; i < count; i++) {
      bar(i, 1, i < index ? Colors.white : Colors.white24);
    }
    if (index >= 0 && index < count) bar(index, progress.value, Colors.white);
  }

  @override
  bool shouldRepaint(_Segments old) => index != old.index || count != old.count ||
      progress != old.progress || rtl != old.rtl;
}
