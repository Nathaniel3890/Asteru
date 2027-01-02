<div align="center">
  <img src="assets/images/logo.png" width="96" alt="Asteru">
  <h1>Asteru</h1>
  <p><strong>Keep up with the anime you watch and the manga you read.</strong><br>
  An Android app for AniList and MyAnimeList, built on Dartotsu.</p>
  <p>
    <a href="https://github.com/Nathaniel3890/Asteru/releases/download/v0.6.11/Asteru-0.6.11-arm64.apk"><img alt="Download Asteru 0.6.11 for Android ARM64" src="https://img.shields.io/badge/Download_APK-0.6.11-70E1CF?style=for-the-badge&amp;logo=android&amp;logoColor=70E1CF&amp;labelColor=161B26"></a>
  </p>
  <p>
    <a href="https://github.com/Nathaniel3890/Asteru/releases/latest">Release notes &amp; checksum</a> ·
    <a href="#install">Install</a> ·
    <a href="#guides">Guides</a> ·
    <a href="https://github.com/Nathaniel3890/Asteru/issues">Issues</a>
  </p>
</div>

## Your week in anime and manga

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>Catch up</h3>
      <p>Resume unfinished episodes and chapters from <b>In Progress</b>, then swipe to <b>Up Next</b>. <b>Catch Up</b> shows how many released episodes you have left.</p>
    </td>
    <td width="50%" valign="top">
      <h3>Plan ahead</h3>
      <p>Pair <b>Next up</b> with <b>My list only</b> in Calendar to see what airs next in your time zone. Seasonal opens on the current season for AniList and MyAnimeList, and follows MAL when its website switches early. You can still pick any season.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>Find something new</h3>
      <p>Bookmark a search with its filters and sort order. Pick a title to see trailers, watch order, MAL scores, reviews, news and AniList discussions.</p>
    </td>
    <td width="50%" valign="top">
      <h3>Pick up where you left off</h3>
      <p>Resume an episode or chapter, download for later, or set <b>Stop after this episode</b> for one night. Your usual autoplay setting stays the same.</p>
    </td>
  </tr>
</table>

**Heard a song you like?** Open **Info → Themes** to play an opening or ending. Tap the music note to look it up on Apple Music, Spotify or YouTube. Apple Music tries alternate Japanese and English or romanized credits when the first name misses. Matches vary by region and catalog.

## Install

1. Download the [Android ARM64 APK](https://github.com/Nathaniel3890/Asteru/releases/download/v0.6.11/Asteru-0.6.11-arm64.apk) from GitHub Releases.
2. Open the file and choose **Install**. If you have Asteru 0.3.0 or newer, choose **Update** to keep the same installation, accounts and settings.
3. Sign in to your preferred tracker. For future updates, open **Settings → About → Check now**.

Asteru includes a directory of third-party repositories. You decide which ones to use and which extensions to install. Playback, downloads and available titles depend on the services you choose.

<details>
<summary><strong>Moving from a preview build (0.2.1 or earlier)</strong></summary>

The stable app installs alongside the preview. In the preview, use **Settings → General → Backup and restore → Back up** and save the backup outside the app. Restore it in the stable app, sign in and check your lists. Save downloaded media separately before removing the preview.

</details>

## Guides

<details>
<summary><strong>Measure scrolling and navigation performance</strong></summary>

1. Open **Settings → Appearance → Performance monitor** and select **Start 60-second test**.
2. Return to Home and switch tabs, scroll through a long row, open a title and go back. Keep Asteru in the foreground.
3. Return to the monitor and choose **Copy report**. To compare runs, use the same sequence and refresh rate.

**Over budget** counts frames where either the UI or rendering stage took longer than the display interval. The target is under 2%. At 120 Hz, each stage has about 8.33 ms. The p95 times show how long each stage took for 95% of the measured frames. Memory use is sampled, and load times appear for operations completed during the test.

The report groups frames by activity, including tab swipes, title opens and closes, story skips and changes between friends. It also tracks the first 400 ms after a title transition until another gesture begins. Each group shows slow frames out of the total, separate UI and raster counts, and any stalls of 50 ms or longer. A frame that exceeds both limits counts once in the total.

Recording is optional. Results stay in memory until cleared, replaced or the app closes. No titles, queries or account details appear in the report.

</details>

<details>
<summary><strong>Customize Home and watch stories</strong></summary>

Tap the **sliders** on Home, drag sections into place, choose a display density and tap **Done**. Comfortable highlights your current episode. Compact leaves more room for your list. Spacious gives Up Next more room. Your saved card style applies to Home in every layout.

- The floating navigation bar follows your swipe. Enable **Settings → Appearance → Flat main tab bar** for the full-width option. **Flat in-page tabs** controls detail, profile and notification screens separately.
- Swipe the feed outside a card row or swipe the bottom bar to move one tab at a time. Flick across posters to browse the row at any speed. In Notifications, swipe the list to change the filter or the bottom bar to switch sections.
- **In Progress** shows your most recent pauses first. Tap **Resume** to pick up at the saved time or page. If Asteru can't capture a frame, it uses episode or title art.
- **Up Next** starts at the bottom of Continue Watching and skips titles already in progress. Tap **Play** to use your saved source, or choose a source from the title page if needed.
- Swipe the artwork or tap a dot to change episodes. Use **⋯ → Home queue** to jump to any card.
- Hold a cover and choose **Hide from Home**. Hold **Continue Watching** or **Continue Reading** to reveal hidden titles. Hold a hidden cover to restore it.
- Tap a friend's circle to see their stories full-screen. Tap the left or right edge to skip, hold to pause and swipe down anywhere to close, including over the cover.
- On AniList, tap a bell under **Airing Today** to schedule a reminder for that episode. Android may delay alerts. Suggestions and schedules depend on the information your tracker provides.

</details>

<details>
<summary><strong>Find and switch extension repositories</strong></summary>

1. Open **Extensions → GitHub icon → Browse repositories**, or use the shortcut on an empty extension tab.
2. Choose **Anime**, **Manga**, **Novels** or **All**. Tap **All directories** to filter by source, or search by name, manager or directory. Shared listings show all their sources. Check the URL and manager before choosing **Add & view**.
3. If prompted, confirm the manager change and review any required plugin. Choose the individual extensions you want from the Available tab. Select **Open** in the directory to return to a saved listing.

Asteru combines [Extensions Hub](https://extension-download-rho.vercel.app/), the [community directory](catalog/repositories.json), [Wotaku](https://wotaku.wiki/ext/) and EverythingMoe’s guides for [Aniyomi](https://everythingmoe.com/post/aniyomirepo.html), [Mihon](https://everythingmoe.com/post/mihonguide.html) and [Mangayomi](https://everythingmoe.com/post/mangayomirepo.html). Only supported index formats appear.

Pull down or tap refresh to check for new repositories. The directory also checks when opened after 12 hours. If one guide is unavailable, Asteru keeps that guide’s last usable listings while the others update. Refreshing leaves your saved repositories alone. Use **Add by URL** for other compatible indexes.

</details>

<details>
<summary><strong>Saved searches, Catch up and Calendar</strong></summary>

- **Saved searches** — Try filtering for comedies from a specific season. Tap the bookmark above the results, name your search, then clear the search bar to see your shortcuts. Each tracker, account and search type has its own shortcuts. Incognito hides saved and recent searches.
- **Catch up** — Open your anime or manga list and select **Catch up**. If the next episode is 5 and you have seen 2, the list shows episode 3 next with 2 left. It uses the final count for finished titles and leaves out titles without enough release or progress data.
- **Calendar** — Select **Next up** for the rest of today and the following five days. Use the day tabs to review earlier releases. Watched and read labels require a known episode or chapter number and matching progress.

</details>

<details>
<summary><strong>List sync, scores and notifications</strong></summary>

- Connect both accounts and enable **Settings → Account → Sync lists → Options → AniList → MyAnimeList progress**. In-app edits use exact MAL IDs and preserve higher progress, scores and notes. Private and incognito entries are skipped. Use full sync for changes made outside Asteru.
- Open **Info → MAL statistics** to see the score, vote distribution and list totals. From AniList, the title needs a matching MAL ID.
- Allow Android notifications, enable **Settings → Notifications → AniList → System notifications**, and turn on airing alerts on AniList. Related notifications are grouped. Android battery restrictions can delay delivery.
- At launch, the extension update sheet shows how many updates are available and which extensions have them. Tap a category to review installed extensions. Swipe down or choose **Later** to dismiss. Manage the alert under **Settings → Extensions → Extension update alerts**.

<p align="center">
  <img src="docs/screenshots/extension-updates-red.png" width="330" alt="Extension updates in the Red theme with sample anime, manga and novel updates">
</p>

</details>

<details>
<summary><strong>Layout, themes and navigation</strong></summary>

- Use **⋮ → Edit Info layout** on a title to drag or hide sections. Anime and manga have separate layouts.
- Try **Monochrome** or **Red** in **Settings → Appearance**. Both support light, dark and AMOLED black.
- Set a starting tab for each tracker in **Settings → General → Default tab**. Back returns to it from other main tabs. Press Back twice there within two seconds to exit.

</details>

<details>
<summary><strong>Playback and troubleshooting</strong></summary>

- Choose a video in **All trailers** for embedded YouTube playback. Back leaves fullscreen first. If the uploader blocks embedding, the external arrow follows your Android link preferences.
- **Settings → Watch & read → Anime → Engine → Buffer the full episode** lets compatible streams load ahead on temporary storage. It defaults to unmetered connections. Select **Any network** to include mobile data or **Off** for standard buffering. Closing the stream releases the temporary file.
- For dropped frames, try **MID-END → Asteru • Adaptive** in the optional Anime4K shader pack. For missing sound, check the audio track. If playback ends early, try another server for the same episode.
- To [report a bug](https://github.com/Nathaniel3890/Asteru/issues/new), include your Asteru version, device and steps to reproduce it. For playback problems, add the extension, server, episode and timestamp.
- After a crash, open **Settings → About → Share crash report**. Review the report before sharing. It can include earlier exits retained by Android. Keep private links, tokens and account information out of public issues.

</details>

<details>
<summary><strong>Build and test</strong></summary>

Use the tool versions in the [Android workflow](.github/workflows/asteru.yml). From the repository root, run

```sh
test -f .env || echo "hash=$(git rev-parse --short HEAD)" > .env
python3 scripts/asteru_brand.py
flutter pub get
flutter gen-l10n
flutter test --no-pub test/asteru/asteru_test.dart
```

See the [device checks](FEATURES.md) and [build history](https://github.com/Nathaniel3890/Asteru/actions/workflows/asteru.yml). Keep signing keys out of the repository.

</details>

## Credits

Asteru is an independent fork of [Dartotsu 1.2.2](https://github.com/aayush2622/Dartotsu/tree/6c9e6a671b999878b260e0eebb08fc2f8edd57b2), inspired by [Dantotsu](https://git.rebelonion.dev/rebelonion/Dantotsu). News, threads, charts and interface fixes also draw on the [Dartotsu alpha](https://github.com/aayush2622/Dartotsu/tree/31ecbadbf49a853bc7688f674e724a1a15a58417).

Thanks to the upstream contributors, [AniList](https://anilist.co), [MyAnimeList](https://myanimelist.net) and [AnimeThemes](https://animethemes.moe). [Komikku](https://github.com/komikku-app/komikku), [AnymeX](https://github.com/RyanYuuki/AnymeX) and [Seanime](https://github.com/5rahim/seanime) inspired the search and progress features.

[Upstream notices](UPSTREAM.md) · [Unabandon Public License](LICENSE.md)
