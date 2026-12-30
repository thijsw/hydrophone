# CLAUDE.md

Hydrophone: native macOS (14+) music player for OpenSubsonic/Navidrome servers.
Swift 6 (strict concurrency), SwiftUI + AppKit track table, streaming-only.
iTunes 12's interaction patterns in a look of its own (`UI/Theme.swift`).

Deliberately out of scope: offline downloads, smart playlists, multiple
servers, tag editing, a direct Last.fm client (the server relays scrobbles).

## Build / test

```sh
xcodebuild -project Hydrophone.xcodeproj -scheme Hydrophone \
  -destination 'platform=macOS' build CODE_SIGNING_ALLOWED=NO   # or: test
swiftlint   # config in .swiftlint.yml; must pass clean
```

- Baseline: zero compiler warnings, zero SwiftLint violations. New files are
  picked up automatically (synchronized groups).
- Tests are hermetic. `LiveDecodeTests` and `LivePlaybackTests` (real engine,
  muted) need a server: set `TEST_RUNNER_HYDROPHONE_HOST/USER/PASS`.
- CI runs the suite and builds the iPhone app on pushes to `main` and on pull
  requests.
- DEBUG only: `HYDROPHONE_SCREENSHOT_SERVER/USER/PASS` runs the app against
  another server without touching the Keychain; `HYDROPHONE_SCREENSHOT_FRESH=1`
  starts unconfigured.

## iOS app

- Target `HydrophoneiOS` (iOS 17+): `HydrophoneiOS/` plus what both apps share:
  the `Models`, `Networking`, `Playback`, `Services`, `UI/Shared` and
  `Resources/Fonts` folders of `Hydrophone/`. The rest of `UI/` and `App/` are
  Mac only.
- `Session` wires the services and models for both apps. CarPlay (planned) can
  launch the app without a window, so whatever it needs belongs there or in a
  model, never in a view.
- `Router` holds the tab and its open pages; open a page from a menu or the
  player with `router.show(_:)`. `TabPage` lists what can be opened.
- Bare symbols are buttons with `SymbolButtonStyle`: a `.frame` or
  `.contentShape` around a button doesn't take taps.
- Mobile data has its own streaming quality (`TranscodePrefs.Network`).
- Sign-in in the simulator needs a signed build (`CODE_SIGN_IDENTITY=-`), or the
  Keychain refuses.
- Shared code must compile for both: wrap Core Audio devices and AppKit in
  `#if os(macOS)`, use `PlatformTypes.swift` for images and colors.
- The system picks the output; `AudioSession` claims it and reports calls and
  unplugged headphones.

## House rules

- **Zero third-party dependencies** — Apple frameworks only.
- Credentials live in the Keychain; never in logs or commits. Request URLs
  carry the login, so server traffic uses `URLSession.uncached`, never
  `.shared`/`.default` (those write URLs to disk).
- Views talk to models, models to services; views never import AVFoundation,
  MediaPlayer or URLSession. `PlayerModel` is the only source of playback state.
- Live-verify player behavior against a real server before claiming done
  (`demo.navidrome.org`, demo/demo).
- Guard macOS 15+/26 APIs with `#available`. macOS 14 is compile-verified only.

## Playback engine

- One player node, one timeline format; tracks are scheduled back to back,
  which is what makes it gapless. Crossfade would need a second node.
- Pull model: the engine emits `.wantNext`, `PlayerModel` answers with
  `enqueueNext`/`enqueueNoMore`. The node can't unschedule, so a follower is
  held until ~5 s before the boundary; `HandoffLedger` + `invalidateNext()`
  handle queue edits before that.
- Read-ahead is capped at 8–15 s, counting frames *decoded*, not scheduled.
  Parse in 64 KB slices, or a coalesced chunk blows past the cap.
- Never create AVFoundation buffers inside the AudioFileStream packet callback:
  it corrupts the FLAC parser. Copy bytes there, convert afterwards.
- Decode with the C `AudioConverter` (`PacketDecoder`); `AVAudioConverter`
  rejects ALAC. Linear PCM is the exception.
- The parser never delivers FLAC's last frame (`FlacFrameTail` recovers it).
- Merge decoder output into ~1 s buffers; many tiny ones starve the IO thread.
- The server ignores `timeOffset` for original files, so seeking streams from 0
  and discards. Transcoded streams do use it.
- Route/config changes rebuild the engine and hard-restart at the playhead; a
  live device swap silently wedges it. The config-change notifications this
  provokes are ignored for 1 s. A vanished pinned device sends none, hence the
  separate device-list listener.
- AirPlay devices: never set the nominal sample rate (fixed network clock).
- When paused or finished, pause the *engine*, not just the node, or
  coreaudiod keeps the Mac awake.

## UI

- No tap gestures or `.contentShape` on `List` rows: they kill drag reordering
  (Up Next) and row selection (sidebar, hence `ListReselectMonitor`).
- `Theme.swift` colors and Geist are for content; the frame (sidebar, toolbar,
  menus, Settings) keeps system fonts, materials and the accent. `pulse` (green)
  means "playing" and nothing else.
- The queue panel is NOT `.inspector` and lives inside the detail column;
  otherwise toggling it shoves the split view and toolbar around.
  Its header is a title bar accessory (`TitlebarAccessory`), which moves the
  search field over; views under the toolbar don't get clicks.
- Reach under the toolbar with `.background(_:)`, which does so by itself. An
  `ignoresSafeArea` beside the queue relayouts the window on every player tick
  (check CPU while playing: ~3 %).
- The window and its page sit in `FixedMinimum`. Without it, any text that
  changes has AppKit measure every list and page for the window's minimum size.
- No custom toolbar items on the sidebar column: they break the whole toolbar.
- NSToolbar swallows right-clicks on its items — no context menus there.
- The main scene is a single `Window`, not `WindowGroup`: App Review requires
  that it can be reopened from the Window menu.
- `scrollPosition(id:)` restore is one-shot (`Binding.scrollMemory`); a live
  binding makes scrolling snap.

## Server quirks

- There is no "all songs" endpoint: Songs pages through `search3` with an empty
  query, and falls back to a random sample where a server doesn't answer that.
- Every song has its own `coverArt` id for the same album image, so artwork is
  cached per album (`artworkKey`) and per server.
- Reordering a playlist = `createPlaylist` with its `playlistId`.
- `getTopSongs` takes the artist's name, not id. `getPlayQueue`'s `current` is a
  string on Navidrome, a number elsewhere.

## Releasing

- `scripts/publish.sh <version>`: bump → notarized build → tag → GitHub
  Release. The website (`site/`) redeploys itself and stamps the version.
  Afterwards: hand-write the release notes (`gh release edit`), add a website
  changelog entry, and sync README.md's feature list.
- `scripts/release.sh app-store` archives and uploads to App Store Connect
  (app ID 6795956982).
- App Store screenshots must show only artwork we have rights to (an earlier
  set was rejected). Review notes use the Navidrome demo server.
- Icon masters: `docs/assets/AppIcon.svg`, and `AppIcon-small.svg` for 64 px and
  below. Keep the PNG corners transparent.
