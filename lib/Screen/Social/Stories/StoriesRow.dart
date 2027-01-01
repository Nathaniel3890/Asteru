import '../../../Core/Services/Model/Media.dart';
import '../../../Logger.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../../Core/Services/MediaService.dart';
import '../../../Utils/Extensions/ContextExtensions.dart';
import '../../../Utils/Extensions/Responsive.dart';
import '../../../Utils/Functions/NavigateToScreen.dart';
import '../../../Utils/Animation/WidgetAnimations.dart';
import '../../../Utils/Nav/DpadNav.dart';
import '../../../Widgets/Components/Clickable.dart';
import '../../../Widgets/Components/ScrollConfig.dart';
import '../Components/ActivityComposer.dart';
import '../../../Widgets/Components/UserAvatar.dart';
import '../SocialNavigation.dart';
import 'StorySeen.dart';
import 'StoryViewer.dart';
import '../../../Core/State/State.dart';
import '../../../Core/ThemeManager/LanguageSwitcher.dart';

class StoriesRow extends StatefulWidget {
  final MediaService service;

  final bool loadOnly;
  const StoriesRow({super.key, required this.service, this.loadOnly = false});

  static Live<List<Media>> watching(MediaService service) =>
      _StoriesRowState._watching.putIfAbsent(
          '${service.id}:${service.auth?.user.value?.name}', () => Live<List<Media>>([]));

  static final _loaders = <String, Future<void> Function()>{};

  static Future<void> reload(MediaService service) =>
      _loaders['${service.id}:${service.auth?.user.value?.name}']?.call() ??
      Future.value();

  @override
  State<StoriesRow> createState() => _StoriesRowState();
}

class _StoriesRowState extends State<StoriesRow> {
  SocialScreenView get _view => widget.service.socialView!;
  final _groups = Live<List<StoryGroup>?>(null);
  final _own = Live<StoryGroup?>(null);
  final _failed = false.live;
  final _seenTick = Trigger();
  final _scroll = ScrollController();
  static const _circleSize = 78.0;
  static const _stride = _circleSize + 12;
  late final String _identity = _cacheKey;
  static final _watching = <String, Live<List<Media>>>{};

  @override
  void dispose() {
    if (StoriesRow._loaders[_identity] == _load) StoriesRow._loaders.remove(_identity);
    _scroll.dispose();
    super.dispose();
  }

  void _reveal(String userId) {
    if (!mounted || !_scroll.hasClients) return;
    final items = [?_own.value, ..._ordered(StorySeen.read(widget.service))];
    final index = items.indexWhere((g) => g.user.id == userId);
    if (index < 0) return;
    final position = _scroll.position;
    final target =
        (Dimens.pagePad +
                index * _stride -
                (position.viewportDimension - _circleSize) / 2)
            .clamp(0.0, position.maxScrollExtent);
    unawaited(
      _scroll.animateTo(
        target,
        duration: animDuration(260),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  static final _cache =
      <String, ({List<StoryGroup> groups, StoryGroup? own, DateTime at})>{};
  static const _fresh = Duration(minutes: 2);

  String get _cacheKey =>
      '${widget.service.id}:${widget.service.auth?.user.value?.name}';

  @override
  void initState() {
    super.initState();
    StoriesRow._loaders[_identity] = _load;
    final cached = _cache[_cacheKey];
    if (cached != null) {
      _groups.value = cached.groups;
      _own.value = cached.own;
      if (DateTime.now().difference(cached.at) < _fresh) return;
    }
    unawaited(_load());
  }

  bool _isMe(StoryGroup g) {
    final me = _view.currentUserId;
    final name = widget.service.auth?.user.value?.name;
    return (me != null && g.user.id == me) ||
        (name != null && g.user.name == name);
  }

  Future<void> _load() async {
    try {
      final user = widget.service.auth?.user.value;
      final all = await _view.stories();
      if (!mounted || _identity != _cacheKey) return;
      final mine = all.where(_isMe).toList();
      final others = all.where((g) => !_isMe(g) && g.activities.isNotEmpty).toList();
      final events = others.expand((g) => g.activities).where((a) =>
        !a.isPrivate && a.media?.isAnime == true &&
        (a.status ?? '').toLowerCase().contains('watch')).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      final seen = <String>{};
      StoriesRow.watching(widget.service).value = [
        for (final a in events)
          if (seen.add(a.media!.id)) a.media!,
      ].take(16).toList();
      StoryGroup? own;
      if (user != null) {
        own = StoryGroup(
          UserBrief(
            id: _view.currentUserId ?? '',
            name: getString.yourStory,
            avatar: user.avatar,
            banner: user.banner,
          ),
          mine.isEmpty ? const [] : mine.first.activities,
        );
      }
      _cache[_cacheKey] = (groups: others, own: own, at: DateTime.now());
      if (!mounted) return;
      _groups.value = others;
      _own.value = own;
      _failed.value = false;
    } catch (e, st) {
      logError('StoriesRow', e, st);
      if (mounted) _failed.value = true;
    }
  }

  Future<void> _compose() async {
    final done = await showActivityComposer(
      context,
      _view,
      kind: ComposerKind.activity,
    );
    if (done) await _load();
  }

  Future<void> _open(StoryGroup group) async {
    final playable = [
      if (_own.value != null && _own.value!.activities.isNotEmpty) _own.value!,
      ..._ordered(StorySeen.read(widget.service)),
    ];
    final index = playable.indexWhere((g) => g.user.id == group.user.id);
    if (index < 0) return;
    unawaited(HapticFeedback.selectionClick());
    String? lastUser;
    await navigateToPage(
      context,
      StoryViewer(
        service: widget.service,
        groups: playable,
        initialGroup: index,
        onUserChanged: (id) => lastUser = id,
      ),
      hero: true,
    );
    if (!mounted) return;
    _seenTick.fire();
    // Reorder and reveal once on return, never animate the hidden row.
    final id = lastUser;
    if (id != null) WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(id));
  }

  static final _placeholder = StoryGroup(
    UserBrief(id: '0', name: 'Loading'),
    const [],
  );

  List<StoryGroup> _ordered(Set<String> seen) {
    bool unseen(StoryGroup g) => g.activities.any((a) => !seen.contains(a.id));
    final groups = [
      for (final g in _groups.value!)
        if (!_isMe(g)) g,
    ];
    groups.sort((a, b) {
      if (unseen(a) != unseen(b)) return unseen(a) ? -1 : 1;
      return b.activities.last.createdAt.compareTo(a.activities.last.createdAt);
    });
    return groups;
  }

  @override
  Widget build(BuildContext context) => widget.loadOnly
      ? const SizedBox.shrink() : Watch(() => _build(context));

  Widget _build(BuildContext context) {
    _seenTick.track();
    if (_failed.value ||
        (_groups.value != null &&
            _groups.value!.isEmpty &&
            _own.value == null)) {
      return const SizedBox.shrink();
    }
    final loading = _groups.value == null;
    final seen = StorySeen.read(widget.service);
    final items = <StoryGroup>[
      ?_own.value,
      if (!loading) ..._ordered(seen) else ...List.filled(6, _placeholder),
    ];
    return SizedBox(
      height: 98 + MediaQuery.textScalerOf(context).scale(17),
      child: Skeletonizer(
        enabled: loading,
        child: ScrollConfig(
          context,
          child: ListView.separated(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(
              horizontal: Dimens.pagePad,
              vertical: 6,
            ),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final item = items[i];
              final circle = _circle(item, seen, loading);
              if (loading) return circle;
              return KeyedSubtree(
                key: ValueKey('story-${item.user.id}'),
                child: circle,
              );
            },
          ),
        ),
      ),
    );
  }

  void _tap(StoryGroup g, bool isOwn) {
    if (g.activities.isNotEmpty) {
      unawaited(_open(g));
    } else if (isOwn) {
      unawaited(_compose());
    } else {
      openProfile(context, widget.service, id: g.user.id, user: g.user);
    }
  }

  void _hold(StoryGroup g, bool isOwn) {
    unawaited(HapticFeedback.mediumImpact());
    if (isOwn) {
      unawaited(_compose());
    } else {
      openProfile(context, widget.service, id: g.user.id, user: g.user);
    }
  }

  Widget _circle(StoryGroup g, Set<String> seen, bool loading) {
    final isOwn = _own.value != null && g.user.id == _own.value!.user.id;
    final scheme = context.colorScheme;
    final fresh = g.activities.any((a) => !seen.contains(a.id));
    return DpadFocusable(
      onSelect: loading ? () {} : () => _tap(g, isOwn),
      builder: dpadScaleFocus,
      child: Clickable(
        onTap: loading ? null : () => _tap(g, isOwn),
        onLongPress: loading ? null : () => _hold(g, isOwn),
        child: SizedBox(
          width: _circleSize,
          child: Column(
            children: [
              SizedBox(
                width: _circleSize,
                height: _circleSize,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    TweenAnimationBuilder<double>(
                      // Recycled stories appear immediately. Animate only a
                      // real change between seen and unseen.
                      tween: Tween<double>(begin: fresh ? 1 : 0, end: fresh ? 1 : 0),
                      duration: animDuration(520),
                      curve: Curves.easeInOutCubic,
                      builder: (_, glow, _) => CustomPaint(
                        size: const Size(_circleSize, _circleSize),
                        painter: _RingPainter(
                          flags: [
                            for (final a in g.activities) seen.contains(a.id),
                          ],
                          start: scheme.primary,
                          end: scheme.tertiary,
                          idle: scheme.outlineVariant,
                          glow: glow,
                        ),
                      ),
                    ),
                    UserAvatar(
                      url: g.user.avatar,
                      name: g.user.name,
                      size: 66,
                      heroTag: loading ? null : 'story-${g.user.id}',
                    ),
                    if (isOwn && g.activities.isEmpty)
                      PositionedDirectional(
                        end: 2,
                        bottom: 2,
                        child: Container(
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: scheme.surface, width: 2),
                          ),
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            Icons.add_rounded,
                            size: 15,
                            color: scheme.onPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                g.user.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textTheme.labelSmall?.copyWith(
                  fontWeight: fresh ? FontWeight.w600 : FontWeight.w500,
                  color: fresh ? null : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final List<bool> flags;
  final Color start;
  final Color end;
  final Color idle;
  final double glow;

  _RingPainter({
    required this.flags,
    required this.start,
    required this.end,
    required this.idle,
    required this.glow,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    if (flags.isEmpty) {
      paint
        ..strokeWidth = 1.5
        ..color = idle.withValues(alpha: 0.6);
      canvas.drawArc(rect, 0, math.pi * 2, false, paint);
      return;
    }
    final count = flags.length;
    final gap = count == 1 ? 0.0 : math.min(.16, math.pi / count);
    final sweep = (math.pi * 2 - gap * count) / count;
    double startAt(int i) => -math.pi / 2 + gap / 2 + i * (sweep + gap);
    paint
      ..shader = null
      ..strokeWidth = 2.2
      ..color = idle;
    for (var i = 0; i < count; i++) {
      canvas.drawArc(rect, startAt(i), sweep, false, paint);
    }
    if (glow <= 0) return;
    final gradient = SweepGradient(
      startAngle: -math.pi / 2,
      endAngle: math.pi * 1.5,
      colors: [start, end, start],
      transform: const GradientRotation(-math.pi / 2),
    ).createShader(rect);
    paint
      ..color = Colors.white.withValues(alpha: glow.clamp(0.0, 1.0))
      ..shader = gradient
      ..strokeWidth = 3.2;
    for (var i = 0; i < count; i++) {
      if (!flags[i]) canvas.drawArc(rect, startAt(i), sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.glow != glow ||
      old.flags.length != flags.length ||
      !_same(old.flags, flags) ||
      old.start != start || old.end != end || old.idle != idle;

  static bool _same(List<bool> a, List<bool> b) {
    for (var i = 0; i < a.length && i < b.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
