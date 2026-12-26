import 'package:youtube_explode_dart/youtube_explode_dart.dart' show YoutubeExplode;

import '../../../Api/Services/MyAnimeList/Auth.dart' show malAuth;
import '../../../Core/Preferences/Incognito.dart';
import '../../../Core/Services/Api/IdMapper.dart';
import '../../../Core/Services/MediaService.dart';
import '../../../Core/Services/Model/Media.dart';
import 'TrailerState.dart' show youtubeId;

class Promo {
  final String id;
  final String title;
  final DateTime? date;
  final String source;
  const Promo(this.id, this.title, {this.date, this.source = ''});

  String get url => 'https://www.youtube.com/watch?v=$id';
  String get thumbnail => 'https://img.youtube.com/vi/$id/mqdefault.jpg';
}

List<Promo> newestPromos(Iterable<Promo> promos, String? original) {
  final unique = <String, Promo>{};
  for (final item in promos) {
    if (!RegExp(r'^[\w-]{11}$').hasMatch(item.id)) continue;
    final old = unique[item.id];
    if (old == null || (old.date == null && item.date != null)) unique[item.id] = item;
  }
  final fallback = youtubeId(original ?? '');
  if (fallback != null) unique.putIfAbsent(fallback, () => Promo(fallback, 'Trailer'));
  final indexed = unique.values.indexed.toList();
  indexed.sort((a, b) {
    final left = a.$2.date?.millisecondsSinceEpoch ?? 0;
    final right = b.$2.date?.millisecondsSinceEpoch ?? 0;
    return left == right ? a.$1.compareTo(b.$1) : right.compareTo(left);
  });
  return indexed.map((row) => row.$2).toList();
}

List<Promo> animePromos(Object? data) {
  if (data is! Map || data['promo'] is! List) return [];
  final result = <Promo>[];
  for (final entry in data['promo'] as List) {
    if (entry is! Map) continue;
    final video = entry['trailer'];
    if (video is! Map || video['privacy_status'] == 'private') continue;
    final id = youtubeId('${video['url']}') ?? youtubeId('${video['embed_url']}') ??
        video['youtube_id']?.toString();
    if (id == null) continue;
    final title = '${entry['title'] ?? ''}'.trim();
    result.add(Promo(id, title.isEmpty ? '${video['title'] ?? 'Trailer'}' : title,
        date: DateTime.tryParse('${video['published_at'] ?? entry['published_at']}'),
        source: 'MyAnimeList'));
  }
  return result;
}

String _words(String value) => value.toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();

bool mangaMatch(String name, String video, String author) {
  final publisher = _words(author);
  final title = ' ${_words(video)} ';
  final wanted = _words(name);
  if (wanted.isEmpty || !title.contains(' $wanted ')) return false;
  if (!const {'viz media', 'vizmedia', 'kodansha usa', 'kodansha manga',
    'yen press', 'seven seas entertainment', 'manga plus by shueisha',
    'manga plus', 'square enix manga books', 'webtoon', 'webtoon official',
    'tokyopop', 'dark horse comics', 'shonen jump', 'vertical comics',
    'kodansha', 'mangaplus by shueisha'}.contains(publisher)) return false;
  return RegExp(r'\b(trailer|teaser|pv|promo)\b').hasMatch(title) &&
      RegExp(r'\b(manga|manhwa|webtoon|comic|volume|vol)\b').hasMatch(title) &&
      !RegExp(r'\b(anime|live action|reaction|review|fan made|movie|season)\b').hasMatch(title);
}

class TrailerCatalog {
  static final _cache = <String, (DateTime, Future<List<Promo>>)>{};

  static Future<List<Promo>> load(MediaService service, Media media, {bool force = false}) {
    final private = isIncognito || media.isListPrivate;
    if (private) return Future.value(newestPromos([], media.trailer));
    final key = '${service.id}/${media.isAnime}/${media.id}/${media.trailer}';
    final hit = _cache[key];
    if (!force && hit != null && DateTime.now().difference(hit.$1).inMinutes < 20) {
      return hit.$2;
    }
    final future = _lookup(service, media).timeout(const Duration(seconds: 14));
    if (_cache.length >= 48) _cache.remove(_cache.keys.first);
    _cache[key] = (DateTime.now(), future);
    future.then<void>((_) {}, onError: (Object error) {
      if (_cache[key]?.$2 == future) _cache.remove(key);
    });
    return future;
  }

  static Future<List<Promo>> _lookup(MediaService service, Media media) async {
    if (media.isAnime) {
      final mal = media.malId ??
          (service.id == 'mal' ? int.tryParse(media.id.split('/').last) : null) ??
          (await IdMapper.resolve(service, media, need: const {'mal'})).mal;
      if (mal == null || mal <= 0) return newestPromos([], media.trailer);
      final result = await malAuth.tenrai.get('/anime/$mal/videos');
      return newestPromos(animePromos(result['data']), media.trailer);
    }
    final name = (media.name ?? media.mainName).trim();
    if (name.isEmpty) return newestPromos([], media.trailer);
    final yt = YoutubeExplode();
    try {
      final videos = await yt.search.search('"$name" manga trailer')
          .timeout(const Duration(seconds: 8));
      final clips = <Promo>[];
      for (final video in videos) {
        if (video.isLive || !mangaMatch(name, video.title, video.author)) continue;
        clips.add(Promo(video.id.value, video.title,
            date: video.publishDate ?? video.uploadDate, source: video.author));
      }
      return newestPromos(clips, media.trailer);
    } finally {
      yt.close();
    }
  }
}
