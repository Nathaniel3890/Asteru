import 'package:flutter/material.dart';

import '../../../Api/Updater/AppUpdater.dart';
import '../../../Core/Preferences/PrefManager.dart';
import '../../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../../Model/Setting.dart';
import 'package:markdown_widget/widget/markdown.dart';
import '../../../Core/State/State.dart';

List<Setting> updateSettings(BuildContext context) => [
  Setting.header(getString.settingsUpdates),
  Setting.switchType(
    name: getString.checkForUpdates,
    description: getString.checkForUpdatesDesc,
    icon: Icons.system_update_rounded,
    isChecked: PrefName.checkForUpdates.rx.value,
    onSwitchChange: (v) => PrefName.checkForUpdates.value = v,
  ),
  Setting.normal(
    name: getString.updateWhatsNew,
    description: 'Read the latest Asteru release notes and earlier changes',
    icon: Icons.history_rounded,
    onClick: () => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const ReleaseHistory(),
    ),
  ),
  Setting.normal(
    name: getString.checkNow,
    description: getString.checkNowDesc,
    icon: Icons.refresh_rounded,
    trailingIcon: Icons.chevron_right_rounded,
    onClick: () => find<AppUpdater>().checkForUpdate(force: true),
  ),
];

class ReleaseHistory extends StatefulWidget {
  const ReleaseHistory({super.key});

  @override
  State<ReleaseHistory> createState() => _ReleaseHistoryState();
}

class _ReleaseHistoryState extends State<ReleaseHistory> {
  late Future<List<UpdateInfo>> releases = find<AppUpdater>().history();

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: .82,
    child: Column(children: [
      ListTile(
        title: Text(getString.updateWhatsNew, style: Theme.of(context).textTheme.titleLarge),
        trailing: CloseButton(onPressed: () => Navigator.pop(context)),
      ),
      Expanded(child: FutureBuilder<List<UpdateInfo>>(
        future: releases,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (!snapshot.hasData || snapshot.data!.isEmpty) {
            return Center(child: TextButton.icon(
              icon: const Icon(Icons.refresh_rounded),
              label: Text(getString.retry),
              onPressed: () => setState(() => releases = find<AppUpdater>().history()),
            ));
          }
          final items = snapshot.data!;
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            itemCount: items.length,
            itemBuilder: (context, i) {
              final info = items[i];
              return Card(child: ExpansionTile(
                title: Text(i == 0 ? '${info.tag}  ·  Latest' : info.tag),
                subtitle: info.published == null ? null : Text(
                    MaterialLocalizations.of(context).formatMediumDate(info.published!)),
                initiallyExpanded: i == 0,
                childrenPadding: const EdgeInsets.all(16),
                children: [MarkdownWidget(
                  data: info.body.isEmpty ? info.name : info.body,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                )],
              ));
            },
          );
        },
      )),
    ]),
  );
}
