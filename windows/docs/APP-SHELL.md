# The app shell

`src/Lunalyr.App` (the `Lunalyr.exe` process) hosts `src/Lunalyr.Shell` (its logic, tested with fakes in
`tests/Lunalyr.Shell.Tests`). Milestone 3; the settings window's pages and the tray flyout are milestone 5 (see "Settings window"
and "Tray flyout").

## Build and run

```powershell
dotnet publish src/Lunalyr.App/Lunalyr.App.csproj -c Release -p:Platform=x64
# → artifacts\bin\Lunalyr.App\x64\Release\net10.0-windows10.0.26100.0\win-x64\publish\Lunalyr.exe
Lunalyr.exe --no-playback --no-network --seconds 20 --data $env:TEMP\lunalyr-check
```

Unpackaged, self-contained Windows App SDK (only the WinUI and Foundation packages, not the metapackage), Native
AOT, PerMonitorV2. The published folder is about 74 MB plus a 65 MB `Lunalyr.pdb` that need not ship.

## Command line

| Flag | Meaning |
|---|---|
| `--no-playback` | Turns off every playback command to players and every sound Lunalyr could make, for the whole process. Set first thing in `Main` (`PlaybackGuard.Process`); every GSMTC `Try…Async` refuses while it is set. A second launch can turn it on in the running instance, never off. Use it for every check. |
| `--data <folder>` | Keep settings, logs and caches here instead of `%LOCALAPPDATA%\Lunalyr`. Instances are per data folder, so a test instance never talks to the real one. |
| `--seconds <N>` | Quit cleanly after N seconds. |
| `--log-level <debug\|info\|warn\|error>` | Minimum log level (default `info`). |
| `--settings` | Open the settings window (a second launch does this anyway). |
| `--no-network` | No lyric lookups at all (status "Lyric lookups are off for this run"). The lyric service is still built; only its lookups are refused. For checks, so a launch doesn't send the song playing to lyric services. |
| `--demo` | Follow a silent built-in demo player instead of the system's players (see "Demo mode"). Implies `--no-network` and `--no-playback`; uses `%LOCALAPPDATA%\Lunalyr\Demo` unless `--data` is given. |
| `--settings-page <page>` | Open settings at a page: `general`, `lyric-style`, `readings`, `timing`, `wallpaper`, `covers`, `players`, `performance` or `about` (any part of the page's name); `floating` opens Lyric style at its Floating lyrics section. Implies `--settings`; a second launch forwards it, so checks (and other surfaces) can open a page. |
| `--theme <light\|dark\|system>` | How Lunalyr's own windows look for this run only (for screenshots). Nothing is saved and Windows' setting is never touched; a second launch can change it in the running instance. |
| `--quiet-windows` | For checks while someone works at the PC: the settings window opens without being activated and at the bottom of the z-order, so it never takes the foreground or the keyboard. Capture it with `tools/capture-window.ps1` (PrintWindow). Not forwarded to a running instance. |
| `--lyric-card` | Open the lyric card window once Lunalyr is up (checks; with `--quiet-windows` it opens unactivated at the bottom of the z-order, as the settings window does). Not forwarded to a running instance. |
| `--youtube-search` | Open the Search YouTube window once Lunalyr is up (checks, as `--lyric-card`). Not forwarded to a running instance. |
| `--stats <file>` | On quitting, write the renderer's frame statistics (since 3 s after start-up) as JSON, in the engine harness's shape; `tools/measure.ps1` passes it. |
| `--floating-capture <file>` | On quitting, write the floating lyrics window's back buffer as a PNG (the engine draws a frame for it even while hidden or with the displays off) and log the window's style and extended style, and whether it is the foreground window. For checks. |
| `--player-debug <list>` | Checks of the desktop player without moving the pointer or changing Windows' settings, comma-separated: `show` (up on the main display, whatever the pointer does), `top` (over every window instead of just above the desktop, to see it on screen), `light`, `dark`, `reduce-motion`, `opaque`, `contrast` (force that look), `scrub=0.6` (a drag held at that share of the seek bar: the wallpaper follows it; nothing is sent to a player). `fake-youtube` (only with playback off): the Search YouTube window gets five invented results for the demo song (long and Japanese titles among them), nothing sent to YouTube and nothing used when one is clicked; `fake-youtube=empty`, `=rate-limited`, `=failed`, `=unavailable` or `=loading` (never answers) give that state instead. `ticker-unpaused` (only with `--quiet-windows`): the tray lyric strip shows the sung line although the check's wallpaper is paused, for `--ticker-capture`. |
| `--ticker-capture <file>` | On quitting, write the tray lyric strip's last frame as a PNG and log its styles and whether it is the foreground window. For checks. With `--quiet-windows` the strip is drawn but never shown. |
| `--discord-pipe <prefix>` | Discord status dials `\\.\pipe\<prefix>0…9` instead of Discord's own pipes, and runs even under `--demo` and `--no-network`: for checks against a pipe of one's own. A prefix starting with "discord" is refused. Not forwarded to a running instance. |
| `lunalyr://…` | A link to act on (see "Shortcuts, links and the action HUD"). A second launch forwards it to the running instance; a first launch runs it once start-up has finished. Every link is checked first and anything that isn't exactly one of Lunalyr's is logged and ignored. |
| `--link <link>…` | Every argument after it is a link, never a flag (what the installer registers: `Lunalyr.exe --link "%1"`, so a link with quotes in it can't add `--data` or `--stats`). |
| `--login` | Windows started Lunalyr at sign-in (launch at login's Run value: `"…\Lunalyr.exe" --login`). Starts quietly in the tray: no settings window, no welcome. A second launch with it opens nothing. |
| `--updated <version>` | The installer started this copy after an update: the action HUD says "Updated to Lunalyr <version>" once. |
| `--hud-capture <file>` | Each action HUD note's bitmap is also written as a PNG (`file`, then `file-2`, `file-3`…), with the window's styles, display affinity and whether it is the foreground window in the log. For checks: the window itself is left out of screen captures. With `--quiet-windows` the note is drawn and written but the window never shows. |
| `--flyout-capture <file>` | Opens the tray flyout off screen, not topmost and never activated (no click on the icon, no focus), writes it as a PNG (PrintWindow) after `--flyout-capture-after <seconds>` (default 6; about 55 catches the demo's Japanese song), logs whether it was ever the foreground window, and quits. Added by the visual sweep (14 Nov 2026). Not forwarded to a running instance. |
| `--onboarding-capture <file>` | Opens the first-run welcome (as a first run sees it) unactivated at the bottom of the z-order, at `--onboarding-step`; once it has settled (2 s after start-up, 4 s on the look step for the live preview), writes it as a PNG with PrintWindow, logs whether it was ever the foreground window, and quits. Records nothing (`onboardingDone` is left alone). See "Onboarding". Not forwarded to a running instance. |
| `--onboarding-step <name>` | The page `--onboarding-capture` shows: `welcome`, `music`, `sound`, `look`, `lyrics`, `karaoke`, `extras` (or its title, or 1–7; `tray` is `extras`), `look-layout`, `look-typeface` or `look-video` (a part of the look step; `look-lyrics` is `look-layout`), `karaoke-neon` (the karaoke step on Neon) or `opening` (the glass logo opening). Default `welcome`. |
| `--settings-loader-capture <file>` | Opens Settings quietly with its loader (the glass logo while the first page builds, which quiet windows otherwise skip, also with animation effects off), writes the window with the logo up as a PNG (PrintWindow) about 0.6 s in, logs the video's position and whether it was ever the foreground window, and quits. Implies `--settings` and `--quiet-windows`. Not forwarded to a running instance. |
| `--settings-capture <file>` | Opens Settings quietly (at `--settings-page`), lets it settle for 2.5 s, then writes the whole page from its title to its last row as a PNG (drawn off the screen with `RenderTargetBitmap` over the theme's solid base colour, so a long page needs no scrolling), the window as `…-window.png` (PrintWindow) and, when the page has closed expanders, `…-expanded.png` with them opened; logs text cut short, menus whose longest choice doesn't fit and anything reaching past the page's edge; and quits. Nothing is activated or focused. Implies `--settings` and `--quiet-windows`. Not forwarded to a running instance. |
| `--settings-capture-scale <percent>` | Dev only, with `--settings-capture`: the window opens at the size in DIPs it would have at that display scale (100–400), drawn at the display's own scale, so a capture shows another scale's layout without changing Windows' setting. |

## Demo mode (`--demo`)

For screenshots, and for trying the wallpaper without playing anything:

```powershell
Lunalyr.exe --demo                         # until "Quit Lunalyr" in the tray menu
Lunalyr.exe --demo --seconds 60 --data $env:TEMP\lunalyr-demo
```

- **Player:** `DemoMediaSessionSource` (`src/Lunalyr.Shell/Demo/`) stands in for GSMTC: one session, "Lunalyr demo",
  always Playing, a timeline that advances in real time from launch and loops through the demo songs. There is no
  audio at all, and every command (`TryPlayAsync`…) is refused (returns false). No system media session is opened.
- **Songs** (`DemoSongs`, invented, built with `LyricBuilder` through the real TTML parser): "Neon Harbour" (45 s,
  English: an 8 s intro with the full opening title, then two invented production credits shown by the credits layer
  once it has gone, backing vocals at ~14 s, a duet answer held under the next line at ~19 s, a held note at ~22–26 s,
  an instrumental break at 26–32.5 s, a wrapping line at ~33–38 s) then "夕暮れの窓" (35 s, Japanese: a 5 s intro whose
  opening title shows the title's reading, "Yuugure no Mado"; kanji, partly unspaced and partly spaced by phrase; its
  readings are worked out word by word by the app's own readings service, so they show under each phrase). Each song
  has a cover painted in code (`DemoCover`), so the album colours and the opening title's cover run through the real
  decode path.
- **Lyrics:** `DemoLyricLookup` answers only the demo songs; no lyric service is built and nothing touches the network
  or the lyric cache. Settings › Timing's search gets canned matches for a demo song, ranked and labelled by the real
  ranking (its own lyrics as LRCLIB's, a line-timed copy as NetEase's, and a 3:58 Kugou recording the recording check
  turns away); a title that isn't a demo song finds nothing. A choice saved for a demo song lasts until Lunalyr quits.
- **Data folder:** its own (`…\Lunalyr\Demo`), so it never changes the real settings; that also makes it a separate
  instance, so quit the normal Lunalyr first or two wallpapers will compete for the desktop. Settings for the demo
  (composition, background…) go in that folder's `settings.json`.

## Process

- **Single instance per data folder:** a named mutex `Local\Lunalyr.{hash of the data folder}`. A second launch
  finds the first's hidden window (class `Lunalyr.Host.{hash}`), calls `AllowSetForegroundWindow` for it, sends its
  command line with `WM_COPYDATA` and exits 0. The first opens settings (or acts on the links: no window opens for a link but Settings).
- **WinUI from launch (since the tray flyout):** the tray icon (`Shell_NotifyIcon`, version 4, re-added on
  `TaskbarCreated`) goes up first; then the main thread starts WinUI (`Application.Start`), whose loop pumps the
  hidden tray window too. No window opens until one is asked for; `DispatcherShutdownMode.OnExplicitShutdown` keeps
  it running with none. Until milestone 5 WinUI started only on the first "Open settings", from a plain Win32 loop.
  That stopped working once start-up decoded a cover: `Application.Start` then failed with `0x8007029C` (an
  assertion) in most runs, Test Builds 3 and 4.1 included (5 of 6 and 6 of 6 second launches asking for settings
  crashed), and a retry was followed by a fail-fast in `combase.dll`. With the cover decoding (WIC, on each track
  change) switched off it started every time; one shared WIC factory didn't help, so the exact cause is still open.
  Starting WinUI before any cover is decoded (as `--settings` always did) never failed (10 of 10 tray opens, 4 of 4
  second launches). It costs about 30 MB (see "Measured"); whether to keep it this way is the owner's call.
- **Start-up:** the tray icon is up before anything else, then WinUI; the lyric service, GSMTC and the controller start
  on a background task begun in WinUI's first callback, so nothing decodes a cover before WinUI is up. The moments are
  logged ("tray ready … ms", "WinUI started in … ms (… ms after launch)", "following now playing … ms").
- **Shutdown:** tray icon removed, controller disposed (lookups cancelled), settings flushed, log flushed, mutex
  released; each step bounded by a time-out. Logged as "Stopped cleanly".
- **Crashes:** `AppDomain.UnhandledException`, WinUI's `UnhandledException` and exceptions inside the window
  procedure write `{data}\Logs\crash-{time}.txt` directly (not through the log queue) and log an error;
  unobserved task exceptions are logged as warnings.

## Tray

Placeholder monochrome icon drawn in code (a crescent and a lyric line; white on a dark taskbar, near-black on a
light one). Tooltip: "Lunalyr", the song, the status, "Wallpaper paused". Right-click menu: the song (disabled),
Open Settings, Pause wallpaper / Resume wallpaper, Quit Lunalyr. Left-click (or Enter/Space on the focused icon) opens
the tray flyout, and closes it again. No balloons (they make a sound). The line being sung can show beside the clock
(Settings › General › Lyric by the tray; see "Tray lyric and Discord status").

## Tray flyout

The Windows counterpart of the Mac's menu-bar panel (`MenuBarView`), in `src/Lunalyr.App/Tray/TrayFlyout.xaml`; what
it shows is worked out in `src/Lunalyr.Shell/Flyout/` (tested without a window). Previews:
`docs/previews/tray/tray-flyout-{dark,light}.png` (as it opens) and `…-{dark,light}-changed.png` (offset nudged,
wallpaper paused, credits off, Colour chosen).

- **Window:** a WinUI window with no title bar (`OverlappedPresenter`, border kept, not resizable, always on top, not
  in Alt+Tab or the taskbar), Desktop Acrylic (its own controller, so it stays Acrylic while open even without the
  focus), Windows 11's rounded corners (`DWMWA_WINDOW_CORNER_PREFERENCE`) and a border in the panel's theme. Light/dark
  follow Windows (or `--theme`); the accent colour lights the chosen tile, the toggles that are on and play/pause.
  364 wide like the Mac's panel (455 pixels at 125%), as tall as its content, cut to the work area (it scrolls).
- **Placement** (`FlyoutPlacement`): beside the taskbar on whichever edge it is, centred on the icon
  (`Shell_NotifyIconGetRect`, or the click point) and kept inside the monitor's work area with a 12-pixel gap at that
  monitor's scale; with an auto-hidden taskbar it keeps clear of the icon instead. An icon in the overflow anchors to
  the taskbar under its column.
- **Closing:** a click anywhere else (deactivation), Esc, Alt+F4, or another click on the icon (a click within 300 ms
  of a deactivation is the click that caused it and doesn't reopen it).
- **Keyboard and Narrator:** Tab goes through every enabled control in reading order; the first one has the focus when
  it opens. Ctrl+, opens settings, Ctrl+Q quits. Every control has a Narrator name in the Mac's wording ("Pause music",
  "Lyrics earlier", "Reset song offset", "Pause wallpaper"…), with help text; the lyric block reads "Current lyric: …";
  a nudge announces the Mac's note ("Lyrics 0.1 s earlier · +0.30 s for this song's lyric source").

Top to bottom (the Mac's order and wording):

| Part | What it does |
|---|---|
| Song | Cover (the controller's decoded cover), title, artist ("Live stream" without one), and the player's name. Nothing playing: "Nothing playing" / "Play a song in any music app". |
| Transport | Previous, play/pause ("Play music" / "Pause music", shown at once on a press and confirmed by the player within 1.5 s), next: each enabled only where the player takes it from other apps (`PlayerCapabilities`), with a calm line saying which it doesn't. Every press goes through `PlaybackCommands`, which asks `PlaybackGuard` first, and the GSMTC layer asks it again; with `--no-playback` or `--demo` the buttons are off and the line says "Playback controls are off for this run (--demo)." |
| Lyric line | The line being sung (two rows at most) with the next one under it, "♪" between lines, or "Looking for lyrics…", "No synced lyrics for this song.", "Lyrics appear here while a song plays."; the source and precision at its foot ("Apple Music · Word-by-word"), or the controller's status line when it says more ("Offline — …", "Lyric lookups are off for this run"). One height whatever it shows. On the wallpaper's own clock (both offsets), with readings shown in place of the lines when they replace them. |
| Lyric timing | Earlier / Later (a tenth of a second for this song, saved per recording and lyric source in `songOffsets`, the Mac's keys), the offset ("+0.20 s"), and reset. "Tap to sync…" (the flyout steps aside and the Tap to sync panel takes the keyboard; "Stop tap to sync" while it listens) and, while the last tap sync's offset is in force for the song playing, "Undo tap sync". Off with nothing playing. See "Lyric tools". |
| Search YouTube… | Opens the Search YouTube window for the playing song, as the Mac's picker (see "Music video"); never the browser. Available while a song plays; in a run without playback (`--demo`, `--no-network`) the window says YouTube is off for the run. |
| Lyric card | A fourth quick tile beside Pause, Readings and Credits (the Mac's menu-bar "Lyric card" tile): it closes the flyout and opens the lyric card window; off while nothing plays ("Available while a song plays"). See "Lyric cards". |
| Wallpaper | "Options…" opens settings. Every wallpaper type as a tile, the Mac's menu-bar grid: Match, Visualiser, Effects, Patterns, Colour, then Your wallpaper, Image or video and Music video; Image or video with nothing imported opens Settings › Wallpaper instead. Layout: "Match the music" and every composition (`lyricComposition`). Quick toggles: Karaoke (`karaoke`, under Hide lyrics; named "Karaoke mode", state "Karaoke mode on"), Pause / Resume (`wallpaperPaused`; "Paused: your desktop is frozen until you resume it."), Readings (`romanizationDisplay` below ↔ off; "replace" counts as on and stays until switched off), Credits (`creditsLayer`). |
| Karaoke | While Karaoke is on (`TrayFlyout.Karaoke.cs`, rows from Shell's `KaraokePanel`; the Mac's `MenuBarKaraokeRows`), under the switches and in place of the Layout list, Search YouTube… and the Discord and lyric card tiles: Layout (`karaokeLook`: Stage, Neon, Band, Scroll), Font (`karaokeLyricFont`: "Karaoke (Rounded)" or "My Lyric Font"), Readings (`karaokeReadings`; the item in force checked, then the footnote "Romanisation uses Settings › Lyrics › Language"), Title (`karaokeTitle`, then Corner: Top Left / Top Right, `karaokeTitleCorner`, offered only for a mode with a corner), Background (`karaokeBackground`, the scenes as `karaokeScene`, My Videos asking for a folder first; Choose Video Folder… opens Windows' folder picker after the flyout closes), Full screen (the displays from `IKaraokeFullScreen`, with a note while one is covered), Scoring (a switch, `karaokeScoring`), Microphones while scoring or hearing mics (`IKaraokeMicrophones`), the scoring caption and the privacy line ("Nothing is recorded or leaves this PC."), and Karaoke Controls… when its window exists. Each row is a name and a drop-down with its value (as Lyrics › Source); the menus are read as they open. Rows come and go only as the settings and parts change; the menus follow the microphones and displays as they change. |
| Music video | While Music video is the type and a song plays (`TrayFlyout.MusicVideo.cs`, the Mac's `MenuBarWallpaperControls` rows): Open video on YouTube (a YouTube video only; the browser, only from that click, never under `--no-playback`), Search YouTube… (the Search YouTube window), Tap to sync, Earlier / Later (the video a quarter second sooner or later, kept for that video), "Video timing: +x s" and the tap's note. See "Music video". |
| Footer | Settings… (Ctrl+,) and Quit Lunalyr (Ctrl+Q). |

## Controller

`AppController`: `GsmtcMediaSessionSource` → `NowPlayingMonitor` → on each track change: wait up to 2 s for the
player's timeline (after that, show "no position" or "stream" but keep checking once a second, so a timeline that
arrives late still gets the lyrics), then `LyricService.LookupAsync` with progress → `LyricPresentation.Prepare` (the Mac's
presentation steps: credits, QQ gap repair, estimated words, mixed-timing copies) → `SceneSnapshot`, then readings
(`LyricRomanizer`, off the lookup's flow) added when ready. Each track change cancels the previous lookup and starts
a new generation; late answers are dropped. The renderer's clock is `SongClock.Read()` + the global offset + the
song's offset (`SongOffsets`, tuned per source). It never sends a playback command; "Pause wallpaper" stops the
renderer.

Status lines (`StatusText`), shown instead of lyrics: "Looking up lyrics…", "No lyrics found for this song",
"Offline — showing nothing until you're back online" (looked up again when the connection returns), "This player
doesn't share its position", "This looks like a live stream, so lyrics aren't looked up", "Couldn't look up lyrics
for this song", "Lyric lookups are off for this run". Since the lyric tools, every one of these but "Looking up lyrics…"
counts as "none found" and shows as `noLyrics` says: by default it fades after 4 s instead of staying (see "Lyric
tools"); the tray tooltip, the flyout and Settings keep showing it.

**Album colours:** on each track change the controller reads the player's thumbnail
(`IMediaSession.OpenThumbnailAsync`; if there is none yet it looks again after 0.5, 1, 2 and 4 s, as players often
send the cover after the title), decodes it with `ArtworkDecoder`, maps it with `PaletteMapper` and puts the `Palette`
in the `SceneSnapshot`, all off the caller's thread (`AppController.Artwork.cs`). Palettes are cached per track (last
32); a new track or player cancels a cover still loading, and a late answer for an older track is dropped. The
previous colours stay until the new cover is read (so the background fades once); a track without a readable cover,
and no player at all, get `PaletteMapper.Fallback`. Looking the lyrics up again keeps the colours. Scenes are handed to
the renderer under one lock that always reads the latest snapshot, so lyrics, readings and colours arriving on
different threads can't leave it on an older one.

The renderer is behind `IWallpaperRenderer` (`Start`, `Stop`, `SetScene`, `SetLayers`, `SetClock`, `SetFrameRate`, `ReplaceLayer`);
the app uses `EngineWallpaperRenderer` over `RenderEngine` with every background and composition of `WallpaperLayers`
(`AppHost.CreateWallpaper`); the background is chosen by `AppController.Wallpaper.cs` (see "Wallpaper types").


## Desktop player

The Mac's "Sleeve" player: a card in the playing album's colour that comes up in the middle of the display where the
pointer rests on the empty desktop. Its look follows `docs/DESIGN.md` ("Desktop player"; the Mac's Test Build 88 look,
tokens in `Core/Player/PlayerTokens.cs`). Code: `src/Lunalyr.App/Player/` (window, drawing, input, UI
Automation), `src/Lunalyr.Core/Player/` (the portable rules, ported with the Mac's tests), `src/Lunalyr.Shell/Player/`
(commands) and `AppController.Player.cs` (the scrub preview). Previews: `docs/previews/player/` (`card-*.png` drawn
offscreen by `tools/PlayerCardPreview` with the app's own painter; the `desktop-*.png` captures are from milestone 5's look).

### How it is drawn: a DirectComposition window, not WinUI

The card is a borderless `WS_POPUP` tool window with `WS_EX_NOREDIRECTIONBITMAP`. Its one DirectComposition visual is a
premultiplied-alpha flip swap chain, drawn with Direct2D and DirectWrite on the UI thread, on a small D3D11 device of
its own. Windows 11 rounds the window at 8 px (`DWMWA_WINDOW_CORNER_PREFERENCE`) and draws its own 1 px border in the system's colour (`DWMWA_BORDER_COLOR` = `DWMWA_COLOR_DEFAULT`; the text colour in a contrast theme; until Test Build 88's look it was the album's colour, a tinted rim the design now rules out). A pop-up gets no system shadow: seen on screen with `--player-debug top`, the card's edge is that border alone. The three
DirectComposition calls go through the COM vtables, so there is no new package. Why not a borderless WinUI window with
Acrylic:
- **WinUI is not running while Lunalyr idles.** It can only start by leaving the plain Win32 loop, once per process,
  and keeps ~95 MB loaded from then on (see "Measured"). The card comes up many times a day. With WinUI, the first
  reveal would wait 150–700 ms and every later minute would carry the WinUI cost. The Direct2D card needs no WinUI
  and works under either message loop.
- **The card is all custom drawing:** the record, the album wash, the seek bar with ticks, section gaps, capsules and
  the rubber band. Fluent controls would add little, and an animated custom bar is cheaper drawn directly.
- **Shape and hit testing.** A WinUI window is an opaque rectangle. The Mac's soft 28 pt card would need a
  transparent margin for its shadow, and that margin would eat clicks meant for the desktop (`HTTRANSPARENT` only
  passes clicks to windows on the same thread). The window is exactly the card, so clicks beside it reach the
  desktop. DWM rounds it at Windows 11's own 8 px, not the Mac's 28.
- **No Acrylic.** Windows' Acrylic backdrops are documented to fall back to a flat colour while the window is inactive, and the card is almost always inactive (not tried here).
  The card is the Mac's veil (black at 24 %) and the album's flat tint (`ArtworkPalette.CardTint` at 92 %) over the
  wallpaper instead, about 94 % opaque, unblurred. With transparency effects off it is solid.
- **The price is accessibility, paid in code.** `PlayerAutomation.cs` is a UI Automation provider using
  source-generated COM, so it is AOT safe. The card is a pane holding the cover, Previous, Play/Pause, Next and time
  label buttons (Invoke), plus a "Playback position" slider. The slider has RangeValue (seconds; setting it seeks) and
  Value: the Mac's VoiceOver text, "1:23 of 3:33, line: …". Focus moves with clicks and Tab and raises focus events.
  Notes (a refused command) and the card coming up are announced with `UiaRaiseNotificationEvent`. The tree was
  checked with a silent UIA client. Narrator itself was not started, because it speaks.

### When it comes up: polling, not hooks

A Win32 timer on the card's own window polls `GetCursorPos`, at the Mac's intervals: 90 ms while the pointer moves,
250 ms once it has rested 1.5 s, 45 ms while the card is up or a reveal is pending. A low-level mouse hook
(`WH_MOUSE_LL`) would sit in front of every mouse event on the system for a decision needed a few times a second; the
poll costs nothing while the pointer rests, since a resting pointer can't start a reveal.
- **Where:** each display (`EnumDisplayMonitors`, re-read every 2 s, on `WM_DISPLAYCHANGE` and when the card's height
  changes) has a hot zone and a keep zone, the Mac's card zones (Test Build 88, `Core/Player/HoverZones.cs`): the card
  as it is now (at its current height), centred in the work area, plus 24 DIP reveals it; plus 56 DIP
  keeps a shown card up. Both are kept within the work area. (Before: the resting card plus 56 × 40 DIP, and the card
  plus 28; the Mac's were the middle 30 % of the screen and a 780-pt square.) The card shows on the display under the
  pointer, centred in its work area at that display's DPI, and stays centred if it grows. One display at a time: another display, or a window under the pointer, hides it at
  once. Leaving the zone on the same display lingers 0.7 s.
- **Exposed desktop:** `WindowFromPoint` → `GetAncestor(GA_ROOT)` must be `Progman` or `WorkerW` (the wallpaper and
  the icons; Lunalyr's own wallpaper is a child of Progman) or the card itself. Hovering a desktop icon counts as the
  desktop, as on the Mac. Lunalyr never sends messages into Explorer to hit-test icons. The answer is cached while the
  pointer stays on the same window.
- **Full-screen apps:** a full-screen window under the pointer is a window, so the card doesn't come up. When
  `SHQueryUserNotificationState` says busy, Direct3D full-screen or presentation mode, no new reveal starts.
- **Intent and guards** (`Core/Player/HoverIntent.cs`, ported): the pointer must slow down, or dwell 0.22 s, and a
  fly-through never reveals. Speeds are in DIPs, so they mean the same at every scale. A held button never starts a
  reveal and never carries one across displays. A drag holds the card up, even over a window. A click holds it
  for 1.2 s.
- **Z-order:** just above the desktop (`Progman`), under every app's window, so a window over the middle of the
  screen covers the card. It is shown without activating; a click activates it so keys reach it.

### The seek bar and the wallpaper

- The Mac's bar, ported in `ScrubMath`, `ScrubSession` and `ScrubController`:
  - hairline at rest; thicker with the knob, the line ticks, section gaps and repeated lines on hover;
  - the time and lyric capsules at the pointer, with the titles stepping aside;
  - snapping to line starts (Ctrl turns it off); fine scrub by moving away from the bar, or with Alt;
  - the rubber band past the ends, and a 0.2 s pre-roll on snapped seeks;
  - Esc cancels, and the right-hand time toggles between time left and length on a click.
- **The wallpaper follows the drag:** `AppController.SetScrubPreview` makes the renderer's clock
  (`ReadRendererClock`) show the dragged moment, held still. `ReadClock`, which times lyric swaps, keeps following the
  player. The preview never outlives the button: the poll cancels a drag whose button is up. One clock drives every
  display on Windows, so the preview shows on all of them (the Mac's is per display).
- **The wallpaper's lyrics under the card:** `RenderEngine.SetLyricFocus` fades them to 15 % while the card is up and
  to 80 % while dragging. This is the Mac's Reduce Motion look; the Windows wallpaper fades without blurring.
- **One command, on release:** play/pause, next, previous and seek go through `PlayerCommands`. It asks the
  `PlaybackGuard` first, before even looking at the session, then the player's capabilities, then the GSMTC session.
  With `--no-playback` or `--demo` every command is refused. The card says "Controls are off for this run; scrubbing
  only previews." for a few seconds, the play glyph and the bar go back at once, and the transport is drawn at 60 %.
  The drag still previews on the wallpaper.

### Keys (once a click has given the card the keyboard)

| Windows | Mac | Does |
|---|---|---|
| Space | Space | play or pause |
| ← / → | ← / → | 5 s back / on |
| Alt+← / Alt+→ | ⌥← / ⌥→ | previous / next lyric line (10 s without synced lyrics) |
| Ctrl+← / Ctrl+→ | ⌘← / ⌘→ | previous / next song |
| 0–9 (and the keypad's) | 0–9 | 0 %–90 % of the song |
| Esc | Esc | cancel a drag, else give the keyboard back to the window that had it |
| Ctrl while dragging | ⌘ while dragging | no snapping |
| Alt while dragging | ⌥ while dragging | fine scrub (0.1×) |
| Tab / Shift+Tab, Enter | — | Windows only: walk the card's controls (with a focus ring) and press one |

The Mac's search keys (⌘F, /, ↑ ↓ Return) have no counterpart: Windows has no player search. The Windows key (the
Mac's Control) is left to the system. Alt never opens a window menu or beeps on the card
(`WM_SYSKEY*` and `SC_KEYMENU` are swallowed).

### Accessibility settings (read, never changed)

| Windows setting | The card |
|---|---|
| Animation effects off | no rise, no record slide (the record stays out), no press scale; 0.18 s fades in and out (the Mac's `reduced`) |
| Transparency effects off | solid card and capsules (the Mac's Reduce Transparency colours) |
| A contrast theme | the theme's own colours only (`COLOR_WINDOW`, `COLOR_WINDOWTEXT`, `COLOR_HIGHLIGHT`, `COLOR_HIGHLIGHTTEXT`, `COLOR_GRAYTEXT`), never faded, a 2 px edge, no tint; the cover stays |
| Light app mode | a light flat tint of the album's hue under a white veil with near-black ink at the same four levels, lightened until near-black reaches 12:1 (Windows only: the Mac's card is always dark) |
| Narrator | the UI Automation tree above |

They are re-read on `WM_SETTINGCHANGE`, `WM_THEMECHANGED` and `WM_DWMCOLORIZATIONCOLORCHANGED`. `--player-debug`
forces one for checks.

### No search or queue on Windows

The Mac's card also opens a search and the queue in its right-hand column. Windows had them (Spotify's Web API with
the owner's own developer app) until 14 Nov 2026, when the owner removed them: they needed a Spotify developer client
ID nobody would set up. The card is the song card only; Settings › Music players has no Spotify section and
`spotifyClientId` is gone (an old `settings.json` that has it still loads; the key is ignored and dropped on the next
save). A sign-in kept by an earlier build stays in `{data}\Spotify\account.bin` (encrypted) until deleted; nothing
reads it.

### Left for the next rounds

- Double-clicking the cover brings an `.exe` player's window forward (`PlayerWindows`). Packaged players (Apple Music,
  Media Player) and browsers aren't found that way yet.

## Settings v1 (`{data}\settings.json`)

Keys follow the Mac's `UserDefaults` keys without `custom.` where the setting means the same; values are the Mac's
raw values. The file also has `schemaVersion` (1). Unknown or out-of-range values are reset to the default on load.

A new install (no file yet) starts with the owner's look of November 2026 (`ShippedDefaults`, the Mac's 2fe4dd7b): the Star
Trails visualiser with system audio on (captured only once the welcome is finished), 93 pt floating text without a shade,
the title card always shown, Custom Mix layouts, sung-sweep colour and the owner's Floating style (Hinge). A key an
existing file lacks reads the record's own (older) default, never the new install's (`MissingKeyDefaults`, Windows'
counterpart of the Mac's `ownerDefaults2026` migration).

| Key | Default | Values | Mac key |
|---|---|---|---|
| `lyricComposition` | `"editorial"` | `automatic` (Match the music: a composition per song, see `docs/compositions/matching.md`), `scattered`, `constellation`, `constellationEditorial`, `echo`, `editorial`, `spoken`, `cascade`, `cutout`, `hinge`, `broadside`, `portal`, `mosaic`, `torque`, `fable` | `lyricComposition` (Mac default: Constellation + Editorial) |
| `wordArrival` | `"automatic"` | `automatic`, `fade` (Soft focus), `lift` (Float up), `pop`, `orbit`, `glide`, `unfold`, `cutoutFold`, `cutoutSlide`, `cutoutHighlight`, `satinRibbon`, `splitInk`, `mix` | The entrance for every layout without one of its own in `wordArrivalByStyle` (Windows v1's one-for-all key) |
| `wordArrivalByStyle` | `{}` | composition id → `wordArrival` value; `"automatic"` is Match the music's own, used for every layout it picks. The window writes here, for the layout chosen (re-implemented from the behaviour of the Mac's `arrival(in:)`) | `custom.wordArrivalByStyle` |
| `wordEntranceMix` | `["fade","lift","cutoutFold"]` | the Custom mix's entrances (any `wordArrival` value but `automatic` and `mix`), kept in the Mac's order; empty leaves each layout its own | `custom.wordEntranceMix` |
| `constellationSpread` | `1.0` | 0.4–1.8: "Spread", how far the constellations throw their words apart | `constellationSpread` |
| `constellationLinkOpacity` | `0.2` | 0–0.6: "Links", the constellations' hairlines (0 draws none) | `constellationLinkOpacity` |
| `echoStrength` | `1.0` | 0–1.8: "Repeats", how present Echo's repeats are (0 draws none) | `echoStrength` |
| `wordSymbolsEnabled`, `actionWordsEnabled` | `true` | "Symbols beside listed words", "Animate action words" | `custom.wordSymbols.enabled`, `custom.actionWords.enabled` |
| `wordSymbolsWords`, `actionWordsWords` | absent | the edited lists (word → symbol / action); absent is the default list. Shared by both surfaces | `custom.wordSymbols.words`, `custom.actionWords.words` |
| `actionWordsStrength` | `"wild"` | "Action word strength": `subtle` (0.2), `middle` (0.5), `wild` (1.0); shown under Animate action words while it is on; unknown reads as `wild` | `custom.actionWords.strength` |
| `lyricScale` | `1.0` | 0.5–2 | `lyricScale` |
| `fontChoice` | `"system"` | `system` (Segoe UI Variable), `installed` | `fontChoice` (Mac fonts aren't on Windows) |
| `fontFamily` | `""` | an installed family | `googleFontFamily` |
| `romanizationDisplay` | `"below"` | `off`, `below`, `replace` | `custom.romanizationDisplay` |
| `romanizationLanguage` | `"automatic"` | `automatic`, `japanese`, `mandarin`, `cantonese`, `korean`, `other` | `custom.romanizationLanguage` |
| `romanizationTones` | `true` | | `custom.romanizationTones` |
| `romanizationSaved` | `true` | prefer readings that came with the lyrics | `custom.romanizationSaved` |
| `showTranslations` | `true` | Readings › Show translations (and the welcome's checkbox): a translation that came with the lyrics shows with its line; a rolling stage keeps a band for it. Nothing is ever translated on Windows | `custom.showTranslations` |
| `translationPlacement` | `"below"` | "Translation sits": `below`, `above` (the line), `bottom`, `top` (of the screen, or the floating window); part of a lyric style | `custom.translationPlacement` |
| `backgroundMode` | `"auto"` | the Mac's types: `auto` (Match the music), `pattern`, `shader`, `colourOnly`, `visualizer`, `desktop`, `custom`, `musicVideo`. Windows' old `gradient` reads as `colourOnly` with `albumGradientWallpaper: false`; `colour`/`colorOnly` as `colourOnly`; unknown as `auto` (see "Wallpaper types") | `backgroundMode` |
| `albumGradientWallpaper` | `true` | Colour only › Album gradient (off: the album colour field) | `custom.albumGradientWallpaper` |
| `shaderStyle` | `""` | a GPU effect's id, `""` = Match the music | `shaderStyle` |
| `patternStyle` | `""` | a line pattern's id, `""` = Match the music | `patternStyle` (an Int on the Mac) |
| `wallpaperPath`, `wallpaperName` | `""` | Lunalyr's copy of the imported picture or video (`{data}Wallpapers…`) and the original's name | `custom.wallpaperPath`, `custom.wallpaperName` |
| `wallpaperPlacement` | `"fill"` | `fill`, `fillTop`, `fillBottom`, `fit` | `custom.wallpaperPlacement` |
| `effectSpeed` | `1` | 0.2–2, "Motion speed" | `effectSpeed` |
| `vividness` | `1` | 0.4–1.8, "Colour richness" | `vividness` |
| `scrimStrength` | `1` (new installs `0.77`) | 0–2, "Darkening". Lyrics are always light on Windows (the owner, 19 Nov 2026; the Mac turns them dark on a light wallpaper): while a song's lyrics or title show on a desktop, a wallpaper measured brighter than 0.2 behind them (`StageMeter`) is dimmed to it (`StageLimitShade`), however low this is set | `scrimStrength` |
| `patternOpacity` | `0.85` | 0–1, "Pattern visibility" | `patternOpacity` |
| `textBackingAutomatic` | `true` | "Automatic text backing" | `custom.textBackingAutomatic` |
| `textBacking` | `0.35` | 0–1, "Text backing" when not automatic | `custom.textBacking` |
| `useMotionArtwork` | `true` | Covers › Use animated covers (Match the music, Apple Music songs) | `useMotionArtwork` |
| `motionPlacement` | `"fill"` | Covers › Placement: `fill`, `fillTop`, `fillBottom`, `fit` | `motionPlacement` |
| `motionBlur` | `5` | 0–25, Covers › Softening (reaches the cover through the scene; Reset adjustments puts it back) | `motionBlur` |
| `motionExclusions` | `[]` | Covers › Excluded albums: each the artist and album in lower case, joined by a vertical bar | `motionExclusions` |
| `visualizerStyle` | `"silk"` | Wallpaper › Visualiser › Scene: `silk`, `aurora`, `tunnel`, `curtainAurora`, `fosforaAurora`, `wavefield`, `wavefieldSphere`, `starTrails`, `colourStrata`, `overprint`; the Mac's web scenes read as their native stand-ins (`wavefieldOriginal` → `wavefield`, `wavecore` → `fosforaAurora`, `light3D` → `starTrails`), anything else as `silk` | `custom.visualizerStyle` |
| `audioReactiveEnabled` | `false` | Wallpaper › Music response › System audio: WASAPI loopback of the default output, analysed in memory only (`--demo` uses a built-in signal and never captures) | `custom.audioReactiveEnabled` |
| `audioSensitivity` | `1` | 0.3–3, Music response › Sensitivity | `custom.audioSensitivity` |
| `visualizerPunch` | `1` | 0–2, Visualiser › Beat punch (off while Animation effects are off) | `custom.visualizerPunch` |
| `starTrailsColours` | `"album"` | `album` or `original`, Visualiser › Colours (Star Trails) | `custom.starTrailsColours` |
| `wavefieldColours` | `"album"` | `album` or `original` (anything else reads as `album`), Visualiser › Colours (Wavefield and Wavefield Sphere): `original` draws them with no album palette, in Wavefield's own heatmap | `custom.wavefieldColours` |
| `wavecoreColours` | `"album"` | `album` or `original` (anything else reads as `album`), Visualiser › Colours (Fosfora Aurora): `original` draws it with no album palette, in its own rainbow | `custom.wavecoreColours` |
| `musicVideoFallback` | `"auto"` | "Without a video": any type but `musicVideo` (anything else reads as `auto`); choosing Music video stores the type it replaced here | `custom.musicVideoFallback` |
| `musicVideoOnline` | `false` | "Search YouTube for videos" (sends the title and artist to YouTube: its results page, or the Data API with the owner's key) | `custom.musicVideoOnline` |
| `musicVideoSearch` | `"site"` | "Search YouTube with": `site`, "Search YouTube’s site (no key)", the results page as on the Mac, with the owner's key (if any) as the fallback; or `apiKey`, "Use my API key", the Data API only. Anything else reads as `site` | Windows only |
| `musicVideoDim` | `0.35` | 0–0.85, "Video dimming" | `custom.musicVideoDim` |
| `musicVideoBlur` | `0` | 0–24 points, "Video blur" | `custom.musicVideoBlur` |
| `musicVideoFraming` | `"fill"` | Music video › YouTube videos: `fill` ("Fill the screen") or `whole` ("Show the whole video"); anything else reads as `fill` (see "Music video") | `custom.musicVideoFraming` |
| `libraryVideoFraming` | `"fill"` | Music video › Video files: the same choice for a song's video file (the Mac's library videos) | `custom.libraryVideoFraming` |
| `wallpaperPaused` | `false` | paused from the tray | `custom.wallpaperPaused` |
| `animationRate` | `60` | `15`, `30`, `60`, `0` = follow the display | `custom.animationRate` (Mac default 30) |
| `pauseWhenCovered` | `true` | | `custom.pauseWhenCovered` |
| `pauseOnBatterySaver` | `true` | Performance › Follow energy saver: while Windows’ energy saver is on, power saving applies as for Low power visuals (the key keeps its old name) | nearest: `respectLowPower` |
| `lowPowerVisuals` | `false` | Performance › Low power visuals: every type but Your wallpaper and Colour only shows Line patterns, at no more than 30 fps (see "Power saving") | `custom.lowPowerVisuals` |
| `pauseWhenFullScreen` | `true` | | Windows only |
| `lyricOffset` | `0` | seconds, ±3; positive shows lyrics earlier | `custom.lyricOffset` |
| `repairQQGaps` | `true` | "Treat long pauses as instrumental" | `custom.repairQQGaps` |
| `songOffsets` | `{}` | hashed key → seconds (same keys as the Mac) | `custom.songOffsets` |
| `lyricSourceOrder` | recommended order | source raw values | `custom.lyricSourceOrder` |
| `lyricSources` | all but `lyrimuse`, `appleMusicCache` and `sodaMusic` | source raw values | `custom.lyricSources` |
| `lyricSourcesSeen` | unset | sources added later (`musixmatch`, `petitLyrics`, `deezer`, `migu`, `vibe`, `genie`, `lyricFind`; not `sodaMusic`, which stays off until switched on) already switched on once, so one switched off again stays off; a new source joins a saved order after the one it is placed after | `custom.lyricSourcesSeen` |
| `lyricMatchMode` | `"smart"` | `smart` (Accuracy first), `priority` (Source order) | `custom.lyricMatchMode` |
| `lyrimuseFolder` | `""` | the local lyric folder | `custom.lyrimuseFolder` |
| `artistAliases` | `true` | "Search under other names": artists' native names (MusicBrainz) and songs' original titles (Apple’s catalogue) when the listed names find nothing usable (Timing › Sources) | `custom.artistAliases` |
| `creditsLayer` | `true` | the song's production credits on the wallpaper | `custom.creditsLayer` |
| `openingTitle` | `true` | Song title › At the start or Whole song (until the Mac's 20ceaec, "Show the song title at the start"): the opening title card | `custom.openingTitle` |
| `openingTitleCover` | `true` | "Show the album cover" beside the opening title | `custom.openingTitleCover` |
| `openingTitleCustomColours` | `false` | "Use my own title colours" (Lyric style › Advanced layout): off, the title card is white with a white glow; on, each line takes its own colour and glows in it; app-wide | `custom.openingTitleCustomColours` |
| `openingTitleTitleColour`, `openingTitleArtistColour`, `openingTitleAlbumColour` | `#FFFFFF` | "Title, artist and album colours": `#RRGGBB`, kept as picked (an unreadable one is white); app-wide | `custom.openingTitleTitleColour` / `ArtistColour` / `AlbumColour` |
| `openingTitleAlways` | `false` | Song title › Whole song (until the Mac's 20ceaec, "Keep the song title on screen"; Off leaves it as it was): the card stays for the whole song (a row above the floating lyrics); shared by both surfaces | `custom.openingTitleAlways` |
| `openingTitleStrength` | `0.55` | "Title strength" (Lyric style › Advanced layout): how strong the kept title stays once it rests, 0.3–1 | `custom.openingTitleStrength` |
| `openingTitleLeft`, `openingTitleLift` | unset | the title card's lower-left corner as shares of the screen, dragged on the Settings picture (unset: low on the left; written only once moved) | `custom.openingTitleLeft`, `custom.openingTitleLift` |
| `openingTitleScale` | `1` | the title card's scale, 0.6–1.6, dragged by its corner | `custom.openingTitleScale` |
| `floatingTitleCentre` | `0.5` | the floating title row's centre across the window | `custom.floatingTitleCentre` |
| `floatingTitleEdge` | unset | `"bottom"`: the floating title row at the window's foot (unset: the top) | `custom.floatingTitleEdge` |
| `floatingTitleScale` | `1` | the floating title row's scale, 0.6–1.6 | `custom.floatingTitleScale` |
| `showInterludes` | `true` | three dots during instrumental breaks | `custom.showInterludes` |
| `lyricHighlightMode` | `"complement"` | `complement`, `album`, `custom` (highlight tiles) | `custom.lyricHighlightMode` |
| `lyricHighlightCustom` | `"#FF92A3"` | `#RRGGBB` | `custom.lyricHighlightCustom` |
| `backingVocalsLayer` | `true` | "Backing vocals in the background": bracketed backing words of word-timed lines lifted out of the lead and drawn small and soft behind it; off keeps them in the line | `custom.backingVocalsLayer` |
| `backingVocalStyle` | `""` | "Backing vocals animate like": `scattered`, `constellation`, `constellationEditorial`, `echo`, `editorial`, or `""` for the lead's layout (Spoken, Cascade, Cutout and the stage layouts then take Editorial); also the layout credits animate in | `custom.backingVocalStyle` |
| `editorialTypography` | `false` | "Add Editorial typography": a second, contrasting face in every layout | `custom.editorialTypography` |
| `editorialAmount` | `1` | "Editorial amount", 0–1: how many words take the second face (with the switch on; Editorial and Constellation + Editorial use 1 otherwise) | `custom.editorialAmount` |
| `randomizeLyricFonts` | `false` | "Randomise lyric fonts": each synced word takes one of four typefaces that come with Windows (see "Lyric style extras") | `custom.randomizeLyricFonts` |
| `lyricColourMode` | `"albumDrift"` | `albumDrift`, `sungSweep`, `musicReactive`, `customGradient`; the old `static` reads as `albumDrift` | `custom.lyricColourMode` |
| `lyricColourSpeed` | `1` | "Colour speed", 0.25–2, for the drifting modes | `custom.lyricColourSpeed` |
| `lyricColourStrength` | `1` | "Colour strength", 0 (neutral) – 2 (vivid) | `custom.lyricColourStrength` |
| `lyricColourCustom` | `["#F9D29D","#F28FAD","#9AD0F5"]` | the custom gradient's two to four `#RRGGBB` colours (bad ones dropped, missing ones from the defaults) | `custom.lyricColourCustom` |
| `lyricColourPastel` | `true` | "Make the colours pastel": the custom gradient's colours eased to pastel; off keeps them as picked, at a gentler 1.5:1 floor. Kept per surface | `custom.lyricColourPastel` |
| `wordRevealByStyle` | `{}` | "Reveal sung words" per composition id (`automatic`: every layout Match the music picks); a missing layout reveals. Locked on where the layout (Spoken, Cascade, Cutout) or the entrance (the Cutouts and swipes, or a mix with one) needs it | `custom.wordRevealByStyle` |
| `nextWordPreviewByStyle` | `{}` | "Faint next-word preview" per composition id, keyed as `wordRevealByStyle`; a missing layout previews | `custom.nextWordPreviewByStyle` |
| `nextWordPreviewLead` | `0.45` | "Preview lead", seconds, 0.15–1.25 (also when the opening title leaves and the instrumental dots hand over) | `custom.nextWordPreviewLead` |
| `styleMemoryEnabled` | `true` | "Use remembered styles" | `custom.styleMemory.enabled` |
| `styleMemorySongs` | `{}` | layout and colour remembered per recording: SHA-256 of `"song\|"` + the recording key → `{"composition", "colour"}` (either may be missing) | `custom.styleMemory.songs` |
| `styleMemoryArtists` | `{}` | the same per artist: SHA-256 of `"artist\|"` + the lower-cased artist name | `custom.styleMemory.artists` |
| `rotateLayouts` | `true` | Match the music steps through a rotation (off: by the song's character) | `custom.rotateLayouts` |
| `rotateLayoutCounts` | `{}` | composition → songs in a row, 0–5 (missing = 1) | `custom.rotateLayoutCounts` |
| `rotateLayoutsCursor` | `0` | where the rotation got to (saved by the app) | `custom.rotateLayoutsCursor` |
| `appTheme` | `"system"` | `system` (follow Windows), `light`, `dark`: how Lunalyr's own windows look. Windows only; never changes Windows' setting | Windows only (the Mac's "Look" is a different choice) |
| `showControlsOnHover` | `true` | the desktop player comes up where the pointer rests on the desktop | `custom.showControlsOnHover` |
| `desktopPlayerTimeMode` | `"remaining"` | the seek bar's right-hand time: `remaining` or `total` (anything else reads as `remaining`) | `custom.desktopPlayer.timeMode` |
| `chatScreenSidebar` | `true` | the chat screen's Recently played sidebar, hidden and shown with its own buttons | `custom.chatScreen.sidebar` |
| `chatScreenFullScreenLeft` | `[]` | the displays (by key, sorted) whose chat screen was left full screen on purpose (the header's button or Esc); they stay out until the button is pressed again | `custom.chatScreen.fullScreenLeft` |
| `roadMarkings` | `"none"` | hidden (no control): what Road draws under its words, `none`, `stars` (star streaks flying past) or `lanes` (lane dashes under a faint sheen of road); anything else reads as `none` | `custom.roadMarkings` |
| `messageCards` | `true` | Text messages' picture cards: a line that plainly pictures something (rain, the moon, snow, fire, a birthday, …) arrives as a card with its photograph; no control yet on Windows (the Mac's Animation › Text messages › Picture cards) | `custom.messageCards` |
| `player` | `"automatic"` | Music players › Player and the welcome's Follow menu: `automatic` (the session Windows calls current), `appleMusic`, `spotify`, `mediaPlayer`, a browser (`edge`, `chrome`, `firefox`, `brave`, `arc`, `opera`, `vivaldi`), `airPlay` (only songs AirPlayed to Lunalyr's own receiver; always offered, last) or `app:` and any other app's AppUserModelID. A chosen player's sessions are the only ones followed (`FollowedSessionSource`); anything unknown reads as `automatic` | `custom.player` (the Mac's raw values where the player is the same) |
| `airPlayReceiver` | `false` | General › Music › Receive AirPlay: Lunalyr's own AirPlay 2 receiver (`AirPlayReceiver`, owned by `AppController`), started while on, off the UI thread; never with `--no-playback`, `--demo` or `--no-network`. A sender's song is one more session (`Lunalyr.AirPlay`, "AirPlay"), with Lunalyr's transport off until the sender gives its remote control (DACP; see `docs/AIRPLAY-RECEIVER.md`) | — (Windows only; the Mac uses macOS's AirPlay Receiver) |
| `noLyrics` | `"notice"` | "When none are found" (Timing › Without synced lyrics): `notice` (a short note that fades after 4 s), `trackName` (the song's title and artist), `nothing`; unknown values reset to `notice` | `noLyrics` |
| `lyricsSurface` | `"desktop"` | `desktop` (on the wallpaper), `floating` (over every app). Never both. Changing it swaps the lyric style (see "Floating lyrics") | `custom.lyricsSurface` |
| `floatingTextSize` | `44` | 22–110 points; Small 30, Medium 44, Large 64 | `custom.floating.textSize` |
| `floatingBackdrop` | `0.6` | 0–1, "Shade behind lyrics" | `custom.floating.backdrop` |
| `floatingFadeUnderPointer` | `true` | fade to 18% while the pointer is over them | `custom.floating.fadeUnderPointer` |
| `floatingPlacement` | `"bottom"` | `topLeft`, `top`, `topRight`, `centre`, `bottomLeft`, `bottom`, `bottomRight`, `custom` | `custom.floating.placement` |
| `floatingDisplay` | `""` | where the one floating window went before each display had a choice: read once to migrate (`displayLyrics`), and while no display is known | `custom.floating.display` |
| `floatingPlacementsByDisplay` | none | display key → a place: dragging one display's window makes only that display Custom; picking a place clears them | `custom.floating.placements` |
| `displayLyrics` | none until displays are known | display key → `desktop`, `floating`, `both` or `none` ("Displays" on the Lyrics page, the tray's Floating toggle); migrated once from `lyricsSurface` and `floatingDisplay` | `custom.displayLyrics` |
| `looks` | none | `<display>.desktop` / `<display>.floating` → that slot's lyric style (and, for `.desktop`, its monitor's wallpaper) while Settings is not editing it | `custom.look.<display>.<surface>` |
| `lookMonitor` | none | the display whose look Settings edits (the monitor bar's Monitor menu) | `custom.lookMonitor` |
| `lookSameEverywhere` | `false` | Same on every monitor: every monitor draws the edited look. As on Windows' Copy to All Monitors: when the edited monitor shows one kind of lyrics, the others' lyrics take that style whichever kind they show, at their own size | `custom.lookSameEverywhere` |
| `floatingFrames`, `floatingSizes` | `{}` | display key → `[x, y, width, height]` in points, relative to the display, y up (the Mac's convention): the frame dragged into place, and the size the presets keep | `custom.floating.frames`, `custom.floating.sizes` |
| `trayLyric` | `false` | the line being sung in a strip beside the taskbar's clock (see "Tray lyric and Discord status") | `custom.menuBarLyric` (the menu-bar line; Windows has no menu bar) |
| `trayLyricLength` | `36` | 16–64 characters, "Longest line" | `custom.menuBarLyricLength` |
| `discordPresence` | `false` | show what is playing on Discord (Rich Presence) | `custom.discordPresence` |
| `discordStatusText` | `"lyric"` | `lyric`, `song`, `artist`: what the status under the name shows | `custom.discordStatusText` |
| `discordLyric`, `discordCover`, `discordButton`, `discordProgress` | `true` | show the current lyric, the album cover, a Get Lunalyr button, the progress bar | `custom.discordLyric`, `custom.discordCover`, `custom.discordButton`, `custom.discordProgress` |
| `discordSongButton` | absent | a Play this song button; while absent it follows `discordCover` | `custom.discordSongButton` |
| `discordPaused` | `false` | keep showing while paused | `custom.discordPaused` |
| `discordLyricLead` | `2.5` | 0–6 seconds the line runs ahead of the music | `custom.discordLyricLead` |

| `lyricCardComposition` | `""` | the card's layout: a composition id, `""` follows the wallpaper (Settings › General › Card layout, and the card window) | `custom.lyricCardComposition` |
| `lyricCardLinesBefore`, `lyricCardLinesAfter` | `0` | 0–5, the lines on each side of the one sung a quick card takes (kept for the Mac's parity; no window sets them yet) | `custom.lyricCardLinesBefore/After` |
| `lyricCardAspect` | `"portrait"` | `portrait` (4:5), `square`, `story` (9:16), `landscape` (16:9) | `custom.lyricCardAspect` |
| `lyricCardFormats` | `["mp4","png"]` | any of `mp4`, `gif`, `png` (empty reads as MP4 and PNG) | `custom.lyricCardFormats` |
| `lyricCardBackgroundPath` | `""` | the picture, GIF or video last chosen to sit behind a card | `custom.lyricCardBackgroundPath` |
| `lyricCardUseSong` | `false` | the song's own sound goes under the MP4 | `custom.lyricCardUseSong` |
| `lyricCardTextScale` | `0.85` | 0.5–1.1, the card's text size | `custom.lyricCardTextScale` |
| `lyricStyleDesktop`, `lyricStyleFloating` | absent | the other surface's lyric style while one is in use: the style keys below, as stored (written once the surface has been switched) | `custom.lyricStyle.desktop`, `custom.lyricStyle.floating` |
| `lyricsHidden` | `false` | Hide lyrics: the wallpapers' lyrics and backing fade out and the floating window hides (General, a shortcut or `lunalyr://toggle`) | `custom.lyricsHidden` |
| `karaoke` | `false` | General › Karaoke and the tray's Karaoke tile: synced lyrics drawn as the karaoke stage (in the look `karaokeLook` picks, a 3, 2, 1 badge before each verse) over the whole lyric layer, wallpaper and floating, in place of the layout; app-wide, not part of a lyric style or a monitor's look (Test Build 178) | `custom.karaoke` |
| `karaokePlayerBefore` | absent | The player chosen before Karaoke set Player to AirPlay, put back when Karaoke goes off if Player is still AirPlay; forgotten when another player is picked meanwhile. Windows: the swap happens only while `airPlayReceiver` is on (`KaraokePlayerSwap`). Written only while a player is remembered | `custom.karaoke.playerBefore` |
| `karaokeGuideHidden` | `false` | "Don’t show this again" on the Karaoke how-to (shown when Karaoke is turned on; again from General's "How to Sing Along…" and the tray while Karaoke is on) | `custom.karaoke.guideHidden` |
| `karaokeLook` | `"stage"` | Karaoke's layout (tray › Karaoke › Layout): `stage` (two rows at the foot, wiped white to karaoke blue), `neon` (both rows centred, white tubes lit hot pink), `band` (the line sung centred on a dark band at the foot, the next smaller under it, sung gold), `scroll` (a column from the left in the lyric colours as picked, rolling up); `textMessages` is kept and drawn as Stage until that look lands | `custom.karaoke.look` |
| `karaokeTitle`, `karaokeTitleCorner` | `"introThenCorner"`, `"topLeading"` | The song's title: a card through the intro then a small title in a top corner, the card only, the corner only, or `off`; the corner `topLeading` or `topTrailing`. Wallpaper only (the floating lyrics have none) | `custom.karaoke.title`, `custom.karaoke.titleCorner` |
| `karaokeLyricFont` | `false` | Set in the lyric font instead of karaoke's own rounded face (M PLUS Rounded 1c, bundled in `Assets/Fonts` with its OFL licence; Malgun Gothic, Microsoft YaHei / JhengHei first for Korean and Chinese songs) | `custom.karaoke.lyricFont` |
| `karaokeReadings` | absent | Readings under each karaoke line: `off`, `romanisation` (under the line, wiped with it, even with Settings' readings off: the controller works those out as another surface's), `translation` (the source's own, under the line, never wiped; Stage and Neon only), `both`. Absent follows Settings › Lyrics: romanisation while readings show, else off. Settings' "In place of the line" still replaces the line | `custom.karaoke.readings` |
| `karaokeDuetParts`, `karaokeDuetColour` | `"fromLyrics"`, absent | Duet lines sung in the duet colour: `fromLyrics` (lines the lyrics mark as the duet's or both singers'; none mark parts on Windows yet), `alternateLines` (each verse's bottom-row lines), `off`; the colour `{red, green, blue}` 0–1, absent is coral (1, 0.43, 0.36) | `custom.karaoke.duetParts`, `custom.karaoke.duetColour` |
| `karaokeVoiceLit` | `true` | While Scoring listens, the word being sung glows in its sung colour with the singer's voice (light only), swelling and tilting with their pitch unless Reduce Motion is on. Wallpaper only | `custom.karaoke.voiceLit` |
| `hideLyricsWhileMirroring` | absent | General › Hide lyrics while a display is mirrored: while Windows duplicates a display (Win+P › Duplicate, a projector or TV) the lyrics leave every display until it ends. Absent means not yet chosen, which acts as on; written once chosen | `custom.hideLyricsWhileMirroring` |
| `onBattery` | `"lightEffects"` | Performance › On battery: what the wallpaper eases off to on battery: `full` ("Everything stays on"), `lightEffects` ("Lighter effects only"), `patterns` ("Line patterns instead"), `colourOnly` ("Album colours only"); Windows' own wording, the Mac's titles being Verso lines | `custom.onBattery` |
| `automaticUpdateChecks` | `true` | "Check for updates automatically": once a day, a newer version downloads and is verified in the background; it installs only on Restart and Update (milestone 8; builds without an update service never check) | Sparkle's automatic checks |
| `onboardingDone` | `false` | the first-run welcome has been seen (finished, closed early, or open when Lunalyr quit); only ever set. A file without it (a test build's) is never a first run anyway: see "Onboarding" | `hasOnboarded` |

The scene contract names reveals `softFocus`, `floatUp`…, not the Mac's `fade`, `lift`…; the settings keep the
Mac's values and `AppSettings.SceneReveal` maps them for the renderer.

## Settings window

`src/Lunalyr.App/SettingsWindow.xaml(.cs)` and `src/Lunalyr.App/Settings/`: Mica, a NavigationView grouped as the
Mac's sidebar is (Look: Lyric style, Wallpaper, Covers; Words: Timing, Readings; App: Music players, General,
Performance; About in the footer), Windows 11 settings cards with Segoe Fluent Icons, light/dark/accent from the
theme. The window opens at Lyric style (or `--settings-page`), 1120 × 832 DIPs at every display scale (inside its
display's work area less 24 DIPs, centred; `SettingsWindowSize`). Until 14 Nov 2026 it was a fixed 1400 × 1040 physical
pixels, which left 200 % a 700-DIP window; a card's control moves under its title when its texts would get less than 200
DIPs (docs/sweep/settings.md).

- **Built in code, no runtime binding.** Each page (`LyricStylePage`, `TimingPage`, `SettingsPages.cs`) is built on
  first visit from `SettingsKit` rows: cards, toggles, menus, sliders with their value beside them, number boxes,
  check boxes, expanders, a colour picker and the Windows App SDK's folder picker. A row's control reads the current settings through a
  refresh list (`SettingsContext`) and writes with `store.Update`. Putting values into controls is guarded so it never
  writes back; the store's `Changed` (from any thread: the tray's pause, the rotation cursor, song offsets) is
  marshalled to the UI thread. Choices, wording and captions live in `Lunalyr.Shell.Settings.SettingsCopy` and
  `EntranceSupport` (tested).
- **Live.** The wallpaper follows every change at once through the store (`AppController.ApplySettings`): layers,
  style, frame rate, pauses, readings, and a new lookup when the sources change. The window logs which keys it changed
  ("Settings changed in the window: echoStrength."), one line per run of a dragged slider.
- **Disabled rows.** What the Mac has and Windows can't do yet is shown disabled with "Arrives in a later build".
  The milestone notes are gone: visualisers and music video arrived in milestone 6; floating lyrics, lyric cards,
  shortcuts, the tray lyric and Discord status in milestone 7 (see their sections); launch at login and updates in
  milestone 8 (see "Startup, updates and packaging").
- **Settings that couldn't be read.** When `settings.json` is damaged and the backup (or the defaults) is used, the
  action HUD says "Lunalyr couldn’t read its settings" once at start-up and General shows a warning bar with the
  store's message, naming the kept `settings.json.corrupt-…` file (milestone 8; before, only the log said so).
- **Power saving** (Performance › Low power visuals and Follow energy saver; the battery rule, inexpensive effects
  only, has no row yet and keeps the Mac's default). The renderer works out the rule in force (`PowerPolicy`) and holds
  the frame rate at 30 fps at most; the controller draws what that rule allows (`WallpaperPower.EffectiveMode`,
  re-implemented from the Mac's `effectiveMode(_:under:)`, which is Verso-attributed): Line patterns for every type but
  Your wallpaper and Colour only (Low power visuals, Energy saver), Colour only for all but Your wallpaper (a "Colour
  only" battery rule), and the chosen type otherwise, with a pinned or matched heavy GPU effect swapped for a light one.
  The chosen type is kept and returns when power saving ends; YouTube's player closes while power saving shows another
  type; animated covers and System audio pause as before. Under Performance a caption says what power saving is doing
  (the frame rate held, or a rule other than Low power visuals in force); it reads the Low power visuals switch from
  the settings, as the Mac does, so it shows from the moment the switch is on, also while the wallpaper is paused and
  the renderer reports nothing (`PowerCopy.Current`). Until 14 Nov 2026 Energy saver only held the
  frame rate (the row said it paused the wallpaper, which it never did) and the visualiser showed the album colours.
- **Performance › Show player on hover** (live, `showControlsOnHover`, with the Mac's two captions, less their mention
  of search: `DesktopPlayerCopy`). The Mac's settings have no choice for the seek bar's time label
  (`desktopPlayerTimeMode` is set by clicking the time on the card), so neither does Windows.
- **Readings, Music players and Timing, the last rows** (live since `port/lyrics-players-gaps`):
  - *Readings › Import readings from LRC…*: Windows' file picker (`.lrc`, `.txt`, up to 1 MB, decoded as lyric imports are);
    the file's readings are matched to the lines showing by time (`LocalSidecars.AttachingReadings`), shown at once
    and saved with the recording as a pin, the lyric source and its per-source offset kept
    (`AppController.ImportReadingsFile`). The button waits for timed lyrics and says why; an unreadable file warns; a
    file whose timestamps fall on no line changes nothing and says so.
  - *Readings › Show translations under lyrics* (`showTranslations`): see the key table and READINGS-WINDOWS.md.
  - *Music players › Player* (`player`, `PlayerChoiceCombo`): Automatic, Apple Music and Spotify always, every player
    sharing now and the current choice (the Mac's `Choice.offered`). `FollowedSessionSource` sits between GSMTC and the
    monitor: only the chosen player's sessions are handed on, and a new choice moves the monitor at once. The other
    players' sessions keep the change notifications GSMTC's wrapper always subscribes to, but nothing reads what they
    play. The Mac's web and local player switches exist for macOS permission prompts and have no Windows counterpart.
  - *Timing › Ranking*: the Mac's "Prefer word timing" and "Prefer word-timed LRCLIB" (`custom.preferWordTiming`,
    `custom.preferWordTimedLRCLIB`) are retired on the Mac (LyricSources.swift: "no longer read: word and mixed timing
    always rank first, with LRCLIB after Music's own lyrics"), so Windows has neither key nor switch; the Ranking card
    carries the Mac's ranking text (`LyricSourceSnapshot.RankingText`).
- **Live preview** (`SettingsPreview`, `Lunalyr.Shell.Rendering.SettingsPreviewRenderer`): at the top of Lyric style,
  the scene on the wallpaper (the controller's scene, clock, background and the composition it draws: the chosen one,
  the one remembered for the music, or Match the music's)
  drawn by the wallpaper's own layers into a 640×360 offscreen surface on its own thread at 15 fps, laid out as a
  1080-line display, read back into a `WriteableBitmap`. It draws only while Lyric style shows and the window is
  visible, and lets its device go when you leave the page. About 5% of one core while showing; about 100 MB more
  working set while it exists (a second Direct3D device).
- **Accessibility.** Every control is named after its row for Narrator, with the description (and any note) as help
  text; sliders announce their value in words ("Lyrics 0.25 seconds earlier"); section titles are headings. Colours
  are theme resources set through styles (`App.xaml`), so the App theme, light, dark and high contrast all apply per
  element. The window adds no animations of its own; with Windows' "Animation effects" off, the entrance menu says
  every entrance plays as a simple fade, as the wallpaper and the preview do.
- **The loader** (the Mac's `SettingsLoader`, Test Build 88; `SettingsWindow.Loader.cs`, rules in `OnboardingMedia`'s
  `SettingsLoader`): the first Settings window of a launch opens on `WelcomeGlass.mp4` (muted, at 2×, the square video
  1.6 times the window's shorter side, centred and clipped, on black, the caption buttons drawn light), builds its first
  page behind it once the logo has been drawn, then fades it out over 0.25 s (ease in) `SettingsLoader.Remaining`
  after opening: 0.75 s at most, never a wait of its own making (measured on this PC: the first page built in about
  0.5 s behind it). A click removes it at once. Skipped with Windows' animation effects off, without the video, after
  the first opening of the launch and in quiet windows (`--quiet-windows` checks), unless `--settings-loader-capture`
  asks for it.
- **App theme** (General): follow Windows, light or dark, for Lunalyr's windows only (`Root.RequestedTheme` and the
  title bar's caption buttons). `--theme` overrides it for one run.

## Onboarding (milestone 8; the Mac's "Stage" since Test Build 203: seven dark steps)

The Mac's first-run welcome (`Sources/UI/Onboarding/`), adapted; reworked on 14 Nov 2026 to the Mac's Test Build 88,
then rebuilt on 8 Dec 2026 as the Mac's Test Build 203 "Stage" (7cf6149, e6d0cfb; the Sound step 92d22c7; shown once
after an update, f896955; shown again it changes no setting, 09aa341). The flow, its words and the rules for its moving
pictures are in `src/Lunalyr.Shell/Onboarding/` (`OnboardingFlow`, `OnboardingCopy`, `OnboardingChoices`,
`OnboardingSoundAccess`, `OnboardingRevision`, `OnboardingGate`, `OnboardingNavigation`, `OnboardingPlayers`,
`OnboardingTypefaces`, `OnboardingMedia`; tested without a window, `tests/Lunalyr.Shell.Tests/Onboarding/`:
`WelcomeTests`, `OnboardingReworkTests`, `OnboardingSoundTests`, `OnboardingRevisionTests`,
`OnboardingAgainKeepsSettingsTests`, `TypefaceStepTests`); the window is `src/Lunalyr.App/Onboarding/`
(`OnboardingWindow` with its steps and opening, `OnboardingStage` for the Stage's sizes, colours and controls,
`OnboardingArt`, `OnboardingMediaViews`, `LayoutThumbnails`, `WindowCapture`), shown by `App.Onboarding.cs` and
`Hosting/AppHost.Onboarding.cs`. The previews in `docs/previews/onboarding/` are of the eight-step welcome and wait to be
retaken.

**Media** (`src/Lunalyr.App/Assets/Onboarding/`, copied to the app's folder):

- `OnboardingWelcome.mp4`, `OnboardingKaraokeStage.mp4`, `OnboardingKaraokeNeon.mp4` (960 × 598, 30 fps, 8 s, H.264,
  no audio track, about 0.6 MB each) with their posters (`.jpg`): Lunalyr's own offscreen renders of invented songs,
  made by `tools/CompositionPreview` (`-onboarding <folder>`, `OnboardingRecordings.cs`): the album gradient wallpaper
  with the lyric layers over it, as the desktop draws them. Nothing is captured from a screen and nothing plays. The
  welcome is the Mac's montage in Windows' layouts (Text messages, Fable, karaoke's Stage, Hinge, two seconds each,
  cross-fading); the karaoke ones are karaoke's Stage and Neon with the score strip and an invented singer.
- `OnboardingReadings.mp4` (960 × 620), the owner's recording, unchanged.
- `WelcomeGlass.mp4` (the glass logo opening), `DiscordStatus.gif` (a recording of a Discord member list) and
  `LunalyrIcon.png` (the guide's).
- The Mac's layout stills and menu-bar panel still are not shipped: the layout tiles are drawn by the wallpaper's own
  layers (`LayoutThumbnails`, held still) and the tray panel is drawn in XAML (`OnboardingArt.TrayPanel`, the song with
  its cover, the line being sung and its rows). A picture of the real panel can replace it later.
- All of it together stays under 6 MB (`OnboardingReworkTests`).

**Playback:** each video is a `MediaPlayer` shown by a `MediaPlayerElement` (`MutedVideo`), muted with its volume at 0
before a source is set, with its command manager and transport controls off, so it never becomes a media session in
Windows' media controls. A player exists only while it may play and is disposed when it may not: the recordings loop
only while their step is on screen in the active window, with Windows' animation effects on, outside quiet windows and
captures (`OnboardingClips.Plays`); otherwise the poster shows. A recording fills its step's picture around its focus
(`OnboardingClips.Frame`; karaoke's at 0.8 of the height rather than the Mac's 0.6, because Windows' karaoke lines sit
lower; the Sound step shows karaoke's pitch strip).

### When it shows

- **By itself, on a true first run:** the settings store found neither `settings.json` nor its backup in the data
  folder at launch, and nothing went wrong reading them (`OnboardingGate.IsFirstRun`).
- **Once after an update that changed it** (`OnboardingRevision`, the Mac's f896955): `onboardingRevision` in
  `settings.json` records the revision last seen; when it is lower than `OnboardingRevision.Current` (3, the Stage) the
  next launch shows the welcome once, as "shown again" (Done only at the end), and finishing records the revision.
- **Never** with `--demo`, a capture flag (`--onboarding-capture`, `--floating-capture`, `--ticker-capture`,
  `--hud-capture`, `--settings-loader-capture`), `--stats`, `--seconds`, `--settings`, `--settings-page` or `--lyric-card`: a check, or a launch that
  asked for another window. `--quiet-windows`, `--no-playback`, `--data` and links don't stop it; with
  `--quiet-windows` it opens unactivated at the bottom of the z-order like every other window. Nor does a launch-at-login
  start (`--login`), which holds the update's showing back for a later launch.
- **When:** as soon as WinUI is up (`AppHost.ShowPendingUi`), before the players and the wallpaper have started; the
  music step says "Looking for players…" until they have, and follows from then on.
- **Again:** Settings › General › Welcome › Show welcome… shows it from the first step (one already up comes forward).
  Shown again, finishing just closes: the last step has Done only.
- **While it is up**, Settings asked for from the tray or a second launch brings the welcome forward instead (the Mac's
  Settings window defers to onboarding the same way). Open Settings at the end closes it first, then opens Settings.

### How it ends: `onboardingDone`

However it ends, it counts as seen and `onboardingDone` and `onboardingRevision` are saved at once
(`OnboardingGate.Complete`): **Done**, **Open Settings** (which also opens Settings), or **closing it early** (the close
button, Esc or Alt+F4): the welcome doesn't nag. **Quitting Lunalyr with a first run's welcome open also counts**
(recorded at shutdown). That differs from the Mac, which shows it again at the next launch if the app quit with it open:
on Windows whether that would happen would depend on whether anything had written `settings.json` meanwhile, so it is
one rule instead. Quitting with an after-update welcome open records nothing, so it shows again at the next launch, as
on the Mac. `onboardingDone` is only ever set.

**Shown again, it changes nothing by itself** (the Mac's 09aa341): every control writes only when used, through a pure
function that returns the same settings when the choice is the one already made (`OnboardingChoices`,
`OnboardingCopy.WithVideoWallpaper`), and a switch refreshing from the settings doesn't write (the settings context
ignores changes while it loads). `OnboardingAgainKeepsSettingsTests` walks every step and Done against a temp store and
compares `settings.json` (all but `onboardingRevision`); the captures below compare a seeded `settings.json` too.

### The window

A fixed 640 × 540 DIP window (the Mac's size, its title bar included), centred on the main display's work area, with a
see-through title bar and only a close button; in the taskbar and Alt+Tab while it is up, titled "Welcome to Lunalyr".
**Always dark** (the Mac's Stage), whatever Windows' theme, the App theme setting or `--theme`: the ground is #09090B,
text white (62% for body text, 78% with high contrast on), rules white at 12%, the accent peach #FFB89E (Continue, the
lit progress, chosen tiles and tabs, switches on).

- **A step** is a picture from the very top of the window, under the title bar (a recording, or the look step's live
  preview), with its page on the dark ground below: 40 from the sides, 22 under the picture (44 with none). Picture
  heights: welcome 340, sound 112, lyrics 170, karaoke 280 (the Mac's Test Build 203 has 214, which made room for its
  Learn tunes switch; Windows learns no tunes). Titles 24 (the welcome's 26, the look's 20) in Segoe UI Variable Display
  Semibold standing in for the Mac's SF Pro Expanded; body 13, small 12, captions 11.5. The page scrolls only if larger
  text makes it taller than the window.
- **Progress:** a 22 × 3 segment per step along the top, 4 apart, those reached lit (over 0.28 s); one element to
  Narrator, "Step 2 of 7", with the step's name.
- **The foot:** Back as a plain text button and Continue as a peach pill at the trailing edge (Done and Open Settings on
  a first run's last step), fading in with the step.
- **Motion:** the new step moves in from the trailing edge (the leading one going back) and fades in as the old one moves
  out the other way, 0.28 s (an exponential ease out standing in for the Mac's spring); parts and tabs fade in 0.16 s;
  with animation effects off, a 0.18 s cross-fade.
- **The opening:** the first time the welcome opens in a launch, on its first step, a black overlay covers the whole
  window with `WelcomeGlass.mp4` playing muted in the middle, sized so the logo's glass tile is half the window's
  height (`WelcomeGlass.VideoSide`); the foot is hidden and does nothing. When the video ends its last frame holds
  0.35 s, then the overlay cross-fades (0.6 s) into the welcome; a click, Enter or Space skips it (the same fade), and it
  gives up after 8 s whatever the player says. Never under animation effects off (`WelcomeGlass.OpensOnIntro`), in a
  quiet window, Back to the first step, or the welcome shown again in the same launch.
- **Keys:** Enter presses the primary button (Continue, Open Settings, Done) unless the focused control takes Enter
  itself; Alt+Left is Back; Esc closes it early. On each step the primary button gets the keyboard focus, but only while
  the window is active, so a quiet window never takes it. A held Enter doesn't repeat through the steps.
- **Narrator:** each step's title is a level-1 heading; a new step is announced ("Step 2 of 7, Your music") with a UI
  Automation notification; every control is named after its row, with its caption as help text; the pictures are
  skipped.
- **Animation effects:** the steps' movement, the opening, the recordings and the Discord recording only while Windows'
  Animation effects are on (read each time, never changed); otherwise steps cross-fade and the pictures hold still, as
  they do in a quiet window and in captures.

### The steps

| Step | What it shows and does |
|---|---|
| Welcome | The welcome recording (340 high); "LUNALYR" in peach, "Every word, right on time." and the Mac's sentence. |
| Your music | "Let it see what's playing": Lunalyr follows any app that shares what it plays with Windows, **Windows asks nothing**, and it only reads the song and its position. A group lists the players GSMTC has sessions for, each Playing/Paused, the one followed marked (`OnboardingPlayers`, read only, never a command), then Follow, Settings › Music players' Player, the same setting (`PlayerChoiceCombo`); with one player chosen the others read "Not followed: Lunalyr follows … only". Under it, other players (browsers count) and AirPlay (Settings › General's Receive AirPlay). |
| Sound & microphone | The Mac's Sound step (92d22c7) over karaoke's pitch strip: system audio (always allowed on Windows: any app may hear what the PC plays, no prompt, no switch) and the microphone (no prompt for a desktop app either; Windows' privacy switches decide). The microphone's row reads them with `MicrophoneAccess.Allowed` (the registry, never the device) when the step appears and when the window is active again; while they keep it from desktop apps, the row says so and offers **Open privacy settings**, which opens `ms-settings:privacy-microphone` and nothing else. Nothing on the step opens a microphone or an audio device, and Continue asks nothing (`OnboardingSoundAccess`). |
| Look | The live preview (Settings' `SettingsPreview`, 398 × 224, unframed; drawn only while the window is visible), "Your look" and four tabs kept in the flow so Back returns to the one showing (`OnboardingFlow.LookPart`). **Wallpaper:** seven tiles (every type but Music video, the Video tab's switch) with their glyphs, Image or video with nothing imported opening the file picker and importing, and a line on what the type draws. **Layout:** Custom Mix, four layouts drawn by the wallpaper's own layers with the sample line, held still (Portal, Mosaic, Torque, Text messages; the one in use leads when it is another, Road and Book included, `LayoutChoices.Shown`), "+10" for the rest, and what the chosen one does. **Typeface:** the faces installed on this PC that need no download (`OnboardingTypefaces`), each setting the sample in its face; a choice goes to every lyric style. **Video:** "Play music videos as the wallpaper" (`OnboardingCopy.WithVideoWallpaper`), Framing (`musicVideoFraming`) and "Search YouTube for videos" (`musicVideoOnline`, off by default) with Settings' caption on what YouTube receives. The wallpaper follows at once. |
| Lyrics | "Read along" over the readings recording (170 high): where lyrics come from (sent only the song's title, artist, album and length), nudging the timing from the tray panel, readings with Settings' display choice (`romanizationDisplay`), and Show translations (`showTranslations`): translations that come with the lyrics, never sent anywhere to be translated. |
| Karaoke | "Karaoke night" over a recording of a look (280 high), with Stage and Neon as tabs that only swap the recording; turned on in the tray panel, the mics and Karaoke Controls; the other looks named; singing from an iPhone over AirPlay. No Learn tunes switch: Windows learns no tunes. |
| Extras & tray | "Encore": where Lunalyr lives and the way back (under ^, open Lunalyr again). **Extras:** Desktop player (`showControlsOnHover`), Floating lyrics (the lyric surface, which swaps the lyric style with it), Discord status (the recording of it, then Off or what it shows: Lyric line, Song and lyric, Song, Artist, the Mac's one Status shows choice over `discordPresence`, `discordStatusText` and `discordLyric`; it talks only to the Discord app on this PC), lyric cards. **Tray:** the tray panel drawn in miniature (138 × 230), Lyric by the tray (`trayLyric`), Launch at login, and "Every feature: Lunalyr Guide", which opens the guide (it never opens by itself). No global shortcuts row: the owner removed them. |

**Launch at login** is the same switch as Settings › General's (see "Startup, updates and packaging"). The window takes
two delegates from its host, `AppHost.IsLaunchAtLoginOn` (`Func<bool>`) and `AppHost.SetLaunchAtLogin`
(`Func<bool, string?>`: an error sentence or null), both on `LaunchAtLoginSwitch`; after a change the switch shows what
Windows' entry now says, and an error shows under it (in `--demo`/`--data` runs: "isn’t changed by test runs").

### Checks: `--onboarding-capture`

```powershell
Lunalyr.exe --demo --data $env:TEMP\lunalyr-welcome --quiet-windows --seconds 30 `
  --onboarding-capture $env:TEMP\welcome-look.png --onboarding-step look
```

`--onboarding-step` takes a step (name, title or 1–7; `tray` is the last), a part of the look step (`look-layout`,
`look-typeface`, `look-video`; `look-lyrics` is the old name of `look-layout`), `karaoke-neon` (the karaoke step on
Neon's recording) or `opening` (the glass logo opening, played muted in the quiet window for the capture and caught
about 1.2 s in, with the glass formed; the log gives the video's position). Captures show the recordings' posters.

The data folder's `settings.json` needs `"wallpaperPaused": true` (else the demo draws over the desktop). The window
opens unactivated at the bottom, is drawn with `PrintWindow(PW_RENDERFULLCONTENT)` into a bitmap, cropped to its
visible frame and written as an opaque PNG; the log says "Welcome capture (look) written to …; foreground: False." and
Lunalyr quits. The capture shows a first run's foot and records nothing.

## Floating lyrics (milestone 7)

The Mac's floating lyrics (`FloatingLyrics.swift`, `FloatingLyricsController.swift`, `FloatingLyricsView.swift`,
`FloatingLyricsSection.swift`): the lyrics in a see-through window over every app instead of on the wallpaper, with
their own style. Details, checks and what wasn't seen live: [milestones/M7.md](milestones/M7.md).

- **Either/or.** `lyricsSurface` is `desktop` or `floating`, never both. While floating, the wallpapers keep their
  background (picture, video, visualiser…) but draw no lyric layer and no text backing; the settings preview still
  shows the style being edited (the renderer's per-display `Draws` and the preview's own panel). Pause wallpaper freezes the wallpapers
  (`PerformanceOptions.PauseWallpaper`) and leaves the floating lyrics running, as on the Mac; the renderer stops for
  a pause only while the lyrics are on the desktop.
- **Two styles.** `LyricStyleProfiles` keeps the lyric style per surface. The app's ordinary keys always hold the
  style in use; switching stores it as `lyricStyleDesktop` / `lyricStyleFloating` and loads the other. The first switch
  to Floating starts from the desktop's style with `lyricScale` 1 (Floating has its own text size). Style keys:
  `fontChoice`, `fontFamily`, `lyricComposition`, `constellationSpread`, `constellationLinkOpacity`,
  `wordRevealByStyle`, `wordArrival`, `wordArrivalByStyle`, `nextWordPreviewByStyle`, `nextWordPreviewLead`,
  `wordEntranceMix`, `echoStrength`, `lyricScale`, `showInterludes`, `wordSymbolsEnabled`,
  `actionWordsEnabled`, `actionWordsStrength`, `editorialTypography`, `editorialAmount`,
  `randomizeLyricFonts`, `rotateLayouts`, `backingVocalsLayer`, `backingVocalStyle`, `creditsLayer`, `openingTitle`,
  `openingTitleCover`, `romanizationDisplay`, `lyricColourMode`, `lyricColourSpeed`, `lyricColourStrength`,
  `lyricColourCustom`, `lyricColourPastel`, `lyricHighlightMode`, `lyricHighlightCustom` (the Mac's list where Windows has the setting;
  translations have none yet). Remembered styles are not part of a style: they belong to the music.
- **When it shows** (`FloatingVisibility`, ported): Floating chosen and a song with lyrics (timed and not all
  instrumental, or plain) playing; a pause keeps it up for 10 s; none found, nothing playing or still looking hide it.
  Edit position shows it even with nothing playing ("Lyrics appear here"). It fades in and out over 0.25 s (at once
  under Reduce Motion) and to 18% while the pointer is over it (`floatingFadeUnderPointer`, a 250 ms poll of the
  pointer, only while it shows).
- **The window** (`Platform/Desktop/FloatingWindowHost.cs`, its own thread): a `WS_POPUP` with `WS_EX_NOACTIVATE`,
  `WS_EX_TOOLWINDOW` (never in Alt+Tab or the taskbar), `WS_EX_TOPMOST` (re-asserted when another window comes to the
  front and every 2 s while shown, so it stays over full-screen apps), `WS_EX_NOREDIRECTIONBITMAP` (DirectComposition,
  per-pixel alpha) and `WS_EX_LAYERED | WS_EX_TRANSPARENT` (click-through). Shown with `SWP_NOACTIVATE |
  SWP_SHOWWINDOW`, moved with `SWP_NOACTIVATE`, `WM_MOUSEACTIVATE` answers `MA_NOACTIVATE`: nothing it does takes the
  foreground or the keyboard. Per-monitor DPI v2; it re-places itself on display, DPI and work-area changes.
- **Its surface** (`RenderEngine.Floating.cs`): one more surface on the render thread, with a composition swap chain on
  the GPU that drives its monitor (the engine's own `AcquireGpu`/`CreateSwapChain`), resized in place
  (`ResizeBuffers`) when the window is, moved to another GPU with its monitor, recovered after device loss, and kept
  through wallpaper rebuilds. It follows the frame-rate cap and power saving; it hides only with its window or the
  screens (`SurfaceActivity.ForFloating`): covering windows and full-screen apps are under it. It draws the lyric
  composition chosen for the wallpaper on a scene with `LyricStyle.FloatingTextSize` (`ViewportMetrics.ForText`: the
  text size in points, the stage 94% × 88% of the window) and a palette judged against the shade
  (`FloatingBackdrop.Luminance`). `FloatingFrameDrawer` adds the shade (black at 72% × strength, fading out 22% in
  from the sides and 30% from top and bottom; with transparency effects off a nearly solid rounded panel), one soft
  shadow for the whole stage, and edit mode's chrome. The opening title is compact and centred in the window, and the
  interlude dots wait for it.
- **Place** (`FloatingFrame`, `FloatingDisplay`): seven presets 24 points inside the work area (so clear of the taskbar
  on any edge; an auto-hidden taskbar's edge is reserved too, read with `ABM_GETAUTOHIDEBAREX`), sized from the text size
  (`19 × text` wide, `4.6 × text` tall) unless a size was set by hand on that display. Custom: **Edit position…** makes
  the window take the pointer (never the keyboard): drag it to move, drag the corner grip to resize, **Done** (in the
  window or in settings) locks it again; the frame is kept per display (`floatingFrames`). Closing settings ends edit
  position; it is never saved. **Reset size** forgets frames and sizes.
- **Settings › Lyric style:** "Show lyrics" (On the desktop / Floating over apps, with the Mac's caption naming the
  style being edited), then the Floating lyrics section: Size (Small, Medium, Large), Text size, Shade behind lyrics,
  Fade when the pointer is over them, Place (a small screen with its taskbar and a spot per preset, and Custom),
  Display (only with more than one; names from DisplayConfig, "Main display" first), Edit position… / Done and Reset
  size. Lyric size hides while floating; Readings says it changes the Floating style.
- **Links and Hide lyrics:** `lunalyr://floating` switches the surface (see "Shortcuts, links and the action HUD"), and
  Hide lyrics hides the window (`FloatingVisibility`'s `LyricsVisible` is `!lyricsHidden`).
- **Not built:** the Mac's menu-bar "Floating" toggle (the tray flyout has no such tile) and mirroring.

## Shortcuts, links and the action HUD (milestone 7)

The Mac's `GlobalHotkeys.swift`, `LunalyrExtrasShortcuts.swift`, `LunalyrLinks.swift`, `ActionHUD.swift` and the
actions and notes of `LunalyrExtras.swift`. Logic in `src/Lunalyr.Shell/Extras/` (tested with fakes), Win32 in
`src/Lunalyr.App/Extras/` and `Hosting/AppHost.Extras.cs`. Checks and what wasn't seen live:
[milestones/M7.md](milestones/M7.md), "Shortcuts, links and HUD".

### No global shortcuts

Windows has no global keyboard shortcuts (the owner's call, 14 Nov 2026: "no keyboard shortcuts are needed"). Nothing is
registered with Windows. The actions the Mac's shortcuts run (`HotkeyAction`, `LunalyrExtras.Perform`) stay for
`lunalyr://` links and tests. Settings › General keeps **Tray** and **Lyrics on screen** (Hide lyrics, Karaoke, and hiding
them while a display is mirrored). A settings file from an earlier build may hold `globalShortcuts`,
`globalShortcutModifiers`, `globalShortcutsOff` and `globalShortcutsOn`: they are ignored when read and dropped when the
file is next written. The lyric card's seam is `AppHost.OpenLyricCard` (`Func<bool>`), which `lunalyr://card` calls.

### `lunalyr://` links

| Link | Does |
|---|---|
| `lunalyr://toggle` | Show or hide lyrics |
| `lunalyr://card` | Open lyric card |
| `lunalyr://settings` | Open Settings |
| `lunalyr://floating` | Lyrics between the desktop and floating ("Lyrics floating over apps" / "Lyrics on the desktop", Windows' own note: the Mac's answer is its Shortcuts dialog) |
| `lunalyr://join/<room>` | Checked (exactly ten `a–z0–9`), then a note: Windows has no listen-along relay yet. Nothing connects. |

- **Checked before anything happens** (`LunalyrLink.Parse`, by hand rather than `System.Uri`): the scheme, then `//`,
  a host of letters only (no user, password or port), no query or fragment (not even an empty one), nothing outside
  printable ASCII, at most 256 characters, the raw path (no percent-decoding, so `%61bc…` and `../` never pass), one
  trailing slash allowed. Anything else, other hosts (`quit`, `share`) included, is logged ("Ignored a link that isn't
  one of Lunalyr's: …", escaped and cut short) and ignored.
- **Arriving:** a second launch forwards its links (no settings window opens for them); a link that starts Lunalyr
  waits until start-up has finished, and links run in the order they came. Each runs as its shortcut does, its note in
  the HUD.
- **Registration (milestone 8's installer; the app never writes it):** per user, under `HKCU\Software\Classes\lunalyr`:
  `(Default)` = `URL:Lunalyr link`, `URL Protocol` = `""` (empty), `DefaultIcon\(Default)` = `"<install>pp\Lunalyr.exe",0`,
  `shell\open\command\(Default)` = `"<install>pp\Lunalyr.exe" --link "%1"` (`Lunalyr.Install.InstallRegistry`).
  `--link` keeps a link with quotes in it from adding flags (`--data`, `--stats`…). Links go to the instance using the
  default data folder. Uninstalling removes the key while it still opens that install. See [PACKAGING.md](PACKAGING.md).

**Resizing the floating window (14 Nov, after the owner found the corner didn't resize):** in Edit position any edge or
corner resizes, as a window's own border does (the Mac has only the corner grip, which stays): within 8 points of an
edge, that edge moves (two near a corner), within the screen's work area and never below 220 × 64 points; the cursor
shows the direction. `FloatingEditChrome.EdgesAt`, `FloatingFrame.Resized`. Every edit-mode drag is logged ("moving
from…", "resizing from Right, Bottom…", "placed at…") so a drag that doesn't take shows in the log.

### The action HUD

- **What:** a capsule with a Segoe Fluent Icons glyph (standing in for the Mac's SF Symbol) and the note, centred at
  the top of the work area of the display the pointer is on (6 points below it, and at least 30 below the display's
  top edge, clear of a taskbar docked or auto-hidden there), in a 560 × 56-point window (per-monitor DPI). In over
  0.16 s settling 6 points down, held 1.4 s, out over 0.28 s, then hidden; a second note while it shows changes the
  text in place and restarts the hold. Under Reduce Motion (Animation effects off) it only fades, as the Mac's does.
- **When:** every note from a shortcut or link; from Lunalyr's own controls only while the wallpaper is paused (the
  tray's Pause wallpaper says "Wallpaper paused"). Windows draws no wallpaper notes, so the HUD is where they're seen.
- **Never in the way:** a layered `WS_POPUP` with `WS_EX_TRANSPARENT | WS_EX_LAYERED | WS_EX_NOACTIVATE |
  WS_EX_TOOLWINDOW | WS_EX_TOPMOST` (`ActionHudStyles`), shown with `SW_SHOWNOACTIVATE` and `SWP_NOACTIVATE`,
  `WM_MOUSEACTIVATE` → `MA_NOACTIVATE`, `WM_NCHITTEST` → `HTTRANSPARENT`, and `WDA_EXCLUDEFROMCAPTURE` (out of
  screenshots and sharing, the Mac's `sharingType = .none`). Drawn with Direct2D into a premultiplied DIB for
  `UpdateLayeredWindow`; light or dark app mode, Transparency effects off (opaque) and contrast themes are followed
  (`--player-debug light|dark|opaque|contrast|reduce-motion` force them for checks).

### Hide lyrics

`lyricsHidden` (kept across launches, as the Mac's): the renderer fades the wallpapers' lyric layer out over 0.45 s
and back over 0.6 s (`RenderEngine.SetLyricsShown`, the Mac's `LyricVisibility`, multiplied with the desktop player's
focus), the text backing goes with it, and the floating window hides. A launch with them hidden starts hidden. The
settings preview still shows the lyrics (the Mac's preview follows Hide).

**While a display is mirrored** (`hideLyricsWhileMirroring`, the Mac's `custom.hideLyricsWhileMirroring`): Windows'
counterpart of a mirror set is a duplicated display (Win+P › Duplicate, a projector, a TV, a wireless display), one
DisplayConfig source shown on two or more monitors (`DisplayMirroring`, read only, never changed). The tray window's
`WM_DISPLAYCHANGE` reads it at once and again 2 s later (the Mac's screen observer is on Verso lines, so this is
re-implemented from its behaviour). While one is, the lyrics fade from every wallpaper and the floating window hides
(`AppController.SetHiddenByMirroring`); the user's own Hide is untouched. `LunalyrExtras` keeps the Mac's state machine:
Show lyrics anyway holds for that mirroring, a lapse under 10 s is the same mirroring and says nothing again, the HUD
says "Lyrics hidden while a display is mirrored" once, and the show/hide action reads "Show lyrics anyway" while
mirroring is what hides them. Settings › General has the switch with the Mac's caption (what mirroring is doing now)
and, while mirroring hides the lyrics, Show lyrics anyway. The Mac asks once, in its menu-bar banner, whether to keep
hiding; Windows has no such banner, so the choice is the switch (on until chosen). Not tried live: duplicating a
display on the development PC would change Windows' settings.

### `LunalyrIntents.swift`

Not applicable: App Intents are the Mac's Shortcuts app and Siri. Windows' counterpart is the links: anything that can
open a URL (a `.url` file, a Stream Deck, AutoHotkey, the Run box) runs the same commands. `doneText` is kept
(`LunalyrCommand.DoneText`) and logged when a link runs.

## Tray lyric and Discord status (milestone 7)

Settings › General's "Tray" and "Discord and lyric card" rows for these two are live. Both are **off by
default**. Checks and ported tests: [milestones/M7.md](milestones/M7.md), "Discord and tray lyric".

### Tray lyric (the Mac's menu-bar line)

The Mac shows the line being sung as text in the menu bar, beside Lunalyr's icon (`MenuBarLyricTicker.swift`).
Windows can't put text in the notification area: an icon there is a 16-pixel image, and nothing else may draw inside
the taskbar. The stand-ins were:

| Option | Why not (or why) |
|---|---|
| The tray icon's tooltip | Seen only while the pointer rests on the icon, after Windows' hover delay; the Mac's line is there all the time. The tooltip keeps saying the song and the status. |
| Text drawn over the taskbar | Explorer owns the taskbar; a window over it covers pinned apps or the overflow, whose width Lunalyr can't know (Windows 11's taskbar is XAML inside Explorer). |
| The taskbar thumbnail | Lunalyr has no taskbar button (it lives in the tray), and a thumbnail shows only on hover. |
| **A small strip beside the clock** (chosen) | Always visible like the Mac's line, never in the way: click-through, never activated, out of Alt+Tab, and only as wide as the song's widest line. |

- **The strip** (`App/Ticker/TrayTickerWindow.cs`, its own thread): a `WS_POPUP` with `WS_EX_LAYERED |
  WS_EX_TRANSPARENT` (clicks go to whatever is under it), `WS_EX_NOACTIVATE`, `WS_EX_TOOLWINDOW` and `WS_EX_TOPMOST`;
  shown with `SWP_NOACTIVATE`, `WM_MOUSEACTIVATE` answers `MA_NOACTIVATE`, `WM_NCHITTEST` `HTTRANSPARENT`. Drawn with
  Direct2D and DirectWrite (Segoe UI Variable Text, 13 points, `TickerFont`) into a bitmap it owns and handed to
  `UpdateLayeredWindow` only when something changes, never on a frame loop: a rounded pill in the taskbar's light or
  dark (Windows' `SystemUsesLightTheme`, read only), 28 points tall.
- **Place:** the corner of the main taskbar's display nearest the clock, 8 points clear of the taskbar and the edge
  (`TrayLyricTicker.Place`): bottom right for a taskbar at the bottom or right, top right for one at the top, bottom
  left for one on the left. An auto-hidden taskbar's edge is kept clear too. It moves with display, DPI and work-area
  changes.
- **What it shows** (`TrayTickerModel`, the Mac's `refresh`): the line being sung on the wallpaper's clock (both
  offsets), readings in its place when they replace the lyrics, ♪ between lines and in breaks, a line too wide for
  "Longest line" in two halves (the second from its first sung word), dimmed while the music is paused, "Wallpaper
  paused" with Segoe Fluent Icons' pause glyph while the wallpaper is, "Lyrics hidden" while Hide lyrics is on, and
  a quiet ♪ for 2 s between songs before it leaves. Its width is set once per song from its widest line, so it never jumps while lines change.
- **When it wakes:** once per change (the next line, the second half, a finished line giving way to ♪), at least every
  2 s while playing to catch a scrub, every 2 s while the music is paused, and never otherwise: no song, no timed
  lyrics, a paused wallpaper or sleeping displays (`GUID_CONSOLE_DISPLAY_STATE`) leave it waiting for a change. The
  wake is a one-shot coalescable timer with the Mac's tolerance (0.03 s for a line start). The new line rolls up into
  place over 0.32 s (ease-out), a 0.18 s cross-fade with Windows' "Animation effects" off; lines closer than 0.3 s swap
  without the roll.
- **Full-screen apps:** like the Mac's menu bar, it hides while a full-screen app, a game or presentation mode has the
  screen (`SHQueryUserNotificationState`, checked on each change and every 2 s while shown or hidden behind one, never
  while the displays sleep) and comes back after. Topmost is set when it shows and not re-asserted, so menus, the tray
  flyout (which opens in the same corner) and other pop-ups opened later cover it.
- **Settings:** `trayLyric` (off) and `trayLyricLength` (16–64 characters, 36; an average character of the font turns
  it into points). The Mac's menu on the item (Hide lyrics, Pause, Copy card, Tap to sync, Hide this line) isn't
  ported: the strip takes no clicks, and the tray icon has its own menu and flyout.

### Discord status (Rich Presence)

The Mac's `DiscordPresence.swift`: the song and the line being sung on the user's Discord profile, with "Play this
song" and "Get Lunalyr" buttons for others (Discord never shows a person their own).

- **The connection** (`Core/Extras/DiscordTransport.cs`): Discord's desktop app listens on the named pipes
  `\\.\pipe\discord-ipc-0` … `9` (the Mac's `$TMPDIR/discord-ipc-N` sockets). `DiscordPipeDialer` lists `\\.\pipe\`
  (which opens nothing) and connects to the first that answers; the handshake is opcode 0 `{"v":1,"client_id":…}`,
  Discord answers READY (with the user's display name for the status row), then each update is opcode 1
  `SET_ACTIVITY` with Lunalyr's process ID; an empty activity clears it. Frames are a little-endian opcode and length,
  then JSON. One reader per connection answers PING, logs ERROR and closes on CLOSE or a broken frame. No library,
  no sign-in, no secret.
- **Restarts:** the last activity is kept; a Discord that starts later, or comes back after quitting, is looked for
  every 20 s (the first look straight after it went) and shown it at once; a write that
  finds Discord gone dials again immediately. The status row says "Waiting for Discord" (with "Open the Discord desktop
  app; Lunalyr connects once it's running.") or "Connected as {name}".
- **What is shown** (`DiscordPresence.Activity`, the Mac's rules and words): Listening; details "Title · Artist"
  ("Paused · …" while paused); the status the line read 2.5 s ahead ("Lyric lead", 0–6 s), "♪ Instrumental" in intros
  and breaks, or the song or artist by choice (always the song or artist while Hide lyrics is on or the wallpaper is
  paused); the album on hover; the cover (or Lunalyr's icon); the progress bar
  (kept still unless the song was scrubbed). Every text field is cut to Discord's 128 UTF-16 units between whole
  characters; a button Discord would refuse is dropped rather than losing the whole activity.
- **Play this song:** a song.link page (`https://song.link/i/{Apple ID}`) that lists the song on every service. Windows'
  media sessions carry no Spotify track ID, so the link always comes from Apple's public search (the Mac's
  `CatalogueMatches`, `https://itunes.apple.com/search?term={artist} {title}&media=music&entity=song&limit=8`, the
  title and artist only, the generic User-Agent, 6 s), and only from a result whose title and first-named artist are
  the song's own. The cover comes from the same search (a looser match is fine for it). A song is searched for once
  (the last 256 kept); a miss is asked again after 10 minutes. With the cover and the song button both off, nothing is
  sent to Apple. The song button follows "Show the album cover" until it is changed (`discordSongButton` is unset).
- **Rate limit:** Discord takes five updates in twenty seconds. Lines are spaced at least 5 s apart and use four; the
  fifth is kept for a new song, a pause or a clear. It checks every 0.5 s while playing (or while an update is held
  back), every 5 s otherwise.
- **Clears:** when the music pauses (unless "Keep showing while paused"), when nothing plays, when the switch is turned
  off (the clear is sent, then the pipe is closed) and when Lunalyr quits (the same, bounded to a few seconds).
- **Off for the run** under `--demo` and `--no-network` (invented or private songs must not reach a profile; the row
  says so), unless `--discord-pipe` points it at a pipe of one's own for checks. Apple's search is never built under
  either.
- **Settings:** `discordPresence` (off), `discordStatusText`, `discordLyric`, `discordCover`, `discordButton`,
  `discordSongButton`, `discordProgress`, `discordPaused`, `discordLyricLead`; the Mac's keys without `custom.`. Rows:
  the switch, then Connection, Status shows, Show the current lyric, Show the album cover, Show the progress bar, Show
  a Play this song button, Show a Get Lunalyr button, Keep showing while paused and Lyric lead, with the Mac's captions
  (the longer ones as tooltips).
- **The Discord application:** the presence is shown as the Mac's application, ID `1568919234367717506` (its name and
  the "Listening to …" title come from the Developer Portal; the pictures are links, so no assets need uploading).
  Windows can use it as is if the owner owns that application; nothing else is needed (Rich Presence over the local
  pipe takes no secret, redirect or approval). For a separate Windows application, create one at
  <https://discord.com/developers/applications> named as the profile should read and change
  `DiscordPresence.ApplicationId`. The Get Lunalyr button and the icon point at the Mac's GitHub repository.
- **Not ported:** listen-along's Join party, join requests and the Listen along button (Windows has no listen-along);
  the Mac's advert guard (`!track.isAdvert`): nothing on Windows marks a media session's track as an advert (the
  desktop player never picks its advert row either), so an advert a player reports as a song is shown as one.
- **What counts as listening:** Windows follows any app that shares what it plays (browsers, podcast apps), where the
  Mac follows Music and Spotify, so whatever the followed session plays is shown as "Listening".

## Lyric cards (milestone 7)

The Mac's lyric cards (`LyricCard*.swift`, `SongAudioRecorder.swift`): a shareable picture or short video of lines of the
song playing, made in a window of its own. Details, what was ported and what was checked: [milestones/M7.md](milestones/M7.md),
"Lyric cards". Previews: `docs/previews/lyric-cards/` (made by `tools/LyricCardPreview`, the app's own exporter).

- **Where it opens:** the tray flyout's "Lyric card" tile and Settings › General › "Open lyric card…" (both off while nothing
  plays), as on the Mac (its menu-bar tile and Settings › Share). The Mac has no card button on its desktop player, so
  neither has Windows. `AppHost.OpenLyricCard()` is there for the shortcut and `lunalyr://card` (other branches), and
  `--lyric-card` opens it for checks.
- **The window** (`App/LyricCards/LyricCardWindow.cs`, over `Shell/Cards/LyricCardWindowModel.cs`, the Mac's
  `LyricCardPopoutModel`): the song's vocal lines on the left (click, Shift-click, Ctrl-click; "Whole song"), the line being
  sung picked when it opens; on the right the preview (drop a picture, GIF, video or audio file on it), Layout ("Follow
  wallpaper" or any layout), Background (album colours, or a picture, GIF or video), Clip length (Match background / Match
  lyrics for a video over 2 s, Max 60 s, and what the MP4 will do), Sound (the song, a background video's own sound and audio
  files, each with a level in dB), Text size, Shape (4:5, 1:1, 9:16, 16:9) and Make (MP4, GIF, PNG). **Save…** asks for a
  folder with the Windows App SDK's folder picker (several files are made at once; a folder that holds a card already gets
  "Lunalyr Lyric Card 2.mp4"…) and shows them in Explorer; **Copy** puts them on the clipboard as files (a PNG also as a
  picture), from a folder under `%TEMP%\Lunalyr Lyric Cards` kept a week. A bar with Cancel while a card is made, then what
  was made, Details for any notes and Show in Explorer. The window keeps its work while it is closed for the same song.
- **Drawing** (`Render/Cards/LyricCardPainter.cs`): offscreen on its own Direct2D device (`OffscreenSurface`), in the Mac's
  card points (1080 on the short side). The backdrop is the album gradient, the cover blurred over it and a scrim, or the
  chosen picture/frame with two veils; the chrome is the cover tile, title, artist and the Lunalyr mark. A timed line is drawn
  by **the wallpaper's own composition layer** into the lyric stage (a scene holding only that line, no opening title,
  credits or interlude dots; its time stops just short of the line's end while the card holds), so a card looks like the
  wallpaper; the still (PNG, preview, lines without timing) is the Mac's
  one shaped paragraph of up to three lines, each word in the album ink.
- **Files:** PNG at twice the card's size (2160 × 2700 for 4:5) through WIC; GIF at the card's size, 0.08 s frames at most 90
  (one line) or 120, a palette per frame (Bayer-dithered), only the changed rectangle after the first frame, looping (WIC,
  with the GIF's metadata set through the query writer's vtable); MP4
  through Media Foundation's Sink Writer: H.264 High profile at 4 Mbit/s, BT.709, two thirds of the card (720 × 900 for 4:5),
  30 frames a second, with AAC sound (48 kHz stereo, 192 kbit/s) laid under the finished video by a passthrough copy, as the
  Mac's `mux` does. The sound is mixed in Core (`LyricCardMix`): every strand matched to −16 LUFS, its slider level as real
  gain, the song ducked under a background's sound if asked, a 0.3 s end fade and a −1 dBFS limiter.
- **The song's sound:** "The song", then "Get the song's sound": Lunalyr records the selected lines from what the PC plays
  (WASAPI loopback of the default output, in memory, then `{data}\LyricCards\Recordings\Lunalyr song {guid}.wav`) **while
  the person plays them in their music app**. Unlike the Mac, Lunalyr never seeks, plays or pauses the player for it (the
  Windows brief: never play anything); it waits up to two minutes for the song to reach a moment before the lines and stops
  if it pauses or jumps. Off under `--demo` and `--no-playback`. Recordings left by an earlier run are deleted when the window
  opens (only Lunalyr's own, in that folder). **Not verified live** (the rules forbid recording real sound); the path from the
  capture on is checked with a synthetic capture.

## Wallpaper types (milestone 6)

Settings › Wallpaper offers the Mac's eight types (`backgroundMode`, the Mac's raw values). Owner of the page, the
setting and the plumbing: the `m6/wallpaper-types` branch. What each type draws:

| `backgroundMode` | Type | Background layer drawn |
|---|---|---|
| `auto` (default) | Match the music | per song: `shader.<id>` or `pattern.<id>` ("Match the music" below); the album colours (`gradient`) while neither exists |
| `shader` | GPU effects | `shader.<shaderStyle>`, or the song's match when `shaderStyle` is `""` |
| `pattern` | Line patterns | `pattern.<patternStyle>`, or the song's match when `patternStyle` is `""` |
| `visualizer` | Visualisers | `WallpaperCatalog.VisualiserLayerFor(settings)` (`visualizer` unless the visualiser's hook says otherwise) |
| `colourOnly` | Colour only | `colour` (Album gradient on) or `gradient` (off) |
| `desktop` | Your wallpaper | `desktop`: only the text backing, the rest see-through |
| `custom` | Imported image or video | `custom` (the imported file); `gradient` while there is none |
| `musicVideo` | Music video | `musicVideo` (the song's video file, or the album colours while its video is looked for, up to 3 s) or `musicVideo.youtube` (see-through over YouTube's player); without a video, what `musicVideoFallback` draws (see "Music video") |

A layer id the renderer hasn't registered falls back to `gradient` (`EngineWallpaperRenderer.SetLayers`, logged), so
`auto`, `shader`, `pattern` and `visualizer` draw the album colours until their layers land. Windows' earlier value
`"gradient"` (the album colour field, the old default) is read as `colourOnly` with `albumGradientWallpaper: false`,
which draws exactly that; `"colour"` / `"colorOnly"` as `colourOnly`; anything unknown as `auto`.

### Hooks for other layers

GPU effects, line patterns and visualisers join from **their own files** by implementing `static partial void` methods
declared here. An unimplemented one compiles away, so nobody edits the files above to plug in. Each has one
implementation, so the effects/patterns agent and the visualiser agent each own theirs.

| Where | Hook (declared in) | Implement in | What it does |
|---|---|---|---|
| Catalogue | `AddEffects(List<WallpaperStyle>)`, `AddPatterns(List<WallpaperStyle>)` (`Shell/Wallpaper/WallpaperCatalog.cs`) | `WallpaperCatalog.Effects.cs`, `WallpaperCatalog.Patterns.cs` | One `WallpaperStyle(Id, Title, Character, Heavy, Detail)` per effect / pattern, in menu order. The Wallpaper page's "GPU effect" and "Pattern" menus list them after "Match the music"; "Match the music" chooses among them by `Character` (`WallpaperCharacter(Energy, Density, Organic)`, 0…1 each, in `Lunalyr.Core.Compositions`). Ids are saved in `shaderStyle` / `patternStyle`, so keep them stable. Write your own names and characters: the Mac's tables (`ShaderBackgroundView.swift`, `FractalBackgroundView.swift`) are Verso. |
| Catalogue | `VisualiserLayer(AppSettings, ref string)` (`WallpaperCatalog.cs`) | `WallpaperCatalog.Visualisers.cs` | Which layer id the Visualisers type draws for the settings (a scene's own id, say). |
| Layers | `AddEffectLayers`, `AddPatternLayers`, `AddVisualiserLayers(List<IRenderLayerFactory>, BackgroundOptions, Logger?)` (`Shell/Rendering/WallpaperLayers.cs`) | `WallpaperLayers.Effects.cs`, `…Patterns.cs`, `…Visualisers.cs` | Add the factories: one per effect with id `shader.<id>`, one per pattern with id `pattern.<id>`, and the visualisers' (ids starting `visualizer`). The desktop (`AppHost.CreateWallpaper`) and the settings preview both register `WallpaperLayers.Factories`, so they never drift apart. |
| Page | `AddEffectOptions(StackPanel, SettingsContext)`, `AddPatternOptions(…)` (`App/Settings/WallpaperPage.cs`) | `WallpaperPage.Effects.cs`, `WallpaperPage.Patterns.cs` | Optional rows of your own under the "GPU effect" / "Pattern" menus (which the page owns). Called once for the Match the music section and once for your type's, so make fresh controls each call. |
| Page | `AddVisualiserSections(StackPanel, SettingsContext, ref bool added)` (`WallpaperPage.cs`) | `WallpaperPage.Visualiser.cs` | The whole "Visualiser" section (its scene menu and options) and any after it ("Music response"), built with `SettingsKit`; set `added = true`. The panel shows only while Visualisers is the type; until then it holds a placeholder ("Arrives in a later build of milestone 6."). |
| Settings | `NormalizeEffects(ref AppSettings)`, `NormalizeVisualiser(ref AppSettings)` (`Shell/Settings/AppSettings.Wallpaper.cs`) | `AppSettings.Effects.cs`, `AppSettings.Visualiser.cs` | Your own keys go in your own `partial record AppSettings` file (camelCase JSON, the Mac's key without `custom.`); put them in range here. Called at the end of `Normalized()`. |
| Page, layers, settings | `AddMusicVideoSections` (`WallpaperPage.cs`), `AddMusicVideoLayers` (`WallpaperLayers.cs`), `NormalizeMusicVideo` (`AppSettings.Wallpaper.cs`) | `WallpaperPage.MusicVideo.cs`, `WallpaperLayers.MusicVideo.cs`, `AppSettings.MusicVideo.cs` | Music video's section, its two layers and its four keys. Its controller hooks (`MusicVideoTrackChanging`, `MusicVideoSongKnown`, `MusicVideoNotASong`, `MusicVideoSettingsChanged`, `MusicVideoBackground`) are partial methods declared and implemented in `AppController.MusicVideo.cs`, called from `AppController.cs` and `AppController.Wallpaper.cs`. |

**What a background layer receives.**
- `BackgroundOptions` (factory argument) holds what is fixed for the run: power saving's pixel budget (`Economical`,
  `PixelBudget`), `Grain`, and test overrides. The base values of `Speed`, `Vividness` and `ScrimStrength` stay 1.
- `FrameContext.Scene.Adjustments` (`WallpaperAdjustments`, new) holds the Wallpaper page's sliders, read every
  frame so a drag applies at once without rebuilding factories:
  - `Speed` (0.2–2, "Motion speed"), `Vividness` (0.4–1.8, "Colour richness"), `Darkening` (0–2);
  - `ManualBacking` (null = automatic text backing), `PatternOpacity` (0–1, "Pattern visibility").
  Multiply the speed, richness and darkening into your options' values (`options.Speed * scene.Adjustments.Speed`),
  and rebuild only what you bake: brushes coloured with the richness, say.
- `FrameContext.Scene.ReduceMotion` is Windows' "Animation effects" off: ambient motion at 15%, as the field does.
- The album colours are `Scene.Palette` (`Accents`, `Base`, `ArtworkStops`).
- Draw the scrim and text backing as `gradient` and `colour` do: `WallpaperShadeDrawer`, internal to `Lunalyr.Render`.
  It reads the adjustments itself; pass it your backdrop's luminance.
- A background is opaque: it covers the frame. The engine clears to transparent black, and only `desktop` lets the
  desktop show through (`ISeeThroughLayer`).

**"Match the music"** (`Lunalyr.Core.Compositions.WallpaperMatch`, `AppController.Wallpaper.cs`) picks once per song,
when its lyrics (or the verdict that there are none) arrive. An energetic song (above 0.72) gets a GPU effect, any
other a line pattern. A pinned `shaderStyle` / `patternStyle` is honoured. A kind with nothing in the catalogue falls
back to the other kind, then to the album colours. The choice is deterministic for a song (its seed) and remembered
per track for the session. See [compositions/matching.md](compositions/matching.md), "The wallpaper".

### The Wallpaper page

`App/Settings/WallpaperPage.cs`, ported from the Mac's `WallpaperPage.swift` and `QuickControls.swift`'s
`WallpaperModeGrid` (Lunalyr's own lines; the page's one Verso-attributed line is a declaration). Words in
`SettingsCopy` (tested). Previews: `docs/previews/wallpaper/`.

- **Wallpaper:** every type as a tile, five small ones for what Lunalyr draws (Match, Visualiser, Effects, Patterns,
  Colour) and three wide ones for what starts from something of yours (Your wallpaper, Image or video, Music video).
  The chosen tile is lit; its summary shows under the grid. Image or video with nothing imported
  asks for a file first. Narrator reads each tile's full name and summary.
- **The type's own section:** Match the music (the "GPU effect" and "Pattern" menus, "Match the music picks one of
  each per song; choose one to pin it."), GPU effects, Line patterns (their menu; disabled with the reason until the
  catalogue has entries), Visualiser (the hook, or a placeholder), Your wallpaper (what it does, and that the preview
  can't show it), Image or video (File with "Choose…", the file's name or "missing, choose it again", Placement with
  the Mac's four placements and captions, the note on videos), Colour only (Album gradient).
- **Visualiser** (`WallpaperPage.Visualiser.cs`): Scene; Colours, "Album cover" or "Original <scene>", for Star Trails
  (`starTrailsColours`), Wavefield and Wavefield Sphere (`wavefieldColours`) and Fosfora Aurora (`wavecoreColours`);
  Beat punch with the calm caption. On the Mac the last two keys colour its web scenes Wavefield Original and Wavecore
  and the native scenes standing in for them (`WebVisualizerView.scenePalette`: "original" passes no album palette);
  Windows' Wavefield, Wavefield Sphere and Fosfora Aurora are those stand-ins, so the choice is offered on them and
  works the same way (no palette: the shaders' own colours, as with no cover). One difference: Colour richness
  doesn't change the Original colours on Windows (the shaders apply it with the album palette only, as with no cover),
  while the Mac's web layer, stand-in included, is saturated by it as a whole. The scene's other options belong to
  the Mac's web scenes, which Windows doesn't have, and aren't offered: Wavefield preset (`custom.wavefieldPreset`, the
  web engine's preset list; the native Wavefield has none), Projection (`custom.wavefieldProjection`: the Mac's stand-in
  for "Sphere" is Wavefield Sphere, which is its own scene in Windows' menu), Light 3D's Colours
  (`custom.light3DColours`; Light 3D reads as Star Trails, whose own Colours row applies) and "Heavy scenes on main
  display only" (`custom.visualizerHeavyScenesOnMainDisplay`: it keeps a web scene's WebKit process to one display;
  Windows draws every scene natively, one renderer for every display). Previews of each Colours choice:
  `docs/previews/visualisers/<scene>-colours.png` (`tools/VisualiserPreview --colours`).
- **Legibility:** Automatic text backing (caption by type, as the Mac's), and "Text backing" 0–100% when it is off.
  The Mac's "Shade under the menu bar" has no Windows counterpart (the taskbar draws its own material) and isn't offered.
- **Adjustments** (hidden for Your wallpaper): Motion speed 0.2–2× and Colour richness 40–180% (not for Image or video),
  Darkening 0–200%, Pattern visibility 0–100% (Line patterns), Reset adjustments (also resets Covers › Softening, as on
  the Mac; disabled while all are as Lunalyr comes). Everything applies at once on the wallpaper and the preview.
  The Mac's Increase Contrast floor under Darkening has no Windows setting behind it yet. Its power-saving banner isn't
  on this page: Performance says what power saving is doing (see "Power saving").

### Your wallpaper

Only the text backing (no scrim, no grain) and the lyrics are drawn; the surface is see-through, so Windows' own
wallpaper or a wallpaper app shows behind them (docs/ARCHITECTURE.md, "See-through wallpaper"). With nothing playing
nothing is drawn. Lunalyr never reads or changes the wallpaper; the automatic backing assumes a light-middling desktop
(`DesktopLayer.AssumedLuminance`, 0.35), since a wallpaper app's picture can't be read.

### Imported image or video

- **Importing** (`Shell/Wallpaper/WallpaperImporter.cs`, the Mac's `WallpaperImporter`; `Platform/Wallpaper/CustomWallpaperStore.cs`,
  the Mac's `CustomWallpaperStore`): only on a click, through the Windows App SDK's file picker (pictures and videos
  Windows can open). The file is checked (a picture must decode; a video must have a playable video track) and copied
  to `{data}\Wallpapers\{guid}.ext`; the settings point at the copy, the type becomes Image or video, and the copy it
  replaced is deleted (only ever a file in that folder). A file that can't be used changes nothing and says why
  ("This image could not be opened.", "This file has no playable video track.", or how to get HEIC/AVIF support). A
  copy deleted later falls back to the album colours and the page asks for the file again.
- **Drawing:** the `custom` layer (`CustomLayerFactory`), see docs/ARCHITECTURE.md, "Imported pictures and videos".
  The scrim (Darkening) and the text backing lie over it; the automatic backing reads the picture where the lyric stage
  sits (`PictureLegibility.StageLuminance`, the Mac's `stageLuminance`); a video takes a dark-middling 0.2.
- **Video:** muted always (no audio stream is ever read), looping, decoded on the GPU, frozen while the wallpaper is
  paused, covered or hidden, and still on its first frame when Windows' Animation effects are off.

### Music video

The playing song's music video behind the lyrics, muted, filled to the screen or shown whole ("Framing and hiding" below) and kept on the song's own clock: the
Mac's Music video type (`Sources/MusicVideo/`, `MusicVideoSettings.swift`; Lunalyr's own code,
ported with its tests). Its automatic sync was removed on the Mac and isn't ported: the timing is the length estimate
plus the user's Tap to sync and nudges. Code: `Core/MusicVideo/` (the rules), `Shell/AppController.MusicVideo.cs`
and `Shell/MusicVideo/` (following the song, the layers' feed), `Render/Backgrounds/MusicVideoLayer.cs` (the layers),
`Platform/MusicVideo/` (playability, HTTP, the API key), `App/MusicVideo/` (YouTube's player), `App/Settings/
WallpaperPage.MusicVideo.cs`, `App/Tray/TrayFlyout.MusicVideo.cs`. Previews:
`docs/previews/music-video/`.

**Where a song's video comes from**, in the Mac's order (`MusicVideoResolver`):
1. **A video file** chosen for the song (Settings › Music video › Video file, per recording: the Mac's Music library,
   which Apple Music for Windows doesn't expose). Played when Media Foundation decodes its video track; a file that can't
   be shown says so and falls back.
2. **A YouTube link** pasted for the song, or picked in Search YouTube…; played even with search off.
3. **With "Search YouTube for videos" on** (off by default): the cached answer (found videos for 60 days, "nothing
   official" for a week, 500 songs at most), else one search for "artist title official music video", **the Mac's way
   by default** ("Search YouTube with" › "Search YouTube’s site (no key)", `musicVideoSearch`):
   - **YouTube's results page** (`YouTubeSearchPage`, the Mac's): one plain GET of
     `https://www.youtube.com/results?search_query=…` with the Mac's WebKit User-Agent and `Accept-Language: en`, no
     cookies, no redirects followed, nothing cached on disk; the videos in its `ytInitialData` (title, channel, the
     verified-artist badge, length, views, age), read off the calling thread.
   - **The owner's YouTube Data API key** (`YouTubeDataApi`) is the fallback, asked once, when the page fails, is busy
     (429/503) or isn't available (below), and is the only search under "Use my API key" (`search.list`, embeddable
     videos only, 12 results, then `videos.list` for lengths and views; the Data API has no verified badge).
   
   Either way ranked as the Mac ranks: this song by exact title (`MusicVideoTitleMatch`), from the artist's own or VEVO
   channel or one with the verified-artist badge, never "- Topic", live, fan, lyric, audio or other excluded uploads;
   "official music video" first, and an official video as long as the song ahead of the rest. A page with no videos is
   a failure, not "nothing official" (the Mac's rule), and isn't cached. Rate limited as on the Mac (2 s apart, 8 a
   minute; 429 backs off as asked, up to an hour, or a minute); the Data API has its own limiter, the same spacing with
   a used-up daily quota waiting until midnight Pacific, so neither stops the other. A lookup held back by Lunalyr's
   own spacing (not by YouTube) is "too many lookups" and never spends the key. A lookup skipped past sends nothing.
   A refused video makes way for the song's next official one (three at most), then "can't be embedded" is
   remembered.
   
   **The guardrail (the owner's rule): YouTube's bot, consent, sign-in and PO-token protections are never worked
   around.** A reply that isn't a results page is "unavailable": a consent page ("Before you continue"), a "confirm
   you're not a bot" page, a sign-in wall, a captcha, Google's /sorry/ page, a 403, any redirect (where it points says
   which), or a page without `ytInitialData`. The page is parsed first, so a real results page (whose scripts mention
   sign-in, consent and captcha) is never mistaken for one. Then: no retry, no other User-Agent, no cookies, nothing
   solved; the page isn't asked again for 15 minutes (`PageStandDown`), the key (if set) is asked instead, and
   otherwise Settings and the picker say "YouTube’s search isn’t available right now." (the automatic lookup reports
   the Mac's "lookup failed", retried once by the controller as on the Mac, which sends nothing during the stand-down).
4. Otherwise the type chosen as **"Without a video"** (`musicVideoFallback`, the type Music video replaced), with a
   note in Settings only. A song change shows the album colours (the `musicVideo` layer with no file) while its video is
   looked for, for up to 3 s.

**Ported since (the owner's decision, 13 Nov 2026: search the Mac's way, without a key):** the results-page reader, its
User-Agent and failure rules, the verified-artist badge, and the result rows' thumbnails built by hand
(`https://i.ytimg.com/vi/<id>/mqdefault.jpg`, as the Mac's picker builds them).

**Captions are forced off** (14 Nov, after the owner saw them on the wallpaper), as on the Mac: besides
`cc_load_policy=0`, the page unloads the player's captions module and clears its track when the player is ready, when its
API changes and on each load or play (`YouTubeEmbed`, test `CaptionsAreForcedOff`, ported from the Mac's
`testCaptionsAreForcedOff`).

**What isn't ported, because the Mac's means aren't official:** the still-image check (it reads YouTube's undocumented
numbered stills, `1.jpg`–`3.jpg`, for up to three candidates of each automatic lookup, and keeps its verdicts under
`custom.musicVideoStill`), so a found video is used without it, and the Mac's note for a pasted still-image upload is
dropped.

**The video's still** (the Mac's `YouTubeThumbnail`, ported 14 Nov 2026; no setting): once a YouTube video is the one on
screen, `AppController.MusicVideoStill.cs` fetches its still from YouTube's image host (`i.ytimg.com`, the host the
Search YouTube window's rows already load from; `maxresdefault.jpg`, then `hqdefault.jpg`, the stills the Data API lists
as a video's thumbnails), through the same client (`MusicVideoHttpClient`: no cookies, nothing cached, allowed hosts
only), decodes it to at most 1280 px and hands it to the `musicVideo.youtube` layer through the feed. The layer draws
it, softened by Video blur (filled, or at the picture's place when shown whole), wherever the player is covered: paused,
buffering or held, under Reduce Motion (Windows' Animation
effects off; the player is then never opened, as on the Mac), in the settings preview, and while the player loads or
after it has closed. The other displays, where no player ever plays, show the album colours instead of a still frozen
for the whole song (Windows' choice; the Mac shows the still there). It fades in over the album colours in 0.4 s; dimming, scrim and backing
go over it as over the player. Nothing is fetched where no player could be shown (`--demo`, `--no-network`,
`--no-playback`). Not seen live: the development rules allow no request to YouTube's hosts, so the fetch is tested with
a fake image host and the drawing offscreen (`YouTubeThumbnailTests`, `MusicVideoStillTests`, `YouTubeStillLayerTests`).

**Framing and hiding, as on the Mac** (Test Build 88, ported 14 Nov 2026 at the owner's request; this replaces milestone
6's choice to show YouTube's player "as YouTube draws it", uncropped and in every state). Settings › Wallpaper › Music
video › **YouTube videos** and **Video files** (`musicVideoFraming`, `libraryVideoFraming`): "Fill the screen" (the
default) or "Show the whole video" (`Core/MusicVideo/MusicVideoFraming.cs`, `MusicVideoFramings`).
- **Fill:** the picture covers the screen, cropping its edges; a YouTube player is drawn 1.25× larger still
  (`YouTubeEmbed.Overscan`), so YouTube's title bar and logo fall off-screen.
- **Whole:** the picture's width matches the screen's, grown by a 1 % bleed, with no overscan. A wider picture (16:9 on
  16:10, 21:9 anywhere) leaves bands above and below; a taller one (4:3) loses a little of its top and bottom. The bands
  show the album colours under a blurred, darkened copy of the cover, or of the YouTube video's still once it has loaded
  (`MusicVideoBackdrop`: reduced to 256 px wide and blurred once off the render thread, darkened 0.45), never black.
  Windows' own refinement: a still's backdrop blurs only the video's own picture, cut out of the bars YouTube bakes
  into its stills (`MusicVideoBackdrop.PictureIn`), so a wide video's bands don't go near-black; the Mac blurs the whole
  still. The still itself is aspect-filled into the 16:9 player's frame, so the 4:3 `hqdefault` fallback is cropped,
  not squashed.
  Video files: the Mac's `videoGravity` (a fit for a wider picture, a fill for a taller one).
- **A YouTube video shown whole:** its own shape comes from YouTube's oEmbed endpoint (`YouTubeVideoShape`: only the
  video's ID is in the address; asked only while a YouTube video is on screen and shown whole, through the stills'
  client, so never under `--demo`, `--no-network` or `--no-playback`; remembered for the run; 16:9 until it answers). No
  guessing from dark edges (on the Mac that zoomed dark lyric videos). The WebView2 is only the visible picture's size,
  centred, never larger than the screen (`MusicVideoFramings.VisiblePixels`), and the page sizes the 16:9 player inside it
  (`YouTubeEmbed.Box`, `window.lunalyrBox`) so YouTube's own letterbox or pillarbox bars fall outside. The wallpaper is
  see-through over exactly that rectangle (a pixel in from each band) and draws the bands itself.
- **Hiding (both framings):** the player is uncovered only while it plays (`YouTubeEmbed.ShowsVideo`, state 1). Paused,
  ended, unstarted or buffering, the wallpaper's layer covers it with the video's still (the album colours until the still
  loads); a buffering player stays up for a 0.3 s grace when filled, and is covered at once when whole. Shown whole, every
  change from covered to playing (a start, a resume, a seek) stays covered for 5 s (`MusicVideoFramings.TitleOverlayHold`;
  the Mac measured YouTube's title, buttons and logo gone 4.0–4.4 s in). `YouTubePlayerReveal` holds that rule (tests with
  hand-fired timers). The covering is the wallpaper's layer, not a hidden WebView2: the page keeps playing beneath it.
  Each cover or uncover asks every surface for one frame (`RenderEngine.RequestFrame`), so a wallpaper frozen by Pause
  wallpaper still covers a player that stopped. Filled, the still is zoomed like the player only on the main desktop
  surface; elsewhere (the preview, Reduce Motion) it simply fills.
- **Not ported:** the Mac's frozen frame (a picture of the paused player's last frame laid in its place). A paused
  YouTube player shows its still instead.

**The YouTube Data API key** is optional (YouTube's site needs none) and the owner's own: Google Cloud Console › a project › enable "YouTube Data API v3" ›
Credentials › API key (restricted to that API). Pasted in Settings › Wallpaper › Music video › YouTube Data API key; kept
in `{data}\MusicVideo\youtube-key.bin`, encrypted with DPAPI for the Windows user (never in `settings.json`, never
logged), and sent only in the `X-Goog-Api-Key` header to `www.googleapis.com`. Each automatic search costs about 101 of
the default 10,000 daily quota units (to confirm for the owner's project), and is spent only under "Use my API key" or
when the site isn't available. Under "Use my API key" without a key, Search YouTube says so; a refused key says so and
isn't retried until it changes.

**Playing it, silently:**
- **A file:** the `musicVideo` layer decodes it on a worker thread (video stream only, on the surface's GPU when it can)
  and shows the frame the song's own clock asks for (the player's position, never the lyrics' clock or the scrub
  preview, plus the video offset): it seeks for a jump, decodes forward otherwise, and holds before the video's start
  and past its end. So there is no drift to correct (the Mac's AVPlayer rate nudging is ported, with its tests, for
  fidelity only). Paused, covered or hidden wallpapers hold it; under Reduce Motion it holds its first frame. Every
  display decodes its own copy.
- **YouTube (not verified live):** a WebView2 in a disabled `WS_CHILD` window under `Progman`, the size of the main
  display's wallpaper surface and just beneath it, framed and hidden as above. The surface draws `musicVideo.youtube`,
  see-through while the player is uncovered (dimming, scrim and backing over it), and the video's still (the album
  colours until it loads) while it is covered (loading, paused, buffering, held, failed, closed, Reduce Motion). The
  framing, box, blur and bounds are applied when the page is ready and re-checked every 2 s and when the video's shape
  arrives. The browser runs with `--mute-audio`, the WebView2 is muted
  (`CoreWebView2.IsMuted`) before it loads anything, and the page mutes the player before every play, seek and sample.
  InPrivate profile under `{data}\MusicVideo\WebView2`, the page served from a virtual https host, no other
  navigation, no new windows, every permission denied. Steered by the ported sync loop (led seeks with hysteresis,
  `MusicVideoCorrector`), embed session (ready timeout, error codes, crash reloads, a stuck player falls back) and
  idle rule (`MusicVideoIdlePlayer`: after ten minutes not playing the player is closed, and opened again when the song
  plays). Other displays show the album colours. Never built under `--demo`, `--no-network` or `--no-playback`.
- **The settings preview** draws the file, or for YouTube the album colours (it never starts a second player).

**Timing** (`MusicVideoOffsets`, per recording and per video, in `{data}\music-video.json`): the user's offset wins
(nudges, Tap to sync), else a video 2–40 s longer than the song is taken to have that much intro ("Estimated"),
else none. **Tap to sync**: armed from Settings or the flyout, a plain key (or the button) marks the singing starting in
the video; the offset is the video's time at the tap less 0.2 s, minus the line's time in the song; taps are averaged.
**No Align**: lining the video up by dragging its own bar (the desktop player's film button and the flyout's Align…)
was removed with the Mac's 7d536c0. Earlier / Later, the Settings nudges and Tap to sync set a video's timing, and
timings saved before are kept and still applied.

**Settings › Wallpaper › Music video:** the status note, Open video on YouTube, Search YouTube for videos and its
privacy caption (the Mac's words), Search YouTube with ("Search YouTube’s site (no key)", the default, or "Use my API
key") and what each does, the API key (optional; opened by itself only under "Use my API key" without a key), Without a
video, this song's Video file / YouTube link with Use, Search… and Clear, Video timing (−5, −0.5, +0.5, +5,
Reset, Tap to sync), YouTube videos and Video files ("Fill the screen" or "Show the whole video", with the Mac's caption
and detail), Video dimming (in the Look expander with framing and blur since the Mac's 20ceaec), Video blur. The Mac's "Show the video on" isn't offered: the renderer draws one
background on every display.

**Search YouTube window** (`MusicVideo/MusicVideoSearchWindow.cs`, the Mac's `MusicVideoSearchWindow.swift`; its
state is `MusicVideoSearchModel`, ported with the Mac's tests). Opened from the tray flyout's Search YouTube…, its music
video row, and Search… beside the YouTube link; one window, brought forward if open; `--youtube-search` opens it for
checks (`--quiet-windows`: unactivated, at the bottom). "Pick the video for <song>.", the search field filled with the
song (Enter searches), then the results as YouTube lays them out: a 16:9 still (YouTube's `mqdefault.jpg`, cached for the
run; a tint from the video id until it arrives) with the length in its corner, the title in two lines at most, the
channel with the verified-artist note, views and age, and "Playing now" / "Same length as the song" in the accent colour.
Click, or ↑ ↓ and Enter, uses the video for the song and closes; ↓ from the field goes to the results and ↑ from the
first back. Footer: Back to automatic (while a pick is in use) or "The video you pick is kept for this song.", and Close
(Esc). Messages for searching, nothing found, too many searches, a wall ("YouTube’s search isn’t available right now.",
with the API key as a way round), a missing or refused key, nothing playing, and YouTube off for the run. Nothing plays
in it. Windows' difference: the Mac's capsule behind each hint is left out (plain accent text).

**Design pass (14 Nov, after milestone 8),** against Microsoft's winui-design guidance and the owner's list of "AI
design" don'ts: no heading repeats the page title or the single row under it (Wallpaper, Music players, Show lyrics);
a heading that starts a group nested in a page gets the same 22-point gap as any other, so sections are evenly spaced;
About shows "Version 0.8.1 (513d709)" rather than the 40-character commit; the desktop player names the player as it
names itself (no tracked capitals). The lyric layouts and the opening title card wait for the Mac's rework (the
eight original layouts and the title card took Mac Test Build 88's touches on `mac88/original-layouts`).
Before/after: `docs/previews/design-pass/`.

### Covers

Apple Music's animated album covers play behind the lyrics in Match the music, as on the Mac (milestone 6, branch
`m6/motion-artwork`; details and measurements in docs/milestones/M6.md, "Animated covers"). Previews:
`docs/previews/motion-artwork/`.

- **The page** (`App/Settings/CoversPage.cs`, the Mac's `CoversPage.swift`; words in `SettingsCopy`, tested):
  - "Use animated covers", then either the banner "Covers play with Match the music" with "Use Match the music" (while
    another type is chosen) or one line saying what covers are doing for the playing song (`SettingsCopy.CoverStatus`:
    off, paused for power, not looked up in this run, play an album in Apple Music, only Apple Music's songs, radio
    streams, excluded, checking, none found, Apple unreachable, available). Under Windows' Animation effects off: "…
    animated covers hold their first frame."
  - Framing: Placement (the Mac's four, with their captions) and Softening (0–25, "None" or a percentage). Both apply at
    once: a placement change hands over a new layer; Softening reaches the layer through the scene, so a drag never
    restarts the video.
  - "Exclude this album" for the song being looked up (with "artist · album"), and "Excluded albums" with an Allow
    button each (`motionExclusions`). The Mac's Edit › Undo for Allow has no Windows counterpart.
- **Where covers come from** (`Lunalyr.Core.Covers`): `MotionArtworkFinder` asks the public iTunes search (album, then
  song; Windows' region's storefront, then the US one), reads the first matching album page's
  `serialized-server-data`, and resolves each rendition's HLS playlist to the one progressive MP4 Apple publishes
  (a byte-range playlist over a single unencrypted file; an `#EXT-X-KEY` playlist is never used). Plain HTTPS GETs with
  Lunalyr's own User-Agent; no key, token, cookie or sign-in. Answers are cached per album for the session (256), and
  an album Apple answered without a cover is remembered for the session; a failure to reach Apple isn't.
- **Playing it** (`Shell/Covers/MotionCovers.cs`, `AppController.MotionArtwork.cs`): the chosen rendition is downloaded
  once into `{data}\AnimatedCovers` (`MotionCoverCache`: 40 MB per file, 200 MB in all, least recently used first out,
  written to a `.part` file and kept only if it is an MP4), checked to open with a video track, and handed to the
  renderer as the `motion` layer. Media Foundation's Source Reader has no HLS source on Windows (it refuses a `.m3u8`
  with `MF_E_UNSUPPORTED_BYTESTREAM_TYPE`), so a cover Apple publishes only as segmented HLS counts as none.
- **When:** looked up only with the setting on, in Match the music, for a song (not a stream) playing in Apple Music
  (or iTunes), not excluded, and never under `--demo` or `--no-network`. The cover stays across the songs of an album
  and until a different answer arrives. It is drawn instead of Match the music's effect or pattern, except while power
  saving holds the wallpaper to patterns or colour only (`SetPowerConstraint`, from the engine's status).
- **Drawing** (`Render/Backgrounds/MotionCoverLayer.cs`): the imported-video layer's decoder (GPU, muted, looping,
  paused with the wallpaper, first frame under Reduce Motion) with the album gradient beneath, the cover placed and
  softened, a faint album tint, an even shade (40% × Darkening), a round shade darkest in the middle, and the text
  backing (which counts that shade). The song's still cover stands in until the first frame and if the video can't
  play. A portrait display plays the tall rendition when it is a single MP4. The settings preview is handed the same
  layer (`AppController.MotionCover`), as it is the imported one.

### Checks

- `--demo --data <folder>` with `backgroundMode` (and `wallpaperPath` for Image or video) in that folder's
  `settings.json`; `tools/peek-desktop.ps1` captures the desktop with PrintWindow, never showing or activating a window
  (`-Thumbnail` for the DWM thumbnail, shown unactivated).
- `--settings-page wallpaper --theme dark --quiet-windows` and `tools/capture-window.ps1` for the pages. With
  `"wallpaperPaused": true` in the folder's `settings.json` no wallpaper surface is attached, so a running Lunalyr's
  wallpaper is left alone. The Covers page gave rendered captures this way (`docs/previews/motion-artwork/covers-page-*`),
  though later runs in the same session captured a blank window whatever the page or settings (the displays were off;
  UI Automation, read only, still lists the rows).
- `tools/LayerPreview -wallpaper <file> -placements fill,fillTop,fillBottom,fit` draws the imported layer offscreen (a
  video plays in real time to each `-times` mark); `-layer desktop` draws Your wallpaper (keeping alpha);
  `-adjust speed=…,vividness=…,darkening=…,backing=…` draws the adjustments; `-bench <seconds>` measures a picture or
  video wallpaper at 60 fps. `-motion` draws the file as an animated cover instead (`-cover <still>` gives the album's
  colours and still cover, `-adjust softening=0..25`, `-reduce-motion`).
- `tools/WallpaperTestMedia <folder>` makes invented test media (a 6 s H.264 gradient clip with no audio track, and
  pictures, one turned by its EXIF orientation); `… <folder> clip` makes the unit tests' fixture.

## Lyric style extras

The last rows of Lyric style, live on the desktop and in floating lyrics (both draw with the same composition layers
and take the style of the surface showing). Keys in the table above; each joins the per-surface style except
remembered styles, which belong to the music.

- **Backing vocals in the background** (`backingVocalsLayer`): bracketed words of word-timed lines are lifted out of
  the lead (`BackingVocals.Split`) and drawn small and soft in the band below it (`BackingVocalLayout`), in every
  layout: the lead, rolling (`RollingSong(liftsBacking:)`) and stage layouts. Off, they stay in the line as sung,
  brackets and all. **Backing vocals animate like** (`backingVocalStyle`): Scattered, Constellation, Constellation +
  Editorial, Echo or Editorial; "The lead’s layout" keeps the lead's where it can (Spoken, Cascade, Cutout and the stage
  layouts take Editorial). Credits animate in the same layout.
- **Add Editorial typography** and **Editorial amount** (`editorialTypography`, `editorialAmount`): Editorial's wider
  size range and its second, contrasting face (Georgia, else Cambria) in every layout, the Mac's constants
  (`EditorialSetting.Metrics`, Spoken's every-third word, the stage layouts' `Chance(…, 60) < 0.34`). Off, Editorial and
  Constellation + Editorial keep theirs at 1.
- **Randomise lyric fonts** (`randomizeLyricFonts`): each synced word takes one of four faces by its seed, the Mac's
  sans, serif, slab and soft, as Windows has them: Segoe UI Variable Display, Georgia (else Cambria or Times New
  Roman), Rockwell (it comes with Office; else Roboto Slab or Bahnschrift) and Candara (else Corbel). Weights stay as
  the layout has them; a word's reading takes its face. The typeface still sets titles, unsynced lyrics and Echo's
  repeats.
- **Colour** (`lyricColourMode`, `lyricColourStrength`, `lyricColourSpeed`, `lyricColourCustom`): the settled ink is
  worked out in the mode, strength and custom colours (`LyricInks.Settled`), settled again when any of them or the
  cover changes; the speed scales the drift. Album drift is as before. **Sung sweep** (the Mac's Test Build 177):
  grey words (OKLab L 0.68, 0.8 with Increase Contrast, made readable and capped at L 0.97, `LyricInk.SweepRest`) are
  swept white from their leading edge as they are sung (a second label in white drawn over the sung part,
  `SungSweep`), every word the same, and rise 0.06 em as they are sung and stay up (`SungSweep.Lift`; none under
  Reduce Motion, drawn only); a line sung as one fills over its estimated words' time. The stage layouts (Torque,
  Fable, Hinge, Mosaic's big word, Portal's pill) wipe the white across each word over max(0.12 s, its length), the
  grey under it until the wipe is done (`StageLayer.DrawSwept`, `DrawLive`); Torque and Fable then show a word that is
  no longer live at 0.86 of its white, Portal's words off the pill and Mosaic's small stack are grey until sung (the
  Mac's 8249b92). The text on Cutout's labels, the Cutout · Highlight tiles, Portal's pill and Mosaic's bar sweeps
  from 0.4 of the card's text to full. Unsynced lyrics are white. The highlight and the break dots
  keep the cover's colours; there is no underline under sung words.
  **Music reactive**: a line takes the cover's colours brighter and deeper by its loudest moment
  (`OrganicMotion.VocalIntensity`), from six settled inks; the Mac follows the voice frame by frame (or live audio),
  Windows bakes a line's colours when it is set, so they hold for the line. Reduce Motion holds the rest level.
  **Custom gradient**: two to four colours (swatches with Windows' colour picker, a remove button while there are more
  than two, Add colour up to four), drifting through each line.
  Lyric cards take the text colour too (`LyricCardPainter` settles its ink from the style): a still card is drawn in
  the sung colour (white) under Sung sweep (`tools/LyricCardPreview <folder> -colour <mode>` draws one still).
- **Reveal sung words**, **Faint next-word preview** and **Preview lead** (`wordRevealByStyle`,
  `nextWordPreviewByStyle`, `nextWordPreviewLead`): per layout, for the layout chosen or every one Match the music
  picks; they reach the renderer as `LyricStyle.NoWordReveal`, `NoNextWordPreview` and `PreviewLead`
  (`RevealOptionsFor(kind)`). The reveal is locked on, with the reason under it, where the layout or the entrance
  needs it.
- **Remember a style** (`styleMemoryEnabled`, `styleMemorySongs`, `styleMemoryArtists`): "For this song" or "For
  <artist>" keeps the layout and text colour chosen above; a song's own wins over its artist's. While that music plays
  the controller works the style, the layout and Match the music's choice out from the settings as the music sees
  them (`StyleMemory.Applied`; a remembered "automatic" means Match the music over a chosen layout): the artist's from
  the moment the song is known, the song's once its length is (the key is the recording's, as the song offsets').
  Under Layout and Colour a note says what is remembered, with Update and Forget; "This song uses" offers Update with
  the choices above and Forget; Forget all asks first. "Next layout" (the shortcut, `lunalyr://`) steps a remembered
  layout on in place ("Layout for this song: Editorial"). Not ported: the lyric card's use of a remembered style.
- **Checks.** `tools/CompositionPreview -style name=value … -tag word` draws each option on and off offscreen
  (`backing=off`, `backingStyle=echo`, `editorial=0.5`, `fonts=random`, `colour=sungSweep`, `strength=0`, `speed=2`,
  `custom=#RRGGBB,#RRGGBB`, `reveal=off`, `preview=off`, `lead=1.0`).

## Lyric tools

What Settings › Timing and the tray flyout do to a song's lyrics (milestone 5). Logic in `AppController.LyricTools.cs`
(tested with fakes), wording in `Lunalyr.Shell.LyricTools.LyricToolsText`, the page's rows in
`src/Lunalyr.App/Settings/LyricToolsRows.cs`, the panel in `src/Lunalyr.App/LyricTools/TapSyncPanel.cs`. Previews:
`docs/previews/lyric-tools/` (light and dark).

### Tap to sync

- **Start:** Settings › Timing › This song ("Tap to sync lyrics…", "Stop tap to sync" while it listens) or the tray
  flyout's "Tap to sync…" (the flyout closes first). Off with nothing playing.
- **The panel:** a small Acrylic window, 440 wide, at the top of the display with the pointer, always on top, no title
  bar, not in Alt+Tab; light/dark from the App theme or `--theme`. It shows the hand, "Tap to sync lyrics", the
  session's line ("2 tapped, 2 more. Esc stops.") and the tap dots, with **Tap** (Windows only: for a touch screen or a
  pointer) and **Stop**; the result with **Undo** and **Done**. It takes the keyboard (it is activated and brought to
  the front) while it listens.
- **Keys** (`TapSyncKeys`, the Mac's `keyResponse`): while listening every plain key taps (a held key taps once) and
  Esc stops; Ctrl, Alt, the Windows key, Shift and Caps Lock never tap. While a result shows, plain keys are kept from
  the app behind (Space there could pause the song); Esc or Enter close it, Ctrl+Z is Undo. The keys are taken before
  any button sees them, so Space never presses a focused button.
- **What a tap does:** reads the player's own position from the song clock (never the wallpaper's or the scrub
  preview's), adds the global offset, takes off 0.15 s of reaction and hands it to `LyricTapSyncController` (Core,
  ported from the Mac with its tests). Once four taps agree the song's offset is saved in `songOffsets` for the
  recording and the lyric source on screen, like Earlier and Later. **Nothing is ever sent to a player.**
- **Ending:** Esc, Stop or clicking elsewhere (the panel loses activation) stop it with the timing unchanged, as does
  the next tap after a song change, a pause or other lyrics arriving; 30 s without a first tap or 15 s without the
  next one end it too; a result stays 8 s (3 s for a failure), longer while the pointer is over
  the panel. Stopping hands the keyboard back to the window that had it at once; a result keeps it until it closes.
- **Undo:** the panel's Undo (Ctrl+Z), Settings' "Undo tap to sync" and the flyout's "Undo tap sync", offered while the
  tap sync's offset is still the one in force for the song playing.
- **Narrator:** the panel and every button are named (Stop is "Stop tap to sync", Undo "Undo tap to sync" with its
  Ctrl+Z); each tap is announced ("Tap 2 of 4"), and so is the result.
- **Checked live** (M5 "Lyric tools"): taps from the Tap button and from key messages to the panel (a letter, Space
  with the Tap button focused, Esc). **Not yet live:** Enter, Ctrl+Z and swallowed keys on a result, the keyboard after
  a real mouse click, and stopping on a real click elsewhere.

### Find lyrics, a saved choice, importing

- **Search:** the song's title and artist fill the fields when a song starts (pausing never wipes what was typed);
  "Use playing song" puts them back. Search (or Enter in a field) asks **every enabled source** (`ILyricLookup.SearchAsync`,
  `LyricService.LookupAsync` with `force`: no cache, no miss cache) under those words, for the song playing: the
  matches are listed, and the best one shows on the wallpaper as after any lookup (a search that finds nothing leaves
  the song without lyrics, as on the Mac). Off with `--no-network`.
- **The matches** (from every lookup, not only searches): title, artist and length, the source and its timing
  ("LRCLIB · Word-by-word"), and the ranking's own source-list line ("Match found · 1 other source agrees · showing",
  `LyricRanking.Annotate`); "The service didn’t confirm which recording it matched" and "Saved pronunciation readings"
  where they apply. Close matches not used follow with the recording check's reason ("Rejected: duration 3:58 vs
  0:45"). Each has "Use for this song" (Narrator: "Use LRCLIB for this song").
- **A choice** stops whatever the lookup was doing, shows at once and is saved for the **recording** (never for the
  words typed) through `LyricService.Pin` (`pin-<sha256>.json` in `{data}\Lyrics`, the existing saved-lyrics store). This
  song then shows "Using your saved choice" with "Return to automatic", which forgets it and asks every source again.
- **Import LRC or TTML…:** the Windows App SDK's file picker (`.lrc`, `.ttml`, `.xml`, `.txt`), up to 1 MB, decoded by
  `LyricTextDecoder` (UTF-8/16, Shift_JIS, GB18030, Big5, EUC-KR), TTML when the text starts with "<", LRC otherwise;
  shown as "Imported lyrics" and saved as the recording's choice. A file that can't be used says why and changes nothing.

### When none are found

`noLyrics`: what the wallpaper shows when the song playing has no lyrics to show: none found, offline, a stream, a
player without a position, a failed lookup, or lookups off (`StatusText.IsNoneFound`; the scene's `NoneFound`).
"Looking up lyrics…" always shows.
- **Show a short note** (default): the status line eases in, holds 4 s and fades over 1 s (`LyricStagePresence.Notice`,
  ported); the frame clock keeps running through the hold so the fade is drawn, then rests.
- **Show title and artist:** the song's title in the lyric face with the artist smaller under it, centred and still;
  the opening title stays away, since the stage already names the song.
- **Show nothing:** an empty stage.
The text backing (`WallpaperShadeDrawer`) follows the same rule, so an empty stage or a faded note leaves the picture
undarkened.

## Measured (this PC, Release, Native AOT, `--no-playback --no-network`)

| | |
|---|---|
| Published folder | 74.3 MB (237 files) + `Lunalyr.pdb` 65 MB; `Lunalyr.exe` 16.3 MB. The metapackage spike was 124.6 MB. |
| Tray ready | 55–109 ms after launch |
| WinUI up (from launch, milestone 5; 15 runs) | 18–25 ms after "Starting WinUI", 76–117 ms after launch |
| Idle with the wallpaper running, no window opened (`--demo`, milestone 5) | 187 MB working set, 181 MB private; Test Build 4.1 (WinUI on demand) 157 MB / 161–163 MB on the same run |
| After the tray flyout was opened and closed (`--demo`) | 250 MB working set, 223 MB private |
| Following now playing (GSMTC, lyric service, readings loaded) | 157–209 ms after launch |
| Idle (tray only, no window opened yet; milestone 3, before the wallpaper renderer and before WinUI started at launch) | 39.7–41.7 MB working set, 13.6–14.0 MB private |
| Settings window open | 135 MB working set, 103 MB private; WinUI up 18–176 ms after the request |
| Settings window closed again | 130 MB working set, 104 MB private (WinUI stays loaded) |
| Settings window, milestone 5 (`--demo`, the wallpaper drawing on two displays) | General page: 258 MB working set, 229 MB private; Lyric style with the live preview: 373 MB / 346 MB, 5.3% of one core (0.2% on another page) |

Live checks so far saw no media session (nothing was playing), so the GSMTC session path has run only in the unit
tests and the read-only `NowPlayingProbe`, not yet in the AOT app.

## Startup, updates and packaging (milestone 8)

The installer, updates, launch at login, `lunalyr://` registration and signing are in [PACKAGING.md](PACKAGING.md).
In the app:

- **Settings › General › Startup › Launch at login** (`PackagingRows`, `Lunalyr.Shell.Startup.LaunchAtLoginSwitch`):
  writes or removes the `Lunalyr` value in `HKCU\…\CurrentVersion\Run` and reads it back on every refresh. Task
  Manager's Startup apps switch shows as a warning with **Open Startup apps**; another copy's entry is named; a failed
  write says why. Disabled in `--demo` and `--data` runs. Narrator hears "Lunalyr will start when you sign in." (or
  why it didn't change).
- **Settings › General › Updates** (`Lunalyr.Shell.Updates.UpdateService`): the version, the update status and one
  button: Check for updates, Download and install, Restart and update. A progress bar shows while checking and
  downloading. "Check for updates automatically" is `automaticUpdateChecks`. Without a built-in feed and key the row
  says "An update service hasn’t been set up for this build yet." (the Mac's words) and the button explains.
- **Tray menu:** a downloaded, verified update adds **Restart to update to Lunalyr <version>**.
- **Action HUD:** "Lunalyr <version> is ready to install" once a run, "Updated to Lunalyr <version>" after an update,
  "Lunalyr couldn’t read its settings" when the settings were restored.
- **Log** (`app`): at start-up, launch at login's state, where Lunalyr runs from (installed or not) and whether it has an
  update service; each check, download and refusal.
- The app's version is 0.8.0 (Test Build 8) and `Lunalyr.exe` carries Lunalyr's icon (`Assets/Lunalyr.ico`, the Mac's
  app icon PNGs).
