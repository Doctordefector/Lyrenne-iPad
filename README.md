# Lyrenne for iPad and iPhone

A personal, sideloaded iPad and iPhone port of [Lyrenne](https://github.com/Doctordefector/Lyrenne), the
YouTube Music desktop player. SwiftUI + AVPlayer, built with [xtool](https://github.com/xtool-org/xtool).

Ported from Lyrenne `81ac0ac` (2026-10-25).

Made by Andrei ([Doctordefector](https://github.com/Doctordefector)) with love <3

## What it does

- Home: YouTube Music's feed (your own when signed in): Quick picks, mixes, new releases
- Search songs, videos, albums, artists or playlists, with YouTube's suggestions while typing and
  your recent searches. Tap a song to play it and everything below it
- Artist pages (top songs, albums, singles, related artists) and album pages; tap the artist
  under Now Playing, or long-press a song for Go to artist / Go to album
- Library tab: sign in with Google, then your Liked songs and playlists (Play, Shuffle, Download all)
- Playlist covers: on one of your playlists, ⋯ > Change cover, pick a picture, drag and pinch it into the square.
  It goes to YouTube, so your other devices show it too. Remove cover goes back to the one made from the songs
- Downloads (top of Library, signed in or not): songs kept for offline listening; downloaded songs always play from disk. They
  are also in the Files app under **On My iPad > Lyrenne** as `Artist - Title [id].m4a` (the id is
  how the app finds them; deleting one there removes the download)
- Mix (the gold Mix pill on Home): 40 songs on demand, part ones you know and have not heard lately,
  part ones you have never played. Pick Familiar, Balanced or Discover, then Play, Another, or
  Save as playlist (signed in, it lands on YouTube and so on your other devices)
- Count plays on YouTube (Settings, the lyre at the top of the rail; off until you switch it on): songs you finish here
  join your YouTube Music history, so recommendations and mixes see the iPad as well as the phone
- Autoplay (off until you switch it on, in Settings or the queue): when the queue runs out, YouTube Music's radio for the
  last song carries on. Off, a playlist ends where it ends
- Queue (the Up next card under the lyrics, or the third column on a 13" iPad in landscape): jump to, swipe to remove. Long-press any song: Play next, Add to queue, Download
- Shuffle the whole list, songs before the playing one too; it stays on until you switch it off, which puts the list
  back in order. Repeat all or repeat one
- Lyrics from BetterLyrics, LrcLib, KuGou and YouTube: the best timed ones win, plain lyrics when that's all there is. Tap a line to seek. Found lyrics are kept, each source can be switched off in Settings, and the arrow in full-screen lyrics looks a song up again
- Full-screen lyrics (tap the lyrics card or the cover), word by word when the provider times words. Lyrics tools in its top bar: move a song's lyrics earlier or later (timer), show how
  Japanese, Korean, Chinese, Cyrillic and other scripts read under each line (on by default), and
  edit or write a song's lyrics (LRC or plain). All three are kept per song, as on desktop
- Keeps playing in the background and with the screen locked; lock screen / Control Center controls with artwork
- Listen Together (guest): join a room started in desktop or Android Lyrenne with its code; the
  host's songs, play/pause and seeks follow here. Hosting from the iPad is not built
- iPad and iPhone, iOS 17 or newer. An iPhone gets the narrow layout (bottom bar, floating mini player, the player as a sheet), upright only.
  The Lyrenne look (`docs/LYRENNE_LOOK.md`, shared with Android): a rail, browsing, and
  Now Playing as a permanent pane over a backdrop tinted by the cover; a bottom bar and floating mini
  player on an iPhone and in narrow splits. The cover's colours glow softly behind every page and swell with the music; still while paused, in Low Power Mode and under Reduce Motion. Bronze and gold, Plus Jakarta Sans (SIL OFL, `Sources/Lyrenne/Resources/Fonts`)

Left out on purpose: Discord, Last.fm, hosting a Listen Together room, equalizer, crossfade.

## Layout

| Path | What |
|------|------|
| `Sources/LyrenneCore/` | Foundation only, no UI, builds on Linux too. `InnerTube.swift` (search, radio, stream URLs), `Browse.swift` (home, artist pages, search filters, suggestions), `Account.swift` (signed-in calls, session refresh), `Downloads.swift` (fetching audio, offline files), `Lyrics.swift` (the lyrics sources and their formats), `LyricsSource.swift` (which answer wins, the kept lyrics), `QueueRules.swift` (the queue's order under shuffle), `Loudness.swift` (how strongly a song plays, moment by moment), `Romanize.swift` (romanized lyrics: the system's Japanese tokenizer and transliteration, Korean by hand), `ListenTogether.swift` (guest client, hand-rolled protobuf for desktop's `listentogether.proto`), `PlayReport.swift` (what counts as a listen, and reporting one to YouTube), `Mix.swift` (the pure mix builder), `MixMaker.swift` (what a mix is made from, saving it, and the log of songs heard here) |
| `Sources/Lyrenne/` | The app: `Glow.swift` (the glow behind every page and in the glass over it, and the reader behind `LoudnessCurve`), `Player.swift` (queue, AVPlayer, lock screen), `Library.swift` (sign-in, Keychain, library, playlists), `LyricsTweaks.swift` (per-song lyrics timing and edits, in UserDefaults), `DownloadsView.swift`, `TogetherView.swift` (Listen Together room), `Browse.swift` (home, shelves, artist page), `MixView.swift` (the Mix sheet), `LyrenneApp.swift` (layout, search, now playing, lyrics). Every file that needs UIKit is wrapped in `#if canImport(UIKit)`, so off iOS the target is empty and `swift test` can build the package; a new app file needs the same two lines |
| `Sources/lyrenne-check/` | Live end-to-end check of the core: search, radio, lyrics, per-client stream report, download, 500-song playlist paging, the player script's signature timestamp, a signed-out mix; with `LYRENNE_COOKIE` set, the library, the account's history and a mix from it too |
| `Tests/LyrenneCoreTests/` | `swift test`: the rules of Mix, shuffle, stream retries and counting plays, offline, with YouTube stood in for. Runs on Linux and on CI's Mac |
| `Info.plist` | Merged by xtool: iPhone and iPad, iPhone upright only, launch screen (without it an iPhone letterboxes the app), background audio |
| `Resources/AppIcon.png` | App icon, desktop's lyre (`icon-small.svg`) full-bleed at 1024 px |
| `.github/workflows/ipa.yml` | Builds the unsigned `.ipa`, and runs the app on iPad and iPhone 15 Pro simulators with screenshots |

## Sign-in

Google's sign-in page in a web view, the same flow as upstream Android. The resulting cookie is
kept in the Keychain. Google rotates session cookies and a stored copy dies within weeks unless the
rotated ones are folded back, so every launch loads music.youtube.com with it, reads `LOGGED_IN`, and
merges the new cookies (desktop's `AuthManager.refreshSession`). An expired session says so and asks
you to sign in again; being offline keeps the login.

## Playlist edits (December 2026)

- Since December 2026 YouTube answers `400 INVALID_ARGUMENT` to playlist edits that carry `onBehalfOfUser` for an
  ordinary account. `InnerTube.post` sends the field until it is refused once, then leaves it out (desktop's
  `onBehalfOfUserRejected`); a brand account may still need it.
- A cover is three requests (`setCover`): start an upload, send the JPEG, then name it in an edit. `imageKey` is required.
- Your own playlists come with YouTube's Suggestions under them. `songList` keeps those out of the song list.

## Streams (October 2026)

- Most clients now hand out URLs that serve only the first MiB without a PO token (which needs
  BotGuard, not available here). Desktop's **VISIONOS** client still gets whole-file URLs, so it is
  tried first, with `visitorData` sent like desktop. The check before using a URL probes the file's
  **last** byte; desktop's first-byte check passes the truncated URLs.
- YouTube can turn on a visitor id (seen 2026-12-31): VISIONOS then answers `400 FAILED_PRECONDITION` to every song, and
  the IOS client's URLs are refused more often than not. Streams have a signed-out visitor of their own
  (`StreamVisitor`), replaced as soon as that happens; before, one bad id broke songs until the app was relaunched.
- Age-limited songs are refused to every client used here; the player says so.
- googlevideo also refuses (403) a plain GET, open-ended Ranges and any Range over 1 MiB. AVPlayer
  streams with open-ended Ranges, so the app fetches each song in 1 MiB ranges, in parallel (~0.3 s
  for a 6 MB song), and plays the file. Downloads use the same fetch.
- Web clients need YouTube's JS signature deobfuscation (NewPipe), which has no iOS port.

When playback breaks: run `swift run lyrenne-check` and read its `client ...` lines, then compare
`streamClients` in `InnerTube.swift` with desktop's `YouTubeClient.kt` / `ContentAwareFallbackStrategy.kt`.
The app's error under the player also lists each client's reason.

## Mix, and counting plays on YouTube

Ported from desktop on 2026-11-28 (`mix/MixBuilder.kt`, `mix/MixMaker.kt`, `ui/mix/MixDialog.kt`,
`sync/PlayReporter.kt`); desktop's `CLAUDE.md` has the reasons at length. Mix answers "my playlist
is repetitive and I do not know what to play", which a most-played list does not.

- **The account's YouTube history is the sync between devices.** There is no Lyrenne server. A play
  on the phone reaches the iPad only through `InnerTube.history()` (browse `FEmusic_history`), and
  a play here reaches the phone's recommendations only if it is reported (below). That history
  lists each song once, at its latest play, about 200 songs deep, with no counts and no dates.
- **`MixBuilder` is pure** (songs, clock and dice come in) and `MixBuilderTests` pins the rules
  desktop's test pins: a known song qualifies when liked or played twice; its weight is how well
  liked it is times how long it has rested; anything heard here in the last three days, or among
  the newest 40 of the account's history, waits until nothing rested is left; at most two songs
  per artist; one upload per recording; new songs are spaced through the known ones and the mix
  opens on a known song.
- **Known songs without old play counts.** Desktop reads years of plays from its database; the
  iPad kept no play history before Mix. So a liked song is a favourite outright, every listen
  finished here since then counts one play (`HeardLog`, below), and being in the account's history
  adds one. On a fresh install the known half is therefore the liked songs, and it widens to
  unliked songs once they are played twice here, or once here and once anywhere else.
- **`HeardLog`** (`Application Support/heard.json`) is what this iPad remembers hearing: each song
  finished here, when, and how often, newest first, at most 500. It stays on the iPad and feeds
  Mix only. It is written whether or not plays are counted on YouTube.
- **New songs come from YouTube's radio** (`RDAMVM<id>`) of up to six of the listener's own songs,
  half picked from the last three weeks of listening here. One song is taken from each radio in
  turn, sampled from a window rather than the top, because the top of every radio is the same hits.
  Anything already liked, heard here or in the account's history is dropped, and so is what the
  last three mixes used, which is what makes Another give another.
- **A mix costs a fixed, small number of requests**, all ones the web player makes itself: one
  history page (kept ten minutes) and at most six radios, three at a time. Nothing runs unless
  the Mix button is pressed. Blend is the only choice: Familiar, Balanced, Discover (20, 50, 80
  percent new).
- **Save as playlist** makes a private playlist on YouTube (`createPlaylist`), then adds the songs
  one at a time, in order, like desktop's playlist import. Signed out there is nowhere to save to.
- **Play outlives the sheet**, and so do building and saving: `MixStore` owns those tasks, so
  closing the sheet does not cancel a save half way up to YouTube.

### Counting plays on YouTube (`PlayReport.swift`)

`PlayReporter` makes the request the YouTube Music web player makes for every song: read
`playbackTracking.videostatsPlaybackUrl.baseUrl` from a signed-in WEB_REMIX player response and GET
it with `c=WEB_REMIX`, a random 16-character `cpn` and `ver=2` added.

It writes to somebody's Google account, so it is deliberately tame. Do not loosen these:

- **Off until switched on** (`reportPlaysToYouTube` in UserDefaults; in Settings, and offered
  once in the Mix sheet). Only while signed in. Podcast episodes are not reported.
- **A real listen only**: half the song or four minutes heard, counted by `ListenTracker` from
  position that advanced by playing. A seek adds nothing, a pause stops the count, a song under
  30 s never counts, and skipping through a queue reports nothing.
- **One try, no queue.** A report that fails (offline, a refusal, no tracking address) is dropped.
  Nothing is stored to send later: a batch of old plays arriving at once is what does not look
  like a person listening.
- **Nothing from the past.** Plays from before the switch are never sent, and `HeardLog` must
  never be replayed into YouTube.
- **`ReportGate`**: at most 40 an hour and never two within 15 s, a fuse against a bug upstream.
- **The cookie goes to youtube.com only**: a tracking address that is not https at youtube.com is
  not requested at all.

One thing the iPad has to do that desktop gets from NewPipe: a WEB_REMIX player request without the
player script's **signature timestamp** is answered UNPLAYABLE ("The page needs to be reloaded")
with no `playbackTracking`. `InnerTube.signatureTimestamp()` reads it from YouTube's player script
(`iframe_api` names the script, one pattern finds the number; no JavaScript is run), signed out,
and keeps it six hours. If reports stop arriving, that is the first thing to check:
`swift run lyrenne-check` prints it.

`PlayReportTests` pins every rule above with YouTube stood in for. Against the real thing:
`LYRENNE_COOKIE=... swift run lyrenne-check` reads the history, asks for a tracking address and
builds a mix from the library (reads only); adding `LYRENNE_REPORT=1` also reports one play and
checks it tops the history. That last one writes to the account, so it is off unless asked for.

## Listen Together

Same server (`wss://metroserverx.meowery.eu/ws`) and messages as desktop's `listentogether/`.
The iPad only joins: it sends `join_room`, follows `sync_playback` / `sync_state`, and sends
`buffer_ready` once the host's song has loaded so the host can start everyone together.
`lyrenne-check` decodes a sample message and, on macOS, joins a made-up room and expects the
server's "Room not found" (Linux Foundation has no WebSockets, so that part is skipped there).

## The glow

`GlowBackground` draws the cover's hues as three slow lights. Every page, the rail, the tab bar and the player card draw
their own part of that one glow (positions are the window's), over a solid page colour, with their tint on top. That is what
makes the bars look like frosted glass without blurring anything, and why a list under the card never shows through.

- **The music comes from the file, not from a tap on the audio.** Songs always play from a file here, so `LoudnessReader` decodes it
  once, at utility priority, the first time something on screen asks, into 30 numbers a second (`LoudnessCurve`). Drawing then
  looks one up by position. A song heard with the screen off is never read. Over 20 minutes: a slow breath instead.
- **One clock** (`Glow`), stepped by whoever draws, 15 frames a second for pages and 30 for the player. Nothing runs while paused,
  in the background, in Low Power Mode, under Reduce Motion, or behind the player and the lyrics.
- Text over it holds 4.5:1 for any cover: the numbers are Android's, whose `GlowContrastTest` checks them.

## CI and the simulator

YouTube answers every client from GitHub's runners with "Sign in to confirm you're not a bot"
(datacenter IPs), so on CI streams fail by design, while the same code plays from a home connection.
The simulator job therefore proves playback offline: it places a spoken test tone in the app's
Downloads and plays it. Screenshots are uploaded as the `simulator-screenshots` artifact.

The `tests` job runs `swift test` on the Mac. The simulator job also opens Mix (`LYRENNE_MIX=Balanced`)
over a dozen songs written into `heard.json` as heard a month ago, and screenshots the sheet as
`5-mix.png`. That run is signed out, so nothing in CI ever reports a play or touches an account.

## Getting the .ipa (no Mac needed)

The repo is <https://github.com/Doctordefector/Lyrenne-iPad>. The **Build IPA** workflow runs on every push (or by hand from
the Actions tab) and uploads `Lyrenne-iPad` as an artifact; unzip it to get `Lyrenne.ipa`.

## Installing on the iPad

**With SideStore or AltStore:** add this source, then install Lyrenne from it and get updates there:

```
https://raw.githubusercontent.com/Doctordefector/Lyrenne-iPad/main/source.json
```

**With Sideloadly on Windows:**

The .ipa is unsigned; sideloading tools sign it with a free Apple ID (create one at
<https://account.apple.com>, no Apple hardware needed).

1. On Windows, install [iTunes](https://www.apple.com/itunes/) (the non-Store version) and [Sideloadly](https://sideloadly.io).
2. Plug in the iPad, trust the computer, drag `Lyrenne.ipa` into Sideloadly, enter the Apple ID, Start.
3. On the iPad: Settings → General → VPN & Device Management → trust your Apple ID.
   On iPadOS 16+, also turn on Settings → Privacy & Security → Developer Mode.

With a free Apple ID the app expires after 7 days; re-run Sideloadly (it can auto-refresh over Wi-Fi).

## Working from more than one PC

Everything lives in two GitHub repos; nothing machine-specific is committed. The same layout on
every machine (Windows, Linux or Mac) keeps the relative links between them working:

```bash
git clone https://github.com/Doctordefector/Lyrenne       XTool/Windows-Linux/Lyrenne
git clone https://github.com/Doctordefector/Lyrenne-iPad  XTool/iOS/Lyrenne-iPad
```

Pull in both before starting, push before switching machines. `.gitattributes` keeps line endings
LF everywhere, so a checkout on Windows also builds from WSL. The WSL toolchain disk and `xtool/`
(build output, CI screenshots) are per machine and not in git.

## Developing on Windows (WSL)

Optional: CI builds the .ipa. Locally, a WSL distro runs the core check on Linux. Set one up per
machine (on this PC its disk lives at `XTool/iOS/toolchain-wsl/`):

1. `wsl --install -d Ubuntu-24.04`
2. In it: [swiftly](https://www.swift.org/install/linux/) for Swift 6.x; for xtool, the AppImage
   from [xtool releases](https://github.com/xtool-org/xtool/releases) at `/usr/local/bin/xtool`
   (needs `libfuse2t64`); for an iPad over USB, `usbmuxd libimobiledevice-utils`.
3. Only to build or install from Windows without CI (`xtool dev`): download Xcode.xip under a free
   Apple ID from <https://developer.apple.com/download/all/?q=Xcode>, then `xtool setup`, choose
   Password, and give the .xip's path. For USB, [usbipd-win](https://learn.microsoft.com/en-us/windows/wsl/connect-usb)
   `bind`/`attach` the iPad; on `AFCClient.Error.muxError` see
   <https://github.com/xtool-org/xtool/issues/19#issuecomment-2898986718>.

Linux Foundation has no WebSockets, so the Listen Together part of the check only runs on macOS (CI).
Swift UI code can't be compiled on Linux; `swiftc -parse Sources/Lyrenne/*.swift` catches syntax
errors, and CI's simulator screenshots show the result.

```bash
wsl -d Ubuntu-24.04
cd "/mnt/s/Dev/XTool/iOS/Lyrenne-iPad"
swift run lyrenne-check   # live check of the core, on Linux, no SDK needed
swift test                # the rules of Mix, shuffle, stream retries and counting plays, offline
```
