# Mac Test Builds 180 → 203, build by build (for the Windows port)

Windows last ported Mac Test Build 179 = `feat/system-now-playing` a0868de6.
This file lists every Mac test build since then:
- what changed for the user;
- the commits;
- the source and test files touched;
- the Mac-only parts, each with a suggested Windows equivalent.

Paths are relative to the repo root. The constants are in the source at `build/tb203` HEAD, which also gets pushed as `port/mac-tb203`. Notes and older hand-offs record decisions only, and many of their constants were later superseded.

How to read the file lists:
- They come from `git diff --stat <previous tip> <tip> -- Sources Shared Helpers Tests project.yml`.
- Resources are grouped.
- "→ later" marks something a later build replaced or removed. Port only the end state (see "Removed or replaced" below).

Older per-build detail with constants for 180–193 is in `work/WINDOWS-PORT-HANDOFF-2026-11-16.md`, cited by section heading. That file is outside the repo, in the project's `work/` folder. Wherever it and HEAD disagree, HEAD wins.

---

## Suggested split into porting sessions

| Session | Scope | Builds | Depends on |
|---|---|---|---|
| **S1 Karaoke** | Karaoke round two and three: looks, scenes, countdown, title, full-screen screen, scoring with several mics, Controls window, Hear mics, Cheer pad, drama backdrop, score strip and cards, readings, voice-lit sweep, backing lane, the pitch tracker, skip-back, UltraStar charts and the notes ahead | 180, 188 (Karaoke part), 189, 192 (Karaoke part), 193 (scoring and CJK), 194 (Karaoke part), 196 (Karaoke part) | Windows' existing Karaoke "Stage" (178) and GSMTC source (179) |
| **S2 Learn tunes + SCNet** | Learning tunes from the music app while listening, merging listens, SCNet vocal separation, loading the model per piece | 195, 198 (Learn tunes on by default), 199, 200, 201 (`KaraokeSongVoice` memory) | S1: `KaraokeTune`, `KaraokeMelody`, the pitch strip and the Song Melodies section |
| **S3 Text messages** | The layout, the chat screen (window, then wallpaper, then docked), sides and reactions, typing, the full-screen chat, bubble motion and translation replies, the blurred top, picture cards | 183–188 (TM parts), 189 (b69f5ac5), 192 (sides, full screen), 193 (backing), 194 (full screen on every display), 196 (readings), 197, 198 (blur, cards) | Light ties only: "Text messages as a Karaoke layout" (c39fe711) needs S1's `KaraokeLooks` and `KaraokeStage` |
| **S4 App-wide** | Two-colour Sung sweep, browser video titles, the section-label fix, onboarding "Stage" with its Sound step and revision, the Lunalyr Guide, YouTube bot block, InterludeDots (orbs and Sunlight removed), readings preview, menu-bar cover, Japanese credits, Lyrics+ line-timed fix | 182, 183 (video titles), 186 (section labels), 190, 191, 192 (Guide), 193 (YouTube), 196 (dots, readings, Sunlight), 198 (orbs out, menu bar, credits), 200 (Lyrics+) | None. Do it early: several later builds touch the onboarding, Guide and dots code that S4 brings in |
| **S5 Road + Book** | Two new stage layouts | 201, 202, 203 | S4's InterludeDots (Book skips them) and the `LyricComposition` list; Book also draws action words from `WordAccents` |

S1, S3, S4 and S5 can run in parallel. Run S2 after S1.

---

## Build map

| Build | Tip | Branch / note |
|---|---|---|
| 180 | 2f930175 | `feat/karaoke-round2` lineage (Karaoke round two) |
| 181 | none | cancelled (number reserved for Text messages, folded into 183) |
| 182 | f4bad58a | `feat/sweep-album-colours` |
| 183 | 9bac6a2a | `integration/tb183` |
| 184 | 702c3c14 | `integration/tb184` |
| 185 | f196d365 | `integration/tb185` |
| 186 | 5244cd32 | `integration/tb186` |
| 187 | 3cb37c8f | `integration/tb187` |
| 188 | 81d30420 | `integration/tb188` |
| 189 | 09be7fb8 | `integration/tb189` |
| 190 | 103f4e11 | `integration/tb190` |
| 191 | 107b9fa7 | `integration/tb191` = 2.3.0 (build 27). **origin/main 2391e103** = 191 + Xcode 16.4 CI fixes + README |
| 192 | 21e0b023 | `build/tb192` (from main 2391e103) |
| 193 | e6965355 | `build/tb193` |
| 194 | bc665515 | `build/tb194` |
| 195 | f013f64c | `build/tb195` |
| 196 | b3f80b5f | `build/tb196` |
| 197 | 92022da5 | `build/tb197` |
| 198 | dbb6b1a9 | `feat/tb198` |
| 199 | 73492e10 | `feat/tb198` |
| 200 | caf476e7 | `feat/tb198` (`build/tb200`) |
| 201 | fd6a6790 | `trial/tb201-book` (the real 201). `build/tb201` d5b38c23 is the same without Book |
| 202 | 1e421b09 | `build/tb202` |
| 203 | 6f2579fd | `build/tb203` HEAD, to be pushed as `port/mac-tb203` |

Two diff ranges to port:
- **180–191:** `git diff a0868de6..2391e103`
- **192–203:** `git diff 2391e103..build/tb203`

---

## Removed or replaced later (port only the end state)

- **Instrumental-break orbs** (`ThinkingOrb.swift`, `ThinkingOrbEngine.swift`, `ThirdParty/ThinkingOrbs`):
  - 196 made three typing dots the default (`Sources/UI/InterludeDots.swift`) and kept the orbs behind Break style.
  - 198 deleted the orbs, the **Break style / Orb style** setting and the ThinkingOrbs licence.
  - End state: dots only, still switched by the Animation page's instrumental toggle.
- **Sunlight action word:** removed in 196 (`WordActionSunlight.swift` deleted; the owner found it "looked generated"). Its words now stay still.
  - Moonlight is unchanged in behaviour. In 196 its code moved into `Sources/UI/WordActions/WordActionMoonlight.swift`.
  - The 2391e103 CI fix to Sunlight's colours is moot.
- **Cheer pad sounds:**
  - 189: synthesised in code (`KaraokeCheerSynth.swift`).
  - 192: replaced by four CC0 recordings, `Sources/Resources/Cheer-{Applause,Cheer,Laugh,Wow}.m4a`, mono 44.1 kHz.
  - The synth remains only as a fallback when a file can't be read (`KaraokeCheerPlayer.buffer`).
  - The owner rejected the Cheer and Laugh sounds on 3 Dec and wants new ones picked by ear, so expect those files to change.
- **Learn tunes default:**
  - Off in 195.
  - **On** from 198 (`custom.karaoke.learnTunes`, `KaraokeOptions.swift`, `?? true`), and asked in the welcome's Karaoke step.
- **Learn tunes vocal source:**
  - 195: Apple's sound isolation.
  - 199: the SCNet Core ML model.
  - 201: SCNet loaded per 11 s piece and released after (memory). Live scoring still uses Apple's isolation.
- **Chat screen:**
  - 184: an ordinary window.
  - 185: the wallpaper itself, with a clickable chrome panel.
  - 186: docked like a chat app's conversation.
  - 192: full screen; main display from a header button.
  - 194: full screen by itself on every display.
- **Text messages type:**
  - 184: a "chat face".
  - 185: plain white type, unchanged since.
- **Text messages bubble motion:**
  - 186–188: typing into bubbles, then a glide.
  - 197: replaced by sliver-open entrances, section whip-away exits and soft top exits.
  - 198: the blurred top.
- **Translations in Text messages:** small under the words until 197, then small reply bubbles from the other side.
- **Book:** about ten rounds; only HEAD counts. Superseded along the way:
  - a paginated "open book" (reverted);
  - `wlBookFocus`, `wlBookSpread` and `wlBookInk` shaders;
  - a burnt-paper ink (scrapped in 202).
- **Road `StageLyricStyles` fix:** the same AnyView fix exists twice, as fd6a6790 and as b0b13034, cherry-picked onto the Road branch. Mac compiler issue only; nothing to port.

---

## 180: Karaoke mode, round two

**What changed:**
- Karaoke gets its own settings: look, title, background, screen, scoring.
- Looks Neon, Band and Scroll join Stage.
- A numbered countdown, and backing vocals on their own line.
- Five scenes drawn in code, plus a "My videos" folder loop as backgrounds.
- A title card, then a corner title.
- A full-screen Karaoke screen over the TV display.
- A Karaoke section in the menu-bar panel.
- Tier-1 mic-only performance scoring, off by default.

**Commits:** f7405ad7 settings · ccc0e20f scenes + video loop · cf423e4d Neon/Band/Scroll · 86855630 paused loop / frame-step wrap scan · 23fe510e panel, title, font, screen, backgrounds · 81db2b9f highway lanes · a2017393 scoring Tier 1 · 97874545 countdown + backing line · b9f8b373 scoring in scene/panel · 96abb8eb countdown fade · e9802116 changelog · 2f930175 chosen layout, Scroll in lyric colours.

**Source:**
- `Sources/Extras/KaraokeOptions.swift`
- `Sources/Desktop/KaraokeScreen.swift`
- `Sources/Karaoke/Scoring/{KaraokeMicrophone,KaraokePitch,KaraokeScorer,KaraokeScoringModel}.swift`
- `Sources/UI/{KaraokeBacking,KaraokeCountdown,KaraokeFont,KaraokeLooks,KaraokeScenes,KaraokeScoreView,KaraokeStage,KaraokeTitle,KaraokeVideoLoop}.swift`
- `Sources/UI/MenuBar/{MenuBarKaraoke,MenuBarWallpaperControls}.swift`, `Sources/UI/MenuBarView.swift`
- Touched: `LyricLayerView`, `NowPlayingView`, `WallpaperTransition`, `DesktopWallpaperController`, `MusicVideoController`, `SettingsCatalogue`, `AppDelegate`, `Info.plist`, `project.yml` (microphone usage).

**Tests:** `KaraokeLooksTests`, `KaraokeScenesTests`, `KaraokeScoringTests`, `KaraokeScreenTitleTests`, `KaraokeStageTests`, `SettingsReachabilityTests`, `UISnapshots/MenuBarSnapshots`.

**Mac-only:**

| Mac | Windows |
|---|---|
| `KaraokeScreen` lifts a window above the menu bar and Dock (screen-saver level + 1) | Borderless topmost window covering the monitor bounds, `WS_EX_TOOLWINDOW` so it stays out of the taskbar |
| Microphone through AVAudioEngine | WASAPI capture (shared mode) |
| Video loop through AVPlayer | MediaFoundation / WebView2 `<video>` |

**Handoff:** "## 29 Nov: Karaoke mode, round two (Test Build 180)". Its helper notes are under `work/karaoke-mode-renders/round2/build-notes/`.

## 181: cancelled

## 182: Sung sweep in two close cover colours

**What changed:**
- The default colour, Sung sweep, is grey until swept.
- It then fills with two close, soft pastel colours from the cover, not white. The owner picked "softer", chroma ≤ 0.065.
- A mostly black-and-white cover sweeps to a very faint blue.

**Commit:** f4bad58a.

**Source:** `Sources/UI/LyricColour.swift`.

**Tests:** `LayoutColourMatrixTests`, `LyricColourTests`, `LyricPastelTests`.

**Mac-only:** none.

**Handoff:** "## 29 Nov: Sung sweep fills with two close cover colours …".

## 183: Text messages layout; browser video titles

**What changed:**
- New layout **Text messages**: lyrics as chat bubbles, a typing indicator in gaps, a duet's second singer on the other side, and one reaction per bubble.
- It is also usable as a Karaoke layout.
- Five fixes to reading the song from a browser video title.

**Commits:** 1d27e616 new layout · bf9472e0 live layer, small stages, long words · c39fe711 as a Karaoke layout, bubbles fit rows · 26a72b70 browser video titles.

**Source:**
- `Sources/UI/StageLayouts/TextMessagesLayout.swift` (new)
- `Sources/UI/LyricComposition.swift`, `Sources/UI/LyricLayerView.swift`
- `Sources/Settings/{EntranceSupport,Settings}.swift`
- `Sources/UI/{KaraokeLooks,KaraokeStage,KaraokeTitle}.swift`, `Sources/Extras/KaraokeOptions.swift`
- `Sources/NowPlaying/SystemNowPlaying.swift` (video titles)

**Tests:** `TextMessagesLayoutTests`, `KaraokeLooksTests`, `LayoutColourMatrixTests`, `MatchTheMusicTests`, `RenderingPerformanceTests`, `ShippedDefaultsTests`, `SystemNowPlayingTests`, `TypographySettingsTests`.

**Mac-only:** none. On Windows the video-title fixes apply to GSMTC titles from browsers.

**Handoff:**
- "## 29 Nov: New layout "Text messages" …"
- "## 29 Nov: Browser video titles, five fixes to `videoSong` …"
- "## 29 Nov: Test Build 183 …"

## 184: Chat screen (window); Text messages look

**What changed:**
- Text messages gets a received side, whole bubbles, softer corners, a grey singer and violet replies.
- New **chat screen**, opened from a menu-bar button: a window laid out like a chat app, with square covers and search that does Play next.

**Commits:** ac6656fd · 2ee9e08b · 4b725a34 · ae28d0b3 · e4c240b6 · 42652445.

**Source:**
- `Sources/UI/ChatScreen/{ChatScreen,ChatScreenView}.swift` (new)
- `TextMessagesLayout`, `LyricLayerView`
- `Sources/UI/MenuBar/{MenuBarLyricSheet,MenuBarNowPlaying}.swift`
- `Sources/NowPlaying/PlayerConnection.swift`, `Sources/Player/DesktopPlayerModel.swift`, `MusicVideoController`

**Tests:** `ChatScreenTests`, `TextMessagesLayoutTests`.

**Mac-only:**

| Mac | Windows |
|---|---|
| Play next goes through the MediaRemote queue insert from TB170 | No GSMTC equivalent. Fall back to the player's own API, or hide Play next |

**Handoff:**
- "## 29 Nov: Chat screen window …"
- "## 29 Nov: Test Build 184 …"

## 185: Chat screen as the wallpaper; reactions

**What changed:**
- The chat screen is now the wallpaper itself, with a clickable sidebar and header, not a window.
- Plain white Text messages type.
- Lively reactions in a pill-shaped badge.

**Commits:** 8656de31 · 6271e11c · ecef0187 · 668ad3ca · d1fc403d · e33c8cc3 · 4c68a880.

**Source:**
- `Sources/Desktop/ChatChromeController.swift` (new, the clickable panel)
- `Sources/Desktop/{DesktopCoverage,HoverState}.swift`, `AppDelegate`
- `ChatScreen`, `ChatScreenView`, `TextMessagesLayout`, `NowPlayingView`, the MenuBar sheets, `PlayerConnection`, `MusicVideoController`

**Tests:** `ChatScreenTests`, `LayoutColourMatrixTests`, `LyricColourTests`, `TextMessagesLayoutTests`.

**Mac-only:**

| Mac | Windows |
|---|---|
| A click-through panel just above the desktop-icon level (`ChatChromeController`, `desktopIconWindow + 1`) | A layered window over Windows' wallpaper host (WorkerW), taking hits only on the chrome rects |

**Handoff:**
- "## 30 Nov: Text messages and the chat screen, owner's next round …"
- "## 30 Nov: Test Build 185 …"

## 186: Docked thread, typed words; section-label fix

**What changed:**
- The thread sits docked like a chat app's conversation, in the chat screen and the layout.
- Words type into their bubbles.
- **Fix:** sung lines that start with a section word (drop, hook, bridge…) and end with a bracketed ad-lib are no longer erased. This affected all layouts.

**Commits:** 83cdcccd · 6285b085 · e0c9a7e7 · 5244cd32 (`LyricCredits.isSectionLabel`).

**Source:** `Sources/Lyrics/LyricCredits.swift`, `LyricLayerView`, `NowPlayingView`, `TextMessagesLayout`.

**Tests:** `MixedTimingCopyTests`, `TextMessagesLayoutTests`.

**Mac-only:** none. Port the section-label fix to Windows' lyric pipeline regardless of layout.

**Handoff:**
- "## 30 Nov (later): docked thread and typed words …"
- "## 30 Nov: Sung lines mistaken for section labels …"
- "## 30 Nov: Test Build 186 …"

## 187: Livelier typing

**What changed:** livelier typing indicator, and no previews in Text messages.

**Commit:** ab47c146.

**Source:** `TextMessagesLayout`.

**Tests:** `TextMessagesLayoutTests`.

**Handoff:** "## 30 Nov: Test Build 187 …".

## 188: Glide; Karaoke stops per song; AirPlay-only player; Karaoke on its own display

**What changed:**
- Text messages words glide in. The docked thread fills the chat at 1.6×.
- Karaoke stops after each song (song-end logic).
- With the player set to AirPlay, it follows AirPlay only.
- Karaoke full screen covers the display it was turned on from.

**Commits:** ba0ba4d9 · 1cd5dc66 · f60eaead.

**Source:**
- `Sources/Extras/KaraokeSongEnd.swift` (new), `KaraokeOptions`, `KaraokeScreen`
- `Sources/NowPlaying/{LocalPlayerBackends,MusicBackend,NowPlayingMonitor,PlayerBackend,SpotifyBackend,SystemNowPlaying,WebPlayerBackend}.swift`
- `Helpers/QueueReader/LunalyrNowPlaying.m`
- `LyricLayerView`, `TextMessagesLayout`, `AppDelegate`

**Tests:** `KaraokeScreenTitleTests`, `KaraokeSongEndTests`, `SystemNowPlayingTests`, `TextMessagesLayoutTests`.

**Mac-only:**

| Mac | Windows |
|---|---|
| `LunalyrNowPlaying.m`, the MediaRemote helper | GSMTC. Filter sessions by `SourceAppUserModelId` for the "AirPlay only" rule, with Windows' own AirPlay receiver as the source |

**Handoff:**
- "## 30 Nov: Karaoke stops after each song; Player: AirPlay follows AirPlay only …"
- "## 30 Nov: Karaoke full screen covers the display …"
- "## 30 Nov: Test Build 188 …"

## 189: Karaoke round three; Text messages chunks

**What changed:**
- **Several picked microphones**, one session each, giving one score and a ranking; the song's end; tonight's scores (Night).
- **Karaoke Controls window** and a designed **Microphones menu**.
- **Hear mics**: the mics played through this Mac, with echo and reverb. A new mic is heard at 70 %.
- **Key fit** from the Mac's own audio. Key fit and Melody became one Pitch part.
- **K-drama compilation backdrop** (YouTube) behind songs with no music video.
- **Cheer pad**: synthesised sounds then (→ recordings in 192), with emoji up the TV.
- **Scoring on screen**: a shared strip, the "D3" end card and night stats, all animated.
- **Karaoke lyrics**: readings and translations, stack-aware rows, duet colours from the lyrics' own singer marks, and voice-lit lyrics.
- **Karaoke type option A**: rounded, no outline, soft shadow.
- **Text messages**: chunks alternate sides, credits reply, sweep and glow are back.

**Commits:** about 30. Main ones:
- engine: c64a9883 · cac94cbc · 58b3bfcb · 8819ade6 · 2c4e346b · dd924cb7 · 28b56be2
- controls: 929bb9eb · 68a53b5c · 8235b700 · 6505c6d7 · 26c7b1cb · 74449d52
- key fit: 310ef90b · ed1d1551 · c5649fee
- type: bcd5dcc2 · 6d50ea55
- drama: b1653667 · d273d9fc
- duet parts: cd3d9830
- lyrics: 063c5416
- cheer: c5cf3dfb
- stage: 0dfd93e4 · 76f23196
- merge fixes: f1085147 · f5ced92d
- Text messages: b69f5ac5

**Source (new):**
- `Sources/Karaoke/Backdrop/{KaraokeDramaPlayer,KaraokeDramas}.swift`
- `Sources/Karaoke/Cheer/{KaraokeCheer,KaraokeCheerPlayer,KaraokeCheerSynth}.swift`
- `Sources/Karaoke/Monitor/{KaraokeEffects,KaraokeMonitor}.swift`
- `Sources/Karaoke/Night/KaraokeNight.swift`
- `Sources/Karaoke/Scoring/{KaraokeHarmony,KaraokeKeyFit,KaraokeMelody,KaraokeMics,KaraokeRanking}.swift`
- `Sources/Extras/KaraokeLyricOptions.swift`
- `Sources/UI/Karaoke/{KaraokeCheerSection,KaraokeControlsParts,KaraokeControlsView,KaraokeControlsWindow,KaraokeMicMenu}.swift`
- `Sources/UI/{KaraokeCheerLayer,KaraokeReadings,KaraokeScoreCards,KaraokeScoreMotion,KaraokeScoreStrip,KaraokeType,KaraokeVoiceLit}.swift`
- `Sources/Lyrics/LyricParts.swift`

**Source (changed):**
- Lyrics: `KPoeLyricsProvider`, `LyricSources`, `LyricsFetcher`, `LyricsViewModel`, `TTMLLyricParser`
- Audio: `AudioCaptureEnvironment`, `AudioPCMProcessor`, `AudioReactiveController`, `QueueLookAhead`
- Other: `MenuPanelKit`, `SettingsWindow`, `VersoApp`, `Info.plist`, `project.yml`

**Tests:**
- `AudioCaptureControllerTests`, `KaraokeCaptureTests`, `KaraokeCheerTests`, `KaraokeControlsTests`, `KaraokeDramaTests`
- `KaraokeKeyFitTests`, `KaraokeLyricsRound3Tests`, `KaraokeMelodyTests`, `KaraokeMicsTests`, `KaraokeMultiMicModelTests`
- `KaraokeScoreViewTests`, `KaraokeScoringTests`, `LyricRankingTests`, `SettingsReachabilityTests`, `TextMessagesLayoutTests`
- `UISnapshots/{Cheer,KaraokeBackdrop,KaraokeLyrics,KaraokeScore,MenuBar}Snapshots`

**Mac-only:**

| Mac | Windows |
|---|---|
| Multi-mic capture through AVAudioEngine, with an aggregate device per picked device (`KaraokeMicrophone`, `KaraokeMics`) | WASAPI, one `IAudioClient` per endpoint, split channels per picked input |
| Hear mics through an aggregate device (`KaraokeMonitor`) | WASAPI render plus your own echo and reverb (or XAudio2 effects) |
| Key fit and melody hear the Mac's output through a Core Audio process tap | WASAPI loopback |
| `KaraokeHarmony` / `KaraokeMelody` use Apple's `AUSoundIsolation` | No OS equivalent. Skip it, or use the S2 ONNX separator |
| Drama backdrop in a WKWebView YouTube embed | WebView2 |

**Handoff:**
- "## 30 Nov: Karaoke scoring round 3, engine …"
- "… Karaoke Controls window, Microphones menu, Hear mics …"
- "… Karaoke scoring hears the song: Key fit and Melody …"
- "… Karaoke drama backdrop …"
- "… Karaoke Cheer pad …"
- "… Karaoke scoring on screen …"
- "… Karaoke lyrics round 3 …"
- "## 30 Nov: Test Build 189 …"

## 190: Onboarding Sound step

**What changed:** onboarding asks for every permission. A new Sound step asks for system audio and the microphone.

**Commit:** 92d22c7c.

**Source:**
- `Sources/UI/Onboarding/OnboardingSoundAccess.swift` (new)
- `OnboardingFlow`, `OnboardingSteps`, `OnboardingView`
- `Sources/UI/Design/{LunalyrModels,LunalyrNavigation}.swift`
- `AudioCaptureEnvironment`, `AudioReactiveController`, `Info.plist`

**Tests:** `AudioCaptureControllerTests`, `OnboardingSoundTests`, `UISnapshots/OnboardingSnapshots`, `WelcomeTests`.

**Mac-only:**

| Mac | Windows |
|---|---|
| The TCC prompts for System Audio Recording and the microphone | Windows has a mic privacy toggle (`ms-settings:privacy-microphone`) and no loopback permission. Make the step mic-only, with a link to that setting |

**Handoff:** "## 30 Nov: Onboarding asks for every permission: a Sound step …".

## 191: Onboarding "Stage"; onboarding once after an update; 2.3.0

**What changed:**
- Onboarding is rebuilt as direction C, "Stage": seven dark steps in SF Pro Expanded with one peach accent, over **real recordings of the app**.
- It shows once after an update that changed it (`OnboardingRevision`).
- README rewrite.
- 2.3.0 (build 27).

**Commits:** 4e660367 · f896955f · 2dcc77e8 / 4534fc09 (prototypes) · 9fb0b007 README · 7cf61497 Stage · e6d0cfb4 · 09aa341b · 107b9fa7. Then main: b3417957 / d16aac9b / 7694ad34 (Xcode 16.4 CI), 51abe1be (release notes), 2391e103 (README slim).

**Source:**
- `Sources/UI/Onboarding/{OnboardingStage,OnboardingRevision}.swift` (new)
- Rewritten: `OnboardingFlow`, `OnboardingSteps`, `OnboardingView`, `OnboardingClip`, `OnboardingPictures`, `OnboardingLayoutChoices`, `OnboardingTypefaces`, `OnboardingIllustrations`, `DiscordStatusPicture`, `OnboardingWindow`
- Deleted: `OnboardingWallpaperTiles.swift`
- `Sources/UI/Design/DesignTokens.swift`, `Sources/Updates/WhatsNew.swift`, `AppDelegate`
- Resources in `Sources/Resources/Onboarding/`:
  - new: `OnboardingWelcome.{jpg,mp4}`, `OnboardingKaraokeNeon/Stage.{jpg,mp4}`, `OnboardingMenuPanel.jpg`, `OnboardingLayout-<layout>.jpg`
  - removed: `OnboardingHero.*`, `OnboardingFloating.*`

**Tests:** `OnboardingAgainKeepsSettingsTests`, `OnboardingRevisionTests`, `OnboardingReworkPreviewTests`, `OnboardingSoundTests`, `WelcomeTests`, `LocalPlayerReviewTests`, `UISnapshots/OnboardingSnapshots`.

**Mac-only:** the clips are Mac screen recordings. Windows needs its own recordings of the Windows app, or can reuse the Mac clips if the owner allows.

**Handoff:**
- "## 30 Nov: Onboarding shows once after an update …"
- "## 30 Nov: Onboarding rebuilt in direction C "Stage" …"
- "## 30 Nov: Test Build 191 …"
- "## 30 Nov: Lunalyr 2.3.0 released …"

---

## 192: Lunalyr Guide; Cheer recordings; Hear mics output; Text messages sides; Karaoke lyrics fixes

**What changed:**
- **Lunalyr Guide:** an optional in-app user guide (⌘?), from a row in the menu-bar panel, the Help menu, Settings › General › More options, and the welcome's last step. It never opens by itself.
- **Cheer pad:** real CC0 crowd recordings.
- **Hear mics:** plays through this Mac's output (a private aggregate device with the mic first and the output as clock), not into the mic.
- **Text messages:**
  - sides change every verse or chorus;
  - backing vocals, credits and a duet's second singer answer from the opposite side;
  - no repeated reactions, and a returning chorus reacts again;
  - the next-word preview starts from its entrance;
  - the chat screen goes full screen (external displays automatically, the main display from a header button, Esc leaves).
- **Karaoke:**
  - Hide lyrics can't hide karaoke lyrics, and karaoke draws on Floating/None displays;
  - no corner shade behind the title card;
  - the score card comes in at the end pause;
  - a **backing-vocal lane** with its own countdown in Stage, Neon and Band;
  - mirroring no longer hides karaoke lyrics.

**Commits:** 31573460 · 7f806be0 · 7e6e628f · cb452f65 (Guide) · f990254b (Cheer) · 1ae7ae15 (Hear mics) · 64c5b230 · 9f508045 · 12952a2b (Text messages) · 0503cfc8 · c023b70b · 0e468228 · 011dffb6 · ebf6d5fa · db72d4b9 · 47c23fbf · 7e199750 (Karaoke) · 21e0b023 (notices).

**Source:**
- Guide: `Sources/UI/Guide/{GuideContent,GuideView,GuideWindow}.swift` (new), `Sources/Resources/Guide/*.jpg` (5)
- Chat: `Sources/Desktop/ChatFullScreen.swift` (new), `ChatChromeController`
- Karaoke: `Sources/UI/KaraokeBackingLane.swift` (new), `KaraokeLooks`, `KaraokeReadings`, `KaraokeScoreView`, `KaraokeStage`, `KaraokeScreen`
- Cheer: `Sources/Resources/Cheer-*.m4a` (4), `KaraokeCheer`, `KaraokeCheerPlayer`, `KaraokeCheerSynth`
- Hear mics: `KaraokeMonitor`, `KaraokeScoringModel`
- Shared: `LunalyrExtras`, `MenuBarLyricTicker`, `LyricExtrasInspector`, `GeneralPage`, `SettingsCatalogue`, `LunalyrNavigation`, `MenuBarFooter`, `MenuBarKaraoke`, `MenuBarWallpaperControls`, `NowPlayingView`, `OpeningTitle`, `OnboardingFlow`, `OnboardingSteps`, `ChatScreenView`, `TextMessagesLayout`, `LyricLayerView`, `DesktopWallpaperController`, `AppDelegate`, `VersoApp`

**Tests:**
- `GuideTests`, `UISnapshots/GuideSnapshots`, `ChatScreenTests`, `ExtrasPanelBudgetTests`, `FloatingLyricsTests`, `LyricExtrasTests`
- `KaraokeBackingLaneTests`, `KaraokeCheerTests`, `KaraokeControlsTests`, `KaraokeKeyFitTests`, `KaraokeLyricsRound3Tests`, `KaraokeMelodyTests`, `KaraokeMultiMicModelTests`, `KaraokeScoreViewTests`, `KaraokeScoringTests`
- `TextMessagesLayoutTests`
- `UISnapshots/{KaraokeBackingLine,KaraokeCardTiming,KaraokeLyrics,Settings}Snapshots`, `Support/UISnapshotModels`

**Mac-only:**

| Mac | Windows |
|---|---|
| Hear mics' aggregate device; Core Audio error -10875 on mics with no output | WASAPI render to the default output endpoint |
| `ChatFullScreen` lifts the chat panel to screen-saver level + 1 over the menu bar and Dock | Topmost borderless window over the taskbar |

**Licences:** the Cheer recordings are CC0 (Freesound). Their credits are in `THIRD_PARTY_NOTICES.md`, one by one.

**Notes:** `in-app-guide-status.md`, `text-messages-sides-status.md` and `karaoke-lyrics-missing.md` in the side-session notes folder.

**Handoff:** "## 1 Dec: Test Build 192 …".

## 193: Scoring capture fix; dense CJK; backing opposite; YouTube bot block

**What changed:**
- **Scoring:** a settling device-change notice no longer closes the mic. Each mic's capture is logged per song.
- **Karaoke type:** dense kanji are thickened so they don't clog into blobs.
- **Text messages:** backing vocals are full size, across from their own lead.
- **YouTube:** refusals for 3 different songs within 10 minutes count as YouTube's bot block, not "can't be embedded". Nothing is remembered, and YouTube is left alone for 30 minutes.

**Commits:** 98fdc9cc · 795eadfc · 6f05c0bf · bbea2a61 · 083b270b.

**Source:**
- `KaraokeMelody`, `KaraokeMicrophone`, `KaraokeScoringModel`, `KaraokeStage`, `KaraokeType`
- `Sources/MusicVideo/{MusicVideoController,MusicVideoCore,MusicVideoResolver}.swift`
- `TextMessagesLayout`

**Tests:** `KaraokeCaptureLogTests`, `KaraokeDenseGlyphTests`, `MusicVideoTests`, `TextMessagesLayoutTests`, `UISnapshots/KaraokeLyricsSnapshots`.

**Mac-only:** the `AVAudioEngineConfigurationChange` rule. On Windows, ignore a device-change notice while capture still runs.

**Handoff:** "## 1 Dec: Test Build 193 …".

## 194: Pitch strip and sweep fixes; the notes ahead; UltraStar; chat full screen everywhere

**What changed:**
- **Steadier pitch strip:** a new one-voice pitch tracker, also used by scoring.
  - Drawn notes stay put, and blips under 0.06 s are dropped.
  - The dot rests through a breath.
- **Karaoke sweep with Scoring on:** the voice glow follows the sweep. Letters no longer swell or bend (the owner said the swell and bend stay out).
- **The notes ahead:** pale bars on the pitch strip for a known tune, from learned tunes and UltraStar `.txt` charts.
  - Charts live in Karaoke Controls › **Song Melodies**, and are found in subfolders too.
  - Each chart is lined up with the lyrics' timing, and left out if it doesn't fit the version playing.
- **Chat screen:** goes full screen by itself on every display, the main one too. A display you leave stays out.

**Commits:** 70779dca · c34b460e · 8959e8de · 43aefbc5 · 1dace240 · 2388a670 · bc665515.

**Source:**
- `Sources/Karaoke/Scoring/KaraokeTune.swift` (new)
- `Sources/UI/Karaoke/KaraokeMelodiesSection.swift` (new)
- `KaraokePitch`, `KaraokeScorer`, `KaraokeMics`, `KaraokeScoringModel`, `KaraokeNight`
- `KaraokeScoreStrip`, `KaraokeVoiceLit`, `KaraokeLooks`, `KaraokeStage`, `KaraokeControlsView`
- `ChatFullScreen`, `MusicVideoResolver`

**Tests:** `KaraokeTuneTests`, `KaraokeLyricsRound3Tests`, `KaraokeMicsTests`, `KaraokeScoreViewTests`, `KaraokeScoringTests`, `ChatScreenTests`, `UISnapshots/KaraokeLyricsSnapshots`.

**Mac-only:** none beyond earlier capture. Tunes are stored as notes only, never sound.

**Notes:** `karaoke-notes-sweep-status.md` in the side-session notes folder.

## 195: Learn tunes while I listen

**What changed:**
- New Karaoke Controls › Song Melodies › **Learn tunes while I listen**. It was off here; it is **on from 198**.
- It learns songs played in the music app, with Karaoke off too, so their notes are there before you first sing them.
- It hears only the music app, never the rest of the Mac's sound, and needs timed lyrics.
- Several listens are merged.
- It says when the music app can't be heard, and keeps each version's tune.

**Commits:** ab4f6059 · f013f64c.

**Source:**
- `Sources/Karaoke/Scoring/KaraokeTuneLearner.swift` (new)
- `KaraokeTune`, `KaraokeMelody`, `KaraokeKeyFit`, `KaraokeScoringModel`, `KaraokeOptions`, `KaraokeControlsView`, `KaraokeMelodiesSection`
- `Sources/NowPlaying/{AudioOutputActivity,SystemAudioCapture}.swift`
- `SettingsCatalogue`, `AppDelegate`

**Tests:** `KaraokeTuneLearnerTests`, `KaraokeTuneTests`, `SettingsReachabilityTests`, `UISnapshots/MenuBarSnapshots`.

**Mac-only:**

| Mac | Windows |
|---|---|
| A **per-process tap** (`CATapDescription(stereoMixdownOfProcesses:)`, `AudioHardwareCreateProcessTap`) on the music app's processes, found by bundle ID (`AudioOutputActivity`) | **Process loopback:** `ActivateAudioInterfaceAsync` with `AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK`, `PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE`, Windows 10 2004+, on the player's PID found from the GSMTC session's app |
| Pauses in Low Power Mode (`ProcessInfo.isLowPowerModeEnabled`) | Windows' battery saver (`PowerManager.EnergySaverStatus`) |

**Owner decisions:** learn during ordinary listening (3 Dec). The owner allowed a sign-in or pre-download for stored melodies, but UltraStar and listening were chosen instead.

## 196: Skip back; steady strip; typing dots for breaks; readings previewed; Sunlight removed

**What changed:**
- **Scoring:**
  - A skip back after the last line reopens the mics, and the new score replaces the first.
  - A part sung again replaces the first try.
- **Pitch strip:** drawn a measured moment behind the beat line, short dropouts joined, held notes followed through breath.
- **Instrumental breaks:** three large typing dots (`InterludeDots`) become the default. The orbs survive behind Break style until 198.
- **Readings:** readings preview faintly with their word when Show next word is on.
- **Next-word preview:** Japanese, Chinese and Thai runs get it in Text messages, Spoken and Cutout.
- **Text messages:** romaji are swept and spaced.
- **Stretch:** kept inside a long CJK run.
- **Action words:** Sunlight removed.

**Commits:** fbce9a69 · 9f862590 · c6345e24 · b3f80b5f.

**Source:**
- `Sources/UI/InterludeDots.swift` (new)
- `Sources/UI/WordActions/WordActionMoonlight.swift` (new file; code moved, unchanged look)
- `WordActionSunlight.swift` deleted
- `WordActionSparkle`, `WordActionsLively`, `WordActionLanguages`, `WordAccents`, `WordPresentation`
- `LyricTypography`, `ScatteredLyricText`, `SpokenTypographyView`, `TextMessagesLayout`, `LyricLayerView`, `ThinkingOrb`
- Karaoke: `KaraokeKeyFit`, `KaraokeMelody`, `KaraokeMicrophone`, `KaraokeMics`, `KaraokePitch`, `KaraokeRanking`, `KaraokeScorer`, `KaraokeScoringModel`, `KaraokeScoreMotion`, `KaraokeScoreStrip`, `KaraokeScoreView`
- Settings: `AnimationPage`, `TimingPage`, `Settings`, `SettingsCatalogue`, `ShippedDefaults`
- `GuideContent`, `WhatsNew`

**Tests:**
- `ActionWordSmoothnessTests`, `ActionWordsPreviewTests`, `HangulWordTests`, `KaraokeCaptureLogTests`, `KaraokeScoreViewTests`, `KaraokeSkipTests`
- `ReadingSyllableRevealTests`, `RenderingPerformanceTests`, `SettingsReachabilityTests`, `ShippedDefaultsTests`, `TextMessagesLayoutTests`
- `ThinkingOrbTests` (deleted in 198), `WhatsNewTests`, `WordAccentsTests`

**Mac-only:** none.

## 197: Text messages bubble motion and translation replies

**What changed:**
- A new bubble opens from a small tilted sliver and glides to a stop while the thread rises.
- At a new verse or chorus, the old bubbles whip up and away together, and the first bubble flies in from below.
- Near the top a bubble goes back whole, softer and fainter.
- A translation replies in its own small bubble from the other side, with the line it answers small and faint over it, like an Instagram reply ("quite small compared to the normal lyric line").
- Chat screen exits, and the typing-dots hand-over.
- Reduce Motion fades instead.

**Commits:** 5a0273a4 · 4f6b7518 · 92022da5.

**Source:** `TextMessagesLayout`, `GuideContent`.

**Tests:** `TextMessagesLayoutTests`.

**Owner decisions:**
- Bubbles keep their place and area; only entrances and exits change.
- No clock or date.
- The chat screen keeps its old bubbles at a new section.

## 198: Learn tunes by default; orbs out; menu-bar cover; picture cards; blurred thread top; Japanese credits

**What changed:**
- **Learn tunes:** on by default and in the welcome's Karaoke step; smaller tune files; skips logged.
- **Orbs:** removed with the Break style setting. Typing dots only.
- **Japanese credits:** a song sung with kana gets English credits ("Lyrics by: …") even when full of kanji.
- **Hide the menu bar when no windows are open:** Settings › General › On screen › More options, `custom.menuBarHiddenOnBareDesktop`, default off.
  - On a display with no app windows, the wallpaper covers the menu bar and makes way on hover.
  - Over music videos and web or Karaoke backgrounds the top is a black strip fading into the picture.
  - Each wallpaper background reports its top strip (`MenuBarStrip`).
- **Text messages:** the thread blurs little by little over its top three or four bubbles (Metal `wlThreadEdge`).
- **Picture cards:** a line that plainly names one of 14 things arrives as a card with a picture.
  - The 14: place, rain, time, weekday, call (with album cover and artist), sea, drive, flight, heartbeat, money, moon, snow, fire, birthday.
  - Setting `custom.messageCards`, default on, at Settings › Look › Animation › Picture cards.
  - The picture on screen is the last to leave memory.

**Commits:** 9caf4d5a · d41c2ee9 · 1f5e96d7 · 0e9ca5a0 · dab1c3b4 · 2aa78347 · a3c4a4ca · b9372806 · dbb6b1a9.

**Source:**
- New: `Sources/UI/MessageCards/{MessageCard,MessageCardArt,MessageCardPictures}.swift`, `Sources/Desktop/{MenuBarCover,MenuBarCoverController}.swift`, `Sources/UI/MenuBarStrip.swift`, `Sources/Resources/MessageCards/Card{Birthday,Fire,Moon,Snow}.jpg`
- Deleted: `ThinkingOrb.swift`, `ThinkingOrbEngine.swift`, `ThinkingOrbs-LICENSE.txt`
- Changed:
  - Desktop: `DesktopOptions`, `DesktopWallpaperController`, `FloatingLyrics`, `MonitorLooks`
  - Backgrounds that report their top strip: `CustomWallpaperView`, `FractalBackgroundView`, `ShaderBackgroundView`, `AudioVisualizerView`, `WebVisualizerView`, `OrganicMotion`
  - Dots: `InstrumentalCue`, `InterludeDots`
  - Lyrics: `LyricColour`, `LyricLayerView`, `NowPlayingView`, `TextMessagesLayout`, `Shaders.metal`, `LyricCredits`
  - Onboarding: `OnboardingFlow`, `OnboardingRevision`, `OnboardingStage`, `OnboardingSteps`
  - Settings: `AboutPage`, `AnimationPage`, `SettingsPage`, `Settings`, `SettingsCatalogue`, `SettingsStored`, `ShippedDefaults`
  - Karaoke: `KaraokeOptions`, `KaraokeScoringModel`, `KaraokeTune`, `KaraokeTuneLearner`
  - `GuideContent`, `AppDelegate`

**Tests:**
- `InterludeDotsTests`, `MenuBarCoverTests`, `MessageCardTests`, `CreditsLayerTests`, `LookCanvasTests`, `LyricColourTests`, `OrganicMotionTests`
- `SettingsReachabilityTests`, `SettingsReloadTests`, `ShippedDefaultsTests`, `TextMessagesLayoutTests`, `KaraokeSkipTests`, `KaraokeTuneTests`
- `AudioCaptureControllerTests`, `RenderingPerformanceTests`, `UISnapshots/OnboardingSnapshots`
- Deleted: `ThinkingOrbTests`, `ThinkingOrbEngineTests`

**Mac-only:**

| Mac | Windows |
|---|---|
| **Menu-bar cover:** a window at status-bar level + 1 (`MenuBarCoverController.level`), with `CGWindowListCopyWindowInfo` to find app windows | Windows has no menu bar. The closest is auto-hiding the taskbar on bare desktops, which changes a system setting and is likely not wanted, so **probably skip** and ask the owner |
| **`wlThreadEdge`**, a SwiftUI layer shader | A progressive blur in Windows' renderer (HLSL pixel shader, a Direct2D Gaussian blur with a gradient mask, or CSS `backdrop-filter` plus `mask-image` in a WebView) |
| **Picture cards' places** come from `MKMapSnapshotter` (Apple Maps aerial views; 50 places kept) | Needs a Windows map imagery source with acceptable terms, or bundled stills, or drop the place card. The other cards are drawn or use the 4 bundled photos |

**Picture licences:**
- The moon is NASA SVS.
- Snow, fire and birthday are Wikimedia Commons CC0. Snow and birthday were marked "review needed" there.
- Credits are in `THIRD_PARTY_NOTICES.md`.

**Owner decisions:**
- Real pictures or Apple-like UI; drawn scenes look AI.
- The call card shows the album cover.
- Place names may go to Apple Maps.
- No moving cover.

**Notes:** `HANDOVER-3-dec-noon.md` in the side-session notes folder.

## 199: SCNet vocal separation for Learn tunes

**What changed:**
- Learn tunes takes the vocal out with SCNet, a Core ML model (fp32, about 45 MB) run on the GPU, instead of Apple's isolation.
- The app grows from about 83 to about 127 MB.
- A better-heard listen replaces an older tune with a little more in it.
- Live Karaoke scoring keeps Apple's isolation, and its listens never overwrite a SCNet tune.

**Commits:** ba180918 (model + licence) · 577ff2fd · 73492e10.

**Source:**
- `Sources/Karaoke/Scoring/KaraokeSongVoice.swift` (new: `KaraokeSCNet`, `KaraokeSongVoice`, `KaraokeTuneFeed`)
- `KaraokeTune`, `KaraokeTuneLearner`
- `Sources/Resources/Models/SCNet.mlpackage`
- `Sources/Resources/SCNet-LICENSE.txt` (replaces `ThinkingOrbs-LICENSE.txt`)
- `project.yml`

**Tests:** `KaraokeSongVoiceTests`, `KaraokeTuneLearnerTests`.

**Mac-only:**

| Mac | Windows |
|---|---|
| Core ML with `computeUnits = .cpuAndGPU`, Apple silicon only (`#if arch(arm64)`; Intel keeps the old way) | Convert SCNet to ONNX and run it with ONNX Runtime + DirectML |
| STFT in Accelerate | Your own STFT, or one in the ONNX graph |

- The song is taken in 11 s pieces, and only notes are kept.
- The weights are MIT per the author but trained on MUSDB18-HQ (research data), so commercial use is unclear.

**Owner decisions:** keep the 45 MB fp32 model, not the 23 MB fp16 one.

## 200: Lyrics+ line-timed lyrics on the wallpaper; Learn tunes counts one play as one listen

**What changed:**
- **Fix:** Lyrics+ / KPoe lyrics timed only by line showed in the menu, but the wallpaper showed an instrumental break. They now get estimated word timing.
  - This was in public v2.0.2–v2.3.0. **Check Windows for the same bug.**
- **Learn tunes:**
  - one play = one listen, with pauses, skips and rewinds in it;
  - takes keep the ranges they heard;
  - the last ~2.5 s before a skip are dropped;
  - a partly known song isn't called learned.

**Commits:** 80859718 (`LyricGapTiming.estimatingWords`) · 41612ea4 · caf476e7.

**Source:** `Sources/Lyrics/LyricGapTiming.swift`, `KaraokeSongVoice`, `KaraokeTune`, `KaraokeTuneLearner`, `KaraokeMelodiesSection`.

**Tests:** `LyricGapTimingTests`, `KaraokeSongVoiceTests`, `KaraokeTuneLearnerTests`, `KaraokeTuneTests`.

**Mac-only:** none.

## 201: Road layout; Book layout (first approved state); SCNet memory

One entry: `trial/tb201-book` fd6a6790. `build/tb201` d5b38c23 is the same without Book.

**What changed:**
- **Road (new stage layout):**
  - Each word rushes up from below with headlight streaks and lands big at the front.
  - Earlier words slide back towards a vanishing point about 38–40 % down the screen.
  - Each word lands at its own seeded place across the road; about 4–5 stay visible.
  - Duets: colour and side only, with the second singer on the right in soft peach.
  - It is in the Bold group, and **opt-in** in the Custom Mix rotation (`rotateLayoutCounts["road"] = 0`, `LyricLayoutRotation.optIn`).
  - Optional markings (`custom.roadMarkings`: none, stars, lanes; default none) have **no UI**.
- **Book (new layout):** an endless wall of text; the camera jumps from area to area and the lyric is highlighted as it is sung. Book is heavily reworked in 202 and 203, so port from HEAD.
- **SCNet memory:** loaded per piece and released after. 68 % of TB200's 1.3 GB footprint was SCNet holding GPU buffers for the whole listen.

**Commits:**
- Road: d0755544 · ee0f5fc5
- Learn tunes memory: ead9b923 · b7c05ecf
- Book: 510c4dd8 · 79125aee · d8db1e37 · 182f5366 · 2c6c6a99 / 3a10c523 (revert) · e44c4a82
- Release fix: fd6a6790

**Source:**
- `Sources/UI/StageLayouts/{RoadLayout,RoadLayer,BookLayout}.swift` (new)
- `LyricComposition`, `LyricLayerView`, `LyricPhraseRuns`, `StageLyricStyles`, `Shaders.metal`
- `EntranceSupport`, `ShippedDefaults`, `KaraokeSongVoice`
- `Sources/Resources/Onboarding/OnboardingLayout-{road,book}.jpg`

**Tests:** `RoadLayoutTests`, `BookLayoutTests`, `KaraokeSongVoiceTests`, `LayoutColourMatrixTests`, `LyricColourTests`, `LyricHighlightTests`, `RenderingPerformanceTests`.

**Mac-only:**

| Mac | Windows |
|---|---|
| Book's Metal shaders `wlBookPaper` and `wlBookLens` (depth of field and motion blur) | Port to the Windows renderer's shader language |
| `StageLyricStyles` AnyView on `.road` | A Swift Release-compiler workaround; nothing to port |

**Notes:** `road-layout-status.md`, `BOOK-LAYOUT.md` and `MEMORY-BREAKDOWN.md` in the side-session notes folders.

## 202: Road trails spaced; Book round two (approved)

**What changed:**
- **Road:** 2–4 headlight beams, inset 10 % each side and at least 0.9 word sizes apart (was 6 packed).
- **Book:**
  - sharp and bigger jumps across the wall, then a springier move and a livelier hand-held sway;
  - type set once and moved rigidly;
  - romanised readings pencilled under words, translations pencilled above;
  - each language gets its own book (Japanese, Chinese, Korean, Spanish, French, German and Portuguese prose and faces);
  - action words on the page at 60 %;
  - pastel highlighters taken from the wallpaper;
  - the wallpaper is paused and hidden under the page;
  - a real paper scan;
  - backing vocals, duets and a credits colophon;
  - a smooth sway (one `transformEffect`);
  - each word inks in letter by letter in its own direction. The burn was scrapped.

**Commits:** b0b13034 (the same Release fix, cherry-picked) · cad61a93 Road · d80eff67 · 0aab6c9d · 9a4b0652 · 81296252 · d149288f · fa0a1666 · f32753dd · 6eafe352 · 6b70c478 · 0feb9d70 · ca25ddae · 453e1af3 (burn, then removed) · c6df7f71.

**Source:**
- `Sources/UI/StageLayouts/BookLanguages.swift` (new), `BookLayout`, `RoadLayout`
- `LyricLayerView`, `NowPlayingView` (`bookCovers`: pause and hide the wallpaper)
- `Shaders.metal`
- `Sources/Resources/Book/BookPaper.jpg` + `BookPaper-LICENSE.txt` (ambientCG Paper001, CC0)

**Tests:** `BookLayoutTests`, `RoadLayoutTests`.

**Mac-only:**

| Mac | Windows |
|---|---|
| CJK and Latin book faces `HiraMinProN-W3`, `STSongti-SC/TC-Regular`, `AppleMyungjo`, Iowan (Iowan Old Style) | Need Windows substitutes, e.g. Yu Mincho, SimSun/MingLiU, Batang, and a bundled or Georgia-class serif. Ask before bundling fonts |
| Pencil face `Noteworthy-Light` | A Windows substitute |
| `NLLanguageRecognizer` for the book language | Windows.Globalization or a small detector |

**Owner decisions:**
- Book must be an infinite wall with jumps, not a paginated book.
- No burn.
- Springy, not smooth.
- Highlighting stays.
- Instrumentals don't show lyrics.

## 203: Book, fast lines and instrumental gaps

**What changed:**
- **Fast lines:** a line starting < 2.2 s (`BookWall.follow`) after the last is set 2–5 rows from it, less than 21 ems across (`BookWall.together`).
  - Its move is quickened to half the start-to-start time, waits for the line before to end, and lands 0.12 s after the line starts.
  - The quick move happens only when the target is within 16 ems (`BookCamera.near`).
- **Breaks:** the camera roams the prose at 4 ems/s instead of finding a lyric. Credits rests still land.
- **Reduce Motion:** holds on the last line.

**Commits:** 58d9c35e · 1d26afaf · 6f2579fd (merge).

**Source:** `BookLayout`, `LyricLayerView` (Book draws at full rate during a roaming break).

**Tests:** `BookLayoutTests`.

**Mac-only:** none new.

**Owner feedback that led here:** "fast lines dont show properly, instrumental gaps should just be moving around not finding anything".
