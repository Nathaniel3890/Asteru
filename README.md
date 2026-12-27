# Asteru

[![Android build](https://github.com/Nathaniel3890/Asteru/actions/workflows/asteru.yml/badge.svg)](https://github.com/Nathaniel3890/Asteru/actions/workflows/asteru.yml)

An Android preview based on [Dartotsu 1.2.2](https://github.com/aayush2622/Dartotsu/tree/6c9e6a671b999878b260e0eebb08fc2f8edd57b2), with anime details inspired by [Dantotsu](https://git.rebelonion.dev/rebelonion/Dantotsu).

### Install Asteru

**[Asteru 0.3.7 for Android (ARM64 APK)](https://github.com/Nathaniel3890/Asteru/releases/download/v0.3.7/Asteru-0.3.7-arm64.apk)** · [Release notes and checksum](https://github.com/Nathaniel3890/Asteru/releases/tag/v0.3.7)

**Already on 0.3.0 or newer?** Install future stable updates directly over Asteru. Android asks you to confirm installation. Settings, accounts and app data stay in place. Read release notes in **Settings → About → What's new** or select **Check now** for the latest update. Automatic checks run on launch and when returning after four hours.

**Moving from 0.2.1 or earlier?** The stable package `dev.nathaniel3890.asteru.stable` installs alongside the preview. Open **Settings → General → Backup and restore → Back up** in the preview. Save the file outside the app. Install the new APK and restore your preferences from the same menu. Sign in again, check your data and save any downloaded media separately before removing the old preview.

### New in 0.3.7

- **Themes** · Asteru starts looking up songs when you open an anime. Recent titles can show saved song names while video details load. Find Opening and Ending above Reviews. Tap the note to open Apple Music, Spotify, YouTube, in-app audio or alternate versions when available. Tap play to watch the clip.
- **Automatic episode details** · Descriptions appear as providers respond, even while the app is looking up other IDs. Auto respects your enabled sources and their priority. Episodes can match season or series numbering.
- **Smoother browsing** · The default AniList feed loads the first two rows before the rest. Background updates wait while you scroll. The Info tab defers extra sections until the opening animation settles.
- **From [Dartotsu alpha e25f791](https://github.com/aayush2622/Dartotsu/tree/e25f7917b40f2b5aaf54272b6ea81e6037c3252d)** · First title lookup fixes, safer video preview cleanup, AniList rankings and external links.

### New in 0.3.6

- **Earlier results** · Auto splits AniList feeds into two requests. Explicit One big and Split preferences are preserved. On Info, available stats and details appear as the rest loads.
- **Fewer waits** · Identical AniList reads share a request. Browse and media search can reuse results for 45 seconds. Pull to refresh a feed at any time. Edits and account changes clear temporary results.
- **Lists and calendar** · Favorites load in parallel with list entries. Two calendar pages now share a request. Feed snapshots are stored separately for each AniList account.

### New in 0.3.5

**Apple Music** · Tap **Open in → Apple Music** for a link to the selected song. If several recordings could match, choose one inside Asteru. The search icon lets you edit the title or artist. The sheet stays available when you return so you can copy the track link or open it in your browser.

Asteru uses the US storefront. For Japanese titles it can cross-check a Japanese catalog ID against the US catalog. Four localized tracks from Chitose Part 2 and The Salty Koharu have direct links.

### New in 0.3.4

- **Notification cards** · Each show or person keeps its own artwork when available. Within one AniList check, consecutive episodes share a card and repeated likes from the same person show a count. Likes on posts and replies stay separate. Tap a combined card to open the latest item. Android may still stack cards.
- **Theme songs** · The **Open in** menu uses a solid background in light and dark mode.

### New in 0.3.3

**Theme links** · Under **Info → Themes**, tap **Open in** on an opening or ending, including songs listed without clips. Choose Apple Music or Spotify to open a matching track and save it in the destination app. Choose YouTube to look for the anime cut. Tap the search icon to choose another result.

Links use the US Apple catalog, Songlink for Spotify matching, and YouTube video metadata. Lookups run only after you choose a service. Song availability and titles vary by region. For Spotify and YouTube, Asteru opens a prefilled search when a direct match is unavailable.

### New in 0.3.2

- **Picture notifications** · AniList alerts can show artwork even when Asteru is closed. Episode and related-title notifications show a thumbnail. Expand the notification for the banner or cover when available.
- **Social activity** · Replies, likes, follows, mentions and messages use the sender’s avatar.
- **Image fallback** · Asteru limits image size and download time. Missing or invalid images leave the text notification intact.

### New in 0.3.1

- **Trailers** · On Info, tap **All trailers** to browse earlier promos, or open the **Trailers** tab directly. Choose a thumbnail to switch videos. Dated trailers appear newest first.
- **Sources** · Anime uses MyAnimeList promo data through Tenrai. For manga, Asteru searches YouTube by title and filters for matching publisher channels and manga labels. Catalog coverage varies. Private entries and incognito mode use only the original tracker preview.
- **Theme songs** · Find the openings and endings immediately above Reviews on anime pages. For trackers without a reviews section, look at the end of Info.

### Releasing an update

Increment both the version and Android build number in `pubspec.yaml`. Add the release notes in `releases/<version>.md`. Push a commit with `[release <version>]` in its message or dispatch Asteru Android on main. The signing job uses the private `ASTERU_ANDROID_SIGNING` repository secret and verifies the permanent certificate, package ID and version before publication. Keep the original key backed up privately. Never commit it.

### New in 0.2.1

- **Anime charts** · The four tabs read the current weekly charts from Anime Trending. Each chart shows its publication date. Refresh to check for a new week. If a refresh fails, the last loaded rankings remain visible for this session. Tap **View on Anime Trending** to open the original page.
- **Background AniList notifications** · Sign in, grant Android notification permission and check **Settings → Notifications → AniList → System notifications**. Enable **Airing notifications** in your AniList account and leave **Airing** enabled in the app. Other categories include related titles, follows, messages, mentions, replies and likes.
- **Timing** · Android schedules checks while online, normally every 15 minutes or the longer interval you picked. Battery restrictions and force stopping the app can delay or prevent delivery. Opening the app also checks for new activity. Checks leave the AniList unread count intact.
- **Testing** · Open Notifications and hold the sliders icon to send a test alert. This checks Android notification permissions and display. To test background delivery, leave Asteru, wait for a new AniList event and keep it unread until the next check.

### Added in 0.2.0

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

The [workflow](.github/workflows/asteru.yml) documents SDK setup, tests, release signing, compilation and package verification. See [upstream notes](UPSTREAM.md) and the [UPL license](LICENSE.md). This independent fork includes modified code from Dartotsu and retains its upstream attribution. Android Firebase telemetry is disabled. App update checks target this repository. No streaming content or extension repositories are included.

### Device checks

Compare cold and warm launches, return trips to a title, and repeated tab switches with the same theme, animation speed and refresh rate. Check that returning to a tab preserves its position. Compare the same scene at a fixed resolution with shaders off, Mode A (Fast) and Adaptive. Watch for audio drift, dropped frames and device heating. Check the player log for Adaptive Anime4K entries. GPU and network performance vary across devices.
