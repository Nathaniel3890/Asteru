import '../../Core/Performance/PerformanceMonitor.dart';
import '../Animation/AppMotion.dart';
import 'package:flutter/widgets.dart';

import '../Animation/WidgetAnimations.dart';
import '../Nav/DpadLayers.dart';
import '../../Core/State/State.dart';

PageRouteBuilder<T> _route<T>(
  Widget page, {
  bool hero = false,
  bool instant = false,
}) => PageRouteBuilder<T>(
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
}) => Navigator.of(context).push(_route<T>(page, hero: hero, instant: instant || MediaQuery.disableAnimationsOf(context)));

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
