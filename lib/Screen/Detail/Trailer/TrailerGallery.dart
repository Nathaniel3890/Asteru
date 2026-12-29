import 'package:flutter/material.dart';

import '../../../Core/Services/MediaService.dart';
import '../../../Core/Services/Model/Media.dart';
import '../../../Widgets/Components/CachedNetworkImage.dart';
import 'TrailerCatalog.dart';
import 'TrailerSection.dart';
import 'TrailerState.dart' show AndroidTrailer;

class TrailerGallery extends StatefulWidget {
  final MediaService service;
  final Media media;
  final bool expanded;
  final VoidCallback onExpand;

  const TrailerGallery({super.key, required this.service, required this.media,
      required this.expanded, required this.onExpand});

  @override
  State<TrailerGallery> createState() => _TrailerGalleryState();
}

class _TrailerGalleryState extends State<TrailerGallery> {
  late Future<List<Promo>> _items = TrailerCatalog.load(widget.service, widget.media);
  String? selected;

  String _title(Promo clip) => '${widget.media.mainName} · ${clip.title}';

  Future<void> _select(Promo clip) async {
    setState(() => selected = clip.id);
    if (AndroidTrailer.supported && await AndroidTrailer.open(clip.id, _title(clip))) {
      return;
    }
    if (!mounted) return;
    await Scrollable.ensureVisible(context, duration: const Duration(milliseconds: 180));
  }

  void refresh() => setState(() {
    selected = null;
    _items = TrailerCatalog.load(widget.service, widget.media, force: true);
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Promo>>(
    future: _items,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done && !snapshot.hasData) {
        return const Padding(padding: EdgeInsets.all(20), child: LinearProgressIndicator());
      }
      final items = snapshot.data ?? newestPromos([], widget.media.trailer);
      if (items.isEmpty && !widget.expanded && !snapshot.hasError) {
        return const SizedBox.shrink();
      }
      final active = items.where((e) => e.id == selected).firstOrNull ?? items.firstOrNull;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (active != null) ...[
          TrailerSection(key: ValueKey(active.id), url: active.url, title: _title(active)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Text(active.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium),
          ),
        ],
        if (!widget.expanded && active != null)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              icon: const Icon(Icons.video_library_outlined),
              onPressed: widget.onExpand,
              label: Text('All trailers (${items.length})  →'),
            ),
          ),
        if (widget.expanded || snapshot.hasError)
          ListTile(
            title: Text(snapshot.hasError ? 'Couldn’t load additional trailers'
                : items.isEmpty ? 'No trailers found for this title'
                : 'Trailers (${items.length})'),
            trailing: IconButton(tooltip: 'Refresh trailers',
                onPressed: refresh, icon: const Icon(Icons.refresh_rounded)),
          ),
        if (widget.expanded)
          for (final clip in items)
            ListTile(
              selected: clip.id == active?.id,
              selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: cachedNetworkImage(imageUrl: clip.thumbnail, width: 90, height: 51, fit: BoxFit.cover),
              ),
              title: Text(clip.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text([
                if (clip == items.first && clip.date != null) 'Latest',
                if (clip.date != null) MaterialLocalizations.of(context).formatMediumDate(clip.date!.toLocal()),
                if (clip.source.isNotEmpty) clip.source,
              ].join(' · ')),
              trailing: Icon(clip == active ? Icons.play_circle_fill : Icons.play_circle_outline),
              onTap: () => _select(clip),
            ),
      ]);
    },
  );
}
