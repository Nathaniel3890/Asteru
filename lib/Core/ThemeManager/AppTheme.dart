import 'package:flutter/material.dart';

import 'Themes/catppuccin.dart';
import 'Themes/dracula.dart';
import 'Themes/everforest.dart';
import 'Themes/github.dart';
import 'Themes/gruvbox.dart';
import 'Themes/kanagawa.dart';
import 'Themes/monokai.dart';
import 'Themes/nord.dart';
import 'Themes/onedark.dart';
import 'Themes/oriax.dart';
import 'Themes/rosepine.dart';
import 'Themes/saikou.dart';
import 'Themes/solarized.dart';
import 'Themes/tokyonight.dart';

/// The single source of truth for the built-in colour palettes. The theme
/// resolver and the theme picker both iterate [AppTheme.values].
enum AppTheme {
  oriax,
  saikou,
  rosePine,
  catppuccin,
  oneDark,
  gruvbox,
  nord,
  dracula,
  tokyoNight,
  github,
  everforest,
  kanagawa,
  monokai,
  solarized,
  monochrome,
  red;

  String get label => switch (this) {
    AppTheme.rosePine => 'Rosé Pine',
    AppTheme.oneDark => 'One Dark',
    AppTheme.tokyoNight => 'Tokyo Night',
    AppTheme.github => 'GitHub',
    _ => name[0].toUpperCase() + name.substring(1),
  };

  ThemeData themeFor(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (this) {
      AppTheme.oriax => dark ? oriaxDarkTheme : oriaxLightTheme,
      AppTheme.saikou => dark ? saikouDarkTheme : saikouLightTheme,
      AppTheme.rosePine => dark ? rosePineDarkTheme : rosePineLightTheme,
      AppTheme.catppuccin => dark ? catppuccinDarkTheme : catppuccinLightTheme,
      AppTheme.oneDark => dark ? oneDarkDarkTheme : oneDarkLightTheme,
      AppTheme.gruvbox => dark ? gruvboxDarkTheme : gruvboxLightTheme,
      AppTheme.nord => dark ? nordDarkTheme : nordLightTheme,
      AppTheme.dracula => dark ? draculaDarkTheme : draculaLightTheme,
      AppTheme.tokyoNight => dark ? tokyonightDarkTheme : tokyonightLightTheme,
      AppTheme.github => dark ? githubDarkTheme : githubLightTheme,
      AppTheme.everforest => dark ? everforestDarkTheme : everforestLightTheme,
      AppTheme.kanagawa => dark ? kanagawaDarkTheme : kanagawaLightTheme,
      AppTheme.monokai => dark ? monokaiDarkTheme : monokaiLightTheme,
      AppTheme.monochrome => _neutral(brightness),
      AppTheme.red => _neutral(brightness, red: true),
      AppTheme.solarized => dark ? solarizedDarkTheme : solarizedLightTheme,
    };
  }

  static AppTheme byName(String name) =>
      values.firstWhere((e) => e.name == name, orElse: () => AppTheme.oneDark);
}

/// Red keeps the same neutral surfaces as Monochrome, including in OLED mode.
ThemeData _neutral(Brightness brightness, {bool red = false}) {
  final dark = brightness == Brightness.dark;
  final accent = red
      ? (dark ? const Color(0xFFFF676F) : const Color(0xFFBA0C29))
      : (dark ? Colors.white : const Color(0xFF191919));
  final ink = dark ? const Color(0xFF160F10) : Colors.white;
  final container = red
      ? (dark ? const Color(0xFF4D0D1B) : const Color(0xFFFFE5E7))
      : (dark ? const Color(0xFF242424) : const Color(0xFFF1F1F1));
  final surface = dark ? const Color(0xFF101010) : const Color(0xFFFAFAFA);
  final scheme = ColorScheme.fromSeed(
    seedColor: Colors.grey, brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
  ).copyWith(
    surface: surface, surfaceTint: accent,
    primary: accent, onPrimary: red ? ink : dark ? Colors.black : Colors.white,
    primaryContainer: container, onPrimaryContainer: dark ? Colors.white : Colors.black,
    secondary: accent, onSecondary: red ? ink : dark ? Colors.black : Colors.white,
    secondaryContainer: container, onSecondaryContainer: dark ? Colors.white : Colors.black,
    inversePrimary: dark ? const Color(0xFF202020) : const Color(0xFFF3F3F3),
  );
  return ThemeData(
    brightness: brightness,
    colorScheme: scheme,
    primaryColor: accent,
    scaffoldBackgroundColor: surface,
    fontFamily: 'Manrope',
  );
}
