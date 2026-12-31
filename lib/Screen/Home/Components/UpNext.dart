import 'dart:async';
import 'package:flutter/material.dart';

import '../../../Core/Services/MediaService.dart';
import '../../../Core/Services/Model/Media.dart';
import '../../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../../Core/ThemeManager/GlassTheme.dart';
import '../../../Widgets/Components/GlassSurface.dart';
import '../../../Utils/Functions/NavigateToScreen.dart';
import '../../../Widgets/Components/CachedNetworkImage.dart';
import '../../Detail/ListEditorSheet.dart';
import '../../Detail/Watch/Data/Media/ResumeStore.dart';
import '../../Feed/FeedNavigation.dart';
import '../../Feed/ResumeLauncher.dart';
import '../../Feed/ResumeScreen.dart';
import '../../MediaList/CatchUp.dart';
import '../HomeHides.dart';
import '../HomeLayout.dart';
import 'ResumeText.dart';

typedef NextItem = ({Media media, ResumeEntry? entry});

List<NextItem> nextItems(List<ResumeEntry> saved, Iterable<Media> library) {
  final seen = <String>{};
  final result = <NextItem>[];
  for (final entry in saved) {
    if (seen.add(HomeHides.resumeKey(entry))) {
      result.add((media: entry.buildMedia(), entry: entry));
    }
    if (result.length == 6) return result;
  }
  for (final m in library) {
    final done = m.userProgress ?? 0;
    final last = availableThrough(m) ?? m.totalUnits;
    if (m.status == 'NOT_YET_RELEASED' || m.userStatus == 'COMPLETED' ||
        (last != null && done >= last) || !seen.add(HomeHides.key(m))) continue;
    result.add((media: m, entry: null));
    if (result.length == 6) break;
  }
  return result;
}

class UpNext extends StatelessWidget {
  final List<NextItem> items;
  final MediaService service;
  final HomeDensity density;
  final bool atTop;
  const UpNext({super.key, required this.items, required this.service,
    required this.density, required this.atTop});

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
        ids: [for (final item in items) HomeHides.key(item.media)],
        itemBuilder: (_, index) => _slide(context, items[index], compact, big),
      ),
    );
  }

  Widget _slide(BuildContext context, NextItem item, bool compact, bool big) {
    final m = item.media;
    final entry = item.entry;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final source = m.banner?.isNotEmpty == true ? m.banner : entry?.image ?? m.cover;
    final total = m.totalUnits ?? 0;
    final done = m.userProgress ?? 0;
    final progress = entry?.fraction ?? (total > 0 ? done / total : 0.0);
    final detail = entry == null
      ? '${m.isAnime ? "Episode" : "Chapter"} ${done + 1}'
      : resumeDetail(entry);
    void more() => showQuickListEditor(context, service, m, fromHome: true);
    void details() => openDetail(context, service, m);
    void play() {
      if (entry == null) {
        details();
      } else {
        unawaited(openResume(context, service, entry));
      }
    }

    final art = RepaintBoundary(child: ColoredBox(
      color: colors.surfaceContainerHigh,
      child: cachedNetworkImage(imageUrl: source, width: double.infinity,
        height: double.infinity, fit: BoxFit.cover, cacheWidth: compact ? 320 : 1080,
        errorWidget: (_, _, _) => cachedNetworkImage(imageUrl: m.cover,
          width: double.infinity, height: double.infinity, fit: BoxFit.cover, cacheWidth: 600)),
    ));
    final bar = ClipRRect(borderRadius: BorderRadius.circular(8),
      child: LinearProgressIndicator(value: progress.clamp(0.0, 1.0),
        minHeight: 4, color: colors.primary, backgroundColor: Colors.white24));
    final label = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.play_arrow_rounded, size: 15, color: colors.primary),
      Text(' UP NEXT', style: TextStyle(fontSize: 10, letterSpacing: 1.5,
        fontWeight: FontWeight.w800, color: compact ? colors.onSurface : Colors.white)),
    ]);
    final buttonIcon = entry == null
        ? Icons.arrow_forward_rounded
        : entry.isWatch ? Icons.play_arrow_rounded : Icons.menu_book_rounded;

    final menu = PopupMenuButton<String>(
      icon: Icon(Icons.more_horiz_rounded, color: compact ? colors.onSurface : Colors.white),
      onSelected: (v) {
        if (v == 'edit') more();
        if (v == 'all') navigateToPage(context, ResumeScreen(service: service));
        if (v == 'remove' && entry != null) ResumeStore.remove(entry);
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'edit', child: Text('Edit or hide title')),
        PopupMenuItem(value: 'all', child: Text(getString.resumeTitle)),
        if (entry != null) PopupMenuItem(value: 'remove', child: Text(getString.resumeRemove)),
      ],
    );
    if (compact) {
      final radius = BorderRadius.circular(18);
      final content = InkWell(onTap: play, onLongPress: more,
            child: Row(children: [
              SizedBox(width: (MediaQuery.sizeOf(context).width * .22).clamp(64.0, 115.0),
                child: Stack(fit: StackFit.expand, children: [art,
                  if (progress > 0) Align(alignment: Alignment.bottomCenter, child: bar)])),
              const SizedBox(width: 12),
              Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  label, const SizedBox(height: 3),
                  Text(m.mainName, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                  Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall),
                ])),
              IconButton.filled(onPressed: play, icon: Icon(buttonIcon)),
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
                icon: Icon(buttonIcon, size: 20),
                label: Text(entry == null ? 'Open' : getString.resumeTitle,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800)))),
              const SizedBox(width: 14),
              Expanded(flex: 5, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(detail, style: const TextStyle(color: Colors.white, fontSize: 13,
                  fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                if (progress > 0) ...[const SizedBox(height: 7), bar],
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
  const SwipeDeck({super.key, required this.ids, required this.itemBuilder});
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
    final next = index < 0 ? current.clamp(0, widget.ids.length - 1) : index;
    if (next == current) return;
    current = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && pages.hasClients) pages.jumpToPage(current);
    });
  }

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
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
            return Row(mainAxisSize: MainAxisSize.min, children: [
              for (int i = 0; i < widget.ids.length; i++)
                Semantics(button: true, selected: p.round() == i,
                  label: 'Up next ${i+1} of ${widget.ids.length}',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (reduced) {
                        pages.jumpToPage(i);
                      } else {
                        pages.animateToPage(i, duration: const Duration(milliseconds: 330),
                          curve: Curves.easeInOutCubic);
                      }
                    },
                    child: SizedBox(height: 26, width: 26, child: Center(child: Container(
                      height: 5, width: 5 + 15 * (1 - (p - i).abs().clamp(0.0, 1.0)),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(4),
                        color: Color.lerp(scheme.onSurface.withValues(alpha: .36), scheme.primary,
                          1 - (p - i).abs().clamp(0.0, 1.0))),
                    ))))),
            ]);
          })),
    ]);
  }
}
