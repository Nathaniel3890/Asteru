import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../Api/Services/Anilist/Data/Media.dart';
import '../../../Api/Services/MangaBaka/Auth.dart';
import '../../../Core/NetworkManager/NetworkManager.dart';
import '../../../Core/Services/Api/IdMapper.dart';
import '../../../Core/Services/MediaService.dart';
import '../../../Core/Services/Model/Media.dart';
import '../../../Core/Services/Model/News.dart';
import '../../../Core/State/State.dart';
import '../../../Core/Offline/OfflineMode.dart';
import '../../../Logger.dart';
import '../../../Utils/Extensions/ContextExtensions.dart';
import '../../../Utils/Extensions/Responsive.dart';
import '../../../Utils/Function.dart';
import '../../../Widgets/Components/AppSheet.dart';
import '../../../Widgets/Components/AppSpinner.dart';
import '../../../Widgets/Components/CustomBottomDialog.dart';
import '../../../Widgets/Components/EmptyState.dart';
import '../../../Widgets/Components/SheetTile.dart';
import '../../Settings/Sync/Data/SyncModels.dart';

void showMediaNewsSheet(
  BuildContext context,
  MediaService service,
  Media media,
) {
  showCustomBottomDialog(
    context,
    AppSheet(
      title: 'News • ${media.mainName}',
      child: _MediaNewsBody(service: service, media: media),
    ),
  );
}

class _MediaNewsBody extends StatefulWidget {
  final MediaService service;
  final Media media;

  const _MediaNewsBody({required this.service, required this.media});

  @override
  State<_MediaNewsBody> createState() => _MediaNewsBodyState();
}

class _MediaNewsBodyState extends State<_MediaNewsBody> {
  final _loading = true.live;
  final _failed = false.live;
  final _items = <NewsItem>[].liveList;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    _failed.value = false;
    _loading.value = true;
    try {
      if (find<OfflineMode>().isOffline.value) {
        _failed.value = true;
        return;
      }
      final list = widget.media.isAnime
          ? await _fetchAnimeNews(widget.service, widget.media)
          : await _fetchMangaNews(widget.service, widget.media);
      if (mounted) _items.value = list;
    } catch (e, st) {
      if (mounted) _failed.value = true;
      logError('MediaNews', e, st);
    } finally {
      if (mounted) _loading.value = false;
    }
  }

  @override
  Widget build(BuildContext context) => Watch(() {
    if (_loading.value) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: AppSpinner(size: 28)),
      );
    }
    if (_failed.value) {
      return Center(child: TextButton.icon(
        icon: const Icon(Icons.refresh), onPressed: _load,
        label: const Text('Couldn’t load news • Retry')));
    }
    if (_items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: EmptyState(
          icon: Icons.newspaper_rounded,
          title: 'No news for this title yet',
        ),
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.65,
      ),
      child: ListView.builder(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(
          Dimens.gap,
          Dimens.gapXs,
          Dimens.gap,
          Dimens.gapLg,
        ),
        itemCount: _items.length,
        itemBuilder: (context, i) {
          final item = _items[i];
          final subtitle = [
            if (item.source.isNotEmpty) item.source,
            if (item.published != null)
              DateFormat.yMMMd().format(item.published!.toLocal()),
          ].join(' · ');
          return SheetTile(
            tinted: true,
            radius: groupedRadius(i, _items.length),
            onTap: () => openLinkInBrowser(item.url),
            leading: Icon(
              Icons.article_outlined,
              color: context.colorScheme.primary,
            ),
            title: Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: subtitle.isEmpty ? null : Text(subtitle),
            trailing: const Icon(Icons.open_in_new_rounded, size: 18),
          );
        },
      ),
    );
  });
}

int? _malIdOf(Media m) => m is AnilistMedia ? m.idMal : m.malId;

// Manga relations are skipped: their MAL ids name unrelated anime.
Future<List<NewsItem>> _fetchAnimeNews(
  MediaService service,
  Media media,
) async {
  const franchise = ['prequel', 'sequel', 'parent'];
  final ids = <int>{
    ?(_malIdOf(media) ?? await IdMapper.resolveKey(service, media, SyncKey.mal)),
    for (final r in [
      ?media.prequel,
      ?media.sequel,
      for (final r in media.relations ?? const <Media>[])
        if (franchise.any(
          (f) => r.relation?.toLowerCase().contains(f) ?? false,
        ))
          r,
    ])
      if (r.isAnime) ?_malIdOf(r),
  };
  for (final id in ids.take(4)) {
    final items = await _fetchKuroiruNews(id);
    if (items.isNotEmpty) {
      if (id == ids.first) return items;
      return [for (final n in items) NewsItem(id: n.id, title: n.title, url: n.url,
          published: n.published, source: 'Related series • ${n.source}')];
    }
  }
  return const [];
}

Future<List<NewsItem>> _fetchKuroiruNews(int malId) async {
  final res = await find<NetworkManager>().get(
    'https://kuroiru.co/api/anime/$malId',
    decodeJson: false,
  );
  if (res.statusCode == 404) return const [];
  if (!res.isOk) throw StateError('News HTTP ${res.statusCode}');
  final decoded = jsonDecode(res.data.toString());
  if (decoded is! Map<String, dynamic>) return const [];
  final arr = decoded['news'];
  if (arr is! List) return const [];
  final out = <NewsItem>[];
  for (final raw in arr) {
    if (raw is! Map<String, dynamic>) continue;
    final title = (raw['title'] as String?)?.trim() ?? '';
    final link = normalizeNewsLink((raw['link'] as String?) ?? '');
    if (title.isEmpty || link.isEmpty) continue;
    final time = (raw['time'] as num?)?.toInt() ?? 0;
    out.add(
      NewsItem(
        id: out.length,
        title: title,
        url: link,
        published: time > 0
            ? DateTime.fromMillisecondsSinceEpoch(time * 1000)
            : null,
        source: Uri.parse(link).host.replaceFirst(RegExp(r'^www\.'), ''),
      ),
    );
  }
  return _newestFirst(out);
}

bool _isWebLink(String link) {
  final uri = Uri.tryParse(link);
  return uri != null && const {'https', 'http'}.contains(uri.scheme) &&
      uri.host.isNotEmpty && uri.userInfo.isEmpty;
}

String normalizeNewsLink(String raw) {
  final link = raw.trim();
  if (_isWebLink(link)) return link;
  final digits = link.startsWith('.') ? link.substring(1) : link;
  return RegExp(r'^\d+$').hasMatch(digits)
      ? 'https://www.animenewsnetwork.com/news/.$digits' : '';
}

Future<List<NewsItem>> _fetchMangaNews(
  MediaService service,
  Media media,
) async {
  final id = await IdMapper.resolveKey(service, media, SyncKey.mangabaka);
  if (id == null) return const [];
  final items = await mangaBakaAuth.community.seriesNews(id);
  return _newestFirst([
    for (final n in items)
      if (n.title.isNotEmpty && _isWebLink(n.url)) n,
  ]);
}

List<NewsItem> _newestFirst(List<NewsItem> items) => items
  ..sort(
    (a, b) =>
        (b.published ?? DateTime(0)).compareTo(a.published ?? DateTime(0)),
  );
