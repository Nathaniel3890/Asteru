import 'package:flutter/material.dart';

import '../../Core/Services/MediaService.dart';
import '../../Core/Services/Model/Media.dart';
import '../../Core/Services/SectionTitles.dart';
import '../../Utils/Functions/NavigateToScreen.dart';
import '../../Widgets/Components/CachedNetworkImage.dart';
import '../../Widgets/Shelf/CardShelfState.dart';
import '../Detail/ListEditorSheet.dart';
import '../Feed/FeedNavigation.dart';
import '../Feed/ShelfScreen.dart';
import '../MediaList/CatchUp.dart';
import 'HomeLayout.dart';

class HomeShelf extends StatelessWidget {
  final String title;
  final List<Media> items;
  final MediaService service;
  final HomeDensity density;
  final VoidCallback? hold;
  final Future<List<Media>?> Function()? loadMore;
  final String? label;
  const HomeShelf({super.key, required this.title, required this.items,
    required this.service, required this.density, this.hold, this.loadMore, this.label});

  @override
  Widget build(BuildContext context) {
    final name = label ?? sectionLabel(title);
    if (items.isEmpty && hold == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final w = density.width;
    final h = w * 1.43;
    final info = MediaQuery.textScalerOf(context).scale(40) + 14;
    void tap(BuildContext ctx, Media m) => openDetail(ctx, service, m);
    void edit(BuildContext ctx, Media m) => showQuickListEditor(ctx, service, m, fromHome: true);
    String? detail(Media m) {
      if (title == catchUp) return '${catchUpGap(m)} behind';
      if (m.userProgress == null && !m.cameFromContinue) return null;
      return '${m.isAnime ? "Ep" : "Ch"} ${m.userProgress ?? 0}${m.totalUnits == null ? "" : " / ${m.totalUnits}"}';
    }
    void more() => navigateToPage(context, ShelfScreen(title: name,
      media: items, loadMore: loadMore,
      itemFor: (ctx, index, m) => ShelfCardItem(id: m.id, title: m.mainName,
        imageUrl: m.cover, subtitle: detail(m),
        onTap: () => tap(ctx, m), onLongPress: () => edit(ctx, m))));
    return Padding(padding: EdgeInsets.only(top: density.gap * .5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(onTap: items.isEmpty ? null : more, onLongPress: hold,
          child: Padding(padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
            child: Row(children: [
              Expanded(child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(fontSize: 19,
                  fontWeight: FontWeight.w800, letterSpacing: -.45))),
              if (items.isNotEmpty) const Icon(Icons.chevron_right_rounded),
            ]))),
        if (items.isNotEmpty && title == catchUp)
          for (final m in items.take(3))
            ListTile(onTap: () => tap(context, m), onLongPress: () => edit(context, m),
              leading: HomeThumb(m),
              title: Text(m.mainName, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall),
              subtitle: Text('${m.isAnime ? "Episode" : "Chapter"} ${(m.userProgress ?? 0) + 1}'),
              trailing: DecoratedBox(decoration: BoxDecoration(
                color: colors.surfaceContainerHigh, borderRadius: BorderRadius.circular(30)),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Text(detail(m)!, style: theme.textTheme.labelMedium))))
        else if (items.isNotEmpty)
          SizedBox(height: h + info,
            child: ListView.separated(
              key: PageStorageKey('home/${service.id}/$title'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              itemCount: items.length, separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, i) {
                final m = items[i];
                final progress = m.userProgress ?? 0;
                final total = m.totalUnits ?? 0;
                final subtitle = detail(m);
                return SizedBox(width: w, child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => tap(context, m), onLongPress: () => edit(context, m),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    ClipRRect(borderRadius: BorderRadius.circular(14),
                      child: ColoredBox(color: colors.surfaceContainerHighest,
                        child: Stack(children: [
                          cachedNetworkImage(imageUrl: m.cover, width: w, height: h, fit: BoxFit.cover),
                          if (progress > 0 && total > 0 && progress < total)
                            Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(
                              value: progress / total, minHeight: 3, color: colors.primary,
                              backgroundColor: Colors.black54)),
                        ]))),
                    const SizedBox(height: 7),
                    Text(m.mainName, maxLines: subtitle == null ? 2 : 1,
                      overflow: TextOverflow.ellipsis, style: theme.textTheme.labelLarge
                        ?.copyWith(fontSize: 13, height: 1.32, fontWeight: FontWeight.w700)),
                    if (subtitle != null)
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                  ])));
              },
            )),
      ]));
  }
}

class HomeThumb extends StatelessWidget {
  final Media media;
  const HomeThumb(this.media, {super.key});
  @override
  Widget build(BuildContext context) => ClipRRect(borderRadius: BorderRadius.circular(10),
    child: cachedNetworkImage(imageUrl: media.banner ?? media.cover,
      width: 76, height: 48, fit: BoxFit.cover));
}
