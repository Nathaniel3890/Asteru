import 'ScrollConfig.dart';

import 'package:flutter/material.dart';

import '../../Utils/Animation/WidgetAnimations.dart';
import '../../Utils/Extensions/ClickCursor.dart';

import '../../Utils/Extensions/ContextExtensions.dart';
import '../../Utils/Nav/DpadNav.dart';

class AppSegment<T> {
  final T value;
  final String? label;
  final IconData? icon;
  final bool enabled;
  const AppSegment(this.value, {this.label, this.icon, this.enabled = true});
}

class AppSegmented<T> extends StatelessWidget {
  final List<AppSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;

  final bool expand;
  final bool wrap;

  const AppSegmented({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.expand = true,
    this.wrap = false,
  });

  @override
  Widget build(BuildContext context) {
    final last = segments.length - 1;
    if (wrap) {
      return Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          for (var i = 0; i <= last; i++)
            _SegmentButton(
              segment: segments[i],
              selected: segments[i].value == value,
              first: i == 0,
              last: i == last,
              onTap: () => onChanged(segments[i].value),
            ),
        ],
      );
    }
    final row = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (var i = 0; i <= last; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          _wrap(
            _SegmentButton(
              segment: segments[i],
              selected: segments[i].value == value,
              first: i == 0,
              last: i == last,
              onTap: () => onChanged(segments[i].value),
            ),
          ),
        ],
      ],
    );
    return expand ? SizedBox(width: double.infinity, child: row) : row;
  }

  Widget _wrap(Widget child) => expand ? Expanded(child: child) : child;
}

class _SegmentButton<T> extends StatelessWidget {
  final AppSegment<T> segment;
  final bool selected;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.segment,
    required this.selected,
    required this.first,
    required this.last,
    required this.onTap,
  });

  static const _outer = 18.0;
  static const _inner = 6.0;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final radius = selected
        ? BorderRadius.circular(_outer)
        : BorderRadiusDirectional.horizontal(
            start: Radius.circular(first ? _outer : _inner),
            end: Radius.circular(last ? _outer : _inner),
          );
    final foreground = selected
        ? scheme.onPrimary
        : scheme.onSecondaryContainer;
    return AnimatedContainer(
      duration: animDuration(220),
      curve: Curves.easeOutCubic,
      height: 36,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: selected
            ? scheme.primary
            : scheme.onSurface.withValues(alpha: segment.enabled ? 0.08 : 0.03),
        borderRadius: radius,
      ),
      foregroundDecoration: segment.enabled
          ? null
          : BoxDecoration(
              color: scheme.surface.withValues(alpha: 0.35),
              borderRadius: radius,
            ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: segment.enabled ? onTap : null,
          borderRadius: radius.resolve(Directionality.of(context)),
          focusColor: foreground.withValues(alpha: 0.16),
          mouseCursor: kClickCursor,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (segment.icon != null)
                  Icon(segment.icon, size: 16, color: foreground),
                if (segment.icon != null && segment.label != null)
                  const SizedBox(width: 6),
                if (segment.label != null)
                  Flexible(
                    child: Text(
                      segment.label!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textTheme.labelMedium?.copyWith(
                        color: foreground,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LabeledSlider extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? valueLabel;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  const LabeledSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.valueLabel,
    this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: context.textTheme.bodyMedium)),
            if (valueLabel != null)
              Text(
                valueLabel!,
                style: context.textTheme.labelLarge?.copyWith(
                  color: context.colorScheme.primary,
                ),
              ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ],
    );
  }
}

class AppChoiceChips<T> extends StatelessWidget {
  final List<AppSegment<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool scrollable;
  final bool revealSelected;

  const AppChoiceChips({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.scrollable = false,
    this.revealSelected = false,
  });

  Widget _chip(AppSegment<T> o) => ChoiceChip(
    mouseCursor: kClickCursor,
    label: Text(o.label ?? '$o'),
    avatar: o.icon == null ? null : Icon(o.icon, size: 16),
    selected: value == o.value,
    showCheckmark: false,
    onSelected: (_) => onChanged(o.value),
  );

  @override
  Widget build(BuildContext context) {
    if (scrollable) {
      return DpadRegion(
        horizontalEdge: DpadEdgeBehavior.stop,
        child: ScrollConfig(
          context,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  if (revealSelected && options[i].value == value)
                    _RevealChip(key: ValueKey(i), child: _chip(options[i]))
                  else
                    _chip(options[i]),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return DpadRegion(
      horizontalEdge: DpadEdgeBehavior.stop,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final o in options) _chip(o)],
      ),
    );
  }
}

/// Reveal only on a selection change. Arriving notifications should never
/// pull the chip strip away from a user who is browsing other choices.
class _RevealChip extends StatefulWidget {
  const _RevealChip({super.key, required this.child});
  final Widget child;

  @override
  State<_RevealChip> createState() => _RevealChipState();
}

class _RevealChipState extends State<_RevealChip> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = context.findRenderObject();
      if (target == null || !target.attached) return;
      Scrollable.maybeOf(context, axis: Axis.horizontal)?.position.ensureVisible(
        target,
        alignment: .5,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : animDuration(180),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class LabeledField extends StatelessWidget {
  final String label;
  final Widget child;
  const LabeledField({super.key, required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            label,
            style: context.textTheme.labelLarge?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        child,
      ],
    );
  }
}
