import 'package:flutter/material.dart';

import '../../Core/Services/MediaService.dart';
import '../../Core/Services/Model/Media.dart';
import '../../Core/Services/SectionTitles.dart';
import '../../Model/SectionLayout.dart';
import '../../Utils/Extensions/Responsive.dart';
import '../../Utils/Functions/NavigateToScreen.dart';
import '../../Widgets/Components/CachedNetworkImage.dart';
import '../../Widgets/Components/SectionCard.dart';
import '../../Widgets/Shelf/MediaSection.dart';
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
  final bool loading;
  final MediaSection Function(MediaSectionData)? sectionBuilder;

  const HomeShelf({
    super.key,
    required this.title,
    required this.items,
    required this.service,
    required this.density,
    this.hold,
    this.loadMore,
    this.label,
    this.loading = false,
    this.sectionBuilder,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty && !loading) {
      if (hold == null) return const SizedBox.shrink();
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: Dimens.pagePad, vertical: 14),
        child: SectionHeader(title: label ?? sectionLabel(title), onLongPress: hold),
      );
    }

    // Use exactly the shared poster renderer and the provider's overlays.
    // Home density controls spacing, never the user's saved card style.
    late final MediaSection section;
    void openAll() => navigateToPage(
      context,
      ShelfScreen(
        title: label ?? sectionLabel(title),
        media: items,
        loadMore: loadMore,
        itemFor: section.toItem,
      ),
    );
    final data = MediaSectionData(
      type: SectionLayout.shelf,
      loading: loading,
      title: label ?? title,
      heroPrefix: '${service.id}/home/$title',
      mediaList: items,
      onTitleTap: openAll,
      onTitleLongPress: hold,
      onLoadMore: loadMore,
      onMediaTap: (ctx, _, media, tag) => openDetail(ctx, service, media, heroTag: tag),
      onMediaLongPress: (ctx, _, media) =>
          showQuickListEditor(ctx, service, media, fromHome: true),
    );
    section = sectionBuilder?.call(data) ?? MediaSection(data: data);
    if (title != catchUp) {
      return Padding(
        padding: EdgeInsets.only(top: density.extraGap),
        child: section,
      );
    }

    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(top: density.extraGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(title, style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -.45,
            )),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: openAll,
            onLongPress: hold,
          ),
          for (final m in items.take(3))
            ListTile(
              onTap: () => openDetail(context, service, m),
              onLongPress: () => showQuickListEditor(context, service, m, fromHome: true),
              leading: HomeThumb(m),
              title: Text(m.mainName, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall),
              subtitle: Text('${m.isAnime ? "Episode" : "Chapter"} ${(m.userProgress ?? 0) + 1}'),
              trailing: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Text('${catchUpGap(m)} behind', style: theme.textTheme.labelMedium),
                ),
              ),
            ),
        ],
      ),
    );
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
