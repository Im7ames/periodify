# Periodify 0.1.20

- Show homework titles and completion checkboxes in the list. Open assignment details in a modal by default, or select a full page in Homework settings, including on Wear OS.
- Refresh homework on demand without opening the in-app browser on Android, Windows, macOS and Linux. The Chrome and Edge extension also offers Auto scrape homework with the browser’s existing Bromcom session.
- Include the teacher’s instructions from the Bromcom assignment details in homework imports.

# Periodify 0.1.19

- Keep the previous and next controls visible on small round Wear OS timetable tiles so you can browse the full day.

# Periodify 0.1.18

- Redesign the Android timetable widgets with Material You colours on Android 12 and later. The agenda shows today’s lessons, with the current lesson highlighted, and scrolls to show the full day. The compact widget shows the current or next lesson and its room.

# Periodify 0.1.17

- Scrape a Bromcom timetable or homework on Linux using the built-in browser, and enable browser networking in macOS development and profile builds.
- Open the Homework page to see the subject, teacher, due date and set date from Bromcom. Tick off assignments and keep your checkmarks when you import homework again.
- Capture timetable and homework pages from Chrome or Edge with the Periodify extension and import them into the web app.
- Enlarge the current lesson in the full-day Wear OS timetable, with compact rows before and after. Stack the Now and next complication in compatible small-image slots.
- Browse synced assignments in the watch’s Homework tab. When the watch-face complication has no current or next lesson, see the unfinished homework count and tap it to open Homework.

# Periodify 0.1.16

- Browse every lesson in today’s Wear OS timetable tile with previous and next controls. Each page keeps lesson times, room names, and Bromcom colours.

# Periodify 0.1.15

- Keep the timetable tile’s **Open** button readable on small round watch screens and match the watch app’s colours.

# Periodify 0.1.14

- Add a Wear OS **Today’s timetable** tile with muted Bromcom colours, period times, and rooms on the right. Tap **Full timetable** to open the watch app.

# Periodify 0.1.13

- Scroll the Wear OS timetable with the crown or rotating bezel as well as by swiping.
- See today’s lessons in a compact list with muted Bromcom colours, rooms on the right, and the current lesson highlighted.

# Periodify 0.1.12

- Add the Wear OS **Now and next** watch-face complication. It shows the current and following lesson with short subject codes and opens the watch timetable when tapped.

# Periodify 0.1.11

- Jump to today's timetable from any displayed week.
- Choose Cards, Compact, Timeline, Grid, Week or Focus in Appearance settings, with a preview for each.
- Add resizable Today’s timetable and Next lesson widgets to the Android home screen. They use the saved schedule and follow Android's wallpaper colours on Android 12 and later.

# Periodify 0.1.10

- Display Periodify as the app name on desktop and in Windows Settings. Keep the version in the installer, app, and update metadata.

# Periodify 0.1.9

- Add, name, and time as many periods as your school uses, with matching Bromcom labels on the timetable and watch.
- Carry over existing bell times into the period editor and sync period settings with your account.
- Use the Periodify logo in the app, launchers, Windows installer, and browser and installed web app icons.

# Periodify 0.1.8

- Sync encrypted timetable snapshots, homework, and preferences across devices with a Periodify account code.
- Check for updates in the app and hand verified downloads to the platform installer. Restart directly on Windows and reload on the web.
- Capture Bromcom lesson colours and use softer accents in light mode, dark mode, and on Wear OS.

# Periodify 0.1.7

- Configure a repeating timetable and capture its teaching weeks in one guided Bromcom session.
- Show repeats on the phone, desktop, web, and paired Wear OS watch.
- Open Appearance, Timetable, and Data on separate Settings pages.
- Include the Periodify information and downloads page in the web build.

# Periodify 0.1.6

- Integrate Timetable, Watch, and Settings into a custom Windows title bar with window controls.
- Use the new squircle browser favicon and switch between light and dark artwork as the system theme changes.

# Periodify 0.1.5

- Publish an unsigned Windows installer and an unnotarized macOS disk image as labelled previews.
- Keep signing Android, Wear OS, and Linux packages with the existing keys.

# Periodify 0.1.4

- Use a shared build workflow for CI and tagged releases, with a manual dry run.
- Publish signed Android APKs and an Android App Bundle. Verify installer downloads before attaching the update manifest.
- Keep the Windows WebView build compatible with Visual Studio 2026.
- Keep unsigned Windows and macOS builds out of releases while the runners verify compilation.

# Periodify 0.1.3

- Check Windows and macOS compilation before package signing. Unavailable downloads link to their build status.

# Periodify 0.1.2

- Make Cloudflare deployment opt-in. GitHub Actions still builds the web ZIP and release packages.

# Periodify 0.1.1

- Fix extraction of the GitHub Actions web build before Cloudflare deployment.
- Record and verify the source commit and release tag on the deployed site.
- Preserve compatibility with the existing Linux signing key generated on Windows.

# Periodify 0.1.0 — initial preview

- Flutter app for Android, Windows, macOS, Linux and web, with light, dark and system themes.
- Manual Bromcom timetable and visible homework-table import after Microsoft sign-in.
- Offline day views, multi-week snapshots, snapshot import/export and configurable bell times.
- Native Wear OS companion with local timetable caching and phone-to-watch Data Layer sync.
- Release automation for signed packages, SHA-256 checksums, update manifests and download tables.

This is a preview. Portal markup was inspected in an authenticated browser; sign-in inside the packaged WebViews and physical phone/watch sync still require device validation. Web and Linux view imported snapshots. Homework import covers the currently displayed table, not attachments or submission actions. Release signing and Cloudflare deployment require the secrets documented in docs/RELEASING.md. Each installer is listed once its signing job passes.
