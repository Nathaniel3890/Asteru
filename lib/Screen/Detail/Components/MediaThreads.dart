import 'package:flutter/material.dart';

import '../../../Api/Services/Anilist/Auth.dart';
import '../../../Api/Services/Anilist/Threads.dart';
import '../../../Core/Offline/OfflineMode.dart';
import '../../../Core/Preferences/Incognito.dart';
import '../../../Core/Services/MediaService.dart';
import '../../../Core/Services/Model/Media.dart';
import '../../../Core/State/State.dart';
import '../../../Utils/Extensions/Responsive.dart';
import '../../../Utils/Function.dart';
import '../../../Utils/Functions/NavigateToScreen.dart';
import '../../../Utils/Functions/TimeAgo.dart';
import '../../../Widgets/Components/AniHtml.dart';
import '../../../Widgets/Components/PagedShelf.dart';

class MediaThreads extends StatefulWidget {
  final Media media;
  final MediaService service;
  final Live<bool> loading;
  const MediaThreads({super.key, required this.media, required this.service,
    required this.loading});

  @override
  State<MediaThreads> createState() => _MediaThreadsState();
}

class _MediaThreadsState extends State<MediaThreads> {
  Disposer? _gate;
  Future<ThreadPage>? _preview;

  @override
  void initState() {
    super.initState();
    _gate = widget.loading.listen((busy) {
      if (!busy && mounted) _refresh();
    });
  }

  void _refresh() {
    if (!mounted || find<OfflineMode>().isOffline.value) return;
    final next = taggedThreads(widget.media.id, 1, preview: true, refresh: true);
    setState(() {
      _preview = next;
    });
  }

  @override
  void dispose() {
    _gate?.dispose();
    super.dispose();
  }

  Future<void> _all() async {
    await navigateToPage(context, _ThreadList(widget.media, _refresh));
  }

  @override
  Widget build(BuildContext context) => Watch(() {
    if (find<OfflineMode>().isOffline.value || widget.loading.value) {
      return const SizedBox.shrink();
    }
    final media = widget.media;
    final loggedIn = widget.service.isLoggedIn;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: Dimens.pagePad),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: InkWell(onTap: _all, child: Text('Threads',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)))),
          if (loggedIn) IconButton(tooltip: 'Start a thread',
            onPressed: () => _start(context, media, _refresh),
            icon: const Icon(Icons.add_comment_outlined)),
          IconButton(tooltip: 'All threads', onPressed: _all,
            icon: const Icon(Icons.arrow_forward_rounded)),
        ]),
        FutureBuilder<ThreadPage>(
          future: _preview ??= taggedThreads(media.id, 1, preview: true),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return TextButton.icon(onPressed: _refresh, icon: const Icon(Icons.refresh),
                label: const Text('Couldn’t load threads • Retry'));
            }
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final items = snapshot.requireData.entries;
            if (items.isEmpty) return const Text('No discussions for this title yet.');
            return SingleChildScrollView(scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final item in items) SizedBox(
                  width: (MediaQuery.sizeOf(context).width - 66).clamp(214.0, 375.0).toDouble(),
                  child: _ThreadTile(item, media, _refresh)),
              ]));
          },
        ),
      ]),
    );
  });
}

class _ThreadTile extends StatelessWidget {
  final TaggedThread thread;
  final Media media;
  final VoidCallback changed;
  const _ThreadTile(this.thread, this.media, this.changed);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Card(clipBehavior: Clip.antiAlias, child: InkWell(
      onTap: () => navigateToPage(context, _Discussion(media, thread.id, changed)),
      child: Padding(padding: const EdgeInsets.all(15), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text([if (thread.category.isNotEmpty) thread.category, thread.author].join(' • '),
            style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary),
            maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 5),
          Text(thread.title, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Row(children: [
            Icon(thread.locked ? Icons.lock_outline : Icons.chat_bubble_outline, size: 14),
            Text(' ${thread.replies}    ', style: small),
            const Icon(Icons.visibility_outlined, size: 15),
            Expanded(child: Text(' ${thread.views}', style: small)),
            Flexible(child: Text(timeAgo(thread.updated), style: small, maxLines: 1,
              overflow: TextOverflow.ellipsis)),
          ]),
        ],
      )),
    ));
  }
}

Future<void> _start(BuildContext context, Media media, VoidCallback changed) async {
  final id = await _compose(context, media);
  if (id == null) return;
  changed();
  if (context.mounted) await navigateToPage(context, _Discussion(media, id, changed));
}

class _ThreadList extends StatefulWidget {
  final Media media;
  final VoidCallback changed;
  const _ThreadList(this.media, this.changed);
  @override
  State<_ThreadList> createState() => _ThreadListState();
}

class _ThreadListState extends State<_ThreadList> {
  int _version = 0;
  void _changed() {
    widget.changed();
    if (mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Threads'), actions: [
      if (anilistAuth.isLoggedIn)
        IconButton(tooltip: 'Start a thread', icon: const Icon(Icons.add_comment_outlined),
          onPressed: () => _start(context, widget.media, _changed)),
    ]),
    body: SafeArea(child: PagedShelf<TaggedThread>(
      key: ValueKey(_version),
      header: Padding(padding: const EdgeInsets.all(12), child: Text(widget.media.mainName,
        style: Theme.of(context).textTheme.headlineSmall)),
      id: (t) => t.id.toString(),
      load: (page, refresh) => taggedThreads(widget.media.id, page, refresh: refresh),
      card: (t) => _ThreadTile(t, widget.media, _changed),
      empty: const Text('No discussions for this title yet.'),
    )),
  );
}

class _Discussion extends StatefulWidget {
  final Media media;
  final int id;
  final VoidCallback changed;
  const _Discussion(this.media, this.id, this.changed);

  @override
  State<_Discussion> createState() => _DiscussionState();
}

class _DiscussionState extends State<_Discussion> {
  bool _locked = true;
  int _version = 0;
  int _request = 0;
  String _title = '';

  Future<ShelfPage<DiscussionPost>> _load(int page, bool refresh) async {
    final run = ++_request;
    final data = await anilistAuth.client.query(discussionQuery,
      variables: {'id': widget.id, 'page': page}, showErrors: false, reuse: !refresh);
    final thread = data['Thread'] as Map;
    final comments = data['Page'] as Map;
    if (mounted && run == _request) {
      _locked = thread['isLocked'] == true;
      _title = thread['title'] as String? ?? '';
    }
    return (entries: [
      if (page == 1) DiscussionPost(thread, -1),
      ...flattenComments(comments['threadComments'], widget.id),
    ], more: comments['pageInfo']?['hasNextPage'] == true);
  }

  Future<void> _reply(DiscussionPost post) async {
    final result = await _compose(context, widget.media, thread: widget.id,
      parent: post.depth == -1 ? null : post.id, author: post.author);
    if (result == null || !mounted) return;
    widget.changed();
    setState(() => _version++);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Reply posted')));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Discussion'), actions: [
      IconButton(tooltip: 'Open on AniList', icon: const Icon(Icons.open_in_new),
        onPressed: () => openLinkInBrowser('https://anilist.co/forum/thread/${widget.id}')),
    ]),
    body: SafeArea(child: PagedShelf<DiscussionPost>(
      key: ValueKey(_version), load: _load,
      id: (p) => p.depth < 0 ? 'thread' : 'comment-${p.id}',
      card: (p) => Padding(padding: EdgeInsets.only(left: 12.0 * p.depth.clamp(0, 4)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (p.depth < 0) Text(_title, style: Theme.of(context).textTheme.headlineSmall),
          if (p.depth >= 0) const Divider(height: 28),
          const SizedBox(height: 7),
          Text('${p.author}  ·  ${timeAgo(p.createdAt)}',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary)),
          const SizedBox(height: 9),
          AniHtml(html: p.html),
          if (!_locked && !p.locked && anilistAuth.isLoggedIn)
            Align(alignment: Alignment.centerRight, child: TextButton.icon(
              onPressed: () => _reply(p), icon: const Icon(Icons.reply),
              label: const Text('Reply'))),
        ])),
    )),
  );
}

Future<int?> _compose(BuildContext context, Media media,
    {int? thread, int? parent, String? author}) async {
  if (incognitoBlocksEdits || !anilistAuth.isLoggedIn || find<OfflineMode>().isOffline.value) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Posting is unavailable in this mode.')));
    return null;
  }
  final user = anilistAuth.user.value?.id;
  var title = '';
  var body = '';
  var sending = false;
  var failed = false;
  return showModalBottomSheet<int>(
    context: context, useSafeArea: true, isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface.withAlpha(255),
    builder: (context) => StatefulBuilder(builder: (context, update) {
      Future<void> send() async {
        if (sending || anilistAuth.user.value?.id != user ||
            find<OfflineMode>().isOffline.value) {
          return;
        }
        update(() => sending = true);
        try {
          final id = await submitDiscussion(media: media, thread: thread,
            parent: parent, title: title, message: body);
          if (context.mounted) Navigator.pop(context, id);
        } catch (_) {
          if (context.mounted) update(() { failed = true; sending = false; });
        }
      }
      return SafeArea(child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(22, 20, 22, MediaQuery.viewInsetsOf(context).bottom + 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(thread == null ? 'New thread' : 'Reply to $author',
            style: Theme.of(context).textTheme.titleLarge),
          Text('Public on AniList • ${media.mainName}'),
          if (thread == null) TextField(enabled: !sending,
            decoration: const InputDecoration(labelText: 'Title'),
            onChanged: (value) => update(() => title = value)),
          const SizedBox(height: 12),
          TextField(minLines: 4, maxLines: 9, enabled: !sending,
            decoration: const InputDecoration(labelText: 'Message'),
            onChanged: (value) => update(() => body = value)),
          if (failed) const Text('Couldn’t confirm posting. Check AniList before retrying.'),
          const SizedBox(height: 14),
          FilledButton(onPressed: sending || body.trim().isEmpty ||
              (thread == null && title.trim().isEmpty) ? null : send,
            child: Text(sending ? 'Posting…' : thread == null ? 'Post thread' : 'Post reply')),
        ]),
      ));
    }),
  );
}
