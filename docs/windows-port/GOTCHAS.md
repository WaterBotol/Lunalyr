# Gotchas for the Windows port (Mac TB180 → TB203)

Read this before porting anything, and check it again before calling a surface done. Paths are relative to the repo at `port/mac-tb203` (= Mac `build/tb203`, `6f2579fd`).

## 1. Port the end state, not the history

Several things built between TB180 and TB203 were later removed, reversed or redesigned. Windows is at TB179, so it may still have some of the "removed" items below; take them out.

| What | History | State at TB203 | Where |
|---|---|---|---|
| Thinking orbs + the **Break style** setting (`custom.thinkingOrb.style`, shipped default `"listening"`) | Shipped through 2.3.0 | **Removed in TB198** (`d41c2ee9`). Instrumental breaks show **three large typing dots** instead, the same dots as Text messages', lit in turn and moving with the music. `ThinkingOrb.swift` and `ThinkingOrbEngine.swift` are deleted, and the key is gone from `ShippedDefaults` | `Sources/UI/InterludeDots.swift`, `Sources/UI/InstrumentalCue.swift` |
| **Sunlight** word action | Existed at TB179 | **Removed in TB196.** The owner said it looked "very ai". `WordActionSunlight.swift` is deleted. **Moonlight** stays, now in its own file | `Sources/UI/WordActions/WordActionMoonlight.swift` (header comment) |
| Karaoke **Cheer pad** sounds | Synthesised in code (TB189, `KaraokeCheerSynth.swift`) | **Real CC0 crowd recordings** since TB192: `Cheer-Applause.m4a`, `Cheer-Cheer.m4a`, `Cheer-Laugh.m4a`, `Cheer-Wow.m4a`. `KaraokeCheerSynth` is still there, but only as a fallback if a recording can't be read; the player also takes its sample rate (44.1 kHz mono) from it. The owner rejected the Cheer and Laugh sounds and wants new ones, which they will pick by ear; that isn't done yet | `Sources/Karaoke/Cheer/*`, `Sources/Resources/Cheer-*.m4a` |
| **Learn tunes while I listen** | Off by default (TB195) | **On by default** since TB198 (`KaraokeOptions`: `defaults.object(forKey: Keys.learnTunes) as? Bool ?? true`, key `custom.karaoke.learnTunes`). It is also in the welcome's Karaoke step | `Sources/Extras/KaraokeOptions.swift:257` |
| Learn tunes' vocal separation | Apple's `AUSoundIsolation` (TB195) | **SCNet** (Core ML, 45 MB fp32) since TB199. Since TB201 the model is **loaded for each piece and released after**: holding it for a whole listen cost about 880 MB of GPU memory. Live Karaoke scoring still takes its Melody reference from the song's audio through `AUSoundIsolation` (`KaraokeMelody.swift`), and its listens never overwrite an SCNet tune | `Sources/Karaoke/Scoring/KaraokeSongVoice.swift`, `KaraokeTune.swift`, `KaraokeTuneLearner.swift` |
| How a listen counts | Each stretch counted | Since TB200, **one play is one listen**. Takes keep their `heard` ranges, and the last ~2.5 s before a skip are cut (`KaraokeTuneFeed.cut`). A partly known song isn't called learned | same files |
| Chat screen | A separate window opened from a menu-bar button (TB184) | The chat screen is the **wallpaper** (TB185). It goes **full screen by itself on every display whose layout is Text messages** (TB194), covering the menu bar and Dock. It turns on by itself: `ChatScreenState.refresh()` shows it on every display where `ChatScreen.shows(display:)` is true, meaning the wallpaper lyrics use Text messages. It is re-checked when styles, Karaoke or floating options change (`Sources/UI/ChatScreen/ChatScreen.swift`). No menu-bar or app control opens it (checked in `Sources/UI/MenuBar*`, `MenuBarView.swift` and `AppDelegate.swift`), so don't port a button. Displays the user took out of full screen are kept in `custom.chatScreen.fullScreenLeft` | `Sources/UI/ChatScreen/*`, `Sources/Desktop/ChatChromeController.swift` |
| Book layout | Several rounds: depth of field only, an open paginated book (reverted), motion smear, a burnt-paper ink (rejected, all code removed), letter-by-letter ink | **An endless wall of prose.** The camera springs from area to area. Each sung word inks in **one of seven directions**, with no two neighbours the same. The paper is a real CC0 scan. There's a gentle depth of field (`BookLook.softness = 0.03`) and a hand-held sway. Fast lines (< 2.2 s apart) are set close together, and breaks **roam** over the prose | `Sources/UI/StageLayouts/BookLayout.swift`, `BookLanguages.swift` |
| Road | Six packed headlight streaks (TB201) | **2–4 beams**, inset 10 % each side and at least 0.9 word sizes apart (TB202, `RoadWordLight.lanes`) | `Sources/UI/StageLayouts/RoadLayout.swift` |
| Sung sweep colour | Grey swept to **white** with a 0.06 em lift (TB177, which Windows may have) | Since TB182: grey until swept, then **two close cover colours in a soft pastel**. In `sweepPastel`, chroma is clamped to 0.05–0.065 (`sweepPastelChroma = 0.065`) and lightness to 0.8–0.88. A mostly black-and-white cover sweeps to a very faint blue | `Sources/UI/LyricColour.swift:273-277` |
| Text messages bubbles | Many intermediate looks (TB183–189) | Bubbles keep their place and area; only entrances and exits changed (TB197). Translations reply from the other side, "quite small compared to the normal lyric line". The singer changes sides at every verse or chorus. Reactions don't repeat. The top of the thread blurs gradually over the last three or four bubbles (`wlThreadEdge`) | `Sources/UI/StageLayouts/TextMessagesLayout.swift` |
| Onboarding | Several directions prototyped (TB191) | **Direction C, "Stage"**: dark, SF Pro Expanded, one peach accent, real app footage. `OnboardingRevision.current = 3` (key `custom.onboarding.revision`): anyone onboarded on an older revision sees it once after updating | `Sources/UI/Onboarding/*` |

## 2. Constants that differ from older ports

- **Layout rotation**: `LyricLayoutRotation.order` is `.cutout, .hinge, .portal, .spoken, .mosaic, .echo, .torque, .fable, .scattered, .road, .textMessages, .book` (`Sources/UI/LyricComposition.swift:629`).
  - `LyricLayoutRotation.optIn = [.textMessages, .road, .book]` (line 656): an opt-in layout counts 0 unless the user raises it.
  - `ShippedDefaults.rotateLayoutCounts` adds `"road": 0`.
  - No one's song mix changes until they pick Road, Book or Text messages.
- **Default entrance per layout** (`LyricComposition.swift:89-94`): Road → `.fade` (with hinge, portal, mosaic, torque, fable), Text messages → `.lift`.
- **New hidden or settings keys** (full table in FEATURES.md):

  | Key | Default | What it does |
  |---|---|---|
  | `custom.messageCards` | `true` | Picture cards in Text messages |
  | `custom.menuBarHiddenOnBareDesktop` | `false` | Menu bar cover; `Sources/Desktop/DesktopOptions.swift:14` |
  | `custom.karaoke.learnTunes` | `true` | Learn tunes while I listen |
  | `custom.roadMarkings` | `none` | Road markings: `stars` and `lanes` exist; no UI |
  | `custom.karaoke.scoring` | `false` | Read as `defaults.bool` (`KaraokeOptions.swift:243`); scoring needs a mic |

- **Docked thread scale**: `TextThread.dockScale = 2` (`TextMessagesLayout.swift:756`), so type is 30 pt. It went 1.4 → 1.6 (`ba0ba4d9`) → **2** (`b69f5ac5`, the owner's 30 Nov round: "Docked: 2x a chat app's sizes (30 pt type)"). The "1.6x" in the comment above it is stale. Copy 2.
- **Window levels (AppKit)**:
  - The full-screen chat and Karaoke screens use `NSWindow.Level.screenSaver.rawValue + 1` (`ChatChromeController.fullScreenLevel`; `KaraokeScreen.swift` header). They sit above the menu bar and Dock and change no system setting.
  - The docked chat panel sits at `desktopIconWindow + 1`.
  - On Windows: a borderless topmost window that covers the taskbar on that monitor only. Don't change taskbar auto-hide or any other system setting.
- **New shaders** in `Sources/UI/Shaders.metal` (all three are new since TB179 and need a Windows port):
  - `wlThreadEdge`: the thread's top-edge blur;
  - `wlBookPaper`: the paper grain, sampled mirrored from `BookPaper.jpg`;
  - `wlBookLens`: the depth-of-field disc blur and motion smear.

  Earlier Book shaders mentioned in notes (`wlBookFocus`, `wlBookSpread`, `wlBookInk`, `wlBookScorch`, `wlBookBurnInk`) **do not exist at TB203**.
- **Book's look is not stored.** `BookLook` (`BookLayout.swift:1863`) is fixed in code:

  | Field | Value |
  |---|---|
  | `softness` | 0.03 |
  | `near` | 1.3 |
  | `softest` | 0.22 |
  | `focusBand` | 0.45 |
  | `tilt` | 12 |
  | `shake` | 1 |
  | `pastels` | `BookHighlight.palette`, replaced at run time by pastels taken from the wallpaper's colours |

  Action words on the page run at 60 % strength (`BookPageView.actionShare`).
- **Book while shown pauses the wallpaper underneath.** The wallpaper layers are paused and hidden under the paper (`BookCoversWallpaper` preference → `NowPlayingView.bookCovers`), while the lyrics keep their own clock. During a break Book draws at full rate (`BookPage.roams`).

## 3. Owner decisions that must be kept

**Colour and type**
- **Pastel colours are preferred, "not too strong".** This applies to the Sung sweep (chroma 0.05–0.065), Book's highlighters (pastels taken from the wallpaper) and Road's duet peach.
- **A custom colour the user picks is never altered** (from TB175, before this range, but keep it). Add a shade only when white would fall below 1.6:1 with backing off.
- **The title card never follows the lyric colour.** It is white, or the user's own colour per line.

**Karaoke and duets**
- **No outlined text on cards.** Karaoke type is option A: rounded, no outline, soft shadow (`Sources/UI/KaraokeType.swift`, `KaraokeFont.swift`).
- **No name chips. Duets are told apart by colour only**, with one main colour and one duet colour:
  - Karaoke uses its duet colours.
  - Road puts the main singer on the left and the second singer on the right in soft peach: `Color(.sRGB, red: 1.0, green: 0.80, blue: 0.70, opacity: 1)` (`RoadLayout.swift:408`).
  - Book uses `BookHighlight.duet`, the furthest pair of pastels.
  - Text messages uses sides.
  - Mic names never show on the live pitch strip during a song.
- **Karaoke overlays are judged as a TV product.** They need a clear hierarchy, generous spacing and one accent. Fonts must ship with the OS or be OFL. (On Windows, check that each macOS face named in UI-SPEC has a licensed equivalent or is bundled under OFL.)
- **Karaoke scoring is off by default.** It needs a microphone.
- **Karaoke keeps its lyrics on.** "Hide lyrics" can't hide them while Karaoke is on, and Karaoke draws its lyrics whatever its display is set to.
- **Word swell and pitch bend on the Karaoke sweep stay out** (TB194 decision).

**Pictures and motion**
- **Real pictures or Apple-like UI and motion; no drawn or illustrated scenes.** The owner rejected drawn map mock-ups and Sunlight, and said "everything should look kinda appley and animate just as nicely as apple". Springs should be critically damped with a soft settle. On Windows keep the same feel; don't substitute Fluent-style illustrations.

**Text messages and picture cards**
- **All 14 kinds are approved:** place, rain (the old grey-blue), time (StandBy-style clock), call, day, sea, drive, flight, heart, money, moon, snow, fire, birthday.
- **The call card shows the song's album cover** as a rounded square, with the artist as the name. It never shows a profile picture.
- **Place names from lyrics may be sent to Apple Maps** (the owner said yes). On Windows, sending place names to a map service needs the same kind of yes for that service.
- **No moving cover.**
- **No clock or date** in the chat.
- **The instrumental-break orbs are removed**; only the three typing dots stay.
- **The blur builds up over several bubbles**, not only the one leaving.
- **The chat screen goes full screen by itself.**
- **The chat screen keeps its old bubbles at a new section.**

**Other features**
- **Learn tunes is on by default and in the welcome.** It listens only to the music app (an app-only tap), never the whole system.
- **The menu bar cover is off by default.**
  - With it on, the menu bar is hidden on any display with no app windows over the desktop, and shown on hover.
  - Over music videos, web scenes and the like, the cover is a **black strip** fading into the picture (TB198 `a3c4a4ca`).
- **Road:**
  - Road is only how the words animate. **No road is drawn by default** (`custom.roadMarkings` = `none`).
  - Words land in varied, seeded places across the screen, not in one column.
  - Road stays opt-in in the rotation until the owner says otherwise.
- **Book:**
  - It is an infinite wall of text, not a paginated book, and the camera jumps from area to area.
  - Motion should be **springy**, with the first move overshooting.
  - The type stays still: zoom, sway and roll are applied as one rigid transform.
  - Ink comes in per word in varied directions. **No burn.**
  - Each language gets its own prose and face.
  - Action words still work on the page.
  - The wallpaper is paused underneath.
  - Instrumental breaks drift over the prose and don't land on lines.
  - Romanised readings are pencilled under each word and translations pencilled above, inking in the same way.
- **Heartbeat has no shockwave rings** (TB176). Keep this if Windows ported 176–179.

**Release**
- **Every Mac release must carry the current Windows update files**: `Lunalyr-Windows.exe`, `update.json` and `update.json.sig`. Otherwise Windows auto-update reports no update. This doesn't change the port itself, but don't publish a separate Windows "latest" release.

## 4. Known bugs and test notes

- **`RollingStackTests.testWideLabelsTurnLess`** (`Tests/Swift/RollingStackTests.swift:582`):
  - It fails in the full Mac suite from TB192 through TB203, and also on main/2.3.0.
  - It passes when run alone, so it depends on test order: it renders with `ImageRenderer` and reads shared settings.
  - It is not a porting target; don't "fix" Windows to match a failure.
  - TB203's full suite: 3,356 tests, 1 known failure.
- **Two bugs that are also in public releases, and possibly on Windows**:
  - **Line-timed Lyrics+ lyrics never reach the wallpaper.**
    - The cause: their lines have no words, and layouts skip those lines.
    - Fixed on Mac in TB200 (`80859718`, `LyricGapTiming.estimatingWords`).
    - Public Mac v2.0.2 to v2.3.0 have the bug. Check Windows' Lyrics+ path.
  - **Sung lines that start with a section word are erased.**
    - The pattern: the line starts with drop, hook, bridge, intro, solo and the like, and ends with a bracketed ad-lib. An invented example: "Bridge the gap tonight (oh)".
    - Fixed in TB186 (`5244cd32`, `LyricCredits.isSectionLabel`): without an opening bracket, the closing bracket must close the label itself.
- **Japanese credits.** A Japanese song full of kanji got the Chinese credits form. Since TB198 (`1f5e96d7`) it gets English "Lyrics by: …" credits.
- **Dense kanji** in Karaoke type clogged into blobs; fixed in TB193 (`bbea2a61`).
- **The Mac memory leak** (RenderBox `RB::SurfacePool::collect`) is Mac-only and irrelevant to Windows.
- **Stale comment.** `DesignTokens.swift` refers to `OnboardingEditorial.swift` for the rest of onboarding's measurements. That file doesn't exist at TB203; the values are in `Sources/UI/Onboarding/OnboardingStage.swift` and `OnboardingSteps.swift` (see UI-SPEC B2).

## 5. The Release-compiler workaround (Mac-only, but explains odd code)

In `Sources/UI/StageLyricStyles.swift` (around line 639), Road's branch in the stage switch is type-erased:

```swift
        case .fable: fableBody(runs: runs, shown: shown)
        // Erased: one more concrete branch here made the Release optimizer
        // crash (Swift 6.4.2, "non-terminating conformance substitution").
        case .road: AnyView(roadBody(runs: runs, shown: shown))
        default: portalBody(runs: runs, shown: shown)
```

- **Why it's there.** Debug built fine, but the Release build crashed swiftc. The fix landed twice: `fd6a6790` (on the TB201 trial) and the cherry-pick `b0b13034` (on the Road branch).
- **The same family of problems.** Release builds can crash swiftc on branching `some View` helpers in `StageLyricView.body`, so use a ViewModifier. The CI's Xcode 16.4 also times out the type checker on dense literal or ternary expressions; `TextThread.pose`, `BubbleMotion` and `MessageCardArt` are candidates before any Mac release.
- **On Windows** this means nothing behaviourally. Don't copy the `AnyView` as a "feature".

## 6. Mac-only parts to replace

| Mac | Used by | Windows suggestion |
|---|---|---|
| MediaRemote system Now Playing (perl-loaded helper, `Helpers/QueueReader/LunalyrNowPlaying.m`) | "Follow AirPlay and other apps" (`custom.player.systemNowPlaying`, default true). Karaoke switches Player to AirPlay while on | GSMTC (`GlobalSystemMediaTransportControlsSessionManager`). Rank it as the Mac does: a paused music app must not win over a source that is playing. Windows already has its own AirPlay receiver, so Karaoke's "switch to AirPlay" maps to it |
| Core Audio process tap: `CATapDescription(stereoMixdownOfProcesses:)` + `AudioHardwareCreateProcessTap` (`Sources/NowPlaying/SystemAudioCapture.swift`) | Learn tunes, music app only (`KaraokeTuneLearner.swift:95`). The global form, `stereoGlobalTapButExcludeProcesses`, feeds visualisers and Key fit through `AudioReactiveController`. `ScreenAudioCapture.swift` (ScreenCaptureKit) is the older system-audio route | WASAPI process loopback (`ActivateAudioInterfaceAsync`, `AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK`, include the player's process tree), or plain WASAPI loopback for the global case |
| Core ML SCNet (`Sources/Resources/Models/SCNet.mlpackage`, 45 MB fp32, GPU) | Learn tunes' vocal separation | ONNX export plus ONNX Runtime with DirectML. Load per piece and release after, as the Mac does |
| `AUSoundIsolation` (Apple's voice-isolation Audio Unit, run offline on the song's own audio; `KaraokeSoundIsolation` in `KaraokeMelody.swift`) | Live Karaoke scoring's Melody reference, and Learn tunes' fallback when the GPU fails | No Windows equivalent. Run the SCNet ONNX model on the loopback audio as well, or rely on learned tunes and UltraStar charts and score Pitch by key (Key fit). Pitch is read by the app's own YIN tracker (`Sources/Karaoke/Scoring/KaraokePitch.swift`), which ports directly |
| AVAudioEngine mic capture, one engine per picked device (`KaraokeMicrophone.swift`); "Hear mics" with echo and reverb through this Mac's output (`Sources/Karaoke/Monitor/KaraokeMonitor.swift`) | Karaoke scoring and Hear mics | WASAPI capture per device → render. The Mac plays through its output, not back into the mic (TB192) |
| MapKit snapshots (`MessageCardPictures`) | Place, sea, drive and flight picture cards | Another aerial-imagery source with its own attribution, or drop those four cards. The Mac draws an Apple Maps mark (`Image(systemName: "apple.logo")` + "Maps", `MessageCardArt.swift:131`) |
| AppKit window levels, `NSScreen` per display | Chat screen, Karaoke screen, menu bar cover | Per-monitor topmost windows. The menu bar cover maps to covering the taskbar strip, or skip it if Windows has no equivalent need |
| Metal stitchable shaders | `wlThreadEdge`, `wlBookPaper`, `wlBookLens` | HLSL, WGSL or WebGL, depending on Windows' renderer |
| `NLLanguageRecognizer` | Book's language detection | Windows has no direct equivalent; a small script-based detector (kana, hangul, han) plus a lightweight language-ID library |
| macOS fonts: `IowanOldStyle-*`, `HiraMinProN-W3`, `STSongti-SC/TC-Regular`, `AppleMyungjo`, `Noteworthy-Light`, SF Pro Expanded | Book, onboarding | These aren't redistributable from macOS. Pick licensed (OFL) look-alikes and note the substitution |

## 7. Licences and bundled assets (check before shipping on Windows)

- **SCNet model.**
  - The code and weights are MIT (see `THIRD_PARTY_NOTICES.md` › SCNet and `ThirdParty/SCNet/SOURCE.md`).
  - It was trained on **MUSDB18-HQ**, a research set, so commercial use is unclear.
  - The 45 MB blob would also enter public git history. The owner is deciding whether `port/mac-tb203` is pushed with or without it.
- **Cheer recordings**: Freesound, CC0, credited in `THIRD_PARTY_NOTICES.md`.
- **Picture-card photos**:
  - Moon: NASA SVS.
  - Snow, fire and birthday: Wikimedia Commons, CC0. Snow and birthday were marked "review needed" on Commons.
  - All are credited in `THIRD_PARTY_NOTICES.md`.
- **Book paper**: `Sources/Resources/Book/BookPaper.jpg`, from ambientCG "Paper001", CC0. Its licence is in `Sources/Resources/Book/BookPaper-LICENSE.txt`; **it isn't listed in `THIRD_PARTY_NOTICES.md`**, so add it there on Windows.
- **Guide and onboarding media** (`Sources/Resources/Guide/*.jpg`, `Sources/Resources/Onboarding/*`): recordings and stills of the app itself. Some onboarding clips may show music-video footage, and the owner was asked to decide on that. On Windows, record your own app or reuse these with the same caveat.

## 8. Unproven on the Mac (don't treat as verified behaviour)

- Learn tunes' app-only tap and SCNet on real songs: two or three songs were learned in TB199. The newer one-play-one-listen code hadn't heard a real song at the time of the notes.
- Apple Maps pictures from the packaged app, and a picture card in the running app with a real song.
- The live GPU cost of `wlThreadEdge` and Book's two-pass blur; the menu bar cover on a live screen.
- Book under Reduce Motion: the camera move stays eased (no drift or lean) rather than cross-fading.
- A Karaoke score that stops after a mid-song skip back: not reproduced. TB196 has a skip-back fix and TB198 logs each skip.
