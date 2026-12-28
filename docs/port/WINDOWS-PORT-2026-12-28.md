# Mac → Windows port guide, 28 Dec 2026 (everything since 2.5.0)

Base: `v2.5.0`, which Windows already has. This branch sits on top of it: `git diff v2.5.0` shows all that is new. (The first commit is Test Build 291; those after it change nothing you can see. One is worth a look on your side: a click on the player while its cards still move must count, `PlayerSwipeCover`.)
What each thing does for the user stands in `CHANGELOG.md` under **Unreleased**. This page says where it is and what to look out for.

**Aim: Mac and Windows come out together, as the same version.** Nothing of this is public as an app yet.

## Order
1. Wallpapers (scenes), with the sound they hear.
2. Moving type: the shared stage, then its layouts.
3. Breaks, introductions, colours, speed.
4. Mixes, Dynamic last.
5. App: Wallpaper only, Light around the screen, relay set-up, welcome, guide, player, settings.

## 1. Wallpapers
- `Sources/UI/SceneShaders.metal` holds every scene, `Sources/UI/SceneProgram.swift` its drawing passes (`passes`) and pictures (`pictures`: name, kind, `softens` = mipmaps), `Sources/UI/ShaderBackgroundView.swift` the uniforms and the drawing.
- Pictures: `Sources/Resources/<Scene>/`. They are light baked per lamp, and masks packed into channels. Use the files as they are.
- **Load every picture as plain numbers, not as sRGB.** One with `softens: false` is a table: no mipmaps, no resizing, no recompressing, no lossy texture format.
- **`Storm/StormTree.png` is the tree itself**: 1653 boughs as numbers, read in the VERTEX step (`wlStormTree`, texture 4, a triangle strip of 40754). Pictures therefore go to the vertex step too, not only to the pixel step.
- The tree turns bough by bough at its joints. Its gusts come by the clock; how full the song has been sets only how many and how hard. No kick moves it.
- Phone Box: the water on the glass hears nothing of the music, on purpose. Projector and Balloon Night: lights move with their object, the picture behind stands still.
- Thunderstorm's lightning and all other flashes: never more than three a second.
- What the scenes hear: `Sources/Visualizers/SceneSound.swift` (springs, voices, the loudest few bands for voice and bass), `SoundTypeDetector.swift`, `SceneColours.swift`. Known and left as it is: a kick with a clap on top of it is often told as a snare.
- Scenes move slowly with no song; at 30 frames a second on battery.
- Tests: `WallpaperSceneTests`, `WallpaperEnergyTests`.
- Graphics time on an M5 Pro at 2560 x 1440: .35 to 1.4 ms a frame for the thirteen scenes made in 3D.

## 2. Moving type
- Shared: `Sources/UI/StageLayouts/PosterStage.swift` (lines, words, timing, camera, pen), `PosterGround`, `PosterActs` (action words), `PosterFace` (typefaces, in `PosterStage.swift`). A layout is a pure function of a line's word times and `time`: no state, so skipping and pausing need nothing.
- Layouts: `<Name>Layout.swift` for Swell, Squeeze, Heavy, Dive, Rise, Corner, Strobe, FinePrint, Shadow, Crossword, BothWays, Shear, Pour, Spill, Register, Slant.
- Taken out: Portal, Echo, Mosaic, Fable (public before). `Sources/Settings/RetiredLayouts.swift` says what each saved choice becomes. Hold, Pleat and Vantage were never public.
- **No word is read from the bottom up, and none with an apostrophe stands on end** (`PosterLine.Word.hasApostrophe`).
- A word being sung is in its place by the time it is sung, and holds still afterwards.

## 3. Breaks, introductions, colours, speed
- **Breaks:** `LyricRests.swift` puts a break into the song as a line of three dots, so that the layout itself brings it on and takes it away; `RestDance.swift` says how the dots move in each layout. Never more than three, small. Every layout but Book and Text messages gets its breaks this way (karaoke keeps its own). The `*Rest.swift` files hold the older break pictures, which no song shows any more: port the dots, not those.
- **Introductions:** `Sources/MusicVideo/MusicVideoOpening*.swift` (cover) and `Sources/UI/Introductions/` (the glowing title); chosen in `IntroductionPicker.swift`. A song that sings at once goes straight to its words.
- **Colours:** `CalmColours.swift`, `LyricColour.swift`: neighbouring hues, light and soft, the strongest on the word the line is about; grey covers get little colour.
- **Speed:** `LyricTempo.swift`. A layout is given word times and clock both multiplied by its speed (0.5 to 2), so words still land when they are sung, and speed 1 is exactly as before. Anything judged in real seconds (a pause, a flash limit) must use `line.real`, `line.sung` or `LyricTempo.speed(of:)`. Book keeps the real clock.
- Tests: `LyricRestsTests`, `TitleOpeningTests`, `CalmColoursTests`, `LyricTempoTests`.

## 4. Mixes
- `Sources/UI/Mixes/`: `LyricMix` (the twelve), `SongParts` (finds the chorus from the words alone), `MixSeam` (how one layout goes into the next), `MixType` (two typefaces a mix, in `TypesetLayout.swift`). `SongGenres.swift` asks Apple's public song search once a song, only for **Matched to the song**.
- `Weld.swift`: a mix that behaves as ONE layout (Elbow Room, Fresh Paint, Every Line).
- Dynamic: `DynamicLayout` (which page for which line), `DynamicPages` (the arrangements), `DynamicPath` (verses the view rides along), `DynamicMotion` (coming, going, glow). It never covers the wallpaper.

## 5. App
- Wallpaper only: `Sources/Desktop/WallpaperOnly.swift`. Light around the screen: `EdgeLight.swift`. Relay set-up: `Sources/ListenAlong/RelaySetup.swift`, `Sources/Resources/Relay/`.
- Welcome (five steps), permissions page and guide: `Sources/UI/Onboarding/`, `Sources/UI/Guide/`, clips in `Sources/Resources/Clips/`. All songs in them are invented.
- Player: `Sources/Player/PlayerSwipe*.swift`, `PlayerFaces.swift`. Title cards: `TitleCards.swift`.
- Defaults of a new install: `ShippedDefaults.swift`. New settings and where they are listed: `SettingsStored.swift`, `SettingsCatalogue.swift`.
- macOS only, nothing to port: hiding the menu bar, the drawing timers, energy work on macOS's own compositor. The wishes behind them still hold: no slowing down over time, 30 frames a second on battery.
