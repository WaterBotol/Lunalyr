# Lunalyr Mac: the feature set as of Test Build 203

Source of truth: branch `build/tb203` (HEAD 6f2579fd). Every value below was read from that tree; paths are repo-relative. "not found" means I looked and did not find it. Wallpaper, visualiser and Discord settings date from before TB179 and are listed briefly; everything new since TB179 is listed in full.

How defaults work (`Sources/Settings/ShippedDefaults.swift`):
- **Code default.** The value read when a key is missing. Most readers fall back to a `ShippedDefaults` constant.
- **Legacy default.** An install from before Nov 2026 has `DefaultsMigration.legacy` / `legacyStyle` written once for every key it never set (marker key `custom.defaults.ownerDefaults2026` = `"kept"` or `"new"`). When the legacy value differs, the tables show it as "legacy: X".
- **New install.** It also gets `ShippedDefaults.floatingStyle` as its Floating style (see the table at the end of section 1).
- **Style keys.** Many lyric keys belong to a lyric style (`LyricStyleProfiles.keys`), which is kept per surface (Desktop/Floating) and per monitor under `custom.look.<display>.desktop|floating` (`Sources/Desktop/MonitorLooks.swift`). The top-level key is the style currently being edited.

The settings catalogue (`Sources/Settings/SettingsCatalogue.swift`) lists every user-facing control: page, section, label, kind and keys. `Tests/Swift/SettingsReachabilityTests.swift` checks it against every `"custom.*"` literal in Sources. `Scripts/settings-keys.sh` is a read-only grep that produces that list.

---

## 1. Settings window

The sidebar is in `Sources/Settings/Pages/SettingsPage.swift` and has three groups. Every page shows the live preview ("stage") beside its controls. The stored page key is `custom.settingsPage`, default `wallpaper`.

| Group | Page title | Raw value | SF Symbol |
|---|---|---|---|
| Look | Wallpaper | wallpaper | photo.artframe |
| Look | Text | typography | textformat |
| Look | Animation | animation | sparkles |
| Look | Animated covers | covers | square.stack.fill |
| Words | Timing & sources | lyrics | clock.fill |
| Words | Romanisation & translation | readings | character.book.closed.fill |
| App | General | general | gearshape.fill |
| App | Discord & sharing | share | square.and.arrow.up.fill |
| App | Performance | performance | leaf.fill |

The old raw values `players`, `extras` and `about` open General.

"Picture" in the catalogue is the live-preview canvas above a page's inspector. It holds the Wallpaper type picker, the layout tiles, "Change layout every song" and the Editing (Desktop/Floating) menu. "Monitor" is the monitor bar on that canvas (`Sources/Settings/Canvas/MonitorBar.swift`).

### 1.1 Wallpaper (`Sources/Settings/Pages/WallpaperPage.swift`)

Order on the page:
1. Power-saving banner, only while power saving changed the picture. Its button is "Performance Settings…".
2. Looks (`LooksSection`).
3. Title "Wallpaper" with the type's summary.
4. The chosen type's own section, with the adjustments at its foot.
5. "Music response", only when a visualiser is chosen or is the music video's fallback.

| Section | Label | Key | Default (code) | Notes |
|---|---|---|---|---|
| Monitor | Monitor | custom.lookMonitor | none (the main display) | which monitor's look is edited |
| Monitor | This monitor shows | custom.displayLyrics | `.desktop` ("Desktop lyrics") | choices: Desktop lyrics / Floating lyrics / Both / None (wallpaper only); per display |
| Monitor | Copy to All Monitors… | custom.look.* | action | |
| Monitor | Same on every monitor | custom.lookSameEverywhere | false | |
| Picture | Wallpaper type | backgroundMode | `visualizer` (legacy: `auto`) | Custom Mix / Line patterns / GPU effects / Visualisers / Your wallpaper / Imported image or video / Colour only / Music video |
| Custom Mix | GPU effect | shaderStyle | `lightTrails` (legacy: "automatic") | |
| Custom Mix | Pattern | patternStyle | Hex Grid (legacy: -1 = let the track pick) | |
| Colour only | Album gradient | custom.albumGradientWallpaper | true | |
| Visualiser | Scene | custom.visualizerStyle | `starTrails` (legacy: `silk`) | 13 scenes: Silk Ribbons, Spectral Aurora, Spectrum Tunnel, Aurora Curtains, Fosfora Aurora, Wavefield, Wavefield Sphere, Wavefield Original, Wavecore, Light 3D (Cymatic), Star Trails, Colour Strata, Overprint |
| Visualiser | Wavefield preset | custom.wavefieldPreset | "default" | |
| Visualiser | Projection | custom.wavefieldProjection | `screen` (legacy: `preset`) | preset / screen / sphere |
| Visualiser | Colours | custom.light3DColours, custom.starTrailsColours, custom.wavefieldColours, custom.wavecoreColours | original (legacy for light3D and wavefield: album) | |
| Visualiser | Beat punch | custom.visualizerPunch | 1.0 (range 0–2) | |
| Visualiser | Heavy scenes on main display only | custom.visualizerHeavyScenesOnMainDisplay | true (legacy: false) | |
| (type section) | Motion speed | effectSpeed | 1.0 (0.2–2) | adjustment |
| (type section) | Colour richness | vividness | 1.0 (0.4–1.8) | adjustment |
| (type section) | Darkening | scrimStrength | 0.77 (legacy: 1.0) | adjustment |
| Line patterns | Pattern visibility | patternOpacity | 0.85 | adjustment |
| (type section) | Reset Adjustments | effectSpeed, vividness, scrimStrength, patternOpacity, motionBlur | action | |
| Your wallpaper | (caption only) | | | "Only lyrics are drawn over your desktop. Keep using your current macOS wallpaper or wallpaper app; Lunalyr leaves it in place." |
| Image or video | File | custom.wallpaperPath, custom.wallpaperName | "" | |
| Image or video | Placement | custom.wallpaperPlacement | `fill` | Fill / Fill, top / Fill, bottom / Fit whole frame |
| Music video | Search YouTube for videos | custom.musicVideoOnline | false | |
| Music video | Without a video | custom.musicVideoFallback | `auto` (Custom Mix) | |
| Music video | YouTube link | custom.musicVideoLinks | — | text field |
| Music video | Search YouTube… / Open video on YouTube | — | action | |
| Music video | Video timing / Tap to sync | custom.musicVideoOffsets, custom.musicVideoOffsetVideos | — | |
| Music video | Show the video on | custom.musicVideoDisplays | follows "Heavy scenes" (`.followHeavyScenes`) | main / all |
| Music video | Framing | custom.musicVideoFraming | `fill` | Fill the screen / Show the whole video / Whole video, ambient glow |
| Music video | Video dimming | custom.musicVideoDim | 0.35 | |
| Music video | Video blur | custom.musicVideoBlur | 0 | |
| Music response | System audio | custom.audioReactiveEnabled | true (legacy: false) | captures only after the macOS prompt |
| Music response | Sensitivity | custom.audioSensitivity | 3.0 (legacy: 1.0), range 0.3–3 | |
| Music response | Capture method | custom.audioCaptureMethod | `automatic` | Automatic / System audio / Screen recording compatibility |

### 1.2 Text (`Sources/Settings/Pages/LyricStylePage.swift`)

Section order:
1. Looks, then the title "Text". In the Floating style the title is "Floating lyrics" with the subtitle "The Floating style, for every floating window. The desktop lyrics keep their own."
2. Displays (only with two or more displays)
3. Style
4. Size and place
5. Typeface
6. Colour
7. Readability
8. Shown with the lyrics

| Section | Label | Key | Default | Notes |
|---|---|---|---|---|
| Picture | Editing | custom.lyricsSurface | `desktop` | Desktop / Floating style being edited |
| Displays | This display | custom.displayLyrics | `.desktop` | per display |
| Picture | Layout | lyricComposition | nil = Custom Mix (stored "automatic"); legacy "constellation", which becomes Scattered | see section 4 |
| Picture | Change layout every song | custom.rotateLayouts | true | |
| Style | Layouts in the rotation | custom.rotateLayoutCounts | `ShippedDefaults.rotateLayoutCounts` (section 4) | sliders 0–5, under More options |
| Style | Use remembered styles | custom.styleMemory.enabled | true | |
| Style | Remember for This Song / Remember for Artist (reads "Remember for <artist>") / Update with the Choices Above / Update / Forget / Forget All | custom.styleMemory.songs, custom.styleMemory.artists | actions | |
| Size and place | Lyric size | lyricScale | 1.5 (legacy 1.0) | |
| Size and place | Size / Text size | custom.floating.textSize | 93 (legacy 44) | Floating only |
| Size and place | Place | custom.floating.placement | `bottom` | Top left / Top, below the menu bar / Top right / Centre / Bottom left / Bottom, above the Dock / Bottom right / custom |
| Size and place | Edit position… / Reset size | custom.floating.frames, .placements, .sizes | actions | Floating only |
| Typeface | Typeface | fontChoice | `appleMusic` ("Apple Music — SF Pro"; legacy `manrope`) | Manrope / Apple Music — SF Pro / Custom Mix / Sans — Avenir Next / Serif — Charter / Slab — Rockwell / Soft — SF Rounded / Google Fonts / Installed font |
| Typeface | Font variety | custom.randomizeLyricFonts, custom.editorialTypography, custom.editorialAmount | false, false, 1.0 | one menu that writes three keys |
| Typeface | Google Fonts family / Any family | googleFontFamily | "" | |
| Typeface | Installed family / Find new fonts | custom.installedFontFamily | "" | |
| Colour | Colour | custom.lyricColourMode | `sungSweep` (legacy `albumDrift`) | Static white / Album drift / Sung sweep / Custom gradient |
| Colour | Highlight colour | custom.lyricHighlightMode | `album` (legacy `complement`) | Complement lyrics / Album accent / Custom |
| Colour | Colour strength | custom.lyricColourStrength | 2.0 (legacy 1.0), range 0–2 | |
| Colour | Colour speed | custom.lyricColourSpeed | 0.8259117625584113 (legacy 1.0), range 0.25–2 | |
| Colour | Colour 1…4 / Add Colour | custom.lyricColourCustom | — | Custom gradient |
| Colour | Make the colours pastel | custom.lyricColourPastel | false (legacy true) | Custom gradient |
| Colour | Your highlight colour | custom.lyricHighlightCustom | — | |
| Readability | Automatic text backing | custom.textBackingAutomatic | false (legacy true) | |
| Readability | Shade under the menu bar | custom.menuBarShade | true | |
| Readability | Text backing | custom.textBacking | 0.0 (legacy 0.35) | |
| Readability | Shade behind lyrics | custom.floating.backdrop | 0.0 (legacy 0.6) | Floating |
| Readability | Fade when the pointer is over them | custom.floating.fadeUnderPointer | true | Floating |
| Shown with the lyrics | Song title | custom.openingTitle, custom.openingTitleAlways | true, true (legacy Always false) | Off / At the start / Whole song (`SongTitleShowing`) |
| Shown with the lyrics | Title strength | custom.openingTitleStrength | 1.0 | |
| Shown with the lyrics | Reset title position | custom.openingTitleLeft/Lift/Scale, custom.floating.titleFrames, custom.floating.titleStart | Left 0.03317977241847826, Lift 0.045021890096618396, Scale 0.8931764417736521 | |
| Shown with the lyrics | Show the song title card | custom.floating.titleCard | true | Floating |
| Shown with the lyrics | Show the album cover | custom.openingTitleCover | true | |
| Shown with the lyrics | Use my own title colours | custom.openingTitleCustomColours | false | white with white glow when off |
| Shown with the lyrics | Title, artist and album colours | custom.openingTitleTitleColour / ArtistColour / AlbumColour | `OpeningTitle.whiteHex` | |
| Shown with the lyrics | Show credits in the background | custom.creditsLayer | true | |
| Shown with the lyrics | Backing vocals in the background | custom.backingVocalsLayer | true | |
| Shown with the lyrics | Backing vocals animate like | custom.backingVocalStyle | `scattered` (legacy "" = "The lead’s layout") | |

### 1.3 Animation (`Sources/Settings/Pages/AnimationPage.swift`)

The title is "Animation". In the Floating style its subtitle is "The Floating style. The desktop keeps its own." Section order: Word entrances, Instrumental breaks, Text messages (only while the layout is Text messages or Custom Mix), Word symbols and actions.

| Section | Label | Key | Default | Notes |
|---|---|---|---|---|
| Word entrances | Entrance | custom.wordArrivalByStyle (per layout) | cutout→cutoutSlide, mosaic→cutoutHighlight, automatic→automatic, torque→mix, scattered→mix, spoken→fade; missing → "Match the style" | Match the style / Soft focus / Float up / Pop / Orbit / Glide / Unfold / Cutout · Fold / Cutout · Slide / Cutout · Highlight / Satin Ribbon / Split Ink / Mixed entrances |
| Word entrances | (one toggle per mixed entrance) | custom.wordEntranceMix | ["cutoutHighlight","orbit","lift","fade"] (legacy ["fade","lift","cutoutFold"]) | shown when Mixed entrances is chosen |
| Word entrances | Reveal sung words | custom.wordRevealByStyle | scattered true, echo true; missing → true | |
| Word entrances | Faint next-word preview | custom.nextWordPreviewByStyle | cutout, scattered, echo true; missing → true | |
| Word entrances | Preview lead | custom.nextWordPreviewLead | 0.45 s (0.15–1.25) | |
| Word entrances › More options ("Layout fine-tuning" / "Preview and layout fine-tuning") | Repeats (Echo) | echoStrength | 1.2 (legacy 1.0), 0–1.8 | |
| Instrumental breaks | Show typing dots during instrumental breaks | custom.showInterludes | true | **Changed since TB179:** the orbs and the "Break style" setting were removed (d41c2ee9). Only three large typing dots remain (`Sources/UI/InterludeDots.swift`). |
| Text messages | Picture cards | custom.messageCards | true | caption: "A line about a place, the rain, a call and so on arrives with a picture. Views from above come from Apple Maps, which is sent only the spot to show." |
| Word symbols and actions | Show symbols beside listed words | custom.wordSymbols.enabled | true | |
| Word symbols and actions | Animate listed action words | custom.actionWords.enabled | true | |
| Word symbols and actions | Action word strength | custom.actionWords.strength | `wild` | Subtle / Middle / Wild |
| Word symbols and actions | Word symbol list | custom.wordSymbols.words | `LyricWordIcons.defaultSymbols` | editor; "At most two symbols a line, each shown once." |
| Word symbols and actions | Action word list | custom.actionWords.words | `WordAction.defaultList` | editor: Add a word / Add / Restore Defaults; "One action word a line, in English and other common languages." |

### 1.4 Animated covers (`Sources/Settings/Pages/CoversPage.swift`)

| Section | Label | Key | Default |
|---|---|---|---|
| Animated covers | Use animated covers | useMotionArtwork | false (legacy true) |
| Picture | Placement | motionPlacement | `fit` (legacy `fill`) |
| Framing | Softening | motionBlur | 5.0 (0–25) |
| Framing | Exclude this album / Allow | motionExclusions | [] |

### 1.5 Timing & sources (`Sources/Settings/Pages/TimingPage.swift`)

Section order: Lyric timing, Lyrics, Find lyrics, Sources, Advanced timing.

| Section | Label | Key | Default | Notes |
|---|---|---|---|---|
| Lyric timing | Lyric timing / Tap to sync lyrics… / Undo tap to sync / Song offset | custom.songOffsets | 0 | slider ±10 s; idle text "Play a song to adjust its timing or find lyrics." |
| Lyrics | Back to automatic | — | action | |
| Find lyrics | Song title / Artist / Search / Use playing song / Import LRC or TTML… / Use for this song | — | | |
| Sources | (one toggle per source) | custom.lyricSources | all on except Soda Music (`offByDefault`) | recommended order: Word or line timing from Music on this Mac, Lyrimuse · local files, Musixmatch, Lyrics+ / KPoe, AMLL TTML DB, NetEase Cloud Music, LRCLIB, QQ Music, Kugou Music, Kuwo Music, Soda Music, PetitLyrics, Deezer, Migu Music, VIBE, Genie Music, LyricFind (YouTube Music), lyrics.ovh |
| Sources | When none are found | noLyrics | `trackName` "Show title and artist" (legacy `notice`) | Say so briefly / Show title and artist / Show nothing |
| Sources | Choose by | custom.lyricMatchMode | `smart` | smart / priority |
| Sources | Priority order (Raise/Lower) / Restore recommended order | custom.lyricSourceOrder | recommended order | |
| Sources | Search under other names | custom.artistAliases | true | |
| Sources | Lyrimuse lyrics folder / Use Default Lyrimuse Folder | custom.lyrimuseFolder | "" | |
| Advanced timing | Global offset | custom.lyricOffset | 0 (±3 s) | |
| Advanced timing | Treat long pauses as instrumental | custom.repairQQGaps | true | |

Behaviour change since 2.3.0 (80859718, `Sources/Lyrics/LyricGapTiming.swift`): line-timed Lyrics+ lyrics now reach the wallpaper. Before, they had no words and the layouts skipped them.

### 1.6 Romanisation & translation (`Sources/Settings/Pages/ReadingsPage.swift`)

| Section | Label | Key | Default | Notes |
|---|---|---|---|---|
| Romanisation | Display | custom.romanizationDisplay | `below` | off / below / replace |
| Romanisation | Language | custom.romanizationLanguage | `automatic` | Detect language / Japanese · Romaji / Mandarin · Pinyin / Cantonese · Saved readings only / Korean · Revised Romanization / Other scripts · Latin |
| Romanisation | Keep tone marks and accents | custom.romanizationTones | true | |
| Romanisation | Prefer saved readings | custom.romanizationSaved | true | |
| Romanisation | Import Readings from LRC… | — | action | |
| Translation | Show translations | custom.showTranslations | true | |
| Translation | Translation sits | custom.translationPlacement | `below` | Under the line / Above the line / Bottom of the screen / Top of the screen |
| Translation | Translate lyrics on this Mac | custom.machineTranslation | true (legacy false) | Apple Translation, on-device |
| Translation | Translate into | custom.machineTranslationTarget | "" (system language) | |
| Translation | Download Languages… / Try Again | — | actions | |

### 1.7 General (`Sources/Settings/Pages/GeneralPage.swift`, `MusicPlayersSection.swift`, `Sources/Settings/LyricExtrasInspector.swift` › `ExtrasInspector`)

Section order: Music players, On screen, Shortcuts, App.

| Section | Label | Key | Default | Notes |
|---|---|---|---|---|
| Music players | Player | custom.player | `automatic` | Automatic, Apple Music, Spotify, VLC, Swinsian, VOX, Web in Safari/Chrome/Arc/Brave/Edge, AirPlay |
| Music players | Follow web players in browsers | custom.player.webPlayers | false | |
| Music players | Follow AirPlay and other apps | custom.player.systemNowPlaying | true | macOS system Now Playing (TB179 feature) |
| Music players | Follow VLC, Swinsian and VOX (names only the installed players) | custom.player.localPlayers | false | |
| Music players | Allow Access… / Open Privacy Settings | — | actions | |
| Music players | Look ahead in the queue | custom.player.lookAhead | true | |
| On screen | Hide lyrics | custom.lyricsHidden | false | disabled while Karaoke is on ("Karaoke keeps the lyrics on") |
| On screen | Show Lyrics Anyway | — | action | only while hidden by mirroring |
| On screen | Karaoke | custom.karaoke | false | caption: "Lyrics as karaoke rooms show them, over any wallpaper. Player switches to AirPlay while it’s on." |
| On screen | How to Sing Along… | — | action | |
| On screen | Pause wallpaper | not stored (session only) | off | |
| On screen | Show the current line in the menu bar | custom.menuBarLyric | false | |
| On screen › More options | Hide lyrics while a display is mirrored | custom.hideLyricsWhileMirroring | true | |
| On screen › More options | Longest line | custom.menuBarLyricLength | 36 (16–64) | "Short"/"Long", "N characters" |
| On screen › More options | Show player on hover | custom.showControlsOnHover | true | |
| On screen › More options | Hide the menu bar when no windows are open | custom.menuBarHiddenOnBareDesktop | false | **New since TB179:** menu bar cover (section 9) |
| Shortcuts | Use global shortcuts | custom.globalShortcuts | false | |
| Shortcuts | Keys | custom.globalShortcutModifiers | `controlOptionCommand` | or controlShiftCommand |
| Shortcuts | one toggle per action | custom.globalShortcutsOff / custom.globalShortcutsOn | on: Show or hide lyrics, Lyrics 0.05 s earlier for this song, Lyrics 0.05 s later for this song, Next layout, Open lyric card, Pause or resume the wallpaper; off: Tap to sync lyrics, Music video on or off, Next visualiser, Search and queue on the desktop | |
| App | Launch at login | (SMAppService) | — | |
| App | Check for updates automatically | (AppUpdates) | — | "Once a day. It never installs one without asking." |
| App | Window style | custom.settingsStyle | `calm` (shown as "Standard") | Standard / Bold |
| App | Check for Updates… / **Lunalyr Guide…** / Show Welcome Again… / About Lunalyr… / Project & Downloads / View Bundled Licences | — | actions | Lunalyr Guide… is new since 2.3.0 |

### 1.8 Discord & sharing (`ShareInspector` in `Sources/Settings/LyricExtrasInspector.swift`)

Sections: Discord, Listen along, Lyric card. Unchanged since TB179.

| Label | Key | Default |
|---|---|---|
| Show what I'm listening to on Discord | custom.discordPresence | false |
| Status shows | custom.discordStatusText, custom.discordLyric | `.lyric`, true |
| Show the album cover | custom.discordCover | true |
| Show the progress bar | custom.discordProgress | true |
| Show a Play this song button | custom.discordSongButton | unset → follows the album cover setting |
| Show a Get Lunalyr button | custom.discordButton | true |
| Keep showing while paused | custom.discordPaused | false |
| Lyric lead | custom.discordLyricLead | 2.5 s (0–6) |
| Let friends listen along | custom.listenSharing | false |
| Share lyrics with listeners | custom.listenSharesLyrics | true |
| Show a Join button on Discord | custom.discordJoinParty | false |
| Relay | custom.listenRelayURL | "" |
| Card layout | custom.lyricCardComposition | `fable` (legacy "automatic" = "Follow wallpaper") |
| Open Lyric Card… | — | action |

### 1.9 Performance (`Sources/Settings/Pages/PerformancePage.swift`)

| Section | Label | Key | Default |
|---|---|---|---|
| Power | Frame rate | custom.animationRate | 60 "60 fps" (legacy 30); 15 / 30 / 60 |
| Power | On battery | onBattery | `colourOnly` (legacy `lightEffects`); Keep full effects / Only inexpensive effects / Drop to line patterns / Colour only |
| Power | Follow macOS Low Power Mode | respectLowPower | true |
| Power | Pause fully covered wallpapers | custom.pauseWhenCovered | true |
| Troubleshooting | Open Privacy Settings… / Copy Audio Diagnostics / Reconnect / Try Compatibility Capture | — | actions |

### 1.10 Floating style a new install starts with (`ShippedDefaults.floatingStyle`)

Layout `hinge`, lyricScale 1.0, preview lead 0.45, colour speed 2.0, colour `sungSweep`, editorialAmount 1.0, romanisation `below`, echo 1.2, arrival {cutout: cutoutSlide, scattered: mix, spoken: mix}, highlight `album`, pastel **true**, editorial type **true**, showInterludes true, messageCards true, mix = the shipped mix, strength 2.0, randomise false, translations on.

---

## 2. Keys with no Settings control

| Key | Default | Set where / meaning |
|---|---|---|
| custom.roadMarkings | `none` | Road layer: none / stars / lanes. No UI yet (`Sources/UI/StageLayouts/RoadLayer.swift`). |
| custom.karaoke.readings | nil → Romanisation, or Off when Settings' display is off | menu panel › Readings (Off / Romanisation / Translation / Both) |
| custom.karaoke.duetParts | `fromLyrics` | no UI. From the Lyrics / Alternate Lines / Off |
| custom.karaoke.duetColour | nil → coral (sRGB 1.0, 0.43, 0.36) | no UI; JSON `KaraokeRGB` |
| custom.karaoke.voiceLit | true | no UI |
| custom.chatScreen.sidebar | true | the chat screen's sidebar hide button |
| custom.chatScreen.fullScreenLeft | [] | displays left out of chat full screen on purpose |
| custom.onboarding.revision | 0 | `OnboardingRevision.current = 3` |
| custom.audioCaptureAsked.tap, custom.audioCaptureConfirmed(.tap) | — | permission bookkeeping (the onboarding Sound step) |
| custom.guideWindow, custom.karaokeControlsWindow, custom.settingsWindow | — | window frames |
| custom.karaoke.* (look, title, titleCorner, background, scene, videoFolder, screen, screenDeclined, scoring, microphones, lyricFont, learnTunes, hearMics, micEffects, cheerVolume, cheerAuto, ranking) | see section 6 | menu panel and Karaoke Controls (listed in `SettingsCatalogue.excludedKeys`) |
| custom.karaoke.microphone | — | legacy: one mic's device UID from before several mics could be picked. It is read once, migrated to `custom.karaoke.microphones`, then removed (`KaraokeOptions.Keys.legacyMicrophone`). Windows can skip it. |
| custom.thinkingOrb.style | — | **removed in TB198** along with the orbs. Delete it on Windows if present. |
| Book look (`BookLook`) | not stored | code constants only: softness 0.03, near 1.3, softest 0.22, focusBand 0.45, tilt 12°, shake 1 |

---

## 3. Menu-bar panel (`Sources/UI/MenuBarView.swift`, `Sources/UI/MenuBar/*`)

Top to bottom, with a separator between blocks:
1. Update banner, only when an update is pending.
2. What's new slot.
3. Now playing (`MenuBarNowPlaying`). With nothing playing it reads "Nothing playing", then "Following <players>" or "Following AirPlay".
4. Status banners, when any are raised.
5. **Lyrics** (only while a song plays):
   - Source › (submenu; value e.g. "LRCLIB · Word by word"; items include "Return to Automatic" and "Find Lyrics in Settings…")
   - Search every source again
6. **Karaoke off:**
   - Lyric timing: "Earlier" · offset · "Later", then Tap to sync, then "Undo tap to sync".
   - When the wallpaper is a music video: Video timing (Earlier/Later, tap), "Search YouTube…", "Open video on YouTube".
   - Player › (submenu)
   - Layout › (Custom Mix + every layout; value "Custom Mix · <layout>")
   - separator
   - Toggles: Pause, Hide lyrics, **Karaoke**, Floating (+ "Edit position…" / "Done placing lyrics")
   - Discord status
   - separator
   - Search and Queue… (only when Show player on hover is on)
   - Open Lyric Card…
   - Listen-along banner, when available.
7. **Karaoke on** (`MenuBarKaraokePanel`):
   - Karaoke switch
   - Layout › (Stage / Neon / Band / Scroll / Text messages)
   - Font › ("Karaoke (Rounded)" / "My Lyric Font")
   - Readings ›
   - Title › (Intro, then corner / Intro only / Corner only / Off, plus "Corner: Top Left/Top Right")
   - Background › (Music Video, Else Dramas / Dramas / Scene Only / scenes / My Videos / My Wallpaper / Choose Video Folder…)
   - Full screen › (Off / each display), with the caption "Covers the whole screen, menu bar and Dock too. Click it and press Esc, or turn it off here."
   - Scoring (toggle)
   - Microphones › (while scoring or Hear mics is on). Caption: "Listens only while Scoring or Hear mics is on. Nothing is recorded or leaves this Mac."
   - Karaoke Controls…
   - How to Sing Along…
   - separator
   - Lyric timing, music-video rows, Player ›
   - separator
   - Pause, Floating (no Hide lyrics)
8. Footer (`MenuBarFooter.swift`):
   - **Lunalyr Guide ⌘?**
   - Settings… ⌘,
   - Check for Updates…
   - Quit Lunalyr ⌘Q

The panel's width is `LunalyrDesign.Layout.menuPanelWidth`. Its maximum height is the smallest screen's visible height − 24 (min 320, 680 when no screen is known).

**The chat screen has no menu-panel button at HEAD.** It shows by itself on any display whose desktop layout is Text messages, while Karaoke is off (`ChatScreen.shows(display:)`). It goes full screen by itself on every such display (`Sources/Desktop/ChatFullScreen.swift`). To leave, use the header's button, or press Esc once the chat has been clicked.

---

## 4. Layouts (`Sources/UI/LyricComposition.swift`)

| Case | Title | Description (`detail`) | Group | fillsStage | carriesStage | "Match the style" entrance |
|---|---|---|---|---|---|---|
| scattered | Scattered | Words of every size along the line. | Calm | | | Pop |
| echo | Echo | The phrase repeated at many sizes, some inverted. | Bold | | | Float up |
| spoken | Spoken | Each sung word takes focus; recent words settle around it. | Calm | | | Glide |
| cutout | Cutout | Uneven type and album-colour labels, built word by word. | Playful | | | Cutout · Fold |
| hinge | Hinge | Heavy words swing open on a spine, page by page, and the book snaps shut. | Bold | yes | yes | Soft focus |
| portal | Portal | The sung word in a pill; earlier words drift away as pale ones. | Playful | yes | yes | Soft focus |
| mosaic | Mosaic | A collage: each word set huge, on a colour bar, or letter by letter. | Playful | yes | | Soft focus |
| torque | Torque | Words wrung into place with a thick edge, stacking upwards. | Bold | yes | yes | Soft focus |
| fable | Fable | A new shape and accent every line; each word lands its own way. | Playful | yes | | Soft focus |
| **road** | Road | Each word rushes up the road and lands big; earlier words slide back towards the horizon. | Bold | yes | yes | Soft focus |
| **textMessages** | Text messages | A chat thread: each line a bubble that grows as it is sung, backing vocals reply. | Playful | | | Float up |
| **book** | Book | A close-up of a book page: each line set in the prose, highlighted as it is sung. | Calm | | | Soft focus |

Bold rows are new since TB179. `fillsStage` is in `Sources/UI/StageLyricStyles.swift`; `carriesStage` is in `Sources/UI/LyricPhraseRuns.swift`.

Picker groups (`LyricCompositionGroup`):
- Calm: Scattered, Spoken, Book
- Bold: Echo, Hinge, Torque, Road
- Playful: Cutout, Portal, Mosaic, Fable, Text messages

Rotation (`LyricLayoutRotation`):
- `order`: cutout, hinge, portal, spoken, mosaic, echo, torque, fable, scattered, road, textMessages, book.
- `optIn` = {textMessages, road, book}. These count 0 unless the user adds them.
- `maximumCount` = 5.
- Echo is skipped for songs with energy > 0.8.

`ShippedDefaults.rotateLayoutCounts`: cutout 1, spoken 3, torque 2, portal 0, hinge 1, scattered 2, fable 2, echo 0, road 0. Mosaic is absent, so it gets 1. Text messages and Book are absent and opt-in, so they get 0.

With rotation off, Custom Mix falls back to `matching(mood)`: Echo when energy < 0.38 and organic > 0.62, otherwise Scattered.

Onboarding's Look step features Portal, Mosaic, Torque and Text messages (`OnboardingLayoutChoices.featured`) and says "N more in Settings".

Retired layouts are read as their heirs (`Sources/Settings/RetiredLayouts.swift`):
- Editorial and Constellation + Editorial become Scattered.
- Broadside becomes Hinge.
- Cascade becomes Spoken.
- Constellation becomes Scattered.

---

## 5. Word accents: symbols and action words (`Sources/UI/WordAccents.swift`, `WordActionsLively.swift`, `Sources/UI/WordActions/*`)

There are 25 actions. The stored value is the case name and the UI shows the title:

| case | title | case | title | case | title |
|---|---|---|---|---|---|
| spin | Spin | dissolve | Dissolve | wave | Wave |
| float | Float | flicker | Burn | sink | Sink |
| dip | Dip | frost | Freeze | moonlight | Moonlight |
| shake | Shake | bleed | Bleed | rush | Rush |
| hop | Hop | dark | Dark | glitch | Glitch |
| grow | Grow | shatter | Shatter | sparkle | Sparkle |
| shrink | Shrink | melt | Melt | free | Free |
| | | echo | Echo | stretch | Stretch |
| | | pulse | Heartbeat | hide | Hide |

- **Sunlight is removed** (fbce9a69): a list entry "sunlight" is ignored.
- Moonlight existed at TB179 but now draws from its own file, `Sources/UI/WordActions/WordActionMoonlight.swift` (added in fbce9a69).
- Other actions that are no longer offered and are ignored in lists: explode, scream, whisper, ghost, glow, electric.
- Aliases accepted in lists include freeze/ice→frost, heartbeat→pulse, moon→moonlight, run/speed→rush, among others (`init?(listValue:)`).
- Strength: Subtle / Middle / Wild; default Wild.
- Book draws actions at 0.6 strength (`BookPageView.actionShare`).

---

## 6. Karaoke mode

Karaoke is switched on by `custom.karaoke` (General › On screen, or the menu panel). While it is on:
- the layout is replaced by the karaoke look;
- Player switches to AirPlay and the previous player is remembered in `custom.karaoke.playerBefore`;
- Hide lyrics is disabled;
- a how-to window shows unless "Don't show this again" was ticked (`custom.karaoke.guideHidden`).

Code: `Sources/Extras/KaraokeOptions.swift` and `KaraokeLyricOptions.swift`; `Sources/Karaoke/**`; `Sources/UI/Karaoke*.swift`; `Sources/UI/Karaoke/*`; `Sources/Desktop/KaraokeScreen.swift`.

| Setting | Key | Default | Choices |
|---|---|---|---|
| Layout | custom.karaoke.look | `stage` | Stage / Neon / Band / Scroll / Text messages |
| Font | custom.karaoke.lyricFont | false = "Karaoke" | "Karaoke (Rounded)" = SF Pro Rounded plus Hiragino Maru Gothic for Japanese; "My Lyric Font" |
| Title | custom.karaoke.title | `introThenCorner` | Intro, then corner / Intro only / Corner only / Off |
| Corner | custom.karaoke.titleCorner | `topLeading` | Top Left / Top Right |
| Background | custom.karaoke.background | `musicVideo` ("Music Video, Else Dramas") | Music Video, Else Dramas / Dramas (K-drama compilations streamed muted from YouTube, a new cut every 20–30 s) / Scene Only / My Videos (folder) / My Wallpaper |
| Scene | custom.karaoke.scene | `city` | City at Night / Rain on Glass / Sunset Sea / Aurora / Highway |
| Video folder | custom.karaoke.videoFolder | nil | |
| Full screen | custom.karaoke.screen (+ screenDeclined) | nil = Off | covers one display with the menu bar and Dock; no system setting changes |
| Scoring | custom.karaoke.scoring | false | needs a picked microphone |
| Microphones | custom.karaoke.microphones | [] | JSON `[KaraokeMicPick]`; each mic is scored on its own and named on screen |
| Hear mics through this Mac | custom.karaoke.hearMics | false | plays through this Mac's output; "Use headphones or speakers away from the mics. Bluetooth adds a delay." |
| Per-mic Volume / Echo / Reverb / Effects | custom.karaoke.micEffects | fresh = volume 0.7, echo 0, reverb 0, preset None | presets None / Hall / Room / Stadium |
| Cheer Pad: Sound volume | custom.karaoke.cheerVolume | 0 (off until set) | |
| Cheer when a score is 90 or more | custom.karaoke.cheerAuto | false | plays Applause and floats 👏 🔥 👏 🔥, 0.35 s apart |
| Readings | custom.karaoke.readings | see section 2 | |
| Learn tunes while I listen | custom.karaoke.learnTunes | **true** | see section 7 |
| Ranking | custom.karaoke.ranking | [] | top scores, 30 days (`KaraokeRanking.keptDays`) |

**Cheer Pad.** Four sound tiles: Applause (hands.clap.fill), Cheer (megaphone.fill), Laugh (face.smiling.inverse) and Wow (sparkles). These are now **real recordings**, `Sources/Resources/Cheer-*.m4a` (f990254b), not synthesised. There are also four silent emoji that float up the right edge of the TV for 3 s: 👏 🔥 ❤️ 😂.

**Karaoke Controls window** (`Sources/UI/Karaoke/KaraokeControlsView.swift`). Minimum size 900×560; the left column is 500 wide.
- Left column: now playing, Scoring, Microphones ("N picked"; Add Microphone; per mic: name, level, Effects, Volume/Echo/Reverb; Hear mics through this Mac), Cheer Pad.
- Right column:
  - **Karaoke Settings**: Layout, Font, Title, Background, Full screen.
  - **Song Melodies**:
    - Learn tunes while I listen
    - Add UltraStar Charts…
    - Add for This Song…
    - Find Charts on USDB (opens https://usdb.animux.de/)
    - Clear…
  - **Top Scores**: last 30 days; Clear Ranking…

**Since TB179** (Karaoke round two and three, then 192–197):
- looks;
- drawn scenes and the video-folder loop;
- the drama backdrop;
- a numbered countdown;
- backing vocals on their own lane with their own countdown (`KaraokeBackingLane.swift`);
- readings and translations;
- duet colours;
- voice-lit lyrics;
- scoring (one Pitch part from the song's melody or key; several named mics; the shared score strip; the end card at the end pause; night stats);
- Hear mics with echo and reverb;
- the Cheer pad;
- full screen per display;
- Karaoke stops after each song;
- the pitch strip shows the notes ahead from learned tunes and UltraStar `.txt` charts (found in subfolders too; up to 5,000 charts, `KaraokeTuneStore.maximumCharts`).

---

## 7. Learn tunes (`Sources/Karaoke/Scoring/KaraokeTune.swift`, `KaraokeTuneLearner.swift`, `KaraokeSongVoice.swift`)

- **On by default.** It is offered in the welcome's Karaoke step and in Karaoke Controls › Song Melodies.
- **What it listens to.** It taps only the music app's processes (a process tap, not the whole Mac), with Karaoke on or off. Browsers and AirPlay have no process to tap, so their songs are not learned.
- **What it keeps.** Only notes, never sound. They are saved as JSON in `~/Library/Application Support/Lunalyr/Melodies`, at most 2,000,000 bytes per file (`maximumBytes`).
- **When it stops.** It stands down while scoring listens, in Low Power Mode, and once a song is known. It takes at most 4 takes (`mostTakes`); a song counts as known at 0.75 of its singing heard (`knownShare`).
- **Vocal separation.** The vocal is taken out by SCNet, a Core ML model `Sources/Resources/Models/SCNet.mlpackage` (45 MB fp32, run on the GPU). It is loaded for each piece and released after. Segments are 485,100 samples at 44.1 kHz with a ¾ stride. Where SCNet can't run, Apple's voice isolation is used instead, and a song learned that way is learned again later.
- **Counting listens.**
  - One play is one listen, including any skips or rewinds within it.
  - The last ~2.5 s before a skip are dropped.
  - A listen is kept only if enough of the singing was heard.
  - A better-heard listen replaces an older tune.
- **Learner timing.** Polls every 0.5 s. A position jump of 1 s or more counts as a seek. It starts listening 12 s before singing. Songs shorter than 30 s are skipped. After 8 s of silence it reopens the tap, at most 3 times.
- **Windows equivalent.** There is no direct equivalent of the per-process tap or the Core ML model; see GOTCHAS/BUILDS.

---

## 8. Text messages layout, chat screen and picture cards

**Layout** (`Sources/UI/StageLayouts/TextMessagesLayout.swift`):
- Each line is a bubble that grows word by word; earlier bubbles scroll up and blur and fade towards the top.
- The singer changes side each verse or chorus: grey on the left (received), violet on the right (sent).
- Bracketed backing vocals reply at full size from across their line.
- A gap shows a typing bubble with three dots.
- Word symbols become one emoji reaction per bubble, in a pill badge on the bubble's outer bottom corner.
- Translations reply small from the other side, quoting their line.
- Credits reply.
- A returning chorus reacts again.
- There are no names, avatars, input bar or receipts.
- It is also a Karaoke look.

**Chat screen** (`Sources/UI/ChatScreen/*`, `Sources/Desktop/ChatChromeController.swift`, `ChatFullScreen.swift`):
- The wallpaper on a Text messages display is laid out like a chat app.
- Up Next is the conversation list on the left; the sidebar can be hidden (`custom.chatScreen.sidebar`).
- The song playing is the open conversation: a header with a square cover and a seek bar (`headerHeight` 96), and a search with Play next.
- The wallpaper or music video fills the chat pane.
- It goes full screen by itself on every display. No app names or logos are used.

**Picture cards** (`Sources/UI/MessageCards/*`; setting `custom.messageCards`, on by default):

There are 14 kinds:

| Kind | Caption symbol | Caption text |
|---|---|---|
| place | mappin.and.ellipse | the landmark |
| rain | cloud.rain.fill | "Rain" |
| time | clock.fill / alarm.fill | "h:mm" |
| call | phone.fill | "Incoming call" |
| day | calendar | the day |
| sea | water.waves | "The sea" |
| drive | car.fill | "On the road" |
| flight | airplane | "On the way" |
| heart | heart.fill | "Heartbeat" |
| money | creditcard.fill | "Paid" |
| moon | moon.fill | "Full moon" |
| snow | snowflake | "Snow" |
| fire | flame.fill | "Fire" |
| birthday | birthday.cake.fill | "Birthday" |

- The call card shows the album cover and the artist's name.
- Places: **50** in `MessagePlace.all` (Europe, Americas, Asia & Oceania, Africa). Their pictures are Apple Maps snapshots; only the spot is sent.
- Bundled photos: `Sources/Resources/MessageCards/CardMoon.jpg`, `CardSnow.jpg`, `CardFire.jpg` and `CardBirthday.jpg`.
- Spacing between cards:
  - at least 6 lead lines between cards, or 16 when the section has not changed;
  - at least 30 before the same kind returns;
  - a line already sung never gets a card.
- Card width is 13.4 em.

---

## 9. Menu bar cover, interlude dots, Guide, onboarding

**Menu bar cover** (`Sources/UI/MenuBarStrip.swift`, `DesktopOptions.hidesMenuBar`; off by default):
- On displays with no app windows, the menu bar is hidden behind the wallpaper's own top strip and shown again on hover.
- Over a web page or music video the strip is black and fades into the picture.
- Over the user's own desktop picture the menu bar is left as is.

**Interlude dots** (`Sources/UI/InterludeDots.swift`):
- Three large typing dots in the lyric colours. They hop in turn and swell with the audio (60 ms attack, 250 ms release).
- They gather before the next line, then shrink into its first word.
- They replace ThinkingOrb and ThinkingOrbEngine, which were deleted.

**Lunalyr Guide** (`Sources/UI/Guide/*`):
- An optional window titled "Lunalyr Guide". It never opens by itself.
- Entry points: the panel row ⌘?, Help › Lunalyr Guide, Settings › General › "Lunalyr Guide…", and the welcome's last step.
- 23 topics:
  - Welcome to Lunalyr, Install and first launch
  - Layouts, Text messages, How the words move, Opening titles, Backgrounds, Readings and translation
  - Karaoke mode, Scoring and Karaoke Controls, Sing from your iPhone
  - The menu-bar panel, Floating lyrics, The desktop player, Lyric cards, Discord and listening along, Keyboard shortcuts
  - Where lyrics come from, Music apps
  - Accessibility, Permissions and privacy, Updating and uninstalling, FAQ and troubleshooting
- Pictures: `Sources/Resources/Guide/*.jpg`.

**Onboarding** (`Sources/UI/Onboarding/*`; direction C "Stage", over real recordings in `Sources/Resources/Onboarding/`):
- `OnboardingRevision.current = 3`. Anyone who onboarded on an earlier revision sees it once after updating; revision 3 was added for Learn tunes.
- There are 7 steps, announced as "Step N of 7".

| # | Step title | Headline | Sets / asks |
|---|---|---|---|
| 1 | Welcome | "Every word, right on time." | — |
| 2 | Your music | "Let it see what’s playing" | Follow (player picker); Automation prompts on continue; "From iPhone or iPad" note |
| 3 | Sound & microphone | "Let it hear the music" | asks for system audio and the microphone on continue |
| 4 | Look | "Your look" | sub-steps Wallpaper / Layout / Typeface / Video ("Play music videos as the wallpaper", "Search YouTube for videos", Framing) |
| 5 | Lyrics | "Read along" | Readings, Show translations, Translate lyrics on this Mac |
| 6 | Karaoke | "Karaoke night" | Karaoke look (Stage and Neon recorded; "Also Band, Scroll and Text messages, in the karaoke panel."); **Learn tunes while I listen** (on) |
| 7 | Extras & menu bar | "Encore" | Desktop player, Floating lyrics, Global shortcuts, Lyric cards, Discord status (Off) |

The exact paragraphs are in `OnboardingCopy` (`Sources/UI/Onboarding/OnboardingFlow.swift`).

---

## 10. Road and Book

**Road** (`Sources/UI/StageLayouts/RoadLayout.swift`, `RoadLayer.swift`):
- Each word rushes up from below with 2–4 headlight beams, inset 10% each side and at least 0.9 word sizes apart. It lands big at the front at its own seeded spot across the road, so placement is varied, not one column.
- Earlier words slide back towards a vanishing point and about 4–5 stay visible.
- A held word creeps forward. Inside a run, the next line pushes the old one back, then it "crests" and fades.
- Duets: the main singer is on the left and the second singer on the right in soft peach (colour and side only).
- No road is drawn by default (`RoadMarkings.none`); stars and lanes are hidden options.
- Road is opt-in in the rotation (count 0).

**Book** (`Sources/UI/StageLayouts/BookLayout.swift`, `BookLanguages.swift`, shaders at the end of `Sources/UI/Shaders.metal`):
- **The wall.** An endless wall of prose, with each lyric set in its own row of the prose. The camera springs from line to line: move 1.6 s, lead 0.9 s.
- **Fast lines.** A line starting less than 2.2 s after the last (`BookWall.follow`) is set close to it (the pair under 21 em across). Its move is quickened, but only onto targets within 16 em (`BookCamera.near`).
- **Breaks.** A break of 3.2 s or more is a rest (`restGap`). The camera roams at 4 em/s with lean and sway and a 5% pull back.
- **Paper and lens.** The paper is a CC0 scan, `Sources/Resources/Book/BookPaper.jpg` (tile 14 em, grain 0.22). Motion smear lasts 1/60 s, capped at 2.2 em. Depth of field is gentle.
- **Ink.** Ink comes in a letter at a time, and each word fades its own way: from the left, right, middle or ends, scattered, from the top or from the bottom. Neighbours never share a way.
- **Highlighters.** Six pastels taken from the wallpaper's colours; a grey cover uses a fixed set. Each line's colour is hashed from its text, so a chorus keeps its colour. Marks are a band, a low swipe or a pen underline.
- **Readings and translations.** Pencilled in Noteworthy-Light at 0.4 em: readings under each word, translations above. Backing vocals are set in italic. Duets use the furthest pair of pastels. Credits appear as a colophon in a rest.
- **Languages.** English, Spanish, French, German and Portuguese use Iowan Old Style. Japanese uses HiraMinProN-W3, Simplified/Traditional Chinese use STSongti-SC/TC-Regular, and Korean uses AppleMyungjo. Each has its own prose; CJK runs on without gaps.
- **Wallpaper and framing.** The wallpaper under the page is paused and hidden. A stage under 1000×560 pt uses the paragraph framing.
- Book is opt-in in the rotation.
