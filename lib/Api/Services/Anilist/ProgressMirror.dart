import '../../../Core/Preferences/Incognito.dart';
import '../../../Core/Preferences/PrefManager.dart';
import '../../../Core/State/State.dart';
import '../../../Logger.dart';
import '../../../Screen/Settings/Sync/Data/SyncController.dart';
import '../../../Utils/Functions/SnackBar.dart';
import '../MyAnimeList/Auth.dart';

/// Uses the exact MAL identifier returned by AniList. No fuzzy title matches,
/// deletions, notes, ratings, repeat counts or date changes.
class ProgressMirror {
  static Future<void> _tail = Future<void>.value();

  static bool get _enabled {
    final off = PrefName.syncDisabled.value;
    if (!PrefName.malProgress.value || incognitoBlocksEdits || isIncognito ||
        off.contains('anilist') || off.contains('mal')) return false;
    // A user-configured full instant sync already handles this pair.
    final sync = findBuilt<SyncController>();
    return sync == null || !sync.instant ||
        (!sync.isAhead && sync.mainId != 'anilist');
  }

  static Future<void> queue(Map saved, bool Function() sameSource) async {
    try {
      if (!_enabled || !sameSource() || !malAuth.isLoggedIn ||
          saved['private'] != false || saved['media'] is! Map) return;
      final media = saved['media'] as Map;
      final id = media['idMal'];
      if (id is! int || id <= 0) return;
      final anime = media['type'] == 'ANIME';
      if (!anime && media['type'] != 'MANGA') return;
      final account = malAuth.user.value?.id;
      final token = malAuth.token.value;
      bool allowed() => _enabled && sameSource() && malAuth.isLoggedIn &&
          (account == null ? malAuth.token.value == token : malAuth.user.value?.id == account);
      final path = '/${anime ? 'anime' : 'manga'}/$id';
      final prior = _tail;
      final task = prior.then((_) async {
        if (!allowed() || progressForm(saved, const {}).isEmpty) return;
        final current = await malAuth.client.get(path, query: {
          'fields': anime ? 'my_list_status{status,num_episodes_watched}' :
              'my_list_status{status,num_chapters_read}',
        });
        if (!allowed() || current['id'] != id) return;
        final entry = current['my_list_status'];
        final form = progressForm(saved, entry is Map ? entry : const {});
        if (form.isEmpty) return;
        await malAuth.client.put('$path/my_list_status', form);
        malAuth.queries.invalidateLibrary();
        logger('Mirrored $path progress to MAL', tag: 'SYNC');
      });
      _tail = task.catchError((Object _) {});
      await task;
    } catch (e) {
      logger('MAL progress update failed: ${e.runtimeType}', tag: 'SYNC');
      snackString('AniList saved. MAL update failed. Retry from Sync.');
    }
  }
}

Map<String, String> progressForm(Map saved, Map remote) {
  final media = saved['media'];
  if (media is! Map || saved['private'] != false) return {};
  final anime = media['type'] == 'ANIME';
  if (!anime && media['type'] != 'MANGA') return {};
  final done = saved['status'] == 'COMPLETED';
  if (!done && saved['status'] != 'CURRENT' && saved['status'] != 'REPEATING') return {};
  final total = media[anime ? 'episodes' : 'chapters'];
  final progress = saved['progress'];
  final count = done && total is int && total > 0 ? total : progress;
  final old = remote[anime ? 'num_episodes_watched' : 'num_chapters_read'];
  if (count is! int || count < 0 || (!done && count == 0)) return {};
  if (remote['status'] == 'completed' && !done) return {};
  if (old is int && count < old && !done) return {};
  final status = done ? 'completed' : (anime ? 'watching' : 'reading');
  if (remote['status'] == status && old is int && old >= count) return {};
  return {
    'status': status,
    if (count > 0 && (old is! int || old < count))
      anime ? 'num_watched_episodes' : 'num_chapters_read': '$count',
  };
}
