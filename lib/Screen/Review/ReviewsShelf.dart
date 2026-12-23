import 'package:flutter/material.dart';

import '../../Core/Services/MediaServiceController.dart';
import '../../Core/Services/Model/Media.dart';
import '../../Core/ThemeManager/LanguageSwitcher.dart';
import '../../Utils/Extensions/Responsive.dart';
import '../../Utils/Functions/NavigateToScreen.dart';
import '../../Widgets/Shelf/ShelfFrame.dart';
import 'ReviewCard.dart';
import 'ReviewScreen.dart';
import 'ReviewsScreen.dart';
import '../../Core/State/State.dart';
import '../../Widgets/Components/CachedNetworkImage.dart';
import '../../Widgets/Components/ScreenState.dart';
import '../../Widgets/Components/UserAvatar.dart';
import 'ReviewState.dart';

class ReviewsShelf extends StatelessWidget {
  final Media media;
  final DetailScreenView view;

  const ReviewsShelf({super.key, required this.media, required this.view});

  void _openAll(BuildContext context) => navigateToPage(
    context,
    ReviewsScreen(media: media, view: view, initial: [...?media.review]),
  );

  @override
  Widget build(BuildContext context) {
    final shown = (media.review ?? const <Review>[]).take(3).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return ShelfFrame(
      title: getString.reviewsTitle,
      onTitleTap: () => _openAll(context),
      trailing: IconButton(
        icon: const Icon(Icons.arrow_forward_rounded),
        onPressed: () => _openAll(context),
      ),
      child: LayoutBuilder(builder: (context, box) {
        final inset = Dimens.pagePad;
        final width = (box.maxWidth - 2 * inset - (shown.length > 1 ? 18 : 0))
            .clamp(160.0, 450.0).toDouble();
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Row(children: [
            for (final (i, r) in shown.indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              SizedBox(
                width: width,
                child: _Preview(key: ObjectKey(r), review: r,
                    image: media.banner ?? media.cover, view: view),
              ),
            ],
          ]),
        );
      }),
    );
  }
}

class _Preview extends StatefulWidget {
  final Review review;
  final String? image;
  final DetailScreenView view;
  const _Preview({super.key, required this.review, required this.view, this.image});

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> with ScreenStateHost<_Preview, ReviewState> {
  @override
  ReviewState buildState() => ReviewState(
    initial: widget.review, service: widget.view.service, view: widget.view,
  );

  Future<void> _open() async {
    await navigateToPage<void>(context, ReviewScreen(
      review: widget.review, service: widget.view.service, view: widget.view,
    ));
    if (mounted) state.review.refresh();
  }

  @override
  Widget build(BuildContext context) => Watch(() {
    final r = state.review.value;
    final user = r.user;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final accent = scheme.brightness == Brightness.dark ? scheme.primary : scheme.primaryContainer;
    final summary = (r.summary ?? '').trim();
    final excerpt = summary.isNotEmpty ? summary :
        (r.body ?? '').replaceAll(RegExp(r'<[^>]*>'), ' ').trim();
    final busy = state.busy.value;
    Widget vote(ReviewVote direction) => IconButton(
      tooltip: direction == ReviewVote.up ? 'Helpful' : 'Not helpful',
      visualDensity: VisualDensity.compact,
      color: r.vote == direction ? accent : Colors.white70,
      icon: Icon(direction == ReviewVote.up
          ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 19),
      onPressed: busy ? null : () => state.vote(direction),
    );
    return Material(
      color: const Color(0xff17202a),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .6))),
      child: Stack(children: [
        Positioned.fill(child: cachedNetworkImage(
          imageUrl: user?.banner ?? widget.image, fit: BoxFit.cover, cacheWidth: 720,
        )),
        const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Color(0xAA101624), Color(0xEC090D17)]),
        ))),
        Material(color: Colors.transparent, child: InkWell(
          onTap: _open,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(children: [
              InkWell(
                onTap: user == null || user.id == 0 ? null :
                    () => openReviewer(context, widget.view.service, r),
                child: UserAvatar(url: user?.pfp, name: user?.name ?? '?', size: 44),
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(user?.name ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: text.titleSmall?.copyWith(color: accent, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(excerpt, maxLines: 3, overflow: TextOverflow.ellipsis,
                    style: text.bodyMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                  if (r.createdAt != null) Text(ReviewCard.date(r.createdAt!),
                      style: text.labelSmall?.copyWith(color: Colors.white70)),
                  if (state.canVote) vote(ReviewVote.up),
                  if (state.canVote || (r.ratingAmount ?? 0) > 0)
                    Text('${r.rating ?? 0}/${r.ratingAmount ?? 0}',
                      style: text.labelMedium?.copyWith(color: Colors.white)),
                  if (state.canVote) vote(ReviewVote.down),
                ]),
              ])),
            ]),
          ),
        )),
      ]),
    );
  });
}
