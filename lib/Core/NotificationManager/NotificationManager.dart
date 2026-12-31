import 'AlertImage.dart';
import 'package:timezone/timezone.dart' as tz;
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path/path.dart' as p;

import '../../Logger.dart';
import '../NetworkManager/NetworkManager.dart';
import '../Preferences/StorageManager.dart';
import '../State/State.dart';

class NotificationManager extends AppController {
  static const _channel = AndroidNotificationDetails(
    'default',
    'Default',
    channelDescription: 'General notifications',
    importance: Importance.high,
    priority: Priority.high,
  );

  final _plugin = FlutterLocalNotificationsPlugin();
  final permissionGranted = false.live;
  final tapped = Live<String?>(null);

  bool _ready = false;
  final _lastPost = Stopwatch();
  int _nextId =
      10000 + DateTime.now().millisecondsSinceEpoch ~/ 1000 % 1000000000;

  Future<String?> launchPayload() async {
    if (!Platform.isAndroid) return null;
    final details = await _plugin.getNotificationAppLaunchDetails();
    return details?.didNotificationLaunchApp == true
        ? details?.notificationResponse?.payload : null;
  }

  Future<bool> androidAllowed() async =>
      await _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()?.areNotificationsEnabled() ?? false;

  Future<void> initialize({bool background = false}) async {
    if (_ready) return;
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_stat_asteru'),
        iOS: darwin,
        macOS: darwin,
        linux: LinuxInitializationSettings(
          defaultActionName: 'Open',
          defaultIcon: AssetsLinuxIcon('assets/images/logo.png'),
        ),
        windows: const WindowsInitializationSettings(
          appName: 'Asteru',
          appUserModelId: 'ani.aayush262.dartotsu',
          guid: '6f1d6c2e-3b7a-4c58-9e0d-5a2b8c4f7e91',
        ),
      ),
      onDidReceiveNotificationResponse: (r) {
        logger(
          'Response ${r.notificationResponseType.name} id ${r.id} action ${r.actionId} payload ${r.payload}',
          tag: 'NOTIFICATION',
        );
        tapped.value = r.payload;
        tapped.value = null;
      },
    );
    if (background) {
      _ready = true;
      return;
    }
    permissionGranted.value = await requestPermission();
    _ready = true;
    unawaited(_sweepImages());
  }

  Future<bool> requestPermission() async {
    if (kIsWeb) return true;
    if (Platform.isAndroid) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }
    if (Platform.isIOS) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    if (Platform.isMacOS) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                MacOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    return true;
  }

  Future<void> _sweepImages() async {
    try {
      final dir = await StorageManager.getTmpDirectory();
      final cutoff = DateTime.now().subtract(const Duration(days: 3));
      await for (final entity in dir!.list()) {
        if (entity is! File ||
            !p.basename(entity.path).startsWith('notification_')) {
          continue;
        }
        if ((await entity.lastModified()).isBefore(cutoff)) {
          await entity.delete();
        }
      }
    } catch (e, st) {
      logError('NotificationManager', e, st);
    }
  }

  Future<String?> _fetch(String? url) async {
    if (url == null || url.isEmpty || kIsWeb) return null;
    try {
      final dir = await StorageManager.getTmpDirectory();
      final name = url.hashCode.toUnsigned(32).toRadixString(16);
      final file = File(p.join(dir!.path, 'notification_$name.jpg'));
      if (!await file.exists() || await file.length() == 0) {
        await find<NetworkManager>().download(url, file.path);
      }
      return await file.exists() && await file.length() > 0 ? file.path : null;
    } catch (e) {
      logger(
        'Image download failed ($url): $e',
        logLevel: LogLevel.error,
        tag: 'NOTIFICATION',
      );
      return null;
    }
  }

  Future<void> show({
    required String title,
    required String body,
    String? subtitle,
    String? imageUrl,
    int? id,
    String? payload,
    bool aniList = false,
    String? bannerUrl,
    bool mediaPreview = false,
    bool Function()? stillActive,
  }) async {
    if (!_ready) await initialize();
    final illustrated = Platform.isAndroid && aniList;
    final image = illustrated ? null : await _fetch(imageUrl);
    final art = illustrated ? await Future.wait([
      loadArtwork(imageUrl, maxSide: mediaPreview ? 320 : 192),
      loadArtwork(mediaPreview ? bannerUrl : null, maxSide: 560),
    ]) : const <ByteArrayAndroidBitmap?>[null, null];
    // Space out cached or text-only alerts to avoid Android burst throttling.
    if (Platform.isAndroid) {
      final wait = 250 - _lastPost.elapsedMilliseconds;
      if (_lastPost.isRunning && wait > 0) {
        await Future<void>.delayed(Duration(milliseconds: wait));
      }
      _lastPost..reset()..start();
    }
    if (stillActive != null && !stillActive()) return;
    final picture = mediaPreview ? (art[1] ?? art[0]) : null;
    final alertId = id ?? ++_nextId;
    AndroidNotificationDetails android({bool withArtwork = true}) =>
        AndroidNotificationDetails(
          aniList ? 'asteru_anilist' : _channel.channelId,
          aniList ? 'AniList' : _channel.channelName,
          channelDescription: aniList ? 'New episodes and activity' : _channel.channelDescription,
          importance: Importance.high,
          priority: Priority.high,
          // Give each event its own group so Android can keep cards separate.
          groupKey: 'asteru.event.$alertId',
          subText: subtitle,
          largeIcon: !withArtwork ? null : image != null
              ? FilePathAndroidBitmap(image) : art[0] ?? art[1],
          styleInformation: withArtwork && picture != null
              ? BigPictureStyleInformation(picture, contentTitle: title,
                  summaryText: body, hideExpandedLargeIcon: true)
              : BigTextStyleInformation(body, contentTitle: title, summaryText: subtitle),
        );
    if (illustrated) {
      try {
        await _plugin.show(id: alertId, title: title, body: body,
            notificationDetails: NotificationDetails(android: android()), payload: payload);
      } catch (_) {
        if (art[0] == null && art[1] == null) rethrow;
        if (stillActive != null && !stillActive()) return;
        await _plugin.show(id: alertId, title: title, body: body,
            notificationDetails: NotificationDetails(android: android(withArtwork: false)),
            payload: payload);
      }
      return;
    }
    final darwin = DarwinNotificationDetails(
      subtitle: subtitle,
      attachments: image == null ? null : [DarwinNotificationAttachment(image)],
    );
    await _plugin.show(
      id: alertId,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: android(),
        iOS: darwin,
        macOS: darwin,
        linux: LinuxNotificationDetails(
          icon: image == null ? null : FilePathLinuxIcon(image),
        ),
      ),
      payload: payload,
    );
  }

  Future<void> showProgress({
    required int id,
    required String title,
    required String body,
    required int percent,
    String? payload,
  }) async {
    if (!_ready) await initialize();
    if (!Platform.isAndroid) return;
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'downloads',
          'Downloads',
          channelDescription: 'Download progress',
          importance: Importance.low,
          priority: Priority.low,
          showProgress: true,
          maxProgress: 100,
          progress: percent.clamp(0, 100),
          indeterminate: percent < 0,
          ongoing: true,
          onlyAlertOnce: true,
          autoCancel: false,
        ),
      ),
      payload: payload,
    );
  }

  Future<Set<int>>? _reminders;

  Future<bool> hasAiringReminder(int id) async {
    final pending = _reminders ??= _plugin.pendingNotificationRequests()
        .then((requests) => requests.map((r) => r.id).toSet())
        .whenComplete(() { _reminders = null; });
    return (await pending).contains(id);
  }

  Future<void> scheduleAiring(int id, DateTime time, String title, int number,
      String payload) async {
    if (!time.isAfter(DateTime.now())) throw StateError('Already aired');
    await _plugin.zonedSchedule(
      id: id, title: title, body: 'Episode $number is airing',
      scheduledDate: tz.TZDateTime.from(time, tz.UTC),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: const NotificationDetails(android: _channel),
      payload: payload,
    );
  }

  Future<void> cancel(int id) => _plugin.cancel(id: id);

  Future<void> cancelAll() => _plugin.cancelAll();

  @override
  void onClose() {
    tapped.close();
    permissionGranted.close();
    super.onClose();
  }
}
