import '../Utils/Animation/TitleMotion.dart';
import 'dart:async';
import '../Utils/Functions/DisplayMode.dart';
import '../Core/Offline/OfflineMode.dart';
import '../Core/Performance/PerformanceMonitor.dart' show FeedPanel;
import '../Core/Services/SectionCache.dart';
import 'Feed/IdleFeedWarmup.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../Core/Services/MediaServiceController.dart';
import '../Core/ThemeManager/CardStyleController.dart';
import '../Utils/Extensions/ContextExtensions.dart';
import '../Widgets/Components/BaseScreen.dart';
import 'Feed/FeedTabs.dart';
import 'Feed/RootBackGuard.dart';
import 'Navbar.dart';
import '../Api/Discord/DiscordPresence.dart';
import '../Core/State/State.dart';
import '../Utils/Nav/DpadLayers.dart';
import '../Utils/Nav/DpadNav.dart';
import '../Widgets/Components/ScreenState.dart';
import 'MainState.dart';
import '../Widgets/Components/TabSwipe.dart';
import '../Utils/Animation/WidgetAnimations.dart' show kAnimationSpeed;

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  MainScreenState createState() => MainScreenState();
}

class MainScreenState extends BaseScreen<MainScreen>
    with ScreenStateHost<MainScreen, MainState> {
  @override
  Widget build(BuildContext context) => PageUnderlay(child: super.build(context));

  @override
  bool get safeArea => false;

  @override
  MainState buildState() => MainState(onPresenceChanged: refreshPresence);

  MediaServiceController get _services => state.services;

  @override
  DiscordPresence? get presence => state.presence;

  final _dragPage = ValueNotifier<double?>(null);

  @override
  void dispose() {
    _dragPage.dispose();
    super.dispose();
  }

  Widget _navbar(GlobalKey<DpadRegionState> key) => Watch(() {
    final service = _services.currentService.value;
    final tabs = feedTabsFor(service);
    final index = state.tab.value.clamp(0, tabs.length - 1);
    return FloatingBottomNavBar(
      swipeable: true,
      dragPage: _dragPage,
      laneKey: key,
      selectedIndex: index,
      items: [
        for (final (i, t) in tabs.indexed)
          NavItem(index: i, icon: t.icon, label: t.label.toUpperCase()),
      ],
      onTabSelected: state.select,
    );
  });

  // Match the keys used by HomeFeed and BrowseFeed, including account scope.
  // Seasonal has no persisted shelf snapshot and uses its own catalog cache.
  List<String?> _snapshotKeys(MediaService service, List<FeedTab> tabs) {
    if (find<OfflineMode>().isOffline.value) return List.filled(tabs.length, null);
    final signedIn = service.isLoggedIn;
    final account = signedIn ? service.auth?.user.value?.id : null;
    final scope = service.feedScope;
    final homeScope = scope ?? (account == null ? null : 'account/$account');
    return tabs.map((tab) {
      if (tab.tabId == 'seasonal') return null;
      final id = tab.isHome ? 'home/${signedIn ? 'api' : 'local'}' : tab.tabId;
      final owner = tab.isHome ? homeScope : scope;
      final base = '${service.id}/$id';
      return owner == null ? base : '$base/$owner';
    }).toList();
  }

  final _pages = <String, Widget>{};

  Widget _page(MediaService service, int i, FeedTab t) {
    final key = '${service.id}-$i-${t.type?.name}';
    return _pages.putIfAbsent(
      key,
      () => KeyedSubtree(
        key: ValueKey(key),
        child: Watch(() {
          find<CardStyleController>().epoch.value;
          return t.build(service);
        }),
      ),
    );
  }

  @override
  Widget buildContent(BuildContext context) {
    final body = Watch(() {
      final service = _services.currentService.value;
      _pages.removeWhere((k, _) => !k.startsWith('${service.id}-'));
      final tabs = feedTabsFor(service);
      final index = state.tab.value.clamp(0, tabs.length - 1);
      return IdleFeedWarmup(
        keys: _snapshotKeys(service, tabs),
        index: index,
        prepare: SectionCache.warm,
        clear: SectionCache.trim,
        onResume: () => unawaited(applyRefreshRate()),
        child: FeedPager(
          key: ValueKey((service.id, tabs.map((t) => t.tabId).join('/'))),
          index: index,
          count: tabs.length,
          panel: FeedPanel.forTab(tabs[index].tabId),
          motionScale: kAnimationSpeed,
          onDragPage: (page) => _dragPage.value = page,
          onChanged: state.select,
          builder: (_, i) => _page(service, i, tabs[i]),
        ),
      );
    });

    final content = Stack(
      children: [
        Row(
          children: [
            if (!context.isPhone)
              SizedBox(width: 100, child: _navbar(shellRailKey)),
            Expanded(child: body),
          ],
        ),
        if (context.isPhone) _navbar(shellLaneKey),
      ],
    );

    if (defaultTargetPlatform != TargetPlatform.android) return content;
    return Watch(() => RootBackGuard(
      serviceId: _services.currentService.value.id,
      selectedIndex: state.tab.value,
      defaultIndex: state.startIndex,
      onSelect: state.select,
      child: content,
    ));
  }
}
