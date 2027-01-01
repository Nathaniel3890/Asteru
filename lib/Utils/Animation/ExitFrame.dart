import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

/// Reuse the outgoing page only for its short exit. Flutter paints Heroes
/// above this layer, so the avatar or poster still flies back independently.
class ExitFrame extends StatefulWidget {
  const ExitFrame({super.key, required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  static bool fits(Size size, double ratio) {
    final width = size.width * ratio;
    final height = size.height * ratio;
    return width > 0 && height > 0 && width <= 4096 && height <= 4096 &&
        width.ceil() * height.ceil() <= 4750000;
  }

  @override
  State<ExitFrame> createState() => _ExitFrameState();
}

class _ExitFrameState extends State<ExitFrame> with WidgetsBindingObserver {
  // At most one transient surface even during rapid, nested pops.
  static _ExitFrameState? _owner;
  final _controller = SnapshotController();
  bool _eligible = false;
  bool _lowMemory = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.animation.addStatusListener(_status);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _eligible = !kIsWeb && !MediaQuery.disableAnimationsOf(context) &&
        ExitFrame.fits(MediaQuery.sizeOf(context), MediaQuery.devicePixelRatioOf(context));
    if (!_eligible) _release();
  }

  @override
  void didUpdateWidget(ExitFrame old) {
    super.didUpdateWidget(old);
    if (old.animation == widget.animation) return;
    old.animation.removeStatusListener(_status);
    _release();
    widget.animation.addStatusListener(_status);
  }

  @override
  void didHaveMemoryPressure() {
    _lowMemory = true;
    _release();
  }

  void _release() {
    _request++;
    if (identical(_owner, this)) _owner = null;
    _controller.allowSnapshotting = false;
  }

  void _status(AnimationStatus status) {
    if (status != AnimationStatus.reverse) {
      _release();
      return;
    }
    if (!_eligible || _lowMemory || widget.animation.value < .9) return;
    final request = ++_request;
    // HeroController measures both endpoints in the first frame. Wait until
    // its placeholders are installed to avoid capturing a duplicate cover.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || request != _request || _lowMemory || !_eligible ||
          _owner != null || widget.animation.status != AnimationStatus.reverse ||
          widget.animation.value < .5) return;
      _owner = this;
      _controller.allowSnapshotting = true;
    });
  }

  @override
  Widget build(BuildContext context) => SnapshotWidget(
    mode: SnapshotMode.permissive,
    autoresize: true,
    controller: _controller,
    child: widget.child,
  );

  @override
  void dispose() {
    widget.animation.removeStatusListener(_status);
    WidgetsBinding.instance.removeObserver(this);
    if (identical(_owner, this)) _owner = null;
    _controller.dispose();
    super.dispose();
  }
}
