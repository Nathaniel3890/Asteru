# Asteru 0.1.0 feature audit

The starting point is [Dartotsu v1.2.2](https://github.com/aayush2622/Dartotsu/tree/6c9e6a671b999878b260e0eebb08fc2f8edd57b2). This is a source review. Results on a device also depend on the active tracker, account, installed extensions and media.

| Area | Existing support and limits | Changes in Asteru |
| --- | --- | --- |
| Theme songs | [AnimeThemes](lib/Core/Services/Api/AnimeThemes.dart) provides clips by AniList ID. MyAnimeList can supply song text. The original combined preview took four songs after sorting openings first. | Each group previews two songs. Expand to see the rest. Separate audio and video controls, episode ranges and alternate clips. Show song text for missing groups. |
| Reviews | [AniList](lib/Api/Services/Anilist/Screens/Detail.dart) supports voting. [MyAnimeList](lib/Api/Services/MyAnimeList/Screens/Detail.dart) provides review text. Services may return no reviews. | Up to three horizontal previews with art, avatars, dates, summaries and helpful counts where available. Tap to read, use the arrow for more, or vote inline on supported signed-in accounts. |
| Transitions | [General settings](lib/Screen/Settings/Categories/GeneralSettings.dart) has an animation multiplier including zero. Original normal routes used 380 ms and a full-page fade. | 175 ms standard slide, 210 ms hero entry and 145 ms return at 100%. No staggered Info sections. Instant routes remain instant. |
| Tabs | [Home tabs](lib/Screen/MainScreen.dart) are created lazily and retained. The original phone bar uses blur. | Pause tickers, exclude hidden focus and isolate repaints. The flat phone bar can be switched back to the floating bar in Appearance. Tab reordering is outside this preview. |
| Shaders | [Player](lib/Screen/Player/Engine/MpvFiles.dart) includes fixed presets and custom shaders. | An optional adaptive mode reduces filter passes. It does not force a lower stream quality, alter decoder choice or change fixed presets. |
| Playback | [Player settings](lib/Screen/Player/Engine/PlayerSettings.dart) include automatic skips, gesture options, audio language, autoplay and picture-in-picture. Skips need timestamps. [Playback state](lib/Screen/Player/PlayerState.dart) supports per-title overrides, matching remembered stream labels, resuming and preparing the next episode. A remembered label cannot guarantee the same resolution from another source. | Retained. No change to progress sync rules or playback gestures. |
| Reader and scrolling | [Reader](lib/Screen/Reader/Engine/ReaderSettings.dart) includes configurable page preloading. | Retained existing scrolling physics and reader preload behavior. |
| Tracking and discovery | [Account sync](lib/Screen/Settings/Sync/Data/SyncController.dart), [search filters](lib/Screen/Search/Components/SearchFilterSheet.dart), [profile statistics](lib/Screen/Social/Components/ProfileStatsTab.dart), [custom lists](lib/Api/Services/Anilist/Screens/Settings.dart), [list-based recommendations](lib/Api/Services/Anilist/Queries/GetHomePageData.dart) and a [rolling seven-day schedule](lib/Screen/Calendar/CalendarState.dart) already exist. Support varies by service. | Retained. A season-wide calendar editor and a separate recommendation engine are outside this preview. |
| Appearance | [Appearance](lib/Screen/Settings/Categories/AppearanceSettings.dart) includes AMOLED black, accent colors, high refresh rate and card customization. AniList has editable home sections. | Added a flat tab bar option. No forced refresh rate or color override. |

## Compare builds on Android

1. Use the same device, display mode, animation speed, account and title in each app. Keep scrolling position visible on the home page.
2. Open and close a title ten times, then switch away and back ten times. Record cold and warm results separately. Check that tabs retain their position.
3. Compare the same video scene with fixed quality and the same decoder. Run each shader configuration for at least a minute. Check audio sync and dropped frames, separately from network buffering. Reselect Adaptive to reset the filter budget.
4. Check a series with at least five openings, a title without clips, a review with no banner and a signed-out account. Missing audio should hide the note. Voting requires a compatible signed-in service.

The Android build verifies package identity, ABI and signature. A successful build cannot establish frame pacing or thermal performance on a physical phone.
