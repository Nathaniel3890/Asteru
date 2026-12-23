# Asteru

[![Android build](https://github.com/Nathaniel3890/Asteru/actions/workflows/asteru.yml/badge.svg)](https://github.com/Nathaniel3890/Asteru/actions/workflows/asteru.yml)

An Android preview based on [Dartotsu 1.2.2](https://github.com/aayush2622/Dartotsu/tree/6c9e6a671b999878b260e0eebb08fc2f8edd57b2), with anime details inspired by [Dantotsu](https://git.rebelonion.dev/rebelonion/Dantotsu).

### Try the preview

**[Download Asteru 0.1.0 for Android (ARM64 APK)](https://github.com/Nathaniel3890/Asteru/releases/download/v0.1.0/Asteru-0.1.0-arm64.apk)** · [Release notes and checksum](https://github.com/Nathaniel3890/Asteru/releases/tag/v0.1.0)

The package is `dev.nathaniel3890.asteru`. It keeps its own local data. Asteru and Dartotsu can both handle some sign-in links, so choose Asteru when Android asks.

Each CI build uses a temporary signing key. Export any local data before switching builds. A future build with a different key requires uninstalling the earlier Asteru preview first. Never uninstall Dartotsu to try Asteru.

### What's different

- **Themes** · The Info tab shows up to two openings and two endings at once. Expand the list for more. Use the note for audio, play for video, or the menu for alternate clips. Availability depends on the title, tracker mapping and AnimeThemes. MyAnimeList song text fills gaps when available.
- **Reviews** · Swipe across previews, tap the author avatar to open a profile, or tap the header for the full list. Signed-in accounts can vote where supported.
- **Tab bar** · The active label and color indicator sit on a solid bar without live blur. Switch off **Settings → Appearance → Flat tab bar** to restore the floating design.
- **Navigation** · Shorter slide transitions, fewer overlapping animations and paused tickers in inactive tabs. Scrolling behavior is unchanged.
- **Adaptive Anime4K** · Open the player shader menu, install the optional Anime4K pack, then select **MID-END → Asteru • Adaptive**. It starts with three filters. Two consecutive three-second samples with at least three reported display drops each reduce the filter count, first to two and then to one. Selecting the preset again restores all three. The source resolution is untouched. Existing fixed presets remain available. This mode depends on mpv reporting frame drops.

### Development

See the [feature audit and device checks](FEATURES.md) for inherited behavior, limits and testing instructions.

The [workflow](.github/workflows/asteru.yml) documents SDK setup, tests, test signing, compilation and package verification. See [upstream notes](UPSTREAM.md) and the [UPL license](LICENSE.md). This independent fork includes modified code from Dartotsu and retains its upstream attribution. Android Firebase telemetry is disabled. App update checks target this repository. No streaming content or extension repositories are included.

### Device checks

Compare cold and warm launches, return trips to a title, and repeated tab switches with the same theme, animation speed and refresh rate. Check that returning to a tab preserves its position. Compare the same scene at a fixed resolution with shaders off, Mode A (Fast) and Adaptive. Watch for audio drift, dropped frames and device heating. Check the player log for Adaptive Anime4K entries. GPU and network performance vary across devices.
