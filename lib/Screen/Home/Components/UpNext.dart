import '../../../Utils/Animation/AppMotion.dart';
import '../../../Utils/Animation/WidgetAnimations.dart' show animDuration, animationsOff;
import 'dart:async';
import 'package:flutter/material.dart';

import '../../../Core/Services/MediaService.dart';
import '../../../Core/Services/Model/Media.dart';
import '../../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../../Core/ThemeManager/GlassTheme.dart';
import '../../../Widgets/Components/GlassSurface.dart';
import '../../../Widgets/Components/CachedNetworkImage.dart';
import '../../Detail/ListEditorSheet.dart';
import '../../Detail/Watch/Data/Media/ResumeStore.dart';
import '../../Feed/FeedNavigation.dart';
import '../../Feed/ResumeLauncher.dart';
import '../../MediaList/CatchUp.dart';
import '../HomeHides.dart';
import '../HomeLayout.dart';
import 'ResumeText.dart';
import '../../Player/Components/PlayerSeekBar.dart' show formatClock;

typedef NextItem = ({Media media, ResumeEntry? entry});

List<NextItem> nextItems(List<ResumeEntry> saved, Iterable<Media> library) {
  final seen = <String>{};
  final slots = <String>{};
  final result = <NextItem>[];
  final sorted = [...saved]..sort((a, b) => b.at.compareTo(a.at));
  for (final entry in sorted) {
    if (entry.position <= 0 || !slots.add(entry.slot)) continue;
    seen.add(HomeHides.resumeKey(entry));
    result.add((media: entry.buildMedia(), entry: entry));
  }
  final list = library.toList();
  // Reverse only the watching candidates, never the actual Home shelf.
  for (final m in [...list.reversed.where((m) => m.isAnime),
                   ...list.where((m) => !m.isAnime)]) {
    final done = m.userProgress ?? 0;
    final last = availableThrough(m) ?? m.totalUnits;
    if (m.status == 'NOT_YET_RELEASED' || m.userStatus == 'COMPLETED' ||
        (last != null && last > 0 && done >= last) ||
        last == 0 || !seen.add(HomeHides.key(m))) continue;
    result.add((media: m, entry: null));
  }
  return result;
}

String nextItemId(NextItem item) => item.entry?.slot ?? 'next/${HomeHides.key(item.media)}';

String? nextArtwork(NextItem item) {
  final banner = item.media.banner;
  return item.entry?.shot ?? (banner?.isNotEmpty == true ? banner : item.media.cover);
}

String nextUnitText(NextItem item) {
  final unit = item.entry?.number ?? ((item.media.userProgress ?? 0) + 1).toDouble();
  final n = unit == unit.roundToDouble() ? '${unit.toInt()}' : '$unit';
  return item.media.isAnime ? getString.watchEpisodeNumber(n) : getString.watchChapterNumber(n);
}

String stoppedAt(ResumeEntry entry) {
  final time = formatClock(entry.position);
  return entry.duration > 0 ? '$time / ${formatClock(entry.duration)}' : time;
}

class UpNext extends StatefulWidget {
  final List<NextItem> items;
  final MediaService service;
  final HomeDensity density;
  final bool atTop;
  const UpNext({super.key, required this.items, required this.service,
    required this.density, required this.atTop});

  @override
  State<UpNext> createState() => _UpNextState();
}

class _UpNextState extends State<UpNext> {
  final _deck = GlobalKey<_SwipeDeckState>();
  String? _opening;
  List<NextItem> get items => widget.items;
  bool get atTop => widget.atTop;
  HomeDensity get density => widget.density;
  MediaService get service => widget.service;

  Future<void> _queue(NextItem selected) async {
    final rows = items;
    final selectedId = nextItemId(selected);
    final target = await showModalBottomSheet<String>(
      context: context, useSafeArea: true, isScrollControlled: true, showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      builder: (context) => SafeArea(child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .66,
        child: ListView.builder(itemCount: rows.length, itemBuilder: (context, i) {
          final item = rows[i];
          final entry = item.entry;
          final id = nextItemId(item);
          final groupStart = i == 0 || (rows[i - 1].entry != null && entry == null);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (groupStart) Padding(padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
              child: Text(entry != null ? 'In Progress' : 'Up Next',
                style: Theme.of(context).textTheme.titleMedium)),
            ListTile(
              selected: id == selectedId,
              leading: ClipRRect(borderRadius: BorderRadius.circular(9),
                child: cachedNetworkImage(imageUrl: nextArtwork(item),
                  direct: true, width: 74, height: 46, fit: BoxFit.cover, cacheWidth: 222)),
              title: Text(item.media.mainName, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text([
                nextUnitText(item),
                if (entry != null) entry.isWatch ? stoppedAt(entry) : resumeLeft(entry),
              ].join(' · ')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.pop(context, id),
            ),
          ]);
        }),
      )),
    );
    if (!mounted || target == null) return;
    final index = items.indexWhere((i) => nextItemId(i) == target);
    if (index >= 0) _deck.currentState?.go(index);
  }

  Future<void> _launch(NextItem item) async {
    if (_opening != null) return;
    final entry = item.entry;
    setState(() => _opening = nextItemId(item));
    try {
      if (entry != null) {
        await openResume(context, service, entry);
      } else if (item.media.isAnime) {
        await openHomeEpisode(context, service, item.media);
      } else {
        openDetail(context, service, item.media);
      }
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = density == HomeDensity.compact;
    final big = density == HomeDensity.spacious;
    final inset = atTop ? MediaQuery.paddingOf(context).top + 74 : 0.0;
    final extra = (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0.0, 20.0);
    final height = compact ? 122.0 + extra * 2 : inset + (big ? 316 : 249) + extra * 4;
    return SizedBox(
      height: height,
      child: SwipeDeck(
        key: _deck,
        ids: items.map(nextItemId).toList(),
        paused: items.takeWhile((item) => item.entry != null).length,
        itemBuilder: (_, index) => _slide(context, items[index], compact, big),
      ),
    );
  }

  Widget _slide(BuildContext context, NextItem item, bool compact, bool big) {
    final m = item.media;
    final entry = item.entry;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final source = nextArtwork(item);
    final progress = entry?.fraction ?? 0.0;
    final watch = entry != null && entry.isWatch;
    final number = nextUnitText(item);
    final minutes = m.anime?.episodeDuration;
    final detail = entry != null
        ? (entry.isWatch ? stoppedAt(entry) : resumeLeft(entry))
        : (minutes != null && minutes > 0 ? '$minutes min' : number);
    final action = entry != null ? getString.resumeTitle : m.isAnime ? getString.watchPlay : 'Open';
    final busy = _opening == nextItemId(item);
    void more() => showQuickListEditor(context, service, m, fromHome: true);
    void details() => openDetail(context, service, m);
    void play() => unawaited(_launch(item));

    final compactWidth = (MediaQuery.sizeOf(context).width * .22).clamp(64.0, 115.0);
    final art = RepaintBoundary(child: ColoredBox(
      color: colors.surfaceContainerHigh,
      child: LayoutBuilder(builder: (context, box) => cachedNetworkImage(
        imageUrl: source, direct: true, width: double.infinity,
        height: double.infinity, fit: BoxFit.cover,
        cacheWidth: artworkWidth(box.maxWidth, MediaQuery.devicePixelRatioOf(context), limit: 1080),
        errorWidget: (_, _, _) => cachedNetworkImage(
          direct: true,
          imageUrl: source != m.banner && m.banner?.isNotEmpty == true ? m.banner : m.cover,
          width: double.infinity, height: double.infinity, fit: BoxFit.cover, cacheWidth: artworkWidth(box.maxWidth,
            MediaQuery.devicePixelRatioOf(context), limit: 600)))),
    ));
    final bar = ClipRRect(borderRadius: BorderRadius.circular(8),
      child: LinearProgressIndicator(value: progress.clamp(0.0, 1.0),
        minHeight: 4, color: colors.primary, backgroundColor: Colors.white24));
    final ink = compact ? colors.onSurface : Colors.white;
    final label = FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(entry != null ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: 16, color: colors.primary),
        Text(entry != null ? ' IN PROGRESS' : ' UP NEXT',
          style: TextStyle(fontSize: 10.5, letterSpacing: 1.5,
            fontWeight: FontWeight.w800, color: ink)),
        if (!compact && (entry != null || detail != number))
          Text('  •  $number', style: TextStyle(fontSize: 13,
            fontWeight: FontWeight.w600, color: ink)),
      ]));
    final buttonIcon = m.isAnime ? Icons.play_arrow_rounded : Icons.menu_book_rounded;
    final playIcon = busy ? SizedBox.square(dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: colors.onPrimary))
        : Icon(buttonIcon, size: 20);

    final menu = PopupMenuButton<String>(
      icon: Icon(Icons.more_horiz_rounded, color: compact ? colors.onSurface : Colors.white),
      onSelected: (v) {
        if (v == 'edit') more();
        if (v == 'all') unawaited(_queue(item));
        if (v == 'remove' && entry != null) ResumeStore.remove(entry);
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'all', child: Text('Home queue')),
        const PopupMenuItem(value: 'edit', child: Text('Edit or hide title')),
        if (entry != null) PopupMenuItem(value: 'remove', child: Text(getString.resumeRemove)),
      ],
    );
    if (compact) {
      final radius = BorderRadius.circular(18);
      final content = InkWell(onTap: play, onLongPress: more,
            child: Row(children: [
              SizedBox(width: compactWidth,
                child: Stack(fit: StackFit.expand, children: [art,
                  if (progress > 0) Align(alignment: Alignment.bottomCenter, child: bar)])),
              const SizedBox(width: 12),
              Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  label, const SizedBox(height: 3),
                  Text(m.mainName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                  FittedBox(fit: BoxFit.scaleDown, child: Text(
                    entry == null ? number : '$number · $detail',
                    style: theme.textTheme.bodySmall)),
                ])),
              IconButton.filled(tooltip: action, onPressed: play, icon: playIcon),
              menu,
            ]));
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: theme.extension<GlassTheme>() != null
            ? GlassSurface(padding: EdgeInsets.zero, borderRadius: radius, child: content)
            : Material(color: colors.surfaceContainer, borderRadius: radius,
                clipBehavior: Clip.antiAlias, child: content),
      );
    }
    return GestureDetector(onTap: details, onLongPress: more,
      child: Stack(fit: StackFit.expand, children: [
        UpNextBackdrop(atTop: atTop, art: art),
        PositionedDirectional(start: 20, end: 14, bottom: 27,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            label, const SizedBox(height: 4),
            Text(m.mainName, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.white, height: 1.12, fontWeight: FontWeight.w800,
                fontSize: big ? 30 : 26, letterSpacing: -.55,
                shadows: const [Shadow(blurRadius: 12, color: Colors.black87)])),
            const SizedBox(height: 10),
            Row(children: [
              Flexible(flex: 4, child: FilledButton.icon(onPressed: play,
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(44, 44)),
                icon: playIcon,
                label: Text(action,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800)))),
              const SizedBox(width: 14),
              Expanded(flex: 6, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                LayoutBuilder(builder: (context, size) {
                  final showLeft = watch && entry.duration > entry.position &&
                      size.maxWidth >= MediaQuery.textScalerOf(context).scale(166);
                  return Row(children: [
                    if (entry == null && detail != number) ...[
                      const Icon(Icons.schedule_rounded, size: 16, color: Colors.white),
                      const SizedBox(width: 6),
                    ],
                    Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(detail,
                      style: const TextStyle(color: Colors.white, fontSize: 13,
                        fontWeight: FontWeight.w600)))),
                    if (showLeft) ...[
                      const SizedBox(width: 6),
                      Expanded(child: Align(alignment: AlignmentDirectional.centerEnd,
                        child: FittedBox(fit: BoxFit.scaleDown, child: Text(resumeLeft(entry),
                          style: const TextStyle(fontSize: 12, color: Colors.white70))))),
                    ],
                  ]);
                }),
                if (progress > 0) ...[const SizedBox(height: 6), bar],
              ])),
              menu,
            ]),
          ])),
      ]));
  }
}

/// Only mask the artwork and its contrast layer. Controls and account details
/// stay fully opaque. The underlying glass wallpaper already supplies the blur.
class UpNextBackdrop extends StatelessWidget {
  const UpNextBackdrop({super.key, required this.atTop, required this.art});

  final bool atTop;
  final Widget art;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.extension<GlassTheme>() != null;
    final image = Stack(fit: StackFit.expand, children: [
      art,
      DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        stops: const [0, .35, .72, 1], colors: [
          Colors.black.withValues(alpha: atTop ? .76 : .18),
          Colors.black12, Colors.black.withValues(alpha: .75),
          glass ? Colors.black87 : theme.scaffoldBackgroundColor,
        ],
      ))),
    ]);
    if (!glass) return image;

    final fade = LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter,
      stops: const [0, .18, .52, .72, .84, .94, 1],
      colors: [
        atTop ? Colors.white : Colors.transparent,
        Colors.white, Colors.white, const Color(0xEDFFFFFF),
        const Color(0xBCFFFFFF), const Color(0x3DFFFFFF), Colors.transparent,
      ],
    );
    return RepaintBoundary(child: ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => fade.createShader(bounds),
      child: image,
    ));
  }
}

/// Native scroll physics track the finger. Only the two adjacent pages are
/// warmed. The indicator listens to offsets without rebuilding poster images.
class SwipeDeck extends StatefulWidget {
  final List<String> ids;
  final IndexedWidgetBuilder itemBuilder;
  final int paused;
  const SwipeDeck({super.key, this.paused = 0, required this.ids, required this.itemBuilder});
  @override
  State<SwipeDeck> createState() => _SwipeDeckState();
}

class _SwipeDeckState extends State<SwipeDeck> {
  final pages = PageController(keepPage: false);
  int current = 0;

  @override
  void didUpdateWidget(SwipeDeck old) {
    super.didUpdateWidget(old);
    if (old.ids.isEmpty || widget.ids.isEmpty) return;
    final index = widget.ids.indexOf(old.ids[current.clamp(0, old.ids.length - 1)]);
    final newPause = widget.paused > 0 && old.ids.first != widget.ids.first &&
        !old.ids.take(old.paused).contains(widget.ids.first);
    final next = newPause ? 0 : index < 0 ? current.clamp(0, widget.ids.length - 1) : index;
    if (next == current) return;
    current = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && pages.hasClients) pages.jumpToPage(current);
    });
  }

  void go(int i) {
    if (!pages.hasClients) return;
    if (animationsOff || MediaQuery.disableAnimationsOf(context) || (current - i).abs() > 1) {
      pages.jumpToPage(i);
    } else {
      pages.animateToPage(i, duration: animDuration(260), curve: AppMotion.settle);
    }
  }

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {

    return Stack(fit: StackFit.expand, children: [
      PageView.builder(controller: pages, itemCount: widget.ids.length,
        allowImplicitScrolling: true,
        onPageChanged: (i) => current = i,
        itemBuilder: (context, i) => RepaintBoundary(
          key: ValueKey(widget.ids[i]), child: widget.itemBuilder(context, i))),
      if (widget.ids.length > 1)
        Align(alignment: Alignment.bottomCenter, child: AnimatedBuilder(
          animation: pages, builder: (context, _) {
            final p = pages.hasClients && pages.position.hasContentDimensions
                ? pages.page ?? 0.0 : 0.0;
            final scheme = Theme.of(context).colorScheme;
            final count = widget.ids.length;
            final start = count <= 9 ? 0 : (p.round() - 4).clamp(0, count - 9);
            return Row(mainAxisSize: MainAxisSize.min, children: [
              for (int i = start; i < count && i < start + 9; i++) ...[
                if (i == widget.paused && i > start)
                  Container(width: 1, height: 12, margin: const EdgeInsets.symmetric(horizontal: 5),
                    color: scheme.onSurface.withValues(alpha: .28)),
                Semantics(button: true, selected: p.round() == i,
                  label: '${i < widget.paused ? 'In progress' : 'Up next'} ${i+1} of $count',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => go(i),
                    child: SizedBox(height: 26, width: 26, child: Center(child: Container(
                      height: 5, width: 5 + 15 * (1 - (p - i).abs().clamp(0.0, 1.0)),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(4),
                        color: Color.lerp(scheme.onSurface.withValues(alpha: .36), scheme.primary,
                          1 - (p - i).abs().clamp(0.0, 1.0))),
                    ))))),
            ],
            ]);
          })),
    ]);
  }
}
