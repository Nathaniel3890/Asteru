import 'CrashReport.dart';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../../Model/Setting.dart';
import '../../../Logger.dart';
import '../../../Utils/Function.dart';
import '../../../Utils/Functions/CopyToClip.dart';
import '../../../Utils/Functions/SnackBar.dart';
import 'UpdateSettings.dart';
import '../../../Core/State/State.dart';

final settingsAppVersion = ''.live;

List<Setting> aboutSettings(BuildContext context) => [
  ...updateSettings(context),
  Setting.header(getString.sectionAppInfo),
  Setting.normal(
    name: getString.version,
    description: settingsAppVersion.value,
    icon: Icons.info_outline_rounded,
  ),
  if (Platform.isAndroid)
    Setting.normal(
      name: 'Last unexpected exit',
      description: exitSummary.rx.value.isEmpty
          ? 'No unexpected exit recorded by Android.'
          : exitSummary.rx.value,
      icon: Icons.monitor_heart_outlined,
      onClick: () {
        final summary = exitSummary.value;
        if (summary.isNotEmpty) copyToClipboard(summary, message: 'Exit details copied');
      },
    ),
  if (Platform.isAndroid)
    Setting.normal(
      name: 'Share crash report',
      description: 'Preview, save or share up to five recent exits without raw logs.',
      icon: Icons.ios_share_rounded,
      onClick: () => showCrashReport(context),
    ),
  Setting.normal(
    name: getString.logFile,
    description: Platform.isAndroid
        ? 'Full debug log. May include private links and account details. Use Share crash report for crashes.'
        : getString.logFileDesc,
    icon: Icons.description_outlined,
    onClick: _shareLog,
  ),
  Setting.normal(
    name: getString.logDelete,
    description: getString.logDeleteDesc,
    icon: Icons.delete_sweep_outlined,
    onClick: _deleteLogs,
  ),
  Setting.header(getString.sectionCommunity),
  Setting.normal(
    name: getString.gitHub,
    description: getString.gitHubDesc,
    icon: Icons.code_rounded,
    trailingIcon: Icons.open_in_new_rounded,
    onClick: () => openLinkInBrowser('https://github.com/Nathaniel3890/Asteru'),
  ),
  Setting.normal(
    name: 'Open-source licenses',
    icon: Icons.article_outlined,
    onClick: () => showLicensePage(context: context, applicationName: 'Asteru'),
  ),
];

Future<void> _deleteLogs() async {
  await NativeLogger.clearCrashHistory();
  exitSummary.rx.value = '';
  final freed = await Logger.clearFiles();
  snackString(getString.logDeleted(formatBytes(freed)));
}

void _shareLog() {
  final path = Logger.filePath;
  if (path.isEmpty) return;
  if (Platform.isLinux) {
    copyToClipboard(path, message: getString.logFileCopied);
    return;
  }
  shareFile(path, getString.logFile);
}
