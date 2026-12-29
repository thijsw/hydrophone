<div align="center">

# Hydrophone

**A macOS music player for OpenSubsonic and Navidrome servers.**

![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-blue)
![Swift](https://img.shields.io/badge/Swift-6.2-orange)
![Frameworks](https://img.shields.io/badge/dependencies-Apple%20frameworks%20only-green)
![Server](https://img.shields.io/badge/server-OpenSubsonic%20%2F%20Navidrome-8A2BE2)
![License](https://img.shields.io/badge/license-MIT-lightgrey)

**[Website](https://hydrophone.app/)** · **[Latest release](https://github.com/thijsw/hydrophone/releases/latest)**

![Hydrophone playing an album, with the queue and the time each song starts beside it](site/assets/app-window.png)

</div>

---

Hydrophone streams music from a self-hosted
[OpenSubsonic](https://opensubsonic.netlify.app/) server. It is developed
against [Navidrome](https://www.navidrome.org/).

## Features

**Playback**

- Gapless playback of FLAC, ALAC, MP3, AAC, WAV and AIFF; the server
  transcodes other formats
- Optional transcoding to Opus, AAC or MP3 with a maximum bitrate
- Switches the output device to each file's sample rate, if the device
  supports it (can be turned off)
- ReplayGain per track or album, with clipping protection
- Output device selection in the player bar, including AirPlay; returns to a USB
  DAC when it is reconnected

**Library**

- Home: recently played, recently added and most played
- Songs: the whole library in one sortable list, with filters for genre, artist
  and album
- Albums, with filters for genre and decade; artist pages with top songs,
  biography and similar artists
- Quick Search (⌘K): find, play, queue or open albums, songs, artists and
  playlists, and run commands; ⌘F opens the search page
- Playlists: create, rename, reorder and delete, saved on the server
- Stars for songs and albums
- Radio from a song or artist, Shuffle Library and Shuffle Albums

**Queue and controls**

- Queue panel with the start time of each song; reorder it or save it as a
  playlist
- The queue and position are saved on the server and restored on launch
- Mini player (⇧⌘M), menu bar player, media keys and Control Center
- Scrobbling through the server (can be turned off)

**System**

- Light and dark appearance, keyboard shortcuts, VoiceOver
- Sandboxed, with network access as the only entitlement
- Password or API key sign-in, stored in the Keychain
- Demo server button for trying the app without a server

## Tip: music on the hi-fi, calls on the Mac

Hydrophone can play on a different device than the rest of the Mac. For
example, send the music to a hi-fi system connected over USB, and keep the
MacBook's own speakers and microphone for a Teams call. The music keeps playing
on the hi-fi during the call. System sounds and sound from web pages also stay
on the MacBook, so they don't come through the music.

Click the device name in the player bar to choose the hi-fi, and leave the
sound output in macOS on the MacBook speakers. If the hi-fi is disconnected, the
music moves to the Mac's sound output until it is connected again.

## Requirements

- **macOS 14 Sonoma** or later
- An **OpenSubsonic-compatible server** (Navidrome, Gonic, LMS, Astiga, …)

## Status

In active development. Changes are listed in the
[changelog](https://hydrophone.app/#changelog). Also available on the
[Mac App Store](https://apps.apple.com/app/id6795956982).

Not planned: offline downloads, smart playlists, multiple servers, tag
editing.

## For developers

Swift 6 (strict concurrency), SwiftUI with an AppKit core for the track
table, and **zero third-party dependencies**. Build with Xcode 26, or:

```sh
git clone https://github.com/thijsw/hydrophone.git && cd hydrophone
xcodebuild -project Hydrophone.xcodeproj -scheme Hydrophone \
  -destination 'platform=macOS' build   # or: test
```

[`CLAUDE.md`](CLAUDE.md) lists the design constraints and pitfalls worth
knowing before you change something. The test suite runs hermetically — in CI
on `main` and pull requests ([`tests.yml`](.github/workflows/tests.yml)) — and
an opt-in live suite exercises a real server via `HYDROPHONE_HOST/USER/PASS`
env vars. Releases ship through [`scripts/release.sh`](scripts/release.sh)
(archive → notarize → staple) and [`scripts/publish.sh`](scripts/publish.sh);
the [website](https://hydrophone.app/) redeploys itself from
[`site/`](site/) on every release.

## License

[MIT](LICENSE)
