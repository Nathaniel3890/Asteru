// Opt-in previews of the launch panel using the bundled font and sample names.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dartotsu/Core/ThemeManager/ThemeManager.dart';
import 'package:dartotsu/Screen/Extension/ExtensionUpdateAlert.dart';
import 'package:dartotsu/Utils/Nav/DpadNav.dart' show Dpad, DpadThemeData;
import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart'
    show ItemType, Source;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('render extension update panels', (tester) async {
    await tester.runAsync(() async {
      final text = FontLoader('Manrope');
      for (final suffix in ['', '_medium', '_semi_bold', '_bold']) {
        text.addFont(rootBundle.load('assets/fonts/manrope$suffix.ttf'));
      }
      await text.load();
      final icons = FontLoader('MaterialIcons');
      final sdk = Platform.environment['FLUTTER_ROOT']!;
      final font = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      icons.addFont(font.readAsBytes().then((b) => ByteData.sublistView(b)));
      await icons.load();
    });
    final sample = {
      ItemType.anime: [Source(name: 'AniPM'), Source(name: 'Gotaku'), Source(name: 'HiAnime')],
      ItemType.manga: [Source(name: 'MangaDex'), Source(name: 'MANGA Plus')],
      ItemType.novel: [Source(name: 'Royal Road')],
    };
    for (final (palette, brightness, single) in [
      (AppTheme.red, Brightness.dark, false),
      (AppTheme.monochrome, Brightness.dark, true),
      (AppTheme.oneDark, Brightness.light, false),
      (AppTheme.oneDark, Brightness.dark, false),
    ]) {
      final theme = buildAppTheme(palette.themeFor(brightness),
          isOled: palette != AppTheme.oneDark);
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        builder: Dpad.wrap(onBack: () => false, theme: const DpadThemeData()),
        home: Center(child: RepaintBoundary(
          key: key,
          child: SizedBox(
            width: 411,
            child: Material(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 18),
                  width: 40, height: 4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Flexible(child: ExtensionUpdatePanel(groups: single
                    ? {ItemType.anime: [Source(name: 'AniPM')]} : sample)),
              ]),
            ),
          ),
        )),
      ));
      await tester.pumpAndSettle();
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final file = File('build/extension-previews/${palette.name}-${brightness.name}.png');
        await file.create(recursive: true);
        await file.writeAsBytes(png!.buffer.asUint8List());
      });
    }
  });
}
