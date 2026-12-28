# RTarr

A personal native iOS app (SwiftUI) for browsing Rotten Tomatoes movies and TV shows and adding them to **Radarr** (movies) or **Sonarr** (TV) with one tap.

Built from the chosen Direction B design: `design/mockup-b-score-list.html` (score-led list, light grouped UI).

## What works today

- **Movies** — RT browse lists (In Theaters / At Home / Coming Soon), sortable by Popular or Newest from the header button, with infinite scroll (30 titles per page).
- **TV Shows** — RT TV browse list, Popular or Newest.
- **Search** — debounced RT search across movies and TV shows (All / Movies / TV Shows).
- **Title detail** — real RT poster, Tomatometer + Popcornmeter with review counts and Certified Fresh, synopsis, cast, (for TV) seasons, and a tappable **On your server** card when the title is already in Sonarr/Radarr: downloaded/not-downloaded state + size for movies, or per-season episode progress bars (`9/9 episodes`, `4/10 episodes`) for TV.
- **Trailer playback** — each movie / TV detail page scrapes RT's hero video (`primaryVideo`: title, runtime, MPX `publicId`) and shows a **▶ Watch Trailer · 2:17** pill under the title. Tapping it plays the trailer full-screen with `AVPlayer` (native HLS, scrubber, AirPlay, subtitles) — the RT video URL resolves straight to a clear Akamai HLS manifest, so no WebView or DRM is involved. Titles with no trailer on RT simply don't show the button.
- **Server drill-down** — tap **On your server → View files** (or a movie/series in the Library) for a full "On Your Server" screen: folder path, size on disk, monitored/status, and every file on disk. TV shows list each season and episode (downloaded ✓ / Missing / Not monitored); expand an episode to see quality, size, video/audio codecs, subtitles, release group, date added and the file name. Downloaded movies show their file card. Backed by Sonarr's `episode` + `episodefile` and Radarr's `moviefile` endpoints.
- **One-tap add** — `⊕` on any list row. The app runs a Sonarr/Radarr lookup, auto-matches by normalized title (+ year as a tie-breaker), and posts the lookup result with your saved defaults. Ambiguous lookups open the match picker instead of guessing; candidates already in your library are tagged "In Sonarr/Radarr" and can't be re-added.
- **Match preview** — the detail screen shows a "Match in Radarr / Sonarr" card (TMDB/TVDB id + the defaults that will be used) with a **Change** link into the picker.
- **Quality profiles** — profiles are pulled from each server after a connection test (`GET /api/v3/qualityprofile`) and cached for the Settings pickers. Set the default per service in **Settings → Add defaults** (the automatic first-run default skips Radarr's "Any" profile when named profiles exist). Override it per title before adding: tap the **Quality** row in the Match card to choose from the server's profiles, or use the **Quality profile** menu in the match picker sheet. The chosen profile is sent as `qualityProfileId` and shown on the added card; one-tap quick-adds use the Settings default.
- **Activity tab** — three segments:
  - **Queue** — the live Sonarr + Radarr download queues: poster/service icon, show/movie title, episode code, status (Downloading / Queued / Importing / Failed …), progress bar, percent, size left, ETA, release name and download client/indexer. Refreshes on appear, on pull, and every 5 seconds while the tab is on screen.
  - **Schedule** — the next 60 days of upcoming TV episodes (Sonarr calendar) and movie releases (Radarr calendar — Digital / In Cinemas / Physical), grouped by day (Today / Tomorrow / date) with air times.
  - **Library** — synced Radarr movies with Downloaded / Not downloaded badges and size on disk; Sonarr shows with overall episode progress, Partial/Downloaded badges and expandable per-season episode rows. Movie rows and a show's "Episodes & files" link open the server drill-down.
- **Library sync + local cache** — on connect, after every add, and whenever the Library refreshes, the app reads `GET /api/v3/series` and `GET /api/v3/movie` so it knows what's already added and downloaded. Lookup candidates are matched to the library by TVDB/TMDB id. The libraries are saved to a small JSON cache (`Application Support/RTarr/library-cache.json`) and loaded at launch, so list rows show their green ✓ checkmark straight away — even offline — without opening a detail screen or sending any server request.
- **Instant checkmarks on rows** — list and search rows match locally against the cached libraries by normalized title, original title, and server `alternateTitles` (year ±1 only to break ties between same-title remakes / US-vs-UK shows; a single exact-title entry matches even when RT's streaming/re-release date differs from the release year). When RT and the server name a title differently (e.g. RT's **Harry Potter and the Philosopher's Stone** vs Sonarr's **Harry Potter**), the detail lookup's result is remembered as a persisted **alias** in the library cache, so the list row shows ✓ from then on and the detail skips future lookups. Items already in the library are treated like added items: ✓ shown, quick-add disabled. Opening an already-added title's detail uses the cached match — **no Sonarr/Radarr lookup request** on that screen; only titles not yet in the library do a lookup to preview the match. If a lookup is ambiguous but its top candidate is already in the library with a compatible year, the detail shows **Already in Sonarr/Radarr** + the server card instead of "Choose Match & Add".
- **New only filter** — the Movies and TV Show headers have a **New only** toggle (persisted in Settings) that hides every title already added / in the library, including rows that were just added in this session, so only unadded titles remain. The meta row switches to `N new of M`. Infinite scroll keeps loading more pages as you scroll; if every loaded title is already added, a **Nothing new in the first N** card offers an explicit **Check More Titles** button (never an auto-loading loop), and **Nothing new here** appears once the list is exhausted. Matching is pre-indexed once per library sync (`LibraryIndex`), so toggling and scrolling stay instant even with 500+ titles in Radarr/Sonarr.
- **States** — adding spinner, added ✓ on rows, "Added to Radarr / Sonarr" / "Already in …" button states, snackbar confirmations, error snackbars with Retry / Settings actions, empty/error cards for the queue, schedule and library.
- **Settings** — Sonarr/Radarr base URL + API key (key in Keychain), connection test (`/system/status` + version), and defaults picked from each server's own lists: quality profile (first rows of Add defaults), root folder, monitor type, search-on-add, minimum availability.
- **Appearance & layout** — follows the system light/dark mode (adaptive colours throughout), and content sits in a centred readable column on wide screens (iPhone Duo unfolded) with the native tab rail.
- **iPhone Duo navigation** — detail and server drill-down screens are real `NavigationStack` pushes with the **system back button**, which on iPhone Duo renders as the glass back control in the right-hand trailing rail below the status cluster (and as the standard top-left back chevron on slab iPhones). On the Duo the tab rail only holds the tab icons; sort/refresh actions stay in the content header because extra rail items collide with the tabs in iOS 27.
- **App icon** — cream tomato with a cut-out plus on a tomato-red gradient (`design/app-icon/icon-source.webp` → `RTarr/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`, 1024×1024, opaque PNG).

Not built yet: per-episode air-date countdowns/notifications, season-level monitoring choices when adding, an RT proxy (currently scrapes on-device).

## Screenshots

Captured from the simulator UI test: real Rotten Tomatoes data, a mock Sonarr/Radarr server (`tools/mock_arr_server.py`).

| Movies (real RT data) | Match picker (ambiguous lookup) |
|---|---|
| ![Movies list](docs/screenshots/01-movies.jpg) | ![Match picker](docs/screenshots/10-match-picker.jpg) |

| Detail — already on your Sonarr | Server drill-down — expanded episode file |
|---|---|
| ![Detail already in library](docs/screenshots/16-detail-already-in-library.jpg) | ![Server detail episode](docs/screenshots/17-server-detail-episode.jpg) |

| List checkmarks from the cached library (no detail opened) | Detail with the system back button |
|---|---|
| ![Movies library checkmarks](docs/screenshots/09-movies-library-checkmarks.jpg) | ![Detail auto matched](docs/screenshots/13-detail-auto-matched.jpg) |

| New only filter (hides everything already added) | Trailer playing full-screen (AVPlayer) |
|---|---|
| ![Movies new only](docs/screenshots/09-movies-new-only.jpg) | ![Trailer player](docs/screenshots/13-detail-trailer.jpg) |

| Differently named Sonarr show recognised on detail (Already in Sonarr) | TV list after a cold relaunch — learned alias shows ✓ |
|---|---|
| ![Detail Sonarr title mismatch](docs/screenshots/12b-detail-sonarr-title-mismatch.jpg) | ![TV alias checkmark](docs/screenshots/12b-tv-alias-checkmark.jpg) |

| Activity — Queue | Activity — Library (spaced segments) |
|---|---|
| ![Activity queue](docs/screenshots/18-activity-queue.jpg) | ![Activity library movies](docs/screenshots/20-library-movies.jpg) |

| Activity — Schedule |
|---|
| ![Activity schedule](docs/screenshots/19-activity-schedule.jpg) |

| Server drill-down — movie file | Library — TV shows with seasons expanded |
|---|---|
| ![Server detail movie](docs/screenshots/21-server-detail-movie.jpg) | ![Library TV seasons](docs/screenshots/23-library-tv-seasons.jpg) |

| Settings (both servers connected) |
|---|
| ![Settings](docs/screenshots/08-settings-connected.jpg) |

Dark mode on iPhone Duo unfolded — centred column, native trailing rail, and the **New only** chip beside sort/refresh. Note the back button in the rail on the detail screen, the ✓ on Jumanji (already in Radarr), and Harry Potter's ✓ learned from its Sonarr alias:

| Movies | TV Shows | Search | Detail (system back in the rail) |
|---|---|---|---|
| ![Duo dark movies](docs/screenshots/25-duo-dark-movies.jpg) | ![Duo dark TV](docs/screenshots/27-duo-dark-tv.jpg) | ![Duo dark search](docs/screenshots/24-duo-dark-search.jpg) | ![Duo dark detail](docs/screenshots/26-duo-dark-detail.jpg) |

## How it works

```
SwiftUI app ──┬──> rottentomatoes.com (scraped on-device, 12h disk cache)
              ├──> Sonarr  /api/v3  (X-Api-Key)  → TV shows
              └──> Radarr  /api/v3  (X-Api-Key)  → movies
```

### Rotten Tomatoes (no official public API)

| Need | Request | Parsed from |
|---|---|---|
| Browse lists | `GET /cnapi/browse/{list}/{filters}?page=N&after={endCursor}` | JSON — 30 items/page: title, mediaUrl, releaseDateText, criticsScore, audienceScore, posterUri, pageInfo |
| Search | `GET /search?search={q}` | `<search-page-media-row>` elements. Movie rows use hyphenated attributes (`release-year`, `tomatometer-score`); TV rows use un-hyphenated ones (`startyear`, `tomatometerscore`) |
| Title detail | `GET /m/{slug}` or `/tv/{slug}` | JSON-LD (`Movie` / `TVSeries`: name, dateCreated, contentRating, genre, actor, director, aggregateRating) + hero `media-scorecard` slots (`critics-score`, `critics-reviews`, `audience-score`, `audience-reviews`, `certified="true"`) + `data-qa="synopsis-value"` + Runtime item + `<script id="media-hero-json">` → `content.primaryVideo` (title, runtime, `publicId`) |
| Trailer | `GET https://link.theplatform.com/s/NGweTC/media/{publicId}?formats=M3U+none` | 302 → clear Akamai HLS `.m3u8`; played by `AVPlayer` in `TrailerPlayerView` (RT's Fandango/MPX account id is read from the page, default `NGweTC`). Titles with an empty `primaryVideo` stub show no trailer button. |

- Browse lists: `movies_in_theaters`, `movies_at_home`, `movies_coming_soon`, `tv_series_browse` with filters `sort:popular`, `sort:newest`.
- **No external ids on RT** — matching happens through Sonarr's `series/lookup?term=` (TVDB) and Radarr's `movie/lookup?term=` (TMDB).
- TV browse labels are "Latest Episode: Dec 25" (not a year), so list quick-adds match on title alone and fall back to the picker when several same-title shows exist. Movie release labels like "Re-releasing Jan 02, 2027" are treated as tie-breakers only — a single exact-title candidate still matches.
- Search results only expose a Tomatometer score, so search rows show one chip; the detail screen has both.

### Sonarr / Radarr (v3 API)

- `GET /api/v3/system/status`, `/qualityprofile`, `/rootfolder` — connection test and picker options.
- `GET /api/v3/series` — the Sonarr library: every series with `seasons[].statistics` (`episodeFileCount`, `episodeCount`, `totalEpisodeCount`), overall `statistics`, and optional `originalTitle` / `alternateTitles` when the server reports them.
- `GET /api/v3/movie` — the Radarr library: every movie with `hasFile`, `movieFileId`, `sizeOnDisk`, `monitored`, `status`, and `originalTitle` / `alternateTitles` (TMDB alternate titles) when present.
- `GET /api/v3/series/lookup?term=` / `GET /api/v3/movie/lookup?term=` — lookup.
- `POST /api/v3/series` / `POST /api/v3/movie` — posts the selected lookup object with `qualityProfileId`, `rootFolderPath`, `monitored`, and:
  - Sonarr: `seasonFolder`, `addOptions: {monitor, searchForMissingEpisodes, ignoreEpisodesWithFiles, ignoreEpisodesWithoutFiles}`
  - Radarr: `minimumAvailability`, `addOptions: {searchForMovie}`
- `GET /api/v3/episode?seriesId=` — every episode of a series (`seasonNumber`, `episodeNumber`, `title`, `airDateUtc`, `hasFile`, `monitored`, `episodeFileId`).
- `GET /api/v3/episodefile?seriesId=` — the files on disk for a series (`relativePath`, `path`, `size`, `dateAdded`, `quality.quality.name`, `mediaInfo{videoCodec, audioCodec, audioChannels, subtitles, videoBitDepth, …}`, `releaseGroup`).
- `GET /api/v3/moviefile?movieId=` — the movie file with the same detail shape.
- `GET /api/v3/queue/details` — active downloads for both apps (Sonarr: `includeSeries`, `includeEpisodes`, `includeUnknownSeriesItems`; Radarr: `includeMovie`, `includeUnknownMovieItems`): `status`, `trackedDownloadState`, `size`, `sizeleft`, `timeleft`, `title`, `downloadClient`, `indexer`, nested `series`/`episode`/`movie`.
- `GET /api/v3/calendar?start=YYYY-MM-DD&end=YYYY-MM-DD&unmonitored=false` — Sonarr returns airing episodes (`airDateUtc`, nested `series`), Radarr returns movies with `inCinemas` / `digitalRelease` / `physicalRelease` (date-only values, treated as calendar days in the device timezone). The app asks for today → +60 days.
- A lookup result with a non-zero `id` means the title is already in the library; the app also enriches candidates from the synced library by TVDB/TMDB id, so already-added titles are recognised even when lookup returns several candidates.
- Library cache (`Application Support/RTarr/library-cache.json`): the synced series/movie arrays (with their alternate titles) plus learned **aliases** (`titleKey`, `kind`, `rtYear`, `libraryID`). Aliases are written whenever a detail lookup / picker confirms a library item for an RT title, pruned when that library item disappears, and matched with RT-year ±1 compatibility so remakes never inherit each other's checkmark.
- API keys live in the Keychain; URLs and defaults in `UserDefaults`. Plain HTTP is allowed (Info.plist ATS) so LAN / Tailscale / reverse-proxy hosts work; HTTPS hostnames (Cloudflare Tunnel) work too.

## Project layout

```
project.yml                 XcodeGen spec (RTarr, RTarrTests, RTarrUITests)
RTarr/
  App/RTarrApp.swift
  Models/                   RTModels, ArrModels (browse/search/detail + candidates/payload types)
  Services/
    RottenTomatoesClient.swift   browse/search/detail HTTP + cache
    RTHTMLParser.swift           JSON-LD, search rows, scorecard, synopsis parsing
    ResponseCache.swift          12h disk cache (CryptoKit-keyed files)
    LibraryCache.swift           Library cache snapshot (Application Support) + LibraryIndex (pre-indexed titles/original/alternate titles/year/aliases) + LibraryMatcher
    ArrClient.swift              Sonarr/Radarr HTTP client, candidate mapping, add payloads
    MatchResolver.swift          title normalization, exact/year matching, ranking
    Keychain.swift
  Stores/
    SettingsStore.swift          persisted settings + defaults (UserDefaults + Keychain)
    AppModel.swift               connections, add flow, added/busy state, snackbars, picker
  Views/
    RootView.swift               TabView (Movies, TV, Search, Activity, Settings) + snackbar overlay + match picker sheet
    Browse/BrowseScreen.swift    Movies/TV lists, paging, sort menu, New only filter
    Search/SearchScreen.swift
    Activity/ActivityScreen.swift  Queue + Schedule segments (polls queue, calendar fetch, embedded Library)
    Library/LibraryScreen.swift  Synced Radarr/Sonarr library, expandable seasons, drill-down links
    Detail/MediaDetailView.swift MatchCardView.swift LibraryStatusCard.swift ServerDetailView.swift TrailerPlayerView.swift
    MatchPickerSheet.swift
    Settings/SettingsView.swift ServiceSettingsView.swift
    Components/                  MediaRow, ScoreViews, PosterArtView, QuickAddButton, RTSegmentedControl, SnackbarView, ServiceViews
  Theme/Theme.swift
  Resources/Assets.xcassets, Info.plist (generated by XcodeGen)
RTarrTests/                 45 unit tests + captured RT fixtures (incl. LibraryIndex/LibraryMatcher + LibraryCache tests, trailer parsing)
RTarrUITests/               End-to-end flow against live RT + mock *arr server
tools/mock_arr_server.py    Fake Sonarr/Radarr v3 API on 127.0.0.1:8787
scripts/generate.sh         Loads .env.local (signing team) + runs `xcodegen generate`
scripts/uitest.sh           Starts the mock server, runs all tests, exports screenshots
design/                     HTML design mockups (Direction B chosen)
```

## Run it

Requirements: Xcode 27+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
./scripts/generate.sh         # runs `xcodegen generate` (loads .env.local if present)
open RTarr.xcodeproj          # pick an iPhone simulator and Run
```

`RTarr.xcodeproj` is generated from `project.yml` and gitignored — regenerate it after pulling changes. Simulator builds need no signing. For an **on-device** build, set your Apple Developer team locally in a gitignored `.env.local` (never commit it):

```bash
echo 'RTARR_TEAM_ID=XXXXXXXXXX' > .env.local
./scripts/generate.sh         # bakes your team into the generated project
```

or pick your team once under *Signing & Capabilities* in Xcode.

In the app: **Settings → Sonarr / Radarr**, enter base URL (e.g. `http://sonarr.home:8989`, or `http://100.x.y.z:8989` over Tailscale) and the API key from Settings → General → Security, then **Test Connection**. On success the quality profiles and root folders load and the first ones are selected as defaults.

### Tests

```bash
# unit tests only
xcodebuild test -project RTarr.xcodeproj -scheme RTarr \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:RTarrTests

# unit + end-to-end UI test (starts tools/mock_arr_server.py itself, exports screenshots)
scripts/uitest.sh
```

The UI test uses the `-rtarrResetSettings` launch argument (clears saved settings + Keychain keys) and connects the app to the mock server at `http://127.0.0.1:8787/radarr` and `/sonarr`. It exercises: browse Movies/TV, search, unconfigured detail, connecting both servers, quick-add success, ambiguous lookup → match picker → add, the **New only** filter (added movie disappears, returns when toggled off), TV quick-add, a differently named Sonarr show (RT "Harry Potter and the Philosopher's Stone" vs "Harry Potter") showing **Already in Sonarr** on detail and ✓ in the list after a cold relaunch, detail auto-match + quality profile choice → added, trailer playback (full-screen player opens, plays, closes), the **On your server** card for the freshly added movie, an already-in-library show with season/episode counts, **server drill-down** (Severance episodes → expand S1E1 → file facts + name), **Activity → Queue** (Radarr + Sonarr downloads), **Schedule** (upcoming episode + movie releases by day), **Library → movie drill-down** (Dune: Part Two file card) and the TV season expansion. It passes on both an iPhone 18 Pro and an iPhone Duo (unfolded, dark mode) simulator.

- `SIM_NAME=… scripts/uitest.sh` picks the simulator by name (default `iPhone 18 Pro`). A dedicated `RTarr-18Pro` simulator is handy if the shared one is busy: `xcrun simctl create RTarr-18Pro com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro com.apple.CoreSimulator.SimRuntime.iOS-27-2`.
- The UI test also asserts that **Spider-Man: Brand New Day** in the At Home list already shows ✓ from the synced library cache before any detail screen is opened, and the mock log confirms opening the already-added Severance detail made **no** Sonarr lookup request (only the expected lookups: the three quick-adds, the Harry Potter title-mismatch detail, and Inception's detail preview).
- Trailer parsing is covered by fixture tests on the captured Inception and Severance pages (title, runtime, MPX `publicId` → `link.theplatform.com ...?formats=M3U+none`, thumbnail) plus an empty-`primaryVideo` stub case; the UI test opens the trailer from Inception's detail and screenshots it actually playing.
- Quality profiles are covered end-to-end: the match picker sheet shows a Quality profile row defaulting to `HD-1080p`; on the Inception detail the test opens the Quality menu, picks `Ultra-HD`, adds, and sees `Ultra-HD` on the added card. The mock log confirms `qualityProfileId: 2` for that POST while the one-tap quick-adds used the Settings default `1`.
- On the Duo use `SIM_NAME="iPhone Duo" scripts/uitest.sh`; take screenshots with `xcrun simctl io <udid> screenshot --display LCD-1` (`XCUIScreen` captures come out black there). On the Duo's wide layout, a centre tap on an embedded Library row can land in the system rail/hinge zone — the UI test taps the row's leading edge, and `tapBack` taps the nav-bar back button on iPhone or the standalone `BackButton` (the Duo rail back control) on the Duo.

Other launch arguments for tests/screenshots: `-rtarrResetSettings`, `-rtarrStartTab movies|tv|search|activity|settings`.

## Notes

- Personal, sideloaded use only. Rotten Tomatoes' terms prohibit scraping and its scores/logos are trademarks — don't ship this to the App Store.
- RT markup can change; `RTHTMLParser` is covered by fixture tests, and `ResponseCache` keeps the last good pages for 12 hours. Pull-to-refresh bypasses the cache.
- Posters are loaded from RT's image CDN; placeholder gradient art is shown while loading, when a poster is missing, and for lookup candidates.
