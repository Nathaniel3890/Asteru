import 'dart:convert';
import 'dart:typed_data';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

import '../../../Logger.dart';
import '../../../Utils/Functions/SnackBar.dart';

const _modules = {
  'mpv', 'ffmpeg', 'flutter', 'dart', 'codec', 'gpu', 'art',
  'subtitles', 'network', 'sqlite', 'database', 'image',
};

/// Rebuild each entry from structured fields. Do not append Logger output,
/// Android descriptions, arbitrary native text, URLs or the user's device name.
String? formatCrashEntry(String record) {
  if (!RegExp(r'^reason=(CRASH_NATIVE|CRASH|ANR|LOW_MEMORY|SIGNALED|'
          r'EXCESSIVE_RESOURCE_USAGE|INITIALIZATION_FAILURE|DEPENDENCY_DIED) '
          r'status=-?\d+ time=\d{4}-\d\d-\d\d \d\d:\d\d:\d\d rssKb=\d+')
      .hasMatch(record)) return null;
  final summary = summarizeExit(record);
  if (summary == null) return null;
  final lines = record.split('\n');
  final offsets = lines.where((s) => s.startsWith('frames='))
      .expand((s) => s.substring(7).split(','))
      .where((s) => RegExp(r'^[a-z]+\+[a-f0-9]{1,8}$').hasMatch(s) &&
          _modules.contains(s.split('+').first))
      .take(32).join('  ');
  return [
    summary,
    if (lines.contains('build=earlier')) 'Occurred before the current update',
    if (lines.contains('build=current')) 'Occurred on this build',
    if (offsets.isNotEmpty) 'Module offsets (hex)\n$offsets',
  ].join('\n');
}

String? formatCrashReport(List<String> records, String version, int androidApi) {
  final entries = records.map(formatCrashEntry).whereType<String>().take(5);
  if (entries.isEmpty) return null;
  return [
    'Asteru crash report',
    'Installed version $version · Android API $androidApi',
    'Recent Android exits, newest first. RSS is the last memory sample.',
    '',
    entries.join('\n\n'),
  ].join('\n');
}

enum _Action { save, share }

Future<void> showCrashReport(BuildContext context) async {
  try {
    final history = await NativeLogger.crashHistory();
    final app = await PackageInfo.fromPlatform();
    final device = await DeviceInfoPlugin().androidInfo;
    final report = formatCrashReport(history, '${app.version}+${app.buildNumber}',
        device.version.sdkInt);
    if (!context.mounted) return;
    if (report == null) {
      snackString('No recent Android reports available. You can still tap a saved exit to copy it.');
      return;
    }
    final action = await showDialog<_Action>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Crash report'),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Only the text below will be included. Choose where to save or send it.'),
            const Divider(height: 28),
            SelectableText(report, style: Theme.of(dialog).textTheme.bodySmall),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Close')),
          TextButton(
            onPressed: () => Navigator.pop(dialog, _Action.save),
            child: const Text('Save file'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.share_rounded, size: 18),
            onPressed: () => Navigator.pop(dialog, _Action.share),
            label: const Text('Share'),
          ),
        ],
      ),
    );
    if (action == null) return;
    final bytes = Uint8List.fromList(utf8.encode(report));
    final stamp = DateTime.now().toIso8601String().substring(0, 19).replaceAll(':', '-');
    final name = 'Asteru-crash-$stamp.txt';
    if (action == _Action.save) {
      final saved = await FilePicker.saveFile(
        fileName: name, bytes: bytes, mimeType: 'text/plain',
      );
      if (saved != null) snackString('Crash report saved');
    } else {
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'text/plain')],
        fileNameOverrides: [name],
      ));
    }
  } catch (_) {
    snackString('Could not export report. Tap Last unexpected exit to copy the summary.');
  }
}
