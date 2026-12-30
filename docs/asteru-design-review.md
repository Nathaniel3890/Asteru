# Asteru design review

The performance phase keeps the existing interface. Review each proposed visual change with the project owner before changing the app. Approval for one screen covers only the agreed changes to that screen.

## Previews for review

Show current and proposed screens at the same phone size with the same example data, typography and theme. Start at 411 × 891 logical pixels. Include a short interactive preview or recording if touch behavior, scrolling or transitions change. Keep proposals separate from the shipping app until approved.

| Area | What the preview should show |
| --- | --- |
| Shared interface | How the same controls, navigation and sheets look in context. Check red and monochrome themes, dark backgrounds and enlarged text. |
| Home | How to resume a title, reach the next episode and return to the same scroll position. Show both a populated library and an empty one. |
| Tracker sync | What people see when AniList and MAL agree, one is offline or progress differs. Make it clear which changes would be saved. |
| Title info | How to find episode details, themes, reviews and trailers. Include a long title, missing metadata and a customized section order. |

For each review, record the accepted preview and any requested revisions in the change description. Keep the current screen if a decision is pending.

## Performance checks

The automated [phase one tests](../test/asteru/phase_one.dart) exercise timer suspension, section scheduling and request sharing. They count work performed in controlled scenarios. To compare smoothness on Android, use profile builds on the same device and refresh rate with the same feed and network conditions.

1. Capture frame timings for several cycles through Home, Anime, Manga, a title and Back. Compare cold and warm loads separately. Check the slowest frames along with the usual frame time.
2. Leave Home behind another tab and a title page, then background the app. Return and confirm that the carousel continues without jumping to catch up.
3. Refresh a long feed, switch tabs while it loads and return. Verify section order and scroll position. Repeat with a slow connection and with one failing request.
4. Compare memory after repeated navigation and an idle period. Report playback and Home separately. Keep crash logs private and distinguish native crashes from Android reclaiming a process.
