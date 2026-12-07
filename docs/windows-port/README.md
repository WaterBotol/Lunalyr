# Lunalyr Mac → Windows port guide: Mac Test Builds 180 to 203

This folder tells the Windows sessions how to copy the Mac app as exactly as possible, starting from where the last Windows port stopped.

**Where Windows starts.** Windows last ported Mac code up to **Test Build 179**:
- the branch is `feat/system-now-playing` at `a0868de6`;
- that branch sits on `feat/owner-notes-27nov` at `d92288da`;
- both are already on GitHub.

Everything below covers builds 180 to 203.

## Files

| File | What it is | Use it for |
|---|---|---|
| `README.md` | This index | Where the code is and how to read the rest |
| `BUILDS.md` | One entry per Mac test build, 180 → 203. Each gives what changed for the user, the commits, the Swift and test files touched, and the Mac-only parts with a Windows equivalent. The top suggests how to split the work across porting sessions. | Planning, and the order of work |
| `FEATURES.md` | The whole current feature set as of build 203: every Settings page and section in order, each control's exact label, UserDefaults key and default; the menu-bar panel; onboarding; layouts (the `LyricComposition` enum, rotation, opt-in set, groups); word actions; Karaoke; Text messages and the chat screen; picture cards; Learn tunes; Road; Book | Checking that Windows has every control, with the same words and defaults |
| `UI-SPEC.md` | Every surface that is new or changed since TB179: strings, their order and grouping, sizes, spacing, radii, colours, fonts, SF Symbols, animation curves, springs and timings, all quoted from the Swift source with file paths | Making each surface look and move the same |
| `GOTCHAS.md` | Constants that differ from older ports, owner decisions that must be kept, removed features, known bugs, the Release-compiler workaround, licences and unproven parts | Read this before you start, and again before you call a surface done |

## Where the code is

| Builds | Where | How to see the changes |
|---|---|---|
| 180 → 191 | `origin/main` at `2391e103`, the **2.3.0 release** (Mac build 27). It equals TB191 plus Xcode 16.4 CI fixes and a README rewrite. | `git diff a0868de6..2391e103` and `git log a0868de6..2391e103` |
| 192 → 203 | Branch **`port/mac-tb203`**, which is the Mac's local `build/tb203` at tip `6f2579fd`. Pushed to GitHub. | `git diff 2391e103..port/mac-tb203` and `git log --first-parent 2391e103..port/mac-tb203` |

**On GitHub.** `port/mac-tb203` was pushed on the owner's yes at `6f2579fd`, with the 45 MB SCNet model included (see GOTCHAS.md › Licences). This folder is a later commit on the same branch.

**Build tips.** Every build's tip commit is in the build map in `BUILDS.md`.
- 192 → 203 are tips on the `port/mac-tb203` line.
- 180 → 191 are commits on main's history: `2f930175` (180), `f4bad58a` (182; 181 was cancelled), the merges `integration/tb183` … `integration/tb190`, then `107b9fa7` for 191.
- So `git diff <previous tip>..<tip>` gives one build's changes.

## How to use this

1. **Read `GOTCHAS.md` first.** Several things built in early builds were later removed or reversed:
   - the thinking orbs and the Break style setting;
   - the Sunlight action;
   - the synthesised Cheer sounds;
   - Learn tunes being off by default;
   - several earlier Book designs.

   Port only the state at build 203. Use `BUILDS.md` for order and scope, not for intermediate looks.
2. **Pick a session from the split at the top of `BUILDS.md`.** Each session owns a group of features, for example Karaoke, or Text messages with the chat screen and picture cards. Sessions can run in parallel where `BUILDS.md` says they don't depend on each other.
3. **For each feature:**
   - Read its section in `FEATURES.md` for the controls, keys and defaults.
   - Read its section in `UI-SPEC.md` for the look and motion.
   - Then read the Swift files both of them cite at `port/mac-tb203`.
   - The Swift source is the authority. These notes quote it, and if a quote and the code disagree, the code wins.
4. **Mac-only parts** are flagged in `BUILDS.md`, each with a suggested Windows equivalent:
   - MediaRemote → GSMTC;
   - ScreenCaptureKit and process taps → WASAPI (process) loopback;
   - Core ML SCNet → ONNX Runtime / DirectML;
   - AppKit window levels → topmost and tool windows;
   - Metal shaders in `Sources/UI/Shaders.metal` → whatever Windows renders with;
   - MapKit snapshots → another map-imagery source, or drop those cards.
5. **Prose history.**
   - The repo's `CHANGELOG.md` › `[Unreleased]` on `port/mac-tb203` describes builds 192 → 203 in user terms. The `[2.3.0]` section covers 180 → 191.
   - `BUILDS.md` entries 180–193 also cite section headings of the Mac's `WINDOWS-PORT-HANDOFF-2026-11-16.md`. That file is in the Mac's work folder, not the repo; ask the Mac session for it if you need its per-build constants.
6. **Tests.** The Mac's tests are in `Tests/Swift/`, and each build entry names the ones it touched. They make a good checklist of expected behaviour, often with exact numbers. One test fails in the full suite and is not a porting target; see GOTCHAS.md.

## Screenshots

`screenshots/` holds 468 renders of the Mac UI at build 203 (2x, light and dark, WebP), listed with their sizes in points in `screenshots/index.md`: every Settings page (window and full length), the menu-bar panel and its sheets, onboarding, the in-app guide, Karaoke panels, scoring and controls, the lyric card and the design-system gallery. They come from `Scripts/render-ui.sh` with isolated stores and fake players (invented songs, nothing personal). Live wallpaper, Metal and WebKit content shows as a stand-in, and glass and vibrancy are flat approximations, so take materials from UI-SPEC.md, not the pixels. The lyric layouts' motion is in `docs/media/` (layout-*.mp4); Road and Book have no clip there yet.

## Conventions in these files

- Paths are relative to the repo root.
- "TBnnn" means Mac Test Build nnn.
- Quoted strings are exact, including curly quotes (’) and ellipses (…).
- "Not found" means the value was looked for in the source and isn't there as a constant. Don't invent one.
