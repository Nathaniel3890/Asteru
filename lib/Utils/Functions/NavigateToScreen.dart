import '../Animation/TitleMotion.dart';
import '../Animation/ExitFrame.dart';
import '../../Core/Performance/PerformanceMonitor.dart';
import 'package:flutter/widgets.dart';

import '../Animation/WidgetAnimations.dart';
import '../Nav/DpadLayers.dart';
import '../../Core/State/State.dart';

abstract interface class StoriesDestination {}
abstract interface class ProfileDestination {}

Axis _axis(Widget page, bool hero) =>
    hero || page is TitleDestination ? Axis.vertical : Axis.horizontal;

FrameActivity pageActivity(Widget page, {required bool closing, StoryExit? exit}) {
  if (page is TitleDestination) {
    return closing ? FrameActivity.titleBack : FrameActivity.titleOpen;
  }
  if (page is StoriesDestination) {
    if (!closing) return FrameActivity.storyOpen;
    return switch (exit) {
      StoryExit.pull => FrameActivity.storySwipeBack,
      StoryExit.button => FrameActivity.storyButtonBack,
      StoryExit.finished => FrameActivity.storyFinished,
      null => FrameActivity.storyBack,
    };
  }
  if (page is ProfileDestination) {
    return closing ? FrameActivity.profileBack : FrameActivity.profileOpen;
  }
  return FrameActivity.navigation;
}

PageRouteBuilder<T> _route<T>(
  Widget page, {
  bool hero = false,
  bool instant = false,
}) => PageRouteBuilder<T>(
  settings: page is TitleDestination ? titleRouteSettings
      : page is StoriesDestination ? storiesRouteSettings : null,
  opaque: true,
  transitionDuration: instant || animationsOff
      ? Duration.zero
      : animDuration(hero ? 210 : 175),
  reverseTransitionDuration: instant || animationsOff
      ? Duration.zero
      : animDuration(145),
  pageBuilder: (_, animation, _) {
    if (page is NativeViewPage) return page;
    final child = DpadEnter(child: page);
    if (page is TitleDestination || page is StoriesDestination) {
      final surface = PageUnderlay(child: child);
      return instant || animationsOff ? surface : ExitFrame(animation: animation, child: surface);
    }
    if (page is ProfileDestination) return PageUnderlay(child: child);
    return child;
  },
  transitionsBuilder: (context, animation, _, child) {
    if (instant || animationsOff || MediaQuery.disableAnimationsOf(context)) return child;
    if (!animation.isCompleted && !animation.isDismissed) {
      PerformanceMonitor.instance.mark(pageActivity(
        page,
        closing: animation.status == AnimationStatus.reverse,
        exit: page is StoriesDestination ? PageUnderlay.storyExit(animation) : null,
      ));
    }
    return PageUnderlay.transition(animation, child, axis: _axis(page, hero));
  },
);

Future<T?> navigateToPage<T>(
  BuildContext context,
  Widget page, {
  bool header = true,
  bool hero = false,
  bool instant = false,
}) {
  final route = _route<T>(page, hero: hero,
      instant: instant || MediaQuery.disableAnimationsOf(context));
  final result = Navigator.of(context).push(route);
  final social = page is StoriesDestination || page is ProfileDestination;
  if (context.mounted && (page is TitleDestination || social)) {
    PageUnderlay.follow(context, route, axis: _axis(page, hero));
  }
  // Navigator.push completes at the start of a pop. Don't reorder the row
  // behind a flying avatar or restart story playback during a profile exit.
  if (social) return route.completed;
  return result;
}

Future<T?> replacePage<T extends Object?, R extends Object?>(
  BuildContext context,
  Widget page,
) => Navigator.of(context).pushReplacement<T, R>(_route<T>(page, instant: MediaQuery.disableAnimationsOf(context)));

void popPage<T extends Object?>(BuildContext context, [T? result]) {
  final nav = Navigator.of(context);
  if (nav.canPop()) nav.pop<T>(result);
}

bool _backBusy = false;

bool guardedBack() {
  if (_backBusy) return true;
  final nav = appNavigator;
  if (nav == null || !nav.canPop()) return false;
  _backBusy = true;
  nav.maybePop().whenComplete(() => _backBusy = false);
  return true;
}
