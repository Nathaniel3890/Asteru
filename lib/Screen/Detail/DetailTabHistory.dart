import 'package:flutter/material.dart';

/// Each title route owns its own history, rooted at the actual opening tab.
/// Selecting a visited tab unwinds to it instead of creating a Back loop.
class DetailTabHistory {
  final List<int> _tabs;
  final _offsets = <int, double>{};

  DetailTabHistory(int start) : _tabs = [start];

  int get current => _tabs.last;
  int? get previous => _tabs.length > 1 ? _tabs[_tabs.length - 2] : null;

  double? visit(int index, double? leavingOffset) {
    if (leavingOffset != null) _offsets[current] = leavingOffset;
    final existing = _tabs.indexOf(index);
    if (existing == -1) {
      _tabs.add(index);
    } else {
      _tabs.removeRange(existing + 1, _tabs.length);
    }
    return _offsets[index];
  }
}

class DetailTabBack extends StatelessWidget {
  final int? previous;
  final ValueChanged<int> select;
  final Widget child;

  const DetailTabBack({
    super.key,
    required this.previous,
    required this.select,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: previous == null,
    onPopInvokedWithResult: (didPop, _) {
      final target = previous;
      if (!didPop && target != null && context.mounted &&
          ModalRoute.isCurrentOf(context) == true) {
        select(target);
      }
    },
    child: child,
  );
}
