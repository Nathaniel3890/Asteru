import 'package:flutter/material.dart';

import '../../Model/CardStyle.dart';
import 'Responsive.dart';

/// Layout maths for a [CardStyle], derived from the shared [Dimens.cardW] base
/// so every poster card scales together.
extension CardStyleMetrics on CardStyle {
  double get itemWidth => Dimens.cardW * scale;

  double get imageHeight => itemWidth * aspect;

  SliverGridDelegate posterGrid(BuildContext context) =>
      SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: itemWidth + Dimens.cardGap + 6,
        mainAxisExtent: itemHeightFor(context),
        crossAxisSpacing: Dimens.cardGap,
        mainAxisSpacing: Dimens.gap,
      );

  /// Height a horizontal shelf must reserve for one card in this style.
  double itemHeightFor(BuildContext context) {
    // Overlay titles have no text below the artwork.
    if (mode == CardMode.onCard) return imageHeight + 6;
    final text = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle? style, int lines) {
      final painter = TextPainter(
        text: TextSpan(text: 'Ag', style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final height = painter.height * lines;
      painter.dispose();
      return height;
    }

    final title = line(text.bodyLarge, lines);
    final caption = preset == 'people'
        ? line(text.labelMedium, 2) + 2
        : mayShowInfo
        ? line(text.labelMedium, 1) + 2
        : 0.0;
    return mode == CardMode.inCard
        ? imageHeight + 4 + 13 + title + caption + 9 + 6
        : imageHeight + 7 + title + caption + 6;
  }
}
