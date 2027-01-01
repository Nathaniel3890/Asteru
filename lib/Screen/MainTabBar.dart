import '../Utils/Animation/AppMotion.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../Core/Services/Features/NavbarProvider.dart';
import '../Utils/Nav/DpadNav.dart';

/// Main navigation paints its underline and icon/label slides from one clock.
/// Drag updates repaint only these small layers, without laying out the feed.
class MainTabBar extends StatefulWidget {
  const MainTabBar({
    super.key,
    required this.items,
    required this.index,
    required this.onSelect,
    required this.drag,
    required this.motionScale,
    this.flat = false,
  });

  final List<NavItem> items;
  final int index;
  final ValueChanged<int> onSelect;
  final ValueListenable<double?> drag;
  final double motionScale;
  final bool flat;

  @override
  State<MainTabBar> createState() => _MainTabBarState();
}

class _MainTabBarState extends State<MainTabBar>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, value: 1);
  late Listenable _paint;
  late double _start;
  late List<double> _levels;
  bool _reduce = false;

  void _reset() {
    _paint = Listenable.merge([_clock, widget.drag]);
    _start = widget.index.toDouble();
    _levels = List.generate(widget.items.length, (i) => i == widget.index ? 1.0 : 0.0);
    _clock.value = 1;
  }

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduce) _clock.value = 1;
  }

  bool get _instant => _reduce || widget.motionScale <= 0;

  double get _fraction => AppMotion.accent(_clock.value);

  double _position(int target) {
    if (_instant) return target.toDouble();
    return widget.drag.value ?? _start + (target - _start) * _fraction;
  }

  double _level(int i, int target) {
    final end = i == target ? 1.0 : 0.0;
    if (_instant) return end;
    final page = widget.drag.value;
    if (page != null) return (1.0 - (i - page).abs()).clamp(0.0, 1.0);
    return _levels[i] + (end - _levels[i]) * _fraction;
  }

  @override
  void didUpdateWidget(MainTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length ||
        oldWidget.drag != widget.drag || _instant) {
      _reset();
      return;
    }
    if (oldWidget.index == widget.index) return;
    if (widget.drag.value != null) {
      _clock.value = 1;
      return;
    }
    // A second tap can retarget a moving underline, even across several tabs.
    _start = _position(oldWidget.index);
    _levels = List.generate(widget.items.length, (i) => _level(i, oldWidget.index));
    _clock.duration = Duration(milliseconds: (300 * widget.motionScale).round());
    _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final flat = widget.flat;
    final dark = colors.brightness == Brightness.dark;
    final base = dark ? const Color(0xff222222) : const Color(0xffededed);
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: flat ? colors.surface : Color.lerp(base, colors.surfaceContainerHigh, .25),
          borderRadius: flat ? null : BorderRadius.circular(40),
          boxShadow: flat ? null : [
            BoxShadow(color: colors.shadow.withValues(alpha: .22),
              blurRadius: 12, offset: const Offset(0, 4)),
          ],
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: flat ? 0 : 6),
          // Isolate the moving underline from the static pill and its shadow.
          child: RepaintBoundary(
            child: CustomPaint(
              foregroundPainter: _Underline(
                _paint, () => _position(widget.index), widget.items.length,
                flat ? colors.primary : colors.tertiary,
                Directionality.of(context) == TextDirection.rtl, flat,
              ),
              child: SizedBox(height: flat ? 60 : 56, child: Row(children: [
                for (final item in widget.items)
                  Expanded(child: _button(context, item, colors)),
              ])),
            ),
          ),
        ),
      ),
    );
  }

  Widget _button(BuildContext context, NavItem item, ColorScheme colors) {
    final i = item.index;
    return Semantics(
      button: true, selected: widget.index == i, label: item.label,
      child: DpadFocusable(
        onSelect: () => widget.onSelect(i),
        builder: (context, state, child) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            color: kDpadFocused(state) ? colors.secondaryContainer : Colors.transparent,
          ),
          child: child,
        ),
        child: ExcludeSemantics(child: ColoredBox(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Flow(
              delegate: _TabSlide(_paint, () => _level(i, widget.index)),
              children: [
                Center(child: Icon(item.icon, size: 24, color: colors.outline)),
                Center(child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(
                    item.label.toUpperCase(), maxLines: 1, softWrap: false,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800, letterSpacing: .45, color: colors.primary,
                    ),
                  )),
                )),
              ],
            ),
          ),
        )),
      ),
    );
  }
}

class _TabSlide extends FlowDelegate {
  _TabSlide(Listenable clock, this.level) : super(repaint: clock);
  final double Function() level;

  @override
  void paintChildren(FlowPaintingContext context) {
    final t = level();
    final height = context.size.height;
    if (t < 1) {
      context.paintChild(0, transform: Matrix4.translationValues(0, -height * t, 0));
    }
    if (t > 0) {
      context.paintChild(1, transform: Matrix4.translationValues(0, height * (1 - t), 0));
    }
  }

  @override
  bool shouldRepaint(_TabSlide oldDelegate) => oldDelegate.level != level;
}

class _Underline extends CustomPainter {
  _Underline(Listenable clock, this.position, this.count, this.color, this.rtl, this.flat)
      : super(repaint: clock);
  final double Function() position;
  final int count;
  final Color color;
  final bool rtl;
  final bool flat;

  @override
  void paint(Canvas canvas, Size size) {
    if (count == 0) return;
    final slot = size.width / count;
    final page = position();
    final center = slot * ((rtl ? count - 1 - page : page) + .5);
    final width = flat ? slot * .82 : (slot - 56).clamp(14.0, 32.0);
    canvas.drawRect(Rect.fromLTWH(center - width / 2, flat ? 0 : size.height - 9,
        width, 3), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Underline oldDelegate) => true;
}
