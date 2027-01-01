import '../Animation/TitleMotion.dart';
import '../../Core/Performance/PerformanceMonitor.dart';
import '../Animation/AppMotion.dart';
import 'package:flutter/widgets.dart';

import '../Animation/WidgetAnimations.dart';
import '../Nav/DpadLayers.dart';
import '../../Core/State/State.dart';

abstract interface class StoriesDestination {}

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
  pageBuilder: (_, _, _) =>
      page is NativeViewPage ? page : DpadEnter(child: page),
  transitionsBuilder: (context, animation, _, child) {
    if (instant || animationsOff || MediaQuery.disableAnimationsOf(context)) return child;
    if (page is TitleDestination) {
      if (!animation.isCompleted && !animation.isDismissed) {
        PerformanceMonitor.instance.mark(animation.status == AnimationStatus.reverse
            ? FrameActivity.titleBack : FrameActivity.titleOpen);
      }
      // Move a native-size surface a short distance. Only the shared poster
      // scales. The banner, typography and shelves retain their raster size.
      return TitleUnderlay.transition(animation, child);
    }
    if (!animation.isCompleted && !animation.isDismissed) {
      PerformanceMonitor.instance.mark(FrameActivity.navigation);
    }
    if (hero) {
      // Keep the shared poster flight, without fading two full screens.
      return ScaleTransition(
        scale: animation.drive(Tween<double>(begin: .975, end: 1)
            .chain(CurveTween(curve: AppMotion.settle))),
        child: RepaintBoundary(child: child),
      );
    }
    // Keep the entering surface opaque. The old page only shows at the edge.
    return SlideTransition(
      position: animation.drive(Tween<Offset>(
        begin: const Offset(0.045, 0),
        end: Offset.zero,
      ).chain(CurveTween(curve: AppMotion.settle))),
      child: RepaintBoundary(child: child),
    );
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
  if (page is TitleDestination && context.mounted) TitleUnderlay.follow(context, route);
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
