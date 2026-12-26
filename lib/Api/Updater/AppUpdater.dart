import '../../Logger.dart';
import 'package:collection/collection.dart';
import 'dart:async';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:rhttp/rhttp.dart';

import '../../Core/NetworkManager/NetworkManager.dart';
import '../../Core/Preferences/PrefManager.dart';
import '../../Core/Preferences/StorageManager.dart';
import '../../Utils/Function.dart';
import '../../Utils/Functions/SnackBar.dart';
import '../../Screen/Update/UpdateSheet.dart';
import '../../Widgets/Components/CustomBottomDialog.dart';
import '../../Core/State/State.dart';
import '../../Core/ThemeManager/LanguageSwitcher.dart';

enum UpdatePhase { idle, preparing, downloading, installing, failed }

class UpdateInfo {
  final String tag;
  final String name;
  final String body;
  final DateTime? published;
  final num? size;

  const UpdateInfo({
    required this.tag,
    required this.name,
    required this.body,
    this.published,
    this.size,
  });

  factory UpdateInfo.fromRelease(Map data, {num? size}) => UpdateInfo(
    tag: '${data['tag_name'] ?? ''}',
    name: '${data['name'] ?? ''}',
    body: '${data['body'] ?? ''}',
    published: DateTime.tryParse('${data['published_at'] ?? ''}')?.toLocal(),
    size: size,
  );
}

class AppUpdater extends AppController {
  static const _mainRepo = 'Nathaniel3890/Asteru';
  NetworkManager get _network => find();
  bool get _checkForUpdates => PrefName.checkForUpdates.value;

  bool get _isNixManaged =>
      Platform.isLinux && Platform.resolvedExecutable.contains('/nix/store/');

  bool get _runningFromAppImage {
    final appImage = Platform.environment['APPIMAGE'];
    return Platform.isLinux && appImage != null && appImage.isNotEmpty;
  }

  AppLifecycleListener? _listener;
  DateTime? _lastCheck;
  bool _checking = false;
  String? _offered;

  @override
  void onInit() {
    super.onInit();
    _listener = AppLifecycleListener(onResume: () {
      if (_lastCheck == null || DateTime.now().difference(_lastCheck!) >= const Duration(hours: 4)) {
        unawaited(checkForUpdate());
      }
    });
  }

  @override
  void onClose() {
    _listener?.dispose();
    super.onClose();
  }

  Future<List<UpdateInfo>> history() async {
    final res = await _network.get(
      'https://api.github.com/repos/$_mainRepo/releases?per_page=15',
    ).timeout(const Duration(seconds: 15));
    if (!res.isOk || res.data is! List) throw StateError('Cannot load releases');
    return [
      for (final entry in (res.data as List).whereType<Map>())
        if (entry['draft'] != true && entry['prerelease'] != true)
          UpdateInfo.fromRelease(entry),
    ];
  }

  Future<void> checkForUpdate({bool force = false}) async {
    if (_checking || busy || _sheetOpen || (!force && !_checkForUpdates)) return;
    _checking = true;
    try {
      final installed = (await PackageInfo.fromPlatform()).version;
      final data = await _fetchLatestRelease(force: force).timeout(const Duration(seconds: 15));
      if (data == null) return;
      final release = data['tag_name'] as String;
      final newer = newerRelease(installed, release);
      _lastCheck = DateTime.now();
      if (!newer) {
        if (force) snackString(getString.updateUpToDate);
        return;
      }
      if (!force && (_offered == release || PrefName.skippedUpdates.value.contains(release))) return;
      if (Platform.isAndroid && await _pickAsset(data['assets'] as List? ?? const []) == null) {
        if (force) snackString(getString.updateNoAsset);
        return;
      }
      await _showUpdateBottomSheet(data);
      if (_sheetOpen) _offered = release;
    } catch (e, st) {
      logError('AppUpdater', e, st);
      if (force) snackString(getString.updateCheckFailed);
    } finally {
      _checking = false;
    }
  }

  Future<Map?> _fetchLatestRelease({required bool force}) async {
    final response = await _network.get(
      'https://api.github.com/repos/$_mainRepo/releases/latest',
    );
    return _unwrapRelease(response, force: force);
  }

  Map? _unwrapRelease(
    NetworkResponse<dynamic> response, {
    required bool force,
  }) {
    if (response.statusCode == 404) {
      if (force) {
        snackString(getString.updateNotFound('${response.statusMessage}'));
      }
      return null;
    }
    if (response.statusCode != 200) return null;
    if (response.data == null || response.data is! Map) {
      if (force) snackString(getString.updateInvalidResponse);
      return null;
    }
    return response.data as Map;
  }

  Map? _release;
  bool _sheetOpen = false;
  bool _cancelled = false;

  final phase = UpdatePhase.idle.live;
  final error = Live<String?>(null);
  final progress = (-1.0).live;
  final receivedBytes = 0.live;
  final totalBytes = 0.live;
  final speed = 0.0.live;
  CancelToken? _cancelToken;
  DateTime? _sampleAt;
  int _sampleBytes = 0;

  bool get busy =>
      phase.value == UpdatePhase.preparing ||
      phase.value == UpdatePhase.downloading ||
      phase.value == UpdatePhase.installing;

  Future<void> _showUpdateBottomSheet(Map data) async {
    final context = appContext;
    if (_sheetOpen || context == null) return;
    _sheetOpen = true;
    _release = data;
    _cancelled = false;
    _resetDownloadState();
    phase.value = UpdatePhase.idle;
    error.value = null;
    final asset = await _pickAsset((data['assets'] as List?) ?? const []);
    final info = UpdateInfo.fromRelease(data, size: asset?['size'] as num?);
    final skip = false.live;
    if (!context.mounted) {
      _sheetOpen = false;
      return;
    }
    unawaited(
      showCustomBottomDialog(
        context,
        UpdateSheet(
          updater: this,
          info: info,
          skip: skip,
          onLater: () {
            if (skip.value && info.tag.isNotEmpty) {
              PrefName.skippedUpdates.value = [
                ...PrefName.skippedUpdates.value,
                info.tag,
              ];
            }
            appNavigator?.pop();
          },
        ),
        onDismissed: () {
          _sheetOpen = false;
          cancel();
        },
      ),
    );
  }

  Future<void> start() async {
    final data = _release;
    if (data == null || busy) return;
    _cancelled = false;
    error.value = null;
    _resetDownloadState();
    phase.value = UpdatePhase.preparing;
    try {
      await _run(data);
    } catch (e, st) {
      if (_cancelled) return;
      logError('AppUpdater', e, st);
      _fail('$e');
    }
  }

  void cancel() {
    _cancelled = true;
    final token = _cancelToken;
    if (token != null && !token.isCancelled) token.cancel();
    _resetDownloadState();
    phase.value = UpdatePhase.idle;
  }

  Future<void> _run(Map data) async {
    if (Platform.isIOS) {
      final page = data['html_url'];
      if (page is String) unawaited(openLinkInBrowser(page));
      snackString(getString.updateIosHint);
      _finish();
      return;
    }
    if (!Platform.isAndroid && _isNixManaged) {
      snackString(getString.nixManagedUpdate);
      _finish();
      return;
    }
    final asset = await _pickAsset((data['assets'] as List?) ?? const []);
    final url = asset?['browser_download_url'] as String?;
    if (_cancelled) return;
    if (url == null) {
      _fail(getString.updateNoAsset);
      return;
    }
    if (Platform.isAndroid) return _downloadAndInstallApk(url, asset!['digest'] as String?);
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      return _selfUpdateDesktop(url);
    }
    unawaited(openLinkInBrowser(url));
    snackString(getString.updateOpenedBrowser);
    _finish();
  }

  void _finish() {
    _resetDownloadState();
    phase.value = UpdatePhase.idle;
  }

  void _fail(String message) {
    _resetDownloadState();
    error.value = message;
    phase.value = UpdatePhase.failed;
  }

  void _resetDownloadState() {
    progress.value = -1;
    receivedBytes.value = 0;
    totalBytes.value = 0;
    speed.value = 0;
    _sampleAt = null;
    _sampleBytes = 0;
    _cancelToken = null;
  }

  void _onProgress(int received, int total) {
    if (total <= 0) return;
    receivedBytes.value = received;
    totalBytes.value = total;
    progress.value = (received / total) * 100;
    final now = DateTime.now();
    final at = _sampleAt;
    if (at == null) {
      _sampleAt = now;
      _sampleBytes = received;
      return;
    }
    final elapsed = now.difference(at).inMilliseconds;
    if (elapsed < 700) return;
    final rate = (received - _sampleBytes) * 1000 / elapsed;
    speed.value = speed.value == 0 ? rate : speed.value * 0.6 + rate * 0.4;
    _sampleAt = now;
    _sampleBytes = received;
  }

  Future<Map<String, dynamic>?> _pickAsset(List a) async {
    final assets = a.cast<Map<String, dynamic>>();
    if (Platform.isAndroid) {
      final abi = await _getDeviceABI();
      if (abi != 'arm64-v8a') return null;
      return assets.firstWhereOrNull((a) => isAsteruApk(a['name']));
    }
    final platformExtensions = {
      Platform.isWindows: ['.exe', '.msi'],
      Platform.isLinux: _runningFromAppImage
          ? ['.AppImage', '.zip']
          : ['.zip', '.deb', '.tar.gz'],
      Platform.isMacOS: ['.dmg'],
      Platform.isIOS: ['.ipa'],
    };

    for (final entry in platformExtensions.entries) {
      if (!entry.key) continue;
      for (final ext in entry.value) {
        final match = assets.firstWhereOrNull(
          (a) => (a['name'] as String).endsWith(ext),
        );
        if (match != null) return match;
      }
    }
    return null;
  }

  Future<String?> _getDeviceABI() async {
    if (!Platform.isAndroid) return null;

    final abis = (await DeviceInfoPlugin().androidInfo).supportedAbis;
    if (abis.isEmpty) return null;

    const preferred = ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86'];
    return preferred.firstWhereOrNull((abi) => abis.contains(abi));
  }

  Future<void> _downloadAndInstallApk(String apkUrl, String? digest) async {
    try {
      if (!apkUrl.startsWith('https://github.com/$_mainRepo/releases/download/') ||
          digest == null || !digest.startsWith('sha256:')) {
        throw StateError('Unverified update source');
      }
      final dir = Directory(path.join((await getTemporaryDirectory()).path, 'updates'));
      await dir.create(recursive: true);
      final filePath = path.join(dir.path, 'asteru.apk');
      final file = File(filePath);
      _cancelToken = _network.newCancelToken();
      phase.value = UpdatePhase.downloading;
      await _network.download(
        apkUrl,
        filePath,
        cancelToken: _cancelToken,
        onProgress: _onProgress,
      );
      if (_cancelled) return;

      final actual = await sha256.bind(file.openRead()).first;
      if (_cancelled) return;
      if ('sha256:$actual' != digest) {
        await file.delete();
        throw StateError('Download incomplete or corrupted. Please retry.');
      }
      phase.value = UpdatePhase.installing;
      // Keep the APK in private cache until Android finishes reading it.
      await const MethodChannel('asteru/updates').invokeMethod<void>('install');
      _finish();
    } catch (e, st) {
      if (_cancelled) return;
      logError('AppUpdater', e, st);
      _fail(getString.updateInstallFailed('$e'));
    }
  }

  Future<String> _downloadUpdateArchive(String url) async {
    final tempDir = await StorageManager.getTmpDirectory();
    final ext = path.extension(Uri.parse(url).path);
    final filePath = path.join(tempDir!.path, 'dartotsu_update$ext');
    _cancelToken = _network.newCancelToken();
    phase.value = UpdatePhase.downloading;
    await _network.download(
      url,
      filePath,
      cancelToken: _cancelToken,
      onProgress: _onProgress,
    );
    return filePath;
  }

  bool _canWrite(Directory dir) {
    try {
      final probe = File(path.join(dir.path, '.dartotsu-write-test-$pid'));
      probe.writeAsStringSync('');
      probe.deleteSync();
      return true;
    } catch (e, st) {
      logError('AppUpdater', e, st);
      return false;
    }
  }

  Directory _resolveBundleRoot(Directory extracted) {
    final entries = extracted.listSync();
    if (entries.length == 1 && entries.single is Directory) {
      return entries.single as Directory;
    }
    return extracted;
  }

  Future<void> _selfUpdateDesktop(String url) async {
    try {
      final filePath = await _downloadUpdateArchive(url);
      if (_cancelled) return;
      phase.value = UpdatePhase.installing;
      if (Platform.isLinux) {
        await _applyLinuxUpdate(filePath);
      } else if (Platform.isMacOS) {
        await _applyMacUpdate(filePath);
      } else if (Platform.isWindows) {
        await _applyWindowsUpdate(filePath);
      }
    } catch (e) {
      if (_cancelled) return;
      _fail(getString.autoUpdateFailed(e.toString()));
      unawaited(openLinkInBrowser(url));
    }
  }

  Future<void> _applyLinuxUpdate(String filePath) async {
    if (path.extension(filePath).toLowerCase() == '.appimage') {
      await _applyAppImageUpdate(filePath);
      return;
    }
    final zipPath = filePath;
    final exePath = File(
      Platform.resolvedExecutable,
    ).resolveSymbolicLinksSync();
    final installDir = Directory(path.dirname(exePath));
    final parentDir = installDir.parent;

    if (_isNixManaged || !_canWrite(parentDir)) {
      throw 'install directory is not writable';
    }

    final stagingDir = Directory(
      path.join(parentDir.path, '.dartotsu-update-staging'),
    );
    if (stagingDir.existsSync()) stagingDir.deleteSync(recursive: true);
    await extractFileToDisk(zipPath, stagingDir.path);
    final bundleRoot = _resolveBundleRoot(stagingDir);

    for (final name in ['dartotsu', 'dartotsu.bin']) {
      final f = File(path.join(bundleRoot.path, name));
      if (f.existsSync()) {
        await Process.run('chmod', ['+x', f.path]);
      }
    }

    final backupDir = Directory(
      '${installDir.path}.bak-${DateTime.now().millisecondsSinceEpoch}',
    );
    installDir.renameSync(backupDir.path);
    bundleRoot.renameSync(installDir.path);
    if (stagingDir.existsSync()) {
      try {
        stagingDir.deleteSync(recursive: true);
      } catch (e, st) {
        logError('AppUpdater', e, st);
      }
    }

    await Process.start(
      path.join(installDir.path, 'dartotsu'),
      [],
      mode: ProcessStartMode.detached,
    );

    try {
      backupDir.deleteSync(recursive: true);
    } catch (e, st) {
      logError('AppUpdater', e, st);
    }

    exit(0);
  }

  Future<void> _applyAppImageUpdate(String filePath) async {
    final current = Platform.environment['APPIMAGE'];
    if (current == null || current.isEmpty) {
      throw 'not running from an AppImage';
    }
    final target = File(current);
    if (_isNixManaged || !_canWrite(target.parent)) {
      throw 'install directory is not writable';
    }

    final staged = File('$current.partial');
    if (staged.existsSync()) staged.deleteSync();
    await File(filePath).copy(staged.path);
    final chmod = await Process.run('chmod', ['+x', staged.path]);
    if (chmod.exitCode != 0) {
      throw 'failed to mark AppImage executable: ${chmod.stderr}';
    }
    staged.renameSync(current);
    await Process.start(current, [], mode: ProcessStartMode.detached);
    exit(0);
  }

  Future<void> _applyWindowsUpdate(String installerPath) async {
    await Process.start(
      installerPath,
      [],
      mode: ProcessStartMode.detached,
      runInShell: true,
    );
    exit(0);
  }

  Future<void> _applyMacUpdate(String dmgPath) async {
    final exePath = Platform.resolvedExecutable;
    final appDir = Directory(path.dirname(path.dirname(path.dirname(exePath))));

    if (!appDir.path.endsWith('.app') || !_canWrite(appDir.parent)) {
      throw 'app bundle location is not writable';
    }

    final mountPoint = path.join(
      Directory.systemTemp.path,
      'dartotsu-update-mount-${DateTime.now().millisecondsSinceEpoch}',
    );
    final attach = await Process.run('hdiutil', [
      'attach',
      dmgPath,
      '-nobrowse',
      '-mountpoint',
      mountPoint,
      '-quiet',
    ]);
    if (attach.exitCode != 0) {
      throw 'failed to mount update image: ${attach.stderr}';
    }

    try {
      final mounted = Directory(mountPoint)
          .listSync()
          .whereType<Directory>()
          .firstWhere((d) => d.path.endsWith('.app'));

      final stagingApp = Directory(
        path.join(appDir.parent.path, '.dartotsu-update-staging.app'),
      );
      if (stagingApp.existsSync()) stagingApp.deleteSync(recursive: true);
      final copy = await Process.run('cp', [
        '-R',
        mounted.path,
        stagingApp.path,
      ]);
      if (copy.exitCode != 0) {
        throw 'failed to copy update: ${copy.stderr}';
      }

      final backupDir = Directory(
        '${appDir.path}.bak-${DateTime.now().millisecondsSinceEpoch}',
      );
      appDir.renameSync(backupDir.path);
      stagingApp.renameSync(appDir.path);

      await Process.run('xattr', ['-dr', 'com.apple.quarantine', appDir.path]);
      await Process.start('open', [
        '-n',
        appDir.path,
      ], mode: ProcessStartMode.detached);

      try {
        backupDir.deleteSync(recursive: true);
      } catch (e, st) {
        logError('AppUpdater', e, st);
      }
    } finally {
      await Process.run('hdiutil', ['detach', mountPoint, '-quiet']);
      try {
        File(dmgPath).deleteSync();
      } catch (e, st) {
        logError('AppUpdater', e, st);
      }
    }

    exit(0);
  }
}

bool isAsteruApk(Object? name) => name is String &&
    RegExp(r'^Asteru-\d+\.\d+\.\d+-arm64\.apk$').hasMatch(name);

bool newerRelease(String installed, String tag) {
  List<int> parts(String value) {
    final match = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:\+\d+)?$').firstMatch(value);
    if (match == null) throw const FormatException('Invalid Asteru version');
    return [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
  }
  final from = parts(installed);
  final to = parts(tag);
  for (var i = 0; i < 3; i++) {
    if (to[i] != from[i]) return to[i] > from[i];
  }
  return false;
}
