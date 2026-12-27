import '../../../../l10n/app_localizations.dart';
import '../../../../Core/Services/ServiceNotification.dart';
import '../../../../Core/ThemeManager/LanguageSwitcher.dart';

ServiceNotification? parseAnilistNotification(Map<String, dynamic> json,
    {AppLocalizations? language}) {
  final strings = language ?? getString;
  final type = json['__typename'] as String?;
  final id = (json['id'] as num?)?.toInt() ?? 0;
  final createdAt = DateTime.fromMillisecondsSinceEpoch(
    ((json['createdAt'] as num?)?.toInt() ?? 0) * 1000,
  );

  String title(Map<String, dynamic>? media) =>
      (media?['title'] as Map?)?['userPreferred'] as String? ??
      strings.notificationATitle;
  String? artwork(Object? source) {
    if (source is Map) {
      for (final size in ['large', 'medium']) {
        final url = source[size];
        if (url is String && url.trim().isNotEmpty) return url.trim();
      }
    }
    return null;
  }

  bool? isAnime(Map<String, dynamic>? media) {
    final kind = media?['type'] as String?;
    return kind == null ? null : kind == 'ANIME';
  }

  final media = json['media'] as Map<String, dynamic>?;
  final user = json['user'] as Map<String, dynamic>?;

  switch (type) {
    case 'AiringNotification':
      final episode = (json['episode'] as num?)?.toInt();
      return ServiceNotification(
        id: '$id',
        text: strings.notificationAired('$episode', title(media)),
        imageUrl: artwork(media?['coverImage']),
        bannerUrl: media?['bannerImage'] as String?,
        createdAt: createdAt,
        mediaId: (media?['id'] as num?)?.toInt().toString(),
        episode: episode,
        kind: NotificationKind.airing,
        title: title(media),
        detail: strings.notificationAiredDetail('$episode'),
        mediaIsAnime: true,
      );
    case 'RelatedMediaAdditionNotification':
      return ServiceNotification(
        id: '$id',
        text: strings.notificationAdded(title(media)),
        imageUrl: artwork(media?['coverImage']),
        bannerUrl: media?['bannerImage'] as String?,
        createdAt: createdAt,
        mediaId: (media?['id'] as num?)?.toInt().toString(),
        kind: NotificationKind.media,
        title: title(media),
        detail: strings.notificationAddedDetail,
        mediaIsAnime: isAnime(media),
      );
    case 'FollowingNotification':
    case 'ActivityMessageNotification':
    case 'ActivityMentionNotification':
    case 'ActivityReplySubscribedNotification':
    case 'ActivityReplyNotification':
    case 'ActivityLikeNotification':
    case 'ActivityReplyLikeNotification':
      final name = user?['name'] as String? ?? strings.notificationSomeone;
      final context = (json['context'] as String? ?? '').trim();
      return ServiceNotification(
        id: '$id',
        text: '$name $context'.trim(),
        imageUrl: artwork(user?['avatar']),
        createdAt: createdAt,
        userId:
            (json['userId'] as num?)?.toInt().toString() ??
            (user?['id'] as num?)?.toInt().toString(),
        activityId: (json['activityId'] as num?)?.toInt().toString(),
        title: name,
        detail: context.isEmpty ? null : context,
        replyLike: type == 'ActivityReplyLikeNotification',
        kind: switch (type) {
          'FollowingNotification' => NotificationKind.follow,
          'ActivityMessageNotification' => NotificationKind.message,
          'ActivityMentionNotification' => NotificationKind.mention,
          'ActivityLikeNotification' ||
          'ActivityReplyLikeNotification' => NotificationKind.like,
          _ => NotificationKind.reply,
        },
      );
    default:
      return null;
  }
}
