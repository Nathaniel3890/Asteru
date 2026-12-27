import 'package:flutter/material.dart';
import 'ThemeLinks.dart';

/// A single-line control row at normal font sizes, with room for long titles.
class ThemeSongCard extends StatelessWidget {
  final ThemeTrack track;
  final VoidCallback? play;
  final VoidCallback? audio;
  final ThemeVersions versions;
  final bool audioMode;

  const ThemeSongCard({super.key, required this.track, this.play, this.audio,
      this.audioMode = false, this.versions = const []});

  void open(BuildContext context) => showThemeOptions(context, track,
      audio: audio, versions: versions);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final title = track.title.isEmpty ? track.kind : track.title;
    final byline = [
      if (track.artist.isNotEmpty) track.artist,
      if (track.episodes.isNotEmpty) track.episodes,
    ].join(' · ');
    final badge = Container(
      constraints: const BoxConstraints(maxWidth: 64),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        color: track.opening ? colors.primaryContainer : colors.secondaryContainer,
      ),
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(track.label,
        style: text.labelLarge?.copyWith(fontWeight: FontWeight.w800,
          color: track.opening ? colors.onPrimaryContainer : colors.onSecondaryContainer))),
    );
    final details = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.3)),
      if (byline.isNotEmpty) ...[
        const SizedBox(height: 5),
        Text(byline, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant, height: 1.45)),
      ],
    ]);
    final actions = Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
        tooltip: 'Open in',
        onPressed: () => open(context),
        icon: Icon(Icons.music_note_rounded, color: colors.onSurfaceVariant),
      ),
      IconButton.filledTonal(
        tooltip: play == null ? 'Find video on YouTube' : audioMode ? 'Play audio' : 'Play video',
        style: IconButton.styleFrom(
          minimumSize: const Size.square(42),
          backgroundColor: colors.primaryContainer,
          foregroundColor: colors.onPrimaryContainer,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        onPressed: play ?? () => showThemeOptions(context, track, youtube: true),
        icon: Icon(play == null ? Icons.smart_display_rounded : audioMode ? Icons.headphones_rounded : Icons.play_arrow_rounded),
      ),
    ]);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: colors.surfaceContainerHigh.withAlpha(255),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: colors.outlineVariant.withAlpha(150)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => open(context),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 15, 8, 15),
            child: LayoutBuilder(builder: (context, box) {
              final stack = box.maxWidth < 278 || MediaQuery.textScalerOf(context).scale(14) > 18;
              return Column(children: [
                Row(children: [
                  badge, const SizedBox(width: 11), Expanded(child: details),
                  if (!stack) actions,
                ]),
                if (stack) Align(alignment: AlignmentDirectional.centerEnd, child: actions),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}
