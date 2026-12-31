import '../../Core/Offline/OfflineMode.dart';
import '../../Core/ThemeManager/LanguageSwitcher.dart';
import '../Downloads/DownloadsScreen.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../Core/Services/MediaServiceController.dart';
import '../../Core/Preferences/PrefManager.dart';
import '../../Core/ThemeManager/ThemeController.dart';
import '../../Utils/Extensions/ContextExtensions.dart';
import '../Feed/FeedNavigation.dart';
import '../../Utils/Functions/NavigateToScreen.dart';
import '../MediaList/MediaListScreen.dart';
import '../Social/SocialNavigation.dart';
import 'Components/AccountSheet.dart';
import 'Components/BellButton.dart';
import '../../Core/SourceAlerts/SourceSubscriptions.dart';
import 'Components/AvatarSwitcher.dart';
import 'Components/HeaderAvatar.dart';
import 'Components/HeaderBanner.dart';
import 'Components/HeaderStatPill.dart';
import 'Components/IncognitoBadge.dart';
import '../../Core/State/State.dart';
import '../../Utils/Nav/DpadLayers.dart';

class HomeHeader extends StatelessWidget {
  final VoidCallback? customize;
  final bool overlay;
  const HomeHeader({super.key, this.customize, this.overlay = false});

  MediaServiceController get _controller => find();

  void _step(int by) {
    final current = _controller.currentService.peek;
    final cycle = [
      for (final s in _controller.shown)
        if (s.id == current.id || s.auth == null || s.auth!.isLoggedIn) s,
    ];
    if (cycle.length < 2) return;
    final at = cycle.indexWhere((s) => s.id == current.id);
    _controller.switchService(cycle[(at + by) % cycle.length].id);
  }

  @override
  Widget build(BuildContext context) {
    return Watch(() {
      final service = _controller.currentService.value;
      final user = service.auth?.user.value;
      if (customize != null) return _bar(context, service, user);
      final glass = find<ThemeController>().useGlassMode.value;
      final banner = glass ? null : user?.banner;
      return Stack(
        children: [
          if (banner != null && banner.isNotEmpty)
            Positioned.fill(child: HeaderBanner(url: banner)),
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: banner == null
                  ? 0
                  : 136 + MediaQuery.paddingOf(context).top,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                22 + MediaQuery.paddingOf(context).top,
                16,
                6,
              ),
              child: _content(context, service, user),
            ),
          ),
        ],
      );
    });
  }

  Widget _bar(BuildContext context, MediaService service, ServiceUser? user) {
    final scheme = Theme.of(context).colorScheme;
    final ink = overlay ? Colors.white : scheme.onSurface;
    final alerts = tryFind<SourceSubscriptions>();
    final count = (user?.unreadNotifications ?? 0) + (alerts?.unread ?? 0);
    void list(bool anime) => navigateToPage(context,
        MediaListScreen(service: service, anime: anime));
    return Padding(
      padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 8, 8, 10),
      child: IconTheme(data: IconThemeData(color: ink),
        child: DpadRow(child: Row(children: [
          AvatarSwitcher(
            id: service.id, size: 44, onSwitch: _step,
            child: HeaderAvatar(url: user?.avatar, size: 44,
              onTap: () => showAccountSheet(context, _controller),
              onLongPress: user == null || service.socialView == null ? null
                  : () => openProfile(context, service, id: '${user.id}')),
          ),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            GestureDetector(onTap: () => showAccountSheet(context, _controller),
              child: Row(children: [
                Flexible(child: Text(user?.name ?? service.name, maxLines: 1,
                  overflow: TextOverflow.ellipsis, style: TextStyle(color: ink,
                    fontSize: 17, fontWeight: FontWeight.w800))),
                Icon(PrefName.incognito.rx.value ? Icons.visibility_off_outlined
                    : Icons.expand_more_rounded, color: ink, size: 18),
              ])),
            if (user != null) FittedBox(fit: BoxFit.scaleDown,
              child: DefaultTextStyle(style: TextStyle(color: ink.withValues(alpha: .88),
                fontWeight: FontWeight.w600, fontSize: 12),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final anime in [if (service.hasVideo) true, if (service.hasReading) false])
                    GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => list(anime),
                      onLongPress: service.socialView == null ? null :
                        () => openProfile(context, service, id: '${user.id}', tab: 2),
                      child: Padding(padding: const EdgeInsetsDirectional.only(top: 3, end: 7),
                        child: Text(anime ? '${user.episodesWatched} ep' : '${user.chaptersRead} ch'))),
                ]))),
          ])),
          if (service.searchView != null)
            IconButton(tooltip: 'Search', icon: const Icon(Icons.search_rounded),
              color: ink, onPressed: () => openSearch(context, service)),
          if ((user != null && service.notificationView != null) ||
              (alerts?.subs.isNotEmpty ?? false))
            BellButton(unread: count, onOpen: () => openNotifications(context, service)),
          IconButton(tooltip: 'Customize Home', icon: const Icon(Icons.tune_rounded),
            color: ink, onPressed: customize),
        ])),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    MediaService service,
    ServiceUser? user,
  ) {
    final greeting = user?.name ?? 'Welcome';
    return Builder(
      builder: (context) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DpadRow(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          greeting,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Watch(
                          () => find<OfflineMode>().isOffline.value
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: ActionChip(
                                    avatar: const Icon(
                                      Icons.cloud_off_rounded,
                                      size: 18,
                                    ),
                                    label: Text(getString.offlineModeChip),
                                    onPressed: () => navigateToPage(
                                      context,
                                      const DownloadsScreen(),
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        Watch(
                          () => PrefName.incognito.rx.value
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: IncognitoBadge(
                                    onTap: () =>
                                        showAccountSheet(context, _controller),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                  if (service.searchView != null)
                    IconButton(
                      icon: const Icon(Icons.search_rounded),
                      onPressed: () => openSearch(context, service),
                    ),
                  const SizedBox(width: 6),
                  AvatarSwitcher(
                    id: service.id,
                    onSwitch: _step,
                    child: HeaderAvatar(
                      url: user?.avatar,
                      badge: user?.unreadNotifications ?? 0,
                      onTap: () => showAccountSheet(context, _controller),
                      onLongPress: user == null || service.socialView == null
                          ? null
                          : () {
                              unawaited(HapticFeedback.mediumImpact());
                              openProfile(context, service, id: '${user.id}');
                            },
                    ),
                  ),
                ],
              ),
            ),
            if (user != null &&
                ((service.hasVideo ? user.episodesWatched : 0) +
                        (service.hasReading ? user.chaptersRead : 0)) >
                    0)
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 10, end: 8),
                child: Row(
                  children: [
                    if (service.hasVideo)
                      HeaderStatPill(
                        icon: Icons.smart_display_rounded,
                        label: '${user.episodesWatched} ep',
                        onTap: () => navigateToPage(
                          context,
                          MediaListScreen(service: service, anime: true),
                        ),
                        onLongPress: service.socialView == null
                            ? null
                            : () => openProfile(
                                context,
                                service,
                                id: '${user.id}',
                                tab: 2,
                              ),
                      ),
                    if (service.hasVideo && service.hasReading)
                      const SizedBox(width: 6),
                    if (service.hasReading)
                      HeaderStatPill(
                        icon: Icons.menu_book_rounded,
                        label: '${user.chaptersRead} ch',
                        onTap: () => navigateToPage(
                          context,
                          MediaListScreen(service: service, anime: false),
                        ),
                        onLongPress: service.socialView == null
                            ? null
                            : () => openProfile(
                                context,
                                service,
                                id: '${user.id}',
                                tab: 2,
                              ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
