# CINELIST

[Русский](README.ru.md)

A personal movie and TV archive for macOS. Keep a watchlist, record what you watch, rate titles, and build collections. The interface is available in English and Russian.

![CINELIST overview with demo data](Documentation/images/overview-en.png)

[Library in dark mode](Documentation/images/library-en.png) · [TV overview](Documentation/images/series-en.png) · [TMDB setup](Documentation/images/tmdb-en.png)

## Get started

Open CINELIST. Choose a language on the welcome screen or under **Settings → General → Appearance → Interface language**. Explore the ready-made **Demo archive** or start with an empty **My archive**. Switch archives at the bottom of the sidebar. **Help** is available there as well.

1. Choose **Movies** or **TV series** at the top of the sidebar. Each mode has its own library, watchlist, diary, and statistics.
2. Select **Add movie** or **Add series**. Enter the details yourself or search TMDB. You can put a title on the watchlist and choose its priority as you add it.
3. Select **Log a viewing** on a movie's details page or mark an episode on a series page. The diary shows viewing dates and ratings.
4. Open **Collections** to group titles. In **Plot recaps**, you can save the main events and ending of a movie you've watched.
5. In the movie library, click **Select movies** in grid or table view. Mark the movies and click **Edit selected** to add a tag, change watchlist priority, or add them to a collection. Review the changes for each movie before clicking **Apply**.

## Connect TMDB

You can add titles manually, explore the demo, and use your diary without an account. TMDB adds search, posters, descriptions, movie franchises, season information, and user ratings alongside your own.

1. Sign in to TMDB and open your [API settings](https://www.themoviedb.org/settings/api). Apply for developer access if you haven't already.
2. Copy the **API Read Access Token**. CINELIST uses it as a Bearer token. [TMDB documentation](https://developer.themoviedb.org/docs/authentication-application)
3. Open **Settings → TMDB**, paste the token, and select **Verify and save**. The token is kept in macOS Keychain. You can also set it up from the search window.

## Build

CINELIST runs on macOS 14 or later. To build it, install Swift 6.1 or later through Xcode or Command Line Tools. The app uses SwiftUI and the system SQLite library.

### Build and run from Terminal

Run these commands from the project directory.

```sh
./Scripts/build-app.sh
open dist/CINELIST-1.1.0.app
```

The script builds for your Mac's architecture and writes an app and ZIP to the `dist` directory. You can move the app to Applications. The build uses an ad hoc signature for local use. Developer ID signing and notarization are available for distribution. [Apple's distribution guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

### Tests

```sh
./Scripts/test.sh
```

## Data and backups

CINELIST stores its archives locally in `~/Library/Application Support/CINELIST`. Open **Settings → Backup** to export or restore the current library. Back up movies and TV series separately if you use both modes.

The source package includes a demo database and its illustrations. Ratings and viewing dates in the demo are examples. A new demo archive starts in the selected language. Movie titles, notes, and recaps keep the language in which they were saved. Personal archives and API credentials live outside the source package.

This product uses the TMDB API but is not endorsed or certified by TMDB.
