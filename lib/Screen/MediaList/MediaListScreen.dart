import '../../Widgets/Components/CachedNetworkImage.dart';
import 'CatchUp.dart';
import '../../Model/SectionLayout.dart';
import '../../Utils/Extensions/StringExtensions.dart';

import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../Core/Services/MediaService.dart';
import '../../Core/Services/Model/Media.dart';
import '../../Core/ThemeManager/CardStyleController.dart';
import '../../Model/CardStyle.dart';
import '../../Utils/Extensions/CardStyleMetrics.dart';
import '../../Utils/Extensions/Responsive.dart';
import '../../Widgets/Components/AppBars.dart';
import '../../Widgets/Components/BaseScreen.dart';
import '../../Widgets/Components/ScrollConfig.dart';
import '../../Widgets/Shelf/MediaSection.dart';
import '../../Widgets/Shelf/PosterCard.dart';
import '../Feed/FeedNavigation.dart';
import '../../Widgets/Components/EmptyState.dart';
import '../Detail/ListEditorSheet.dart';
import '../../Widgets/Components/AppTabs.dart';
import '../../Widgets/Components/AppControls.dart';
import '../../Widgets/Components/AppSheet.dart';
import '../../Widgets/Components/CustomBottomDialog.dart';
import '../../Api/Discord/DiscordPresence.dart';
import '../../Core/State/State.dart';
import '../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../Utils/Nav/DpadLayers.dart';
import '../../Widgets/Components/ScreenState.dart';
import 'MediaListState.dart';

class MediaListScreen extends StatefulWidget {
  final MediaService service;
  final bool anime;
  final String? userId;
  final String? userName;
  final String? initialKind;

  const MediaListScreen({
    super.key,
    required this.service,
    required this.anime,
    this.userId,
    this.userName,
    this.initialKind,
  });

  @override
  State<MediaListScreen> createState() => _MediaListScreenState();
}

class _MediaListScreenState extends BaseScreen<MediaListScreen>
    with
        TickerProviderStateMixin,
        ScreenStateHost<MediaListScreen, MediaListState> {
  @override
  MediaListState buildState() => MediaListState(
    service: widget.service,
    anime: widget.anime,
    userId: widget.userId,
    userName: widget.userName,
    initialKind: widget.initialKind,
  );

  @override
  DiscordPresence? get presence => state.presence;

  @override
  Widget buildContent(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppScreenBar(
        title: state.searching.value ? null : state.title,
        titleWidget: state.searching.value ? _searchField(context) : null,
        actions: _actions(context),
      ),
      body: state.kinds.isEmpty
          ? _body(context)
          : Column(
              children: [
                _kindChips(context),
                Expanded(child: _body(context)),
              ],
            ),
    );
  }

  Widget _kindChips(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      Dimens.pagePad,
      Dimens.gapXs,
      Dimens.pagePad,
      Dimens.gapXs,
    ),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: AppChoiceChips<String?>(
        value: state.kind.value,
        onChanged: (v) => state.kind.value = v,
        options: [
          AppSegment<String?>(null, label: getString.all),
          for (final k in state.kinds)
            AppSegment<String?>(k.id, label: k.label),
        ],
      ),
    ),
  );

  Widget _searchField(BuildContext context) => TextField(
    controller: state.searchController,
    autofocus: true,
    onChanged: state.searchList,
    decoration: InputDecoration(
      hintText: getString.listSearchHint,
      border: InputBorder.none,
      filled: false,
    ),
  );

  List<Widget> _actions(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      IconButton(
        tooltip: getString.listSearchHint,
        icon: Icon(
          state.searching.value ? Icons.close_rounded : Icons.search_rounded,
        ),
        onPressed: state.toggleSearch,
      ),
      IconButton(
        tooltip: getString.listRandom,
        icon: const Icon(Icons.casino_rounded),
        onPressed: state.loading ? null : () => _random(context),
      ),
      IconButton(
        tooltip: getString.listSort,
        icon: Icon(
          Icons.sort_rounded,
          color: state.sort.value == ListSort.listOrder && !state.reversed.value
              ? null
              : scheme.tertiary,
        ),
        onPressed: state.loading ? null : () => _sortSheet(context),
      ),
      IconButton(
        tooltip: getString.listFilter,
        icon: Icon(
          Icons.filter_list_rounded,
          color: state.filtered ? scheme.tertiary : null,
        ),
        onPressed: state.loading ? null : () => _filterSheet(context),
      ),
    ];
  }

  void _random(BuildContext context) {
    final media = state.randomPick();
    if (media == null) return;
    openDetail(context, widget.service, media, heroTag: 'list:${media.id}');
  }

  String _sortLabel(ListSort s) => switch (s) {
    ListSort.listOrder => getString.listSortDefault,
    ListSort.score => getString.listSortScore,
    ListSort.title => getString.listSortTitle,
    ListSort.updated => getString.listSortUpdated,
    ListSort.progress => getString.listSortProgress,
    ListSort.released => getString.listSortReleased,
    ListSort.average => getString.listSortAverage,
  };

  void _sortSheet(BuildContext context) => showCustomBottomDialog(
    context,
    AppSheet(
      title: getString.listSort,
      child: Watch(
        () => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
          children: [
            AppChoiceChips<ListSort>(
              value: state.sort.value,
              onChanged: (v) => state.sort.value = v,
              options: [
                for (final s in ListSort.values)
                  AppSegment(s, label: _sortLabel(s)),
              ],
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(getString.listReverse),
              value: state.reversed.value,
              onChanged: (v) => state.reversed.value = v,
            ),
          ],
        ),
      ),
    ),
  );

  void _filterSheet(BuildContext context) => showCustomBottomDialog(
    context,
    AppSheet(
      title: getString.listFilter,
      trailing: Watch(
        () => TextButton(
          onPressed: state.filtered ? state.clearFilters : null,
          child: Text(getString.listFilterClear),
        ),
      ),
      child: Watch(() {
        Widget group(
          String label,
          List<String> options,
          Live<Set<String>> sel,
        ) {
          if (options.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final o in options)
                      FilterChip(
                        label: Text(o.replaceAll('_', ' ').titleCase),
                        selected: sel.value.contains(o),
                        showCheckmark: false,
                        onSelected: (_) => state.toggle(sel, o),
                      ),
                  ],
                ),
              ],
            ),
          );
        }

        return ScrollConfig(
          context,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  group(
                    getString.listFilterFormat,
                    state.formatOptions,
                    state.formats,
                  ),
                  group(
                    getString.listFilterStatus,
                    state.statusOptions,
                    state.statuses,
                  ),
                  group(
                    getString.listFilterGenres,
                    state.genreOptions,
                    state.genres,
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    ),
  );

  Widget _body(BuildContext context) {
    final loading = state.loading;
    final lists = state.shown;
    if (lists.isEmpty) return _empty(context);
    if (!loading &&
        lists.values.every((e) => e.isEmpty) &&
        (state.narrowed || state.query.value.isNotEmpty)) {
      return EmptyState(
        icon: Icons.filter_alt_off_rounded,
        title: getString.listNoMatches,
        actionLabel: getString.listFilterClear,
        onAction: () {
          state.clearFilters();
          state.searchController.clear();
          state.searchList('');
        },
      );
    }

    final keys = lists.keys.toList();
    final controller = state.controllerFor(keys.length);
    return Column(
      children: [
        ScrollConfig(
          context,
          child: Skeletonizer(
            enabled: loading,
            child: AppTabs(
              controller: controller,
              items: [
                for (final key in keys)
                  AppTabItem(
                    loading ? getString.loadingList
                        : key == MediaListState.catchUpKey ? 'Catch up' : key,
                    count: loading ? 0 : lists[key]!.length,
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ScrollConfig(
            context,
            child: TabBarView(
              controller: controller,
              children: [
                for (final key in keys)
                  if (key == MediaListState.catchUpKey)
                    _catchUp(context, lists[key]!)
                  else
                    _grid(context, lists[key]!, skeleton: loading, section: key),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _empty(BuildContext context) {
    return RefreshIndicator(
      onRefresh: state.load,
      child: ListView(
        children: [
          SizedBox(
            height: 360,
            child: EmptyState(
              icon: state.failed.value
                  ? Icons.cloud_off_rounded
                  : Icons.inbox_rounded,
              failed: state.failed.value,
              title: state.failed.value
                  ? getString.couldNotLoadList
                  : getString.nothingHereYet,
            ),
          ),
        ],
      ),
    );
  }

  Widget _catchUp(BuildContext context, List<Media> items) {
    final colors = Theme.of(context).colorScheme;
    final unit = widget.anime ? 'episode' : 'chapter';
    return RefreshIndicator(
      onRefresh: state.load,
      child: ListView.builder(
        key: const PageStorageKey('catch-up'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(Dimens.pagePad, 12, Dimens.pagePad, 52),
        itemCount: items.length + 1,
        itemBuilder: (ctx, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(items.isEmpty
                  ? 'No new ${unit}s found for active titles with a known release count.'
                  : 'In progress · Only released ${unit}s with a known count.',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            );
          }
          final media = items[index - 1];
          final last = availableThrough(media);
          final next = (media.userProgress ?? 0) + 1;
          final gap = catchUpGap(media);
          if (last == null || gap == 0) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => openDetail(context, widget.service, media),
                onLongPress: () => showQuickListEditor(context, widget.service, media),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    ClipRRect(borderRadius: BorderRadius.circular(10),
                      child: cachedNetworkImage(imageUrl: media.cover,
                          width: 58, height: 84, fit: BoxFit.cover)),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(media.mainName, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: Theme.of(ctx).textTheme.titleSmall),
                        const SizedBox(height: 6),
                        Text('Next $unit $next · $gap left',
                          style: Theme.of(ctx).textTheme.labelLarge?.copyWith(color: colors.primary)),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(value: (next - 1) / last,
                          borderRadius: BorderRadius.circular(8)),
                      ],
                    )),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right_rounded, size: 20),
                  ]),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _grid(
    BuildContext context,
    List<Media> media, {
    required bool skeleton,
    required String section,
  }) {
    final style = tryFind<CardStyleController>()?.current ?? CardStyle.cozy;
    final grid = DpadColumn(
      child: GridView.builder(
        key: PageStorageKey('list-$section'),
        padding: EdgeInsets.fromLTRB(
          Dimens.pagePad,
          Dimens.gapSm,
          Dimens.pagePad,
          Dimens.gapXl,
        ),
        gridDelegate: style.posterGrid(context),
        itemCount: media.length,
        itemBuilder: (_, i) => Align(
          alignment: Alignment.topCenter,
          child: _card(media[i], i, skeleton: skeleton),
        ),
      ),
    );
    final scrolling = ScrollConfig(context, child: grid);
    return skeleton ? Skeletonizer(child: scrolling) : scrolling;
  }

  static const _shelf = MediaSection(
    data: MediaSectionData(type: SectionLayout.shelf),
  );

  Widget _card(Media media, int index, {required bool skeleton}) {
    final tag = 'list:${media.id}';
    return PosterCard.item(
      _shelf.toItem(context, index, media),
      heroTag: tag,
      skeleton: skeleton,
      onTap: () => openDetail(context, widget.service, media, heroTag: tag),
      onLongPress: () => showQuickListEditor(context, widget.service, media),
    );
  }
}
