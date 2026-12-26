# Asteru

[![Android build](https://github.com/Nathaniel3890/Asteru/actions/workflows/asteru.yml/badge.svg)](https://github.com/Nathaniel3890/Asteru/actions/workflows/asteru.yml)

An Android preview based on [Dartotsu 1.2.2](https://github.com/aayush2622/Dartotsu/tree/6c9e6a671b999878b260e0eebb08fc2f8edd57b2), with anime details inspired by [Dantotsu](https://git.rebelonion.dev/rebelonion/Dantotsu).

### Try the preview

**[Download Asteru 0.2.0 for Android (ARM64 APK)](https://github.com/Nathaniel3890/Asteru/releases/download/v0.2.0/Asteru-0.2.0-arm64.apk)** · [Release notes and checksum](https://github.com/Nathaniel3890/Asteru/releases/tag/v0.2.0)

The package is `dev.nathaniel3890.asteru`. It keeps its own local data. Asteru and Dartotsu can both handle some sign-in links, so choose Asteru when Android asks.

**Upgrading from 0.1.0** requires a reinstall because each preview uses a new temporary signing key.

1. Open **Settings → General → Backup and restore → Back up** in the old preview. Save the file outside the app. Check your tracked progress online and save any local files you want to keep separately. The preferences backup does not include downloaded media.
2. Uninstall the old Asteru preview, install the new APK and use **Restore** in the same menu. Sign in again as needed. Leave any separate Dartotsu installation in place.

### New in 0.2.0

- **Subtitles** · The built-in player starts explicitly labeled hard-sub streams with extra subtitles off. Pick a track to enable it for that stream. The next regular stream follows your usual language settings. Generic “Sub” labels are ambiguous and keep the standard behavior.
- **Theme songs** · Look near the top of **Info** for openings and endings. Asteru can display song names even if clips are unavailable. If neither source responds, use the retry icon.
- **Progress** · Sign in to AniList and MyAnimeList. New AniList episode, chapter and completion saves in Asteru go to the matching MAL entry by default. Manage this in **Settings → Account → Sync lists → Options → AniList → MyAnimeList progress**. The progress switch skips private entries, incognito mode and titles without an exact MAL ID. It preserves higher progress, scores and notes. Existing full sync rules take precedence if configured. Edits made outside Asteru require a separate list sync.
- **Calendar** · Select **My list only** to hide untracked releases. Asteru remembers the selection.
- **Stories** · Tap the right or left third to go forward or back. Double-tap the center to like a post. Press and hold to pause.
- **Settings and identity** · Removed contributor promotions and donation prompts. Login, Discord presence text, sharing and the Android widget now use Asteru branding. Services can still display their registered application name on external sign-in or activity screens.

### Other features

- **Themes** · The Info tab shows up to two openings and two endings at once. Expand the list for more. Use the note for audio, play for video, or the menu for alternate clips. Availability depends on the title, tracker mapping and AnimeThemes. MyAnimeList song text fills gaps when available.
- **Reviews** · Swipe across previews, tap the author avatar to open a profile, or tap the header for the full list. Signed-in accounts can vote where supported.
- **Tab bar** · The active label and color indicator sit on a solid bar without live blur. Switch off **Settings → Appearance → Flat tab bar** to restore the floating design.
- **Navigation** · Shorter slide transitions, fewer overlapping animations and paused tickers in inactive tabs. Scrolling behavior is unchanged.
- **Adaptive Anime4K** · Open the player shader menu, install the optional Anime4K pack, then select **MID-END → Asteru • Adaptive**. It starts with three filters. Two consecutive three-second samples with at least three reported display drops each reduce the filter count, first to two and then to one. Selecting the preset again restores all three. The source resolution is untouched. Existing fixed presets remain available. This mode depends on mpv reporting frame drops.

### Development

For local builds run `python3 scripts/asteru_brand.py` before `flutter pub get` and `flutter gen-l10n` to apply the Asteru name across translations. Existing app links and backup identifiers are retained for compatibility.

See the [feature audit and device checks](FEATURES.md) for inherited behavior, limits and testing instructions.

The [workflow](.github/workflows/asteru.yml) documents SDK setup, tests, test signing, compilation and package verification. See [upstream notes](UPSTREAM.md) and the [UPL license](LICENSE.md). This independent fork includes modified code from Dartotsu and retains its upstream attribution. Android Firebase telemetry is disabled. App update checks target this repository. No streaming content or extension repositories are included.

### Device checks

Compare cold and warm launches, return trips to a title, and repeated tab switches with the same theme, animation speed and refresh rate. Check that returning to a tab preserves its position. Compare the same scene at a fixed resolution with shaders off, Mode A (Fast) and Adaptive. Watch for audio drift, dropped frames and device heating. Check the player log for Adaptive Anime4K entries. GPU and network performance vary across devices.
