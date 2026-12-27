import 'ThemeLinks.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../Core/Services/Api/AnimeThemes.dart';
import '../../../Core/Services/MediaService.dart';
import '../../../Core/Services/Model/Media.dart';
import '../../../Core/State/State.dart';
import '../../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../../Utils/Extensions/ContextExtensions.dart';
import '../../../Utils/Extensions/Responsive.dart';
import '../../../Widgets/Components/ScreenState.dart';
import '../../../Widgets/Components/SectionCard.dart';
import 'ThemesState.dart';
import '../../../Api/Services/MyAnimeList/Screens/ThemeSongs.dart';

class ThemesSection extends StatefulWidget {
  final MediaService service;
  final Media media;

  const ThemesSection({super.key, required this.service, required this.media});

  @override
  State<ThemesSection> createState() => _ThemesSectionState();
}

class _ThemesSectionState extends State<ThemesSection>
    with ScreenStateHost<ThemesSection, ThemesState> {
  @override
  ThemesState buildState() => ThemesState(widget.service, widget.media);

  @override
  Widget build(BuildContext context) => Watch(() => _build(context));

  Widget _build(BuildContext context) {
    final scheme = context.colorScheme;
    final openings = state.group(true);
    final endings = state.group(false);
    final op = (widget.media.anime?.op?.isNotEmpty ?? false)
        ? widget.media.anime!.op! : state.fallbackOp.value;
    final ed = (widget.media.anime?.ed?.isNotEmpty ?? false)
        ? widget.media.anime!.ed! : state.fallbackEd.value;
    final hasClips = openings.isNotEmpty || endings.isNotEmpty;
    final empty = !hasClips && op.isEmpty && ed.isEmpty;
    final pad = EdgeInsets.symmetric(horizontal: Dimens.pagePad);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: pad,
        child: SectionHeader(
          title: getString.themesTitle,
          trailing: hasClips
              ? IconButton(
                  tooltip: getString.themesOpenSite,
                  onPressed: state.openSite,
                  icon: const Icon(Icons.open_in_new_rounded, size: 20),
                )
              : null,
        ),
      ),
      if (empty)
        Padding(
          padding: pad,
          child: state.loading.value
              ? const LinearProgressIndicator()
              : Row(children: [
                  Expanded(child: Text(state.failed.value
                      ? 'Couldn’t load opening and ending songs.'
                      : 'No theme songs listed for this title.')),
                  IconButton(
                    onPressed: state.retry,
                    tooltip: 'Retry theme songs',
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ]),
        ),
      for (final (title, group, fallback) in [
        (getString.openings, openings, op),
        (getString.endings, endings, ed),
      ])
        if (group.isNotEmpty)
          Padding(
            padding: pad,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 6),
                child: Text(title, style: context.textTheme.titleSmall?.copyWith(
                  color: scheme.onSurfaceVariant, fontWeight: FontWeight.w700,
                )),
              ),
              for (final theme in group) _tile(context, theme),
            ]),
          )
        else if (fallback.isNotEmpty)
          ThemeSongs(title: title, songs: fallback, anime: widget.media.mainName,
              opening: title == getString.openings),
      if (hasClips)
        Padding(
          padding: pad,
          child: Row(children: [
            Expanded(child: Text(getString.themesCredit,
                style: context.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ))),
            if (state.hasMore)
              TextButton(
                onPressed: () => state.expanded.value = !state.expanded.value,
                child: Text(state.expanded.value ? getString.showLess : getString.showAll),
              ),
          ]),
        ),
    ]);
  }

  Widget _tile(BuildContext context, AnimeTheme theme) {
    final scheme = context.colorScheme;
    final text = context.textTheme;
    final versions = theme.videos;
    final detail = [
      if (theme.artists.isNotEmpty) theme.artists.join(', '),
      if (theme.episodes.isNotEmpty) getString.themesEpisodes(theme.episodes),
    ].join(' · ');
    final badge = Container(
      constraints: const BoxConstraints(maxWidth: 68),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: theme.isOpening ? scheme.primaryContainer : scheme.tertiaryContainer,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Text(state.label(theme), maxLines: 1, overflow: TextOverflow.ellipsis,
        style: text.labelMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: theme.isOpening ? scheme.onPrimaryContainer : scheme.onTertiaryContainer,
        )),
    );
    final controls = Row(mainAxisSize: MainAxisSize.min, children: [
      if (versions.length > 1)
        PopupMenuButton<int>(
          tooltip: getString.themesVersions,
          icon: const Icon(Icons.more_vert_rounded),
          onSelected: (i) => unawaited(state.play(theme, video: versions[i])),
          itemBuilder: (_) => [
            for (final (i, v) in versions.indexed)
              PopupMenuItem(value: i, child: Text(
                '${getString.themesPlayVideo} ${v.label.isEmpty ? i + 1 : v.label}',
              )),
          ],
        ),
      if (theme.audioTrack != null)
        IconButton(
          tooltip: getString.themesPlayAudio,
          icon: const Icon(Icons.music_note_rounded),
          onPressed: () => unawaited(state.play(theme, audio: true)),
        ),
      if (versions.isNotEmpty) IconButton.filled(
        tooltip: getString.themesPlayVideo,
        icon: const Icon(Icons.play_arrow_rounded),
        onPressed: () => unawaited(state.play(theme)),
      ),
    ]);
    final info = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(theme.title.isEmpty ? theme.type : theme.title,
        maxLines: 2, overflow: TextOverflow.ellipsis,
        style: text.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
      if (detail.isNotEmpty) ...[
        const SizedBox(height: 3),
        Text(detail, style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    ]);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        clipBehavior: Clip.antiAlias,
        color: scheme.surfaceContainerHigh,
        child: InkWell(
          onTap: versions.isEmpty ? null : () => unawaited(state.play(theme)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
            child: LayoutBuilder(builder: (context, box) {
              final stackButtons = box.maxWidth < (versions.length > 1 ? 374 : 300)
                  || MediaQuery.textScalerOf(context).scale(14) > 17;
              return Column(children: [
                Row(children: [
                  badge, const SizedBox(width: 10), Expanded(child: info),
                  if (!stackButtons) controls,
                ]),
                Row(children: [
                  ThemeLinks(track: ThemeTrack(
                    anime: widget.media.mainName,
                    title: theme.title,
                    appleResourceId: theme.appleResourceId,
                    artist: theme.artists.join(', '),
                    opening: theme.isOpening,
                    number: state.label(theme),
                  )),
                  if (stackButtons) Expanded(child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal, reverse: true, child: controls,
                  )),
                ]),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}
