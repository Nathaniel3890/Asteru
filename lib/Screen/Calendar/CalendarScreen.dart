import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../Api/Discord/DiscordPresence.dart';
import '../../Core/Services/MediaServiceController.dart';
import '../../Core/Services/Model/Media.dart';
import '../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../Utils/Extensions/ContextExtensions.dart';
import '../../Utils/Extensions/Responsive.dart';
import '../../Widgets/Components/AppBars.dart';
import '../../Widgets/Components/AppControls.dart';
import '../../Widgets/Components/BaseScreen.dart';
import '../../Widgets/Components/CachedNetworkImage.dart';
import '../../Widgets/Components/EmptyState.dart';
import '../../Widgets/Components/ScrollConfig.dart';
import '../../Widgets/Components/SectionCard.dart';
import '../../Utils/Nav/DpadNav.dart';
import '../Feed/FeedNavigation.dart';
import '../../Core/State/State.dart';
import '../../Widgets/Components/ScreenState.dart';
import 'CalendarState.dart';

class CalendarScreen extends StatefulWidget {
  final CalendarScreenView view;
  const CalendarScreen({super.key, required this.view});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends BaseScreen<CalendarScreen>
    with ScreenStateHost<CalendarScreen, CalendarState> {
  @override
  CalendarState buildState() => CalendarState(widget.view);

  @override
  DiscordPresence? get presence => state.presence;

  @override
  Widget buildContent(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final timeFormat = DateFormat.jm(locale);
    final dateFormat = DateFormat.MMMEd(locale);
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppScreenBar(title: getString.calendarTitle),
      body: Column(
        children: [
          Watch(() {
            final days = state.days;
            final selected = state.upcoming.value ? -2 : state.day.value;
            return ScrollConfig(
              context,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(
                  horizontal: Dimens.gap,
                  vertical: Dimens.gapXs,
                ),
                child: AppChoiceChips<int>(
                  value: selected,
                  onChanged: (v) {
                    if (v != -2) state.day.value = v;
                    state.upcoming.value = v == -2;
                  },
                  options: [
                    const AppSegment(-2, label: 'Next up'),
                    for (var i = 0; i < days.length; i++)
                      AppSegment(
                        i - 1,
                        label: i == 1
                            ? getString.calendarToday
                            : DateFormat('EEE d', locale).format(days[i]),
                      ),
                  ],
                ),
              ),
            );
          }),
          Watch(() => Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: Dimens.gap),
              child: FilterChip(
                selected: state.listOnly.value,
                onSelected: state.toggleList,
                avatar: const Icon(Icons.bookmark_border_rounded, size: 18),
                label: const Text('My list only'),
              ),
            ),
          )),
          Watch(() {
            if (!state.hasBothKinds) return const SizedBox.shrink();
            return Padding(
              padding: EdgeInsets.symmetric(
                horizontal: Dimens.gap,
                vertical: Dimens.gapXs,
              ),
              child: AppSegmented<CalendarFilter>(
                value: state.filter.value,
                onChanged: (v) => state.filter.value = v,
                segments: [
                  AppSegment(CalendarFilter.all, label: getString.calendarAll),
                  AppSegment(
                    CalendarFilter.anime,
                    label: getString.calendarAnime,
                  ),
                  AppSegment(
                    CalendarFilter.manga,
                    label: getString.calendarManga,
                  ),
                ],
              ),
            );
          }),
          Expanded(
            child: RefreshIndicator(
              onRefresh: state.load,
              child: Watch(() {
                final loading = state.loading.value;
                final failed = state.failed.value || (state.listOnly.value && state.listFailed.value);
                if (state.listOnly.value && state.listLoading.value) return _skeleton(timeFormat);
                final items = state.selectedEntries;
                if (loading && state.entries.isEmpty) return _skeleton(timeFormat);
                if (items.isEmpty) {
                  return ScrollConfig(
                    context,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: 320,
                          child: EmptyState(
                            icon: Icons.event_busy_rounded,
                            title: failed
                                ? getString.calendarFailed
                                : state.upcoming.value
                                    ? 'No upcoming releases match these filters.'
                                : state.listOnly.value
                                    ? 'No releases from your list on this day.'
                                    : getString.calendarEmpty,
                            failed: failed,
                            onAction: failed ? state.load : null,
                          ),
                        ),
                      ],
                    ),
                  );
                }
                final agenda = state.upcoming.value;
                return ScrollConfig(
                  context,
                  child: ListView.builder(
                    key: PageStorageKey((state.day.value, agenda, state.filter.value, state.listOnly.value)),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      Dimens.gap,
                      Dimens.gapXs,
                      Dimens.gap,
                      Dimens.gapXl,
                    ),
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final item = items[i];
                      final row = _row(item, timeFormat);
                      if (!agenda || (i > 0 &&
                          DateUtils.isSameDay(items[i - 1].airingAt, item.airingAt))) {
                        return row;
                      }
                      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                          child: Text(dateFormat.format(item.airingAt),
                            style: context.textTheme.titleSmall?.copyWith(color: context.colorScheme.primary)),
                        ),
                        row,
                      ]);
                    },
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(CalendarEntry e, DateFormat timeFormat) {
    final scheme = context.colorScheme;
    final aired = e.airingAt.isBefore(DateTime.now());
    final service = state.service;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: Dimens.gapXs),
      child: SectionCard(
        padding: EdgeInsets.zero,
        child: Material(
          color: Colors.transparent,
          borderRadius: Dimens.border,
          clipBehavior: Clip.antiAlias,
          child: DpadTap(
            borderRadius: Dimens.border,
            onTap: () => e.open != null
                ? e.open!()
                : openDetail(context, service, e.media),
            child: Padding(
              padding: EdgeInsets.all(Dimens.gapSm + 2),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 52,
                      height: 72,
                      child: cachedNetworkImage(
                        imageUrl: e.media.cover,
                        width: 52, height: 72,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.media.mainName,
                          style: context.textTheme.titleSmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        if (e.episode != null || e.source != null)
                          Text(
                            [
                              if (e.episode != null)
                                e.chapter
                                    ? getString.calendarChapter(e.episode!)
                                    : getString.calendarEpisode(e.episode!),
                              ?e.source,
                            ].join(' · '),
                            style: context.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        timeFormat.format(e.airingAt),
                        style: context.textTheme.labelLarge?.copyWith(
                          color: e.expected
                              ? scheme.tertiary
                              : aired
                              ? scheme.onSurfaceVariant
                              : scheme.primary,
                        ),
                      ),
                      if (e.expected)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.schedule_rounded,
                              size: 12,
                              color: scheme.tertiary,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              getString.calendarExpected,
                              style: context.textTheme.labelSmall?.copyWith(
                                color: scheme.tertiary,
                              ),
                            ),
                          ],
                        )
                      else if (aired)
                        Text(calendarCompleted(e) ? (e.chapter ? 'Read' : 'Watched') : 'Aired',
                          style: context.textTheme.labelSmall?.copyWith(
                            color: calendarCompleted(e) ? scheme.primary : scheme.onSurfaceVariant)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _skeleton(DateFormat timeFormat) => Skeletonizer(
    child: ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      itemCount: 6,
      itemBuilder: (_, i) => _row(
        CalendarEntry(
          media: Media.skeleton(),
          episode: 1,
          airingAt: DateTime.now(),
        ),
        timeFormat,
      ),
    ),
  );
}
