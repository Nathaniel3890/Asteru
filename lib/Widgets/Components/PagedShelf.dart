import 'package:flutter/material.dart';

import 'FeedMotion.dart';
import 'TabSwipe.dart' show FeedViewport;

typedef ShelfPage<T> = ({List<T> entries, bool more});

/// A keyed, lazy list. A new filter creates a new State, so old requests
/// cannot replace results from a newer query. Keep rows on a failed refresh.
class PagedShelf<T> extends StatefulWidget {
  final Future<ShelfPage<T>> Function(int page, bool refresh) load;
  final String Function(T) id;
  final Widget Function(T) card;
  final Widget? header;
  final Widget? empty;
  final bool Function(T)? visible;
  final double bottom;
  final bool columns;
  final bool skipEmptyPages;

  const PagedShelf({
    super.key, required this.load, required this.id, required this.card,
    this.header, this.empty, this.visible, this.bottom = 32, this.columns = false,
    this.skipEmptyPages = false,
  });

  @override
  State<PagedShelf<T>> createState() => _PagedShelfState<T>();
}

class _PagedShelfState<T> extends State<PagedShelf<T>> {
  final _items = <String, T>{};
  int _next = 1;
  int _generation = 0;
  bool _loading = false;
  bool _more = true;
  bool _failed = false;
  bool _failedRefresh = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading && !refresh) return;
    final run = ++_generation;
    var page = refresh ? 1 : _next;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      // A local list filter can hide an entire page. Advance until there is
      // something to show, stopping if the tab or filter changed mid-request.
      late ShelfPage<T> result;
      while (true) {
        result = await widget.load(page, refresh);
        if (!mounted || run != _generation) return;
        if (!widget.skipEmptyPages || !result.more ||
            result.entries.any((e) => widget.visible?.call(e) ?? true)) {
          break;
        }
        page++;
      }
      setState(() {
        if (refresh) _items.clear();
        for (final entry in result.entries) {
          _items[widget.id(entry)] = entry;
        }
        _more = result.more;
        _next = page + 1;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || run != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
        _failedRefresh = refresh;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items.values.where((e) => widget.visible?.call(e) ?? true).toList();
    return LayoutBuilder(builder: (context, box) {
      final columns = widget.columns ? (box.maxWidth / 415).floor().clamp(1, 3).toInt() : 1;
      final rows = (items.length / columns).ceil();
      final padding = EdgeInsets.fromLTRB(14, 4, 14, widget.bottom);
      Widget row(BuildContext context, int i) {
        if (i == 0) return widget.header ?? const SizedBox.shrink();
        if (i > rows) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 22),
            child: Center(child: _footer(items.isEmpty)),
          );
        }
        final start = (i - 1) * columns;
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var j = 0; j < columns; j++)
            Expanded(child: start + j >= items.length
                ? const SizedBox.shrink()
                : KeyedSubtree(key: ValueKey(widget.id(items[start + j])),
                    child: widget.card(items[start + j]))),
        ]);
      }
      final feed = FeedViewport.of(context) != null;
      return RefreshIndicator(
        onRefresh: () => _load(refresh: true),
        child: feed
            ? CustomScrollView(
                primary: false,
                physics: FeedGlidePhysics.of(context),
                // Prepare the next couple of season covers ahead of the edge.
                cacheExtent: (box.maxHeight * .65).clamp(280.0, 540.0),
                semanticChildCount: rows + 2,
                slivers: [
                  SliverPadding(
                    padding: padding,
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(row, childCount: rows + 2),
                    ),
                  ),
                ],
              )
            : ListView.builder(
                primary: false,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: padding,
                itemCount: rows + 2,
                itemBuilder: row,
              ),
      );
    });
  }

  Widget _footer(bool empty) {
    if (_loading) return const CircularProgressIndicator();
    if (_failed) {
      return TextButton.icon(onPressed: () => _load(refresh: _failedRefresh),
        icon: const Icon(Icons.refresh), label: const Text('Couldn’t load • Retry'));
    }
    if (_more) {
      return OutlinedButton.icon(onPressed: () => _load(),
        icon: const Icon(Icons.expand_more), label: const Text('Show more'));
    }
    if (empty) return widget.empty ?? const Text('No results');
    return const SizedBox.shrink();
  }
}
