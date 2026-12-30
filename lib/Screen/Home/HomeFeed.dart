import 'HomeHides.dart';
import '../Detail/Watch/Data/Media/ResumeStore.dart';
import '../../Core/Offline/OfflineMode.dart';
import '../Downloads/Components/OfflineFeed.dart';

import 'package:flutter/material.dart';

import '../../Core/Services/MediaService.dart';
import '../Feed/FeedNavigation.dart';
import '../Feed/ScreenWidgetList.dart';
import '../Social/Stories/StoriesRow.dart';
import 'Components/LoginPrompt.dart';
import 'Components/ResumeShelf.dart';
import 'HomeHeader.dart';
import '../Detail/ListEditorSheet.dart';
import '../../Core/State/State.dart';
import '../Detail/Watch/Data/WatchPrefs.dart';

class HomeFeed extends StatelessWidget {
  final MediaService service;

  const HomeFeed({super.key, required this.service});

  @override
  Widget build(BuildContext context) => Watch(() {
    if (find<OfflineMode>().isOffline.value) {
      return OfflineFeed(service: service, header: const HomeHeader());
    }
    if (service.auth == null) return _feed(context, signedIn: false);
    return _feed(context, signedIn: service.isLoggedIn);
  });

  Widget _feed(BuildContext context, {required bool signedIn}) {
    final view = service.homeView;
    final id = '${service.id}/home/${signedIn ? 'api' : 'local'}';

    final account = signedIn ? service.auth?.user.value?.id : null;
    final scope = service.feedScope ?? (account == null ? null : 'account/$account');
    final hides = HomeHides.forService(service);
    final showResume = watchResumeShelfPref.rx.value;
    final mergePrivate = view.isHiddenSection(kHiddenMediaTitle);

    return ScreenWidgetList(
      project: (rows) {
        final keys = hides.pref.rx.value;
        return homeRows(
          rows,
          keys,
          mergePrivate: mergePrivate && rows.any((e) => e.title == kHiddenMediaTitle),
          resume: showResume && keys.isNotEmpty
              ? ResumeStore.visible(service)
                  .where((e) => keys.contains(HomeHides.resumeKey(e)))
                  .map((e) => e.buildMedia())
              : const [],
        );
      },
      cacheScope: scope,
      key: ValueKey(scope == null ? id : '$id/$scope'),
      header: Column(
        children: [
          const HomeHeader(),
          if (!signedIn && service.auth != null) LoginPrompt(service: service),
          Watch(
            () =>
                signedIn &&
                    (service.socialView?.hasStories ?? false) &&
                    (view.storiesPref?.rx.value ?? true)
                ? StoriesRow(
                    key: ValueKey('stories-${service.id}'),
                    service: service,
                  )
                : const SizedBox.shrink(),
          ),
          Watch(
            () => watchResumeShelfPref.rx.value
                ? ResumeShelf(
                    key: ValueKey('resume-${service.id}'),
                    service: service,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
      onPull: () => StoriesRow.reload(service),
      loader: signedIn ? view.screenStreamWithLocal : view.screenStream,
      isHidden: (title) => title == hiddenHomeTitle || view.isHiddenSection(title),
      cacheId: id,
      reloadOn: service.feedScope == null ? service.auth?.user.stream : null,
      onMediaTap: (m, tag) => openDetail(context, service, m, heroTag: tag),
      onMediaLongPress: (m) => showQuickListEditor(context, service, m, fromHome: true),
    );
  }
}
