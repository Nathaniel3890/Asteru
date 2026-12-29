<div align="center">
  <img src="assets/images/logo.png" alt="Asteru logo" width="120">
  <h1>Asteru</h1>
  <p><strong>Track anime and manga, watch episodes and read chapters on Android.</strong></p>
  <p>A Dartotsu fork with customizable title pages, theme playback and AniList integration.</p>
  <p>
    <a href="https://github.com/Nathaniel3890/Asteru/releases/download/v0.3.15/Asteru-0.3.15-arm64.apk"><img alt="Download Asteru 0.3.15 APK" src="https://img.shields.io/badge/Download_APK-0.3.15-59D6E1?style=for-the-badge&amp;logo=android&amp;logoColor=59D6E1&amp;labelColor=0C121E"></a>
    <a href="https://github.com/Nathaniel3890/Asteru/releases"><img alt="All release downloads" src="https://img.shields.io/github/downloads/Nathaniel3890/Asteru/total?style=for-the-badge&amp;label=Downloads&amp;color=B69AF9&amp;labelColor=0C121E"></a>
    <a href="https://github.com/Nathaniel3890/Asteru/actions/workflows/asteru.yml"><img alt="Android build" src="https://img.shields.io/github/actions/workflow/status/Nathaniel3890/Asteru/asteru.yml?style=for-the-badge&amp;label=Build&amp;labelColor=0C121E"></a>
  </p>
  <p>
    <a href="#get-the-app">Install</a> ·
    <a href="https://github.com/Nathaniel3890/Asteru/releases/latest">What's new</a> ·
    <a href="#make-it-yours">Customize</a> ·
    <a href="https://github.com/Nathaniel3890/Asteru/issues">Report a bug</a>
  </p>
</div>

## What you can do

| Feature | How it works |
| --- | --- |
| **Browse the seasons** | Open the calendar tab on AniList or MyAnimeList to see next season, jump to another quarter, or browse all upcoming anime. Filter by format, genre and list status, then add shows to the active tracker. |
| **Plan your week** | Filter the airing calendar to shows on your list. Get AniList alerts with cover art, avatars and grouped updates for related activity. |
| **Explore a title** | Browse trailers, watch order, title news, reviews, staff, rankings and official links. Read and join tagged AniList threads on anime and manga pages. Move your favorite sections to the top. |
| **Find a theme song** | Play an opening or ending, switch to audio without leaving Info, or use the music note to find the song on Apple Music, Spotify or YouTube. |
| **Watch and read** | Resume an episode or chapter, choose audio and subtitles, download for later and adjust the player or reader. When the source identifies built-in subtitles, Asteru starts with extra subtitles off. |
| **Keep lists in sync** | Save progress to AniList and mirror new in-app updates to MyAnimeList. Correct an episode or chapter count with the minus and plus buttons. |
| **Stay in touch** | Browse friends’ stories, read comments and share title cards. Tap the sides of a story to move, or hold to pause. |

## Get the app

**[Download Asteru 0.3.15 for Android ARM64](https://github.com/Nathaniel3890/Asteru/releases/download/v0.3.15/Asteru-0.3.15-arm64.apk)** · [Release notes and SHA-256 checksum](https://github.com/Nathaniel3890/Asteru/releases/tag/v0.3.15)

Already using 0.3.0 or newer? Open the APK and choose **Update** to keep your existing installation, settings and accounts. You can also use **Settings → About → Check now** or read the release history in **What's new**.

<details>
<summary><strong>Moving from 0.2.1 or earlier</strong></summary>

The stable build installs alongside the original preview. Use **Settings → General → Backup and restore → Back up** in the preview and save the backup outside the app. Restore it in the stable build, sign in again and check your lists. Save downloaded media separately before removing the preview.

</details>

Asteru includes no streaming content or extension repositories. Available titles, playback options and metadata depend on the services and extensions you choose.

## Make it yours

- **Trailers** · Tap Play or select a PV under **All trailers** for the embedded YouTube player. Use fullscreen to rotate to landscape. Back leaves fullscreen first. The external arrow opens the video with your Android link preferences, including when an uploader disables embedding.
- **Extension updates** · Asteru checks your installed extensions on launch. Tap Anime, Manga or Novel in the alert to review updates, or choose **Later**. To disable it, turn off **Settings → Extensions → Extension update alerts**.
- **Default tab** · Choose a startup tab for each service in **Settings → General → Default tab**. Back from any other main tab returns there. Press Back twice there within two seconds to exit. The return trip never counts as an exit press.
- **Seasonal on MAL** · Switch to MyAnimeList and tap the calendar icon in the bottom bar. Choose **Continuing TV** for returning shows, or choose **All upcoming** for announcements without a confirmed premiere. Tap the sort button to filter by genre or list status. MAL scores use a ten-point scale.
- **MAL statistics** · Open an anime or manga, then tap **MAL statistics** under the summary on **Info**. Look for the bold number beside the star above the list totals and vote breakdown. Refresh updates the score and charts together. AniList titles with an exact MAL ID offer the same breakdown.
- **Info layout** · Open a title and choose **⋮ → Edit Info layout**. Drag a section to move it or tap the eye to hide it. Save separate layouts for anime and manga. Use **Reset → Save** to restore the defaults.
- **Themes** · Look above Reviews on an anime page. Headphones change the default Play action. The note opens a service picker with alternate versions when available. Tap a song in the opening or ending charts for the same service picker. Song matches depend on catalog coverage and region.
- **Appearance** · Try **Monochrome** or **Red** under **Settings → Appearance**. Both have light and dark palettes and support AMOLED black. Use **General** to adjust animation speed.
- **Video** · Install the optional Anime4K pack in the shader menu and choose **MID-END → Asteru • Adaptive**. The player reduces filters if it detects repeated frame drops.

<details>
<summary><strong>Account sync and notifications</strong></summary>

Connect AniList and MyAnimeList. Check **Settings → Account → Sync lists → Options → AniList → MyAnimeList progress**. The mirror uses exact MAL IDs and preserves higher progress, scores and notes. It skips private and incognito entries. Use full sync for changes made outside Asteru.

For background alerts, allow Android notifications and enable **Settings → Notifications → AniList → System notifications**. Enable airing notifications on AniList too. Android schedules checks, so alerts can arrive later when battery restrictions apply.

</details>

<details>
<summary><strong>Playback help and bug reports</strong></summary>

If a stream cuts out, try another server for the same episode. For missing sound, check the selected audio track. Include the extension, server, episode, timestamp, phone model and Asteru version in a [bug report](https://github.com/Nathaniel3890/Asteru/issues/new).

Asteru checks AniList alerts in the background. Version 0.3.10 fixed a crash that could happen when a background check started while the app was already open. Playback uses your normal settings again. If Android reports low memory while watching, the player can temporarily reduce buffering and pause optional previews for that session.

After a crash, open **Settings → About → Share crash report**. Review the text, then choose **Save file** to attach it later or **Share** to choose a destination. The report includes up to five unexpected exits retained by Android. It can show events from an earlier build, the last sampled memory use, playback state, and recognized native failure details. It excludes raw logs and account information. Nothing is sent automatically.

Tap **Last unexpected exit** to copy a short summary. Full debug logs may contain private links and account information. Review those separately before sharing.

</details>

<details>
<summary><strong>Development and tests</strong></summary>

Use the Flutter and Android versions in the [build workflow](.github/workflows/asteru.yml). From the repository root, run

```sh
python3 scripts/asteru_brand.py
flutter pub get
flutter gen-l10n
flutter test --no-pub test/asteru/asteru_test.dart
```

See the [feature notes and device checks](FEATURES.md) for manual testing. The workflow also documents release signing and verification. Never commit signing keys.

</details>

## Credits and license

Asteru is an independent fork of [Dartotsu 1.2.2](https://github.com/aayush2622/Dartotsu/tree/6c9e6a671b999878b260e0eebb08fc2f8edd57b2), inspired by [Dantotsu](https://git.rebelonion.dev/rebelonion/Dantotsu). The new Android build also adapts title news, threads, charts and UI fixes from the [December 28 Dartotsu alpha](https://github.com/aayush2622/Dartotsu/tree/31ecbadbf49a853bc7688f674e724a1a15a58417). Thanks to the original contributors and to [AniList](https://anilist.co), [MyAnimeList](https://myanimelist.net) and [AnimeThemes](https://animethemes.moe) for the services behind the title pages.

[Upstream notices](UPSTREAM.md) · [Universal Permissive License](LICENSE.md)
