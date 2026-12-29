# Asteru features and device checks

The starting point is [Dartotsu v1.2.2](https://github.com/aayush2622/Dartotsu/tree/6c9e6a671b999878b260e0eebb08fc2f8edd57b2). This is a source review. Results on a device also depend on the active tracker, account, installed extensions and media.

| Area | Existing support and limits | Changes in Asteru |
| --- | --- | --- |
| Theme songs | [AnimeThemes](lib/Core/Services/Api/AnimeThemes.dart) provides versioned clips. MyAnimeList supplies additional song names and episode ranges. | GraphQL and REST support both MAL and AniList IDs. The music note opens streaming services, alternate cuts and available audio. The headphone toggle changes the Play button between audio and video. |
| Info | Trackers expose different metadata. | Use the three-dot menu to reorder or hide sections for anime and manga independently. Reset restores the tracker layout. |
| Player recovery | Streams and timestamps are provided by extensions. | Asteru checks early end events before advancing. It can reconnect, keep a resume point and retry compatible split local HLS audio. An incomplete upload or a missing source track still needs a different stream. |
| Reviews | [AniList](lib/Api/Services/Anilist/Screens/Detail.dart) supports voting. [MyAnimeList](lib/Api/Services/MyAnimeList/Screens/Detail.dart) provides review text. Services may return no reviews. | Up to three horizontal previews with art, avatars, dates, summaries and helpful counts where available. Tap to read, use the arrow for more, or vote inline on supported signed-in accounts. |
| Transitions | [General settings](lib/Screen/Settings/Categories/GeneralSettings.dart) has an animation multiplier including zero. Original normal routes used 380 ms and a full-page fade. | 175 ms standard slide, 210 ms hero entry and 145 ms return at 100%. No staggered Info sections. Instant routes remain instant. |
| Tabs | [Home tabs](lib/Screen/MainScreen.dart) are created lazily and retained. The original phone bar uses blur. | Pause tickers, exclude hidden focus and isolate repaints. The flat phone bar can be switched back to the floating bar in Appearance. Tab reordering is outside this preview. |
| Shaders | [Player](lib/Screen/Player/Engine/MpvFiles.dart) includes fixed presets and custom shaders. | An optional adaptive mode reduces filter passes. It does not force a lower stream quality, alter decoder choice or change fixed presets. |
| Playback | [Player settings](lib/Screen/Player/Engine/PlayerSettings.dart) include automatic skips, gesture options, audio language, autoplay and picture-in-picture. Skips need timestamps. [Playback state](lib/Screen/Player/PlayerState.dart) supports per-title overrides, matching remembered stream labels, resuming and preparing the next episode. A remembered label cannot guarantee the same resolution from another source. | The built-in player suppresses automatic subtitle selection for labeled hard-sub sources, including delayed track discovery. A manual selection overrides this for the current source. |
| Reader and scrolling | [Reader](lib/Screen/Reader/Engine/ReaderSettings.dart) includes configurable page preloading. | Retained existing scrolling physics and reader preload behavior. |
| Tracking and discovery | [Account sync](lib/Screen/Settings/Sync/Data/SyncController.dart), [search filters](lib/Screen/Search/Components/SearchFilterSheet.dart), [profile statistics](lib/Screen/Social/Components/ProfileStatsTab.dart), [custom lists](lib/Api/Services/Anilist/Screens/Settings.dart), [list-based recommendations](lib/Api/Services/Anilist/Queries/GetHomePageData.dart) and a [rolling seven-day schedule](lib/Screen/Calendar/CalendarState.dart) already exist. Support varies by service. | A persistent **My list only** filter narrows the calendar. The [progress mirror](lib/Api/Services/Anilist/ProgressMirror.dart) sends in-app AniList progress and completions to the exact MAL ID when both accounts are connected. |
| Appearance | [Appearance](lib/Screen/Settings/Categories/AppearanceSettings.dart) includes AMOLED black, accent colors, high refresh rate and card customization. AniList has editable home sections. | Added a flat tab bar option. No forced refresh rate or color override. |

## Episode buffering and Apple Music checks

[Automated tests](test/asteru/buffer_catalog.dart) cover cache decisions and catalog matching using simulated player properties and song metadata. Use a device for these checks.

- On an unmetered network with at least 4 GiB free, play a remote episode with a known length. After playback starts, check how far the buffered portion advances. A fast source can reach the end while you watch. Compare with **Buffer the full episode** switched off.
- With the default setting, switch to a metered network during playback. Standard buffering should resume without restarting the episode. Asteru checks every few seconds. Already buffered data can stay available until the stream closes.
- Extended buffering uses the player's existing memory budget and temporary app storage. Asteru backs off on Android memory pressure, sustained frame drops, less than 2 GiB free or around 2 GiB written. The size limit is approximate. Custom mpv cache settings take priority.
- Try a theme with Japanese credits and one with English credits. Confirm the first search uses the displayed spelling, then check a recording listed under another title. A Japanese catalog ID must resolve in the US before Asteru opens the corresponding song. Uncertain results should stay in the picker.

## Discovery and playback checks

These checks cover the changes in 0.3.16. The [automated tests](test/asteru/discovery.dart) cover the data and request handling. Use a device for the interactions below.

| Try this | Expected behavior |
| --- | --- |
| Bookmark a filtered anime search, including an excluded genre. Clear the field and reopen the bookmark. | The same filters and sort order return on page one. Delete the excluded genre chip to include that genre again. |
| Switch search type, account or service. Enable incognito and search for a new term. | Each context has separate saved searches. Incognito hides the shortcuts and leaves the new query out of recent searches. |
| Scroll through several pages. Start a different search while a page is loading. | Earlier results stay out of the new grid. If a later page fails, retry it without losing the preceding pages. |
| Open **Catch up** with the same show in two custom lists, 2 watched, episode 5 airing next and 12 planned. | One row shows episode 3 next and 2 left. Advance to episode 4 and refresh. The row disappears. |
| Check an unfinished series with only a planned total, then a finished manga with 79 of 85 chapters read. | The series stays out until release data is available. The manga shows chapter 80 next and 6 left. |
| In Calendar, enable **My list only** and **Next up**. Compare with day tabs, including a broadcast near midnight. | The agenda starts at the current time and ends after the fifth following local date. A confirmed episode at or below tracked progress gets a watched label after airing. |
| Change Home filters quickly, leave the tab during a refresh, then return. | The final filter wins, and queued refreshes wait for a visible tab. |
| With autoplay enabled, choose **Stop after this episode**. Change quality, finish the episode, then manually start another. | A quality change keeps the preference. The episode ends without a countdown. Autoplay is available again on the next episode. |

## Charts and notifications

The previous chart API returned HTTP 404 for every tab. The [chart reader](lib/Core/Services/Api/AniTrendz.dart) now extracts the matching ranking data from the current public pages, with the chart slug and date checked in automated tests. Changes to the site can affect parsing.

[Background notifications](lib/Core/Services/AniListBackground.dart) use Android WorkManager and require connectivity. The worker reads the current session from app storage, requests the latest page without marking anything read, and shares per-account notification IDs with the running app to prevent duplicate alerts. Signing out or turning off system notifications cancels scheduled checks. Existing muted categories remain muted. Within a single poll, only consecutive episodes of one anime or repeated likes of the same kind by the same user share a card. Other alerts retain their own artwork and destinations.

## Compare builds on Android

1. Use the same device, display mode, animation speed, account and title in each app. Keep scrolling position visible on the home page.
2. Open and close a title ten times, then switch away and back ten times. Record cold and warm results separately. Check that tabs retain their position.
3. Compare the same video scene with fixed quality and the same decoder. Run each shader configuration for at least a minute. Check audio sync and dropped frames, separately from network buffering. Reselect Adaptive to reset the filter budget.
4. Check a series with at least five openings, a title without clips, a review with no banner and a signed-out account. Missing audio should hide the note. Voting requires a compatible signed-in service.

5. Open a labeled hard-sub source with a second subtitle track. Wait for track discovery. Enable one manually, switch to a soft-sub source and check language selection. Switch back to hard subs.
6. With test accounts on both trackers, advance an episode and a chapter, then finish a series. Compare MAL with AniList. Check that a private entry, a lower count and an unrelated rating on MAL remain unchanged.
7. Pick a calendar day with both tracked and untracked titles, enable **My list only**, and reopen the calendar. Check rapid right-edge taps on a multi-post story, then double-tap the center to like.

The Android build verifies package identity, ABI and signature. A successful build cannot establish frame pacing or thermal performance on a physical phone.

## Test an update

- Install the latest ARM64 release over the previous stable build. Confirm your account, layout and current episode are still present.
- Move Themes to the top and hide Synopsis. Reopen the app to check the saved layout, then open a manga to confirm it has an independent layout. Reset and save.
- Check an opening with multiple versions, pause audio inline, switch to video, and leave the page. Audio should stop when you leave.
- Interrupt playback before the ending on a stream you can test. Check that the episode stays resumable, then confirm that advancing after a normal ending still works.
- For intermittent closes, record the app version and the summary under Settings → About → Last unexpected exit. Android may have no recorded reason.
