import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:workmanager/workmanager.dart';

import '../../Api/Services/Anilist/Data/Notification.dart';
import '../../Api/Services/Anilist/Prefs.dart';
import '../../Api/Services/Anilist/Queries.dart' show anilistUnreadQuery;
import '../../Logger.dart';
import '../../l10n/app_localizations.dart';
import '../NotificationManager/NotificationManager.dart';
import '../Preferences/IsarDataClasses/KeyValue/KeyValues.dart';
import '../Preferences/PrefManager.dart';
import 'ServiceNotification.dart';

const _task = 'asteru.anilist.unread';

@pragma('vm:entry-point')
void aniListDispatcher() {
  WidgetsFlutterBinding.ensureInitialized();
  Workmanager().executeTask((name, _) async {
    if (name != _task) return true;
    try {
      await AniListBackground.run();
    } catch (e) {
      // A future periodic cycle retries without a tight loop on rate limits.
      logger('Background AniList check failed (${e.runtimeType})', tag: 'NOTIFICATION');
    }
    return true;
  });
}

Duration backgroundInterval(int minutes) =>
    Duration(minutes: minutes.clamp(15, 60).toInt());

List<ServiceNotification> unreadAniList(Map data, AppLocalizations strings) {
  final count = data['Viewer']?['unreadNotificationCount'];
  final items = data['Page']?['notifications'];
  if (count is! int || count <= 0 || items is! List) return [];
  return items.take(count).whereType<Map<String, dynamic>>()
      .map((n) => parseAnilistNotification(n, language: strings))
      .whereType<ServiceNotification>().toList();
}

List<ServiceNotification> newAlerts(List<ServiceNotification> items,
    Set<String> seen, Set<String> muted) {
  final ids = {...seen};
  return [
    for (final n in items)
      if (n.id != '0' && ids.add(n.id) && !muted.contains(n.kind.name)) n,
  ];
}

class AniListBackground {
  static Future<void> _tail = Future<void>.value();
  static bool _initialized = false;

  static void schedule() {
    _tail = _tail.then((_) async {
      if (!_initialized) {
        await Workmanager().initialize(aniListDispatcher);
        _initialized = true;
      }
      PrefManager.flush();
      if (!PrefName.activityAlerts.value || AnilistPref.token.value.isEmpty) {
        await Workmanager().cancelByUniqueName(_task);
        return;
      }
      final interval = backgroundInterval(PrefName.activityPollMinutes.value);
      await Workmanager().registerPeriodicTask(
        _task, _task,
        frequency: interval,
        initialDelay: interval,
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        constraints: Constraints(networkType: NetworkType.connected),
      );
    }).catchError((Object e, StackTrace st) {
      logError('AniList scheduling', e, st);
    });
  }

  // No credentials are copied to Android job metadata. Read the current
  // session and preferences from the same Isar store as the foreground UI.
  static Future<void> run() async {
    final home = await getApplicationDocumentsDirectory();
    await PrefManager.openForAlerts(path.join(home.path, 'Dartotsu', 'settings'));
    try {
      final token = PrefManager.alertSetting(AnilistPref.token);
      if (token.isEmpty || !PrefManager.alertSetting(PrefName.activityAlerts)) return;
      final manager = NotificationManager();
      await manager.initialize(background: true);
      if (!await manager.androidAllowed()) return;
      final data = await _request(token);
      final id = data['Viewer']?['id'];
      if (id is! int) return;
      final code = PrefManager.alertSetting(PrefName.appLocale);
      final locale = AppLocalizations.supportedLocales.firstWhere(
          (l) => l.languageCode == code, orElse: () => const Locale('en'));
      final strings = lookupAppLocalizations(locale);
      await deliver(manager, id, token, unreadAniList(data, strings), strings);
    } finally {
      await PrefManager.dartotsuPreferences.close();
    }
  }

  static Future<Map> _request(String token) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client.postUrl(Uri.parse('https://graphql.anilist.co/'));
      req.followRedirects = false;
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      req.write(jsonEncode({'query': anilistUnreadQuery}));
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return const {};
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 12));
      final data = jsonDecode(body)['data'];
      return data is Map ? data : const {};
    } finally {
      client.close(force: true);
    }
  }

  // Both isolates claim IDs in one transaction. A timestamp alone can lose
  // distinct events arriving in the same second. Release claims on failure.
  static Future<void> deliver(NotificationManager manager, int account, String token,
      List<ServiceNotification> alerts, AppLocalizations strings) async {
    if (alerts.isEmpty || !await manager.androidAllowed()) return;
    bool active() => token == PrefManager.alertSetting(AnilistPref.token) &&
        PrefManager.alertSetting(PrefName.activityAlerts);
    final db = PrefManager.dartotsuPreferences;
    final key = 'CACHE/asteru/notifications/$account';
    final claimed = <ServiceNotification>[];
    Set<String> history() => {...?db.keyValues.getByKeySync(key)?.stringListValue};
    void save(Iterable<String> ids) {
      db.keyValues.putByKeySync(KeyValue()
        ..key = key
        ..stringListValue = ids.take(160).toList());
    }
    db.writeTxnSync(() {
      if (!active()) return;
      final seen = history();
      final muted = PrefManager.alertSetting(PrefName.activityMutedKinds).split(',').toSet();
      claimed.addAll(newAlerts(alerts, seen, muted));
      save({for (final alert in alerts) alert.id, ...seen});
    });
    if (claimed.isEmpty) return;
    final pending = claimed.map((n) => n.id).toSet();
    try {
      if (!active()) return;
      if (claimed.length > 4) {
        await manager.show(
          imageUrl: claimed.map((n) => n.imageUrl ?? n.bannerUrl).whereType<String>().firstOrNull,
          stillActive: active,
          title: strings.notificationsNewCount(claimed.length),
          subtitle: 'AniList',
          body: claimed.take(4).map((n) => '• ${n.text}').join('\n'),
          aniList: true,
        );
        pending.clear();
        return;
      }
      for (final n in claimed.reversed) {
        if (!active()) return;
        await manager.show(
          title: n.title ?? 'AniList',
          subtitle: 'AniList',
          body: n.detail ?? n.text,
          imageUrl: n.imageUrl,
          bannerUrl: n.bannerUrl,
          mediaPreview: n.mediaId != null,
          stillActive: active,
          id: int.tryParse(n.id)?.toSigned(32),
          aniList: true,
          payload: 'notif:${jsonEncode({
            's': 'anilist', 'm': n.mediaId, 'a': n.activityId, 'u': n.userId,
            'i': n.imageUrl, 't': n.title, 'k': n.mediaIsAnime,
          })}',
        );
        pending.remove(n.id);
      }
    } finally {
      if (pending.isNotEmpty) {
        db.writeTxnSync(() => save(history()..removeAll(pending)));
      }
    }
  }
}
