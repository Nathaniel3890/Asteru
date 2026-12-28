import 'dart:convert';

import '../../../Core/Preferences/Incognito.dart';
import '../../../Core/Services/Model/Media.dart';
import 'Auth.dart';
import 'Data/Sanitize.dart';

const mediaThreadsQuery = r'''
query Tagged($page: Int!, $limit: Int!, $media: Int!) {
  Page(page: $page, perPage: $limit) {
    pageInfo { hasNextPage }
    threads(mediaCategoryId: $media, sort: REPLIED_AT_DESC) {
      id title user { name } replyCount viewCount repliedAt createdAt
      isLocked categories { name }
    }
  }
}
''';

const discussionQuery = r'''
query Discussion($id: Int!, $page: Int!) {
  Thread(id: $id) {
    id title body(asHtml: true) createdAt user { name } isLocked
  }
  Page(page: $page, perPage: 20) {
    pageInfo { hasNextPage }
    threadComments(threadId: $id, sort: ID) {
      id threadId html: comment(asHtml: true) user { name } createdAt isLocked childComments
    }
  }
}
''';

class TaggedThread {
  final int id;
  final String title;
  final String author;
  final int replies;
  final int views;
  final int updated;
  final bool locked;
  final String category;

  TaggedThread(Map row)
    : id = row['id'] as int,
      title = row['title'] as String? ?? 'Discussion',
      author = row['user']?['name'] as String? ?? 'Deleted user',
      replies = row['replyCount'] as int? ?? 0,
      views = row['viewCount'] as int? ?? 0,
      updated = (row['repliedAt'] ?? row['createdAt'] ?? 0) as int,
      locked = row['isLocked'] == true,
      category = (row['categories'] as List?)?.whereType<Map>()
          .map((c) => c['name']).whereType<String>().firstOrNull ?? '';
}

typedef ThreadPage = ({List<TaggedThread> entries, bool more});

ThreadPage parseTaggedThreads(Map data) {
  final page = data['Page'];
  if (page is! Map || page['threads'] is! List) {
    throw const FormatException('Missing threads');
  }
  return (entries: [
    for (final row in (page['threads'] as List).whereType<Map>())
      if (row['id'] is int) TaggedThread(row),
  ], more: page['pageInfo']?['hasNextPage'] == true);
}

Future<ThreadPage> taggedThreads(String mediaId, int page, {
  bool preview = false, bool refresh = false,
}) async => parseTaggedThreads(await anilistAuth.client.query(
  mediaThreadsQuery,
  variables: {'page': page, 'limit': preview ? 4 : 20, 'media': int.parse(mediaId)},
  reuse: !refresh, showErrors: false,
));

class DiscussionPost {
  final int id;
  final int depth;
  final String author;
  final int createdAt;
  final String html;
  final bool locked;

  DiscussionPost(Map row, this.depth)
      : id = row['id'] as int,
        author = row['user']?['name'] as String? ?? 'Deleted user',
        createdAt = row['createdAt'] as int? ?? 0,
        locked = row['isLocked'] == true,
        html = _postHtml(row);
}

String _postHtml(Map row) {
  final formatted = row['body'] ?? row['html'];
  if (formatted is String && formatted.trim().isNotEmpty) return formatted;
  // Nested comments may contain raw Markdown rather than AniList HTML.
  final raw = row['comment'] as String? ?? '';
  return const HtmlEscape().convert(raw)
      .replaceAllMapped(RegExp(r'~!(.*?)!~', dotAll: true),
          (m) => '<span class="markdown_spoiler"><span>${m[1]}</span></span>')
      .replaceAll('\n', '<br>');
}

List<DiscussionPost> flattenComments(Object? comments, int thread) {
  final seen = <int>{};
  final result = <DiscussionPost>[];
  void add(Object? rows, int depth) {
    if (depth > 64) return;
    if (rows is String) {
      try {
        rows = jsonDecode(rows);
      } on FormatException {
        return;
      }
    }
    if (rows is! List) return;
    for (final row in rows.whereType<Map>()) {
      if (row['id'] is! int || (row['threadId'] ?? thread) != thread ||
          !seen.add(row['id'] as int)) continue;
      result.add(DiscussionPost(row, depth));
      add(row['childComments'], depth + 1);
    }
  }
  add(comments, 0);
  return result;
}

// AniList category IDs for Anime, Manga and Light Novels.
int discussionCategory(Media media) => media.isAnime ? 1 :
    (media.format?.toUpperCase().contains('NOVEL') ?? false) ? 3 : 2;

Map<String, dynamic> threadVariables(Media media, String title, String body) => {
  'title': title.trim(), 'body': anilistSafeText(body.trim()),
  'categories': [discussionCategory(media)],
  'mediaCategories': [int.parse(media.id)],
};

Future<int> submitDiscussion({
  required Media media, required String title, required String message,
  int? thread, int? parent,
}) async {
  if (incognitoBlocksEdits || !anilistAuth.isLoggedIn) {
    throw StateError('Posting unavailable');
  }
  if (message.trim().isEmpty || (thread == null && title.trim().isEmpty)) {
    throw ArgumentError('Empty post');
  }
  final result = thread == null
      ? await anilistAuth.client.query(r'''
mutation NewThread($title: String, $body: String, $categories: [Int], $mediaCategories: [Int]) {
  SaveThread(title: $title, body: $body, categories: $categories,
    mediaCategories: $mediaCategories) { id }
}''', variables: threadVariables(media, title, message), showErrors: false)
      : await anilistAuth.client.query(r'''
mutation NewReply($id: Int, $parent: Int, $text: String) {
  SaveThreadComment(threadId: $id, parentCommentId: $parent, comment: $text) { id }
}''', variables: {
        'id': thread, if (parent != null) 'parent': parent,
        'text': anilistSafeText(message.trim()),
      }, showErrors: false);
  return result[thread == null ? 'SaveThread' : 'SaveThreadComment']['id'] as int;
}
