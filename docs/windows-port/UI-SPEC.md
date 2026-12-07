# UI spec: surfaces new or changed since Mac Test Build 179

Every value here is quoted from the Swift source at `port/mac-tb203` (= Mac `build/tb203`, `6f2579fd`). Paths are relative to the repo root. If this file and the code disagree, the code wins. Settings keys and defaults are in FEATURES.md; owner rules and removed features are in GOTCHAS.md.

**Part A**
- A1 Text messages layout
- A2 Chat screen
- A3 Picture (message) cards
- A4 Instrumental-break typing dots
- A5 Menu bar cover
- A6 Karaoke mode surfaces:
  - type, looks, countdown, backing and readings;
  - voice-lit lyrics, the title card, backgrounds and the screen;
  - menu-bar rows, the Controls window, and the scoring strip and cards.

**Part B**
- B1 Design tokens
- B2 Onboarding "Stage"
- B3 Lunalyr Guide
- B4 Menu-bar panel
- B5 Settings page changes
- B6 Road
- B7 Book
- B8 Sung sweep, word actions, title card and the CJK/Thai next-word preview

**Not covered in detail** (read the cited source):
- the "How to Sing Along" window's layout;
- the drawing constants of each Karaoke scene (aurora, rain, sea and so on);
- the night-stats timeline;
- `BookTitle`;
- the per-line set-up of Book's paragraph framing;
- the per-frame body of Book's camera `at(...)` beyond the zoom dip and focus wander;
- the full trigger-word lists and the 50-place table for picture cards (`Sources/UI/MessageCards/MessageCard.swift`).

## Part A — Text messages, chat screen, message cards, interlude dots, menu bar strip, Karaoke surfaces

All values are quoted from HEAD of `build/tb203` (6f2579fd). Paths are repo-relative. "em" means the bubble's or stage's type size in points unless stated. Where a value could not be found in source it says so.

### A1. Text messages layout (`LyricComposition.textMessages`)

Source: `Sources/UI/StageLayouts/TextMessagesLayout.swift` (new since TB179; 1,755 lines). Model `enum TextThread` (pure, every motion is a function of song time), views `TextThreadView`, `MessageBubble`, `TypingBubble`, `ReplyQuote`, `ReactionBadge`, `ThreadAvatar`; shader `wlThreadEdge` in `Sources/UI/Shaders.metal` (line ~1012).

**Concept (file header):** each lyric line is a message bubble that grows word by word as sung. Earlier bubbles scroll up and fade/blur at the top. The singer changes side each verse or chorus: grey on the left (received), violet on the right (sent). Bracketed backing vocals reply at full size from across their line's bubble. A gap shows a typing bubble with three dots. Word symbols become one colour-emoji reaction per bubble. "No names, avatars, header, input bar or receipts" on the wallpaper (the docked chat screen adds an avatar column, see A2).

#### Sides (`TextThread.Sides`, `sides(_:)`)
- The song's first side is `static let singerSide = 0` (left = received).
- Sung lines fall into **chunks**; every other chunk's main voice is on the sent side. A chunk ends at an instrumental or blank row, a gap of `typingGap` (2.2 s) or more, or where lines turn from chorus (lines sung more than once) to verse or back **for at least two lines** (a lone repeated line stays with its chunk).
- A backing reply sits opposite the lead bubble it answers (`leads[row]`); credits sit opposite the main voice at their start time; a duet's second singer (`Line.Part.duet`) takes the other side and never starts a chunk.
- Credits are messages with `line >= creditLines` (`static let creditLines = 1_000_000`).

#### Type and geometry (wallpaper, "free")
```swift
static let typeShare: CGFloat = 0.54
static func typeSize(base: CGFloat, stage: CGSize) -> CGFloat {
    min(base * typeShare, stage.width / 18, stage.height / 7)
}
static let backingShare: CGFloat = 0.78      // credits against the singer's type (backing replies are full size)
static let translationShare: CGFloat = 0.58  // translations against the line's type
static let bubbleStageShare: CGFloat = 0.62
static let bubbleEms: CGFloat = 17.3
static let columnShare: CGFloat = 1.3
// maxBubble = min(stage.width * 0.62, em * 17.3)
// column    = min(stage.width * 0.9, maxBubble * 1.3)
// reach     = min((column - maxBubble) / 2, max(0, (stage.width * 0.9 - column) / 2)); offset = +reach (singerSide 0)
static func font(size: CGFloat) -> Font { .system(size: size, weight: .regular) }      // system face, not the lyric font
static func cardFont(size: CGFloat) -> Font { .system(size: size, weight: .semibold) }
```
- Thread is stacked upward from the foot (`ThreadStack`), bottom inset `em * 0.75 + footInset`; height `stageSize.height - em * 0.5`.
- Gap between elements: `em * 0.12` when the bubble above is the same side, else `em * 0.5` (typing bubble always `em * 0.5`).
- Kept laid out: `static let kept = 9` (wallpaper), `static let keptDocked = 40` (chat screen).
- Words wrap in `ThreadFlow(spacing: size * 0.27, rowSpacing: size * 0.04)`; row slack `1` pt.

#### Bubble shape and padding (`MessageBubble`, `ThreadElementView.corners`)
```swift
static let cornerEms: CGFloat = 0.55   // big corner
static let tightEms: CGFloat = 0.2     // where one side's bubbles stack
// side 0: topLeading = sameAbove ? tight : big; bottomLeading = big→tight as the bubble below (same side) takes room
// side 1: mirrored (topTrailing / bottomTrailing). Other corners = big. UnevenRoundedRectangle(style: .continuous)
.padding(.horizontal, size * 0.66)
.padding(.top, size * 0.4)
.padding(.bottom, size * (card == nil ? 0.4 : 0.16))
.frame(minWidth: size * 1.6, minHeight: card == nil ? size * 2.04 : 0)
```
Fill + 1 pt `strokeBorder(style.stroke)`; a picture card instead gets `MessageCard.fill` and a `.white.opacity(0.1)` 1 pt stroke overlay.

#### Colours (`TextThread`, `ThreadBubbleStyle`)
```swift
static let violet = Color(.sRGB, red: 0x74 / 255.0, green: 0x7A / 255.0, blue: 0xF2 / 255.0)   // #747AF2, owner's pick 29 Nov
static let glass = Color(white: 0.15)
static let badge = Color(white: 0.3)
static let reactionFill = Color(white: 0.2)
```
| Style | fill | stroke | rest (unswept) | sung | reading | dots |
|---|---|---|---|---|---|---|
| `grey(_:)` received/singer | `glass.opacity(0.85)` | `.white.opacity(0.07)` | `.white.opacity(LyricHighlight.unsweptText)` (=0.4, `LyricHighlightColour.swift:253`) | `.white` | `.white.opacity(0.7)` | `.white.opacity(0.55)` |
| `violet(_:)` sent/backing | `TextThread.violet`, or with Custom gradient the user's first stop `Perceptual.color(ink.stops.0)` (held, not drifting) | `.clear` | `.white.opacity(0.4)` | `.white` | `.white.opacity(0.75)` | `.white.opacity(0.8)` |
| `karaokeGrey` | `glass.opacity(0.85)` | `.white.opacity(0.07)` | `KaraokeColours.scrollDefault.rest` | `.sung` | rest | rest |
Type is **plain white** whatever the lyric colours (owner 30 Nov). `readingShare = 0.8`. Reading font `TextThread.font(size: size * 0.46)`. Sung-word glow: `.shadow(color: sung.opacity(0.55), radius: size * 0.16)` (`glowOpacity = 0.55`, `glowRadius = 0.16`). A "Cutout · Highlight" tile behind sung words: `RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)`, `.padding(.horizontal, -size * 0.1)`, fill `ink.tileColour`.

#### Bubble entrance / section exit (`pose(_:)`)
```swift
static let openLead = 0.16   // starts this long before its first word
static let openSpan = 0.36
static let flySpan = 0.46    // a section's first bubble flies in from below and outside
static let flyLead = 0.3
static let leaveLead = 0.44  // old section leaves this long before the new one's first word (or 0.04 s after its own last word)
static let leaveSpan = 0.36
static func glideOut(_ t: Double) -> Double { 1 - pow(1 - min(1, max(0, t)), 4) }
static func spring(_ elapsed: Double, from: Double) -> Double { 1 - (1 - from) * exp(-9 * elapsed) * cos(13 * elapsed) }
```
- `left = 1 - glideOut(elapsed / span)`; `room = 1 - left`; `opacity = smoothstep(elapsed / 0.12)`.
- Normal open (from a sliver under its place): `width = 1 - 0.6*left`, `height = 1 - 0.45*left`, `tilt = 4*left` deg, `drop = 0.5*left` (own heights), `dropEms = 0.5*left`, `blur = 0.3*left` em.
- Fly-in: `width = height = 1 - 0.12*left`, `tilt = 9*left`, `out = 4*left` em, `dropEms = 5*left`, `blur = 0.5*left`.
- Section leave (`gone = (t - leave)/0.36`): opacity × `1 - smoothstep((gone - 0.3)/0.7)`, `lift = 0.75 * gone^2.4` stage heights, `height *= 1 + 0.22*gone²`, `blur += 0.45 * gone^1.4`. The chat screen (`clears: false`) keeps old sections. Karaoke uses `Sections.none` (no exits).
- Transform (`BubbleMotion`): anchored at the bubble's own bottom outer corner; translate outward by `out*em`, down by `drop*h + dropEms*em - lift*stageH`, rotate `-outward * tilt`, scale `(width, height)`.
- Reduce Motion: `room = smoothstep(e/0.14)`, `opacity = smoothstep(e/0.25)`, no geometry; leave = fade only.
- `appear(message) = message.arrive ?? message.start - 0.04`.

#### Word glide (Match the style; `glidePose`)
```swift
static let glideSpan = 0.2...1.6   // the word's own length, clamped
static let previewGhost = 0.3
static let glideDrop: CGFloat = 0.6   // ems below
static let readingDropShare: CGFloat = 0.45
static let glideFrom: CGFloat = 0.8   // start scale
static let glideBlur: CGFloat = 0.12  // ems
static let glideFade = 0.35
// eased = 1 - (1 - p)^3 ; fade = 1 - (1 - min(1, p/0.35))^2 ; no overshoot
```
Typed words only when the arrival is `.automatic` and the message isn't `whole`; another chosen entrance plays as chosen.

#### Typing bubble (`TypingBubble`)
```swift
static let typingGap = 2.2    // a gap before a sung line at least this long shows it
static let typingDelay = 0.45 // arrives this long after the last line ends
// dots: 3 × Circle, diameter size * 0.3, HStack spacing size * 0.2
// phase = (time - since - index * 0.16) / 1.1 ; wave = max(0, sin(2π·phase))
// opacity 0.4 + 0.6*wave ; offset y = -size * 0.16 * wave (none under Reduce Motion)
.frame(height: size * 1.2).padding(.horizontal, size * 0.62).padding(.vertical, size * 0.4)
.background(RoundedRectangle(cornerRadius: size * 0.55, style: .continuous).fill(style.fill))
```
Pose: `arrive = glideOut((t - from)/0.4)`, `width = 0.5 + 0.5*arrive`, `height = (0.6 + 0.4*arrive)*(0.7 + 0.3*leave)`, `dropEms = 0.6*(1-arrive) + 2.5*taken`, `blur = 0.25*(1-arrive)`; it gives up its room exactly as its bubble takes it. Backing replies never get one. Also shown in the lead-in before the first line (`songStart`). Shown on the side of the bubble it waits for.

#### Reactions (emoji badge)
- One per lead bubble: first word with a strong symbol (`LyricWordIcons.strong`), else the first symbol. Backing replies wear none. A bubble repeating word-for-word one of the previous `reactionRun = 4` lead bubbles in its chunk wears none; an emoji already worn in that window is skipped. New chunk starts afresh.
- Badge: dark pill `reactionFill` (white 0.2), `width = size * 1.8`, `height = size * 1.2`, `cornerRadius = size * 1.2 * 0.45 (+grow)`, continuous. Ring = a gap cut through the bubble (`.blendMode(.destinationOut)`), `ring = size * 0.13`. Offset from outer bottom corner: `x = ±size * 0.35`, `y = badge * 0.74`. Emoji `.system(size: size * 0.8)`; fallback SF Symbol `.system(size: size * 0.54, weight: .semibold)` white.
- Flight: emoji pops above the bubble's outer side (`y = -size*0.75`), wobbles, drops into the badge.
```swift
static let reactionLand = 0.6
static let flightEnd = 0.72
static let flightScale: CGFloat = 2.4
// travel = smoothstep((t - 0.4) / (0.6 - 0.4)); angle = 16 * exp(-5t) * sin(17t) deg
// scale = spring(t, from: 0) * (2.4 + (1 - 2.4)*travel); shadow black 0.25, radius size*0.12, y size*0.05
// badge pop = spring(t - start - 0.6, from: 0.4); Reduce Motion: smoothstep((t - start)/0.2)
```
- `emojiByBase` maps SF Symbol base names to emoji (e.g. `"phone": "☎️"`, `"moon": "🌙"`, `"heart": "❤️"`, `"flame": "🔥"`); full table at `TextMessagesLayout.swift:818–834` — copy verbatim.

#### Reply quote (translations reply like a chat reply; `ReplyQuote`)
- Label: **"Replied to you"** (left side) / **"You replied"** (right side), `font(size: size * 0.62)`, `.white.opacity(0.55)`, `padding(.horizontal, size * 0.42)`.
- Quoted text: `font(size: size * 0.8)`, `lineLimit(2)`, `.white.opacity(0.6)`, padding h `size*0.44` v `size*0.26`, background `RoundedRectangle(cornerRadius: size * 0.42).fill(glass.opacity(0.5))`; a bar `Capsule().fill(.white.opacity(0.35))`, width `max(2, size * 0.08)`, on the outer side. Shadow black 0.25 radius `size*0.08`; bottom pad `size*0.14`; VStack spacing `size*0.16`.
- Translation timing: `static let translationDelay = 0.3` s after its line's first word; size `em * 0.58`.

#### Karaoke countdown in a bubble
`Text("\(count)")` (3, 2, 1), `.system(size: size * 0.62, weight: .heavy, design: .rounded)`, white, in a `Circle().fill(TextThread.badge)` `size * 1.1` square, offset `(±size*0.3, -size*0.4)` on the top outer corner, popping with `spring(since, from: 0.6)`.

#### Top-edge blur build-up (`TextThread.TopEdge`, `ThreadTopEdge`, `wlThreadEdge`)
```swift
static func docked(em: CGFloat, height: CGFloat) -> TopEdge {
    TopEdge(zone: min(em * 12, height * 0.45), fade: min(em * 3.6, height * 0.15), radius: em * 0.5)
}
static func free(em: CGFloat, height: CGFloat, card: Double = 0) -> TopEdge {
    let sharp = em * (8 + (MessageCard.sharpEms - 8) * CGFloat(card))
    return TopEdge(zone: max(height * 0.2, min(height * 0.56, height - sharp)), fade: height * 0.22, radius: em * 0.4)
}
```
Shader (separable, two `layerEffect` passes: x then y; `maxSampleOffset = radius * 2.6`):
```metal
float y = position.y - top;
if (y >= zone) return layer.sample(position);
if (fade > 0 && y <= 0) return half4(0);
float up = saturate(1 - y / zone);
float sigma = radius * pow(up, 1.5);
// 12 taps each side at i*0.21 sigma (to 2.5 sigma), Gaussian weights exp(-0.5*at*at), when sigma > 0.15
return fade > 0 ? sum * half(smoothstep(0.0, fade, y)) : sum;
```
Reduce Motion: radius 0 (fade only). Windows: a vertical-gradient Gaussian blur + alpha fade (Direct2D effect / HLSL pixel shader) over the thread layer.

#### Docked thread (chat screen)
```swift
static let dockScale: CGFloat = 2          // was 1.4, then 1.6; 2 since b69f5ac5 (owner: "2x a chat app's sizes"); the "1.6x" comment is stale
static let dockType: CGFloat = 15 * dockScale      // 30
static let dockEdge: CGFloat = 16 * dockScale      // 32
static let dockAvatar: CGFloat = 28 * dockScale    // 56
static let dockAvatarGap: CGFloat = 8 * dockScale  // 16
static let dockBubbleShare: CGFloat = 0.6
// em = dockType * LyricLayer.karaokeScale(Settings.shared.lyricScale)
// leading = (edge + avatar + gap) * em/dockType ; column = width - leading - edge*scale ; maxBubble = min(column, width*0.6)
```
Avatar (`ThreadAvatar`): album cover, `RoundedRectangle(cornerRadius: size * 0.16, .continuous)`, placeholder fill `Color(white: 0.2)`; shown beside the singer's bubble at its foot, only on the last bubble of a same-side run (fades as the next takes its place).

---

### A2. Chat screen (Text messages as a chat app's desktop screen)

Sources: `Sources/UI/ChatScreen/ChatScreen.swift` (state, search, layout maths), `Sources/UI/ChatScreen/ChatScreenView.swift` (views), `Sources/Desktop/ChatChromeController.swift` (click-through panels), `Sources/Desktop/ChatFullScreen.swift` (full screen), `Sources/Desktop/KaraokeScreen.swift` (`WallpaperWindow`, `RaisedScreens`, `KaraokeAwareTop`).

**When shown** (`ChatScreen.shows(display:)`): Karaoke is off, the display's floating-lyrics choice is on the desktop, and that display's desktop style uses `lyricComposition == .textMessages`. Structure only: "no app's name, logo or icons". Up next (Music's queue) is read while any display shows it. Whole chrome is forced `.colorScheme(.dark)`.

**Layout** (`ChatScreen.layout(in:top:sidebarShown:)`), top = menu-bar height (0 when full screen):
| Constant | Value |
|---|---|
| `headerHeight` | `96` |
| `sidebarWidth` | `320` |
| `compactSidebarWidth` | `76` (covers only) |
| `compactWidth` | `900` (sidebar folds to covers below this display width) |
| `sidebarKey` | `"custom.chatScreen.sidebar"` (Bool, default true, all displays) |
| full-screen "left" key | `ChatFullScreen.offKey = "custom.chatScreen.fullScreenLeft"` (string array of display keys) |
Sidebar = left column from `top` down; header across the rest of the top; pane (wallpaper + docked thread, A1) under the header. Backgrounds: sidebar and header `Color(white: 0.05)`; 1 pt `Color.white.opacity(0.1)` divider on the sidebar's trailing edge and header's bottom edge.

**Sidebar (`ChatSidebar`), top to bottom:**
1. Row: **"Up next"** `.system(size: 20, weight: .bold)` · Spacer · icon button `sidebar.left` ("Hide the sidebar"); `.padding(.horizontal, 18).padding(.top, 18)`.
2. Search field (`ChatSearchField`): `magnifyingglass` (white 0.55) + `TextField("Search songs")`, plain; clear button `xmark.circle.fill` (white 0.5, a11y "Clear the search"); `.font(.system(size: 15))`, `.padding(.horizontal, 12).frame(height: 36)`, `Capsule().fill(Color.white.opacity(0.1))`; outer `.padding(.horizontal, 12).padding(.top, 14)`. Return plays the first result; Esc clears and gives the keyboard back. Debounce 300 ms, min 2 characters.
3. Scroll (no indicators):
   - While searching (`ChatSearchResults`, `.padding(.top, 8)`): rows of results; detail = `[artist, "In your library" | "Album" | ""]` joined by `" · "`; help "Play \(title) now"; Apple Music results also get a Play-next icon `text.line.first.and.arrowtriangle.forward` ("Play \(title) next"), white 0.8, trailing pad 12. Notes (13 pt, white 0.75): "Adding “\(title)”…", "“\(title)” plays next", "Couldn’t add “\(title)” to Up next". Status: "Searching…" (13 pt, white 0.5), error/`"Nothing found for “\(text)”"` (13 pt, white 0.6), idle with results: **"Return plays the first now"** (12 pt, white 0.4). After queueing, Up next refreshes after 0.7 s.
   - Else: **Played row** (`ChatPlayedRow`, newest first, up to 8, horizontal, spacing 12, `.padding(.top, 14)`): title pill `.system(size: 11, weight: .semibold)` in `Capsule().fill(white 0.14)` padding h8 v5, maxWidth 80; cover 58; artist 11 pt white 0.75, width 74; VStack spacing 5; help "Played: \(title)".
   - **"Songs"** header `.system(size: 15, weight: .bold)` + "Shuffle" (13 pt, white 0.55) when shuffle is on; padding h18, top 16, bottom 4.
   - **Now row** (`ChatNowRow`, selected): title; detail = current lyric line + `" · now"`, or `"\(artist) · now"`; refreshed every 1 s.
   - Up next rows: detail `ChatScreen.detail` = `"\(artist) · next"`, `"… · after 1 song"`, `"… · after N songs"`; help "Play \(title) now".
   - Empty: "Nothing playing" / "Nothing queued after this song" (13 pt, white 0.5, padding h18 top10). Bottom padding 16.
- **Row (`ChatRow`)**: HStack spacing 12: cover 52 · VStack(spacing 3) title `.system(size: 15, weight: selected ? .semibold : .regular)` / detail 13 pt white 0.6; `.padding(.horizontal, 16).frame(height: 68)`; selected background `Color.white.opacity(0.1)`.
- **Compact sidebar**: VStack spacing 14: `sidebar.left` button (top 18), covers 48 pt spaced 12, help "\(title) · \(artist)".
- **Icon button (`ChatIconButton`)**: `Image(systemName:)` `.system(size: 17)`, 30×30 frame, plain.

**Cover (`ChatCover`)**: `RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)`; fallback gradient from FNV-1a hash of the title (`hue = hash % 360 / 360`): `LinearGradient([Color(hue: h, saturation: 0.55, brightness: 0.8), Color(hue: h+0.1, saturation: 0.6, brightness: 0.38)], .topLeading → .bottomTrailing)` with the title's first letter (`size * 0.4`, semibold, white 0.9) or "♪". Remote lookup placeholder symbol `music.note`. Animated (motion) artwork plays when available (header). Ring (header, while a track exists): `RoundedRectangle(cornerRadius: corner * 1.4)`, `strokeBorder(Color.white.opacity(0.9), lineWidth: max(1.5, size * 0.035))`, `.padding(-size * 0.08)`.

**Header (`ChatHeader`)**: HStack spacing 14, `.padding(.horizontal, 18)`:
`sidebar.left` "Show the sidebar" (only when hidden) · cover 54 with ring · VStack(spacing 2): title `.system(size: 17, weight: .semibold)` ("Nothing playing" when none), artist 13 pt white 0.6, seek bar (not for streams; `.padding(.top, 3)`) · Spacer(min 12) · HStack(spacing 18): `backward.fill` "Previous", `pause.fill`/`play.fill` "Pause"/"Play", `forward.fill` "Next" · full-screen button `arrow.up.left.and.arrow.down.right` "Full Screen" / `arrow.down.right.and.arrow.up.left` "Exit Full Screen".

**Seek bar (`ChatSeekBar`)**: width `260`; track `Capsule` white 0.2 height 3; fill white height 3; knob `Circle` 10×10 white; hit frame height 14; labels `.system(size: 11).monospacedDigit()` m:ss (`ChatScreen.clock`), white 0.6, spacing 8; refresh every 0.25 s while playing; drag seeks on release. A11y "Position", value "m:ss of m:ss".

**Panels and window levels (`ChatChromeController`)** — the wallpaper draws the sidebar/header too; on top of them sit real panels so they take clicks:
```swift
styleMask: [.borderless, .nonactivatingPanel]
panel.level = fullScreen ? NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
                         : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
panel.becomesKeyOnlyIfNeeded = true; isOpaque = true; backgroundColor = .black; hasShadow = false
collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
title = "Lunalyr chat screen"; appearance = .darkAqua; acceptsFirstMouse = true
```
Keyboard is handed back to the front app after a pick/Esc/blur (order out and straight back in; retried every 0.15 s up to 20× while a mouse button is down). Wallpaper window level is `CGWindowLevelForKey(.desktopIconWindow) - 1` (`DesktopWallpaperController.swift:185`); raised = `.screenSaver` (line 167).

**Full screen (`ChatFullScreen`)**: every display showing the chat screen goes full screen **by itself** (owner 3 Dec), main display included: the wallpaper window is lifted to `.screenSaver` over the menu bar and Dock and the panels go one level above; no system setting changes. Leave with the header button or Esc (`WallpaperWindow` keyCode 53 / `cancelOperation`). A display left on purpose stays out across launches (`custom.chatScreen.fullScreenLeft`) until its button is pressed again. Windows equivalent: a borderless topmost window covering the monitor's full bounds (not the work area) over the taskbar; for the non-full-screen state, a window parented behind desktop icons (WorkerW) with the click-through panels as separate top-level windows just above the desktop.


### A3. Message (picture) cards in Text messages

Sources: `Sources/UI/MessageCards/MessageCard.swift` (kinds, triggers, spacing, 50 places, `MessageCardShow`), `MessageCardArt.swift` (the 14 animated pictures), `MessageCardPictures.swift` (Apple Maps snapshots + bundled photos, LRU). Setting `MessageCard.settingKey = "custom.messageCards"` (on by default per notes; check `ShippedDefaults`/FEATURES.md). Owner rules: real pictures or Apple-like UI, never drawn scenes; the call card shows the **album cover**, not a profile picture.

**Card bubble**
```swift
static let widthEms: CGFloat = 13.4    // card width in ems of the bubble type (min with maxBubble)
static let sharpEms: CGFloat = 10.4    // tallest card (two rows of words); TopEdge keeps this much sharp
static let stageEms: CGFloat = 11.5    // a stage shorter than this (minus foot inset) shows plain bubbles
static let wordShare: CGFloat = 0.92   // words on a card: size * 0.92, .semibold
static let fill = Color(red: 0.075, green: 0.078, blue: 0.09)
static let reference = CGSize(width: 506.5, height: 215.5)   // MessageCardArt draws at this and scales to width
```
- Picture sits on top, clipped to the bubble's top corners only; words below (bottom padding `size*0.16`); then a caption row: SF Symbol `.system(size: size * 0.46)` + text `.system(size: size * 0.52, weight: .medium)`, `lineLimit(1)`, `minimumScaleFactor(0.7)`, HStack spacing `size * 0.18`, `.white.opacity(0.62)`, padding h `size*0.66` bottom `size*0.5`, fading in at `smoothstep((t - 0.35)/0.35)`. White 0.1 1 pt border over the whole card. A card never wears a reaction badge.
- Clock: `moves = 6.0` s of motion then slows evenly to a stop over `settle = 2.4` s (`clock = moves + settle*(s - s²/2)`); Reduce Motion freezes at `t = 3`.

**Which lines** (`cards(_:)`): only a line's first occurrence; at least `apart = 6` lead lines after the last card (`apartInSection = 16` within the same verse/chorus); the same kind not again within `apartAlike = 30` lines. Backing-only rows skipped. `MessageCardShow`: decided `ahead = 1.0` s before the line — if the picture isn't loaded then, the line stays a plain bubble; pictures fetched for lines up to `fetch = 90.0` s ahead.

**Kinds** (detection order in `kind(of:)`: birthday → place → time → day → call → flight → moon → snow → rain → fire → sea → drive → heart → money). English plus some Spanish/French/Japanese/Chinese/Korean triggers; copy the word lists verbatim from `MessageCard.swift`.
| Kind | Caption (symbol, text) | Picture | Art notes |
|---|---|---|---|
| place | `mappin.and.ellipse`, landmark name (e.g. "Eiffel Tower, Paris") | Apple Maps 3D aerial, 1200×800 | map zooms `1.55 - 0.42*glideOut(t/1.4) + 0.12*min(1,t/6)`, saturation 0.85, contrast 1.05; red pin (`Color(red: 0.90, green: 0.18, blue: 0.16)`, head gradient `(1,0.42,0.34)→(0.91,0.19,0.17)`, 62 pt, place's SF Symbol 25 pt semibold) drops at t 0.32–0.58 with squash `0.2*exp(-8s)*cos(17s)`, two white ripple ellipses 190×74; " Maps" mark |
| rain | `cloud.rain.fill`, "Rain" | drawn (old grey-blue) | gradient `(0.13,0.18,0.29)→(0.28,0.38,0.52)→(0.47,0.55,0.64)`, 9 blurred cloud ellipses (blur 44), 3 rain layers, 16 drops running down the glass |
| time | `clock.fill` / `alarm.fill`, "h:mm" | drawn (StandBy clock) | black; analogue face r = `height*0.43`, 60 ticks, numerals `r*0.21` rounded medium, orange `Color(red: 1, green: 0.62, blue: 0.04)` seconds hand; hands wind an hour forward over t 0.25–1.95; label "Clock"/"Alarm" 19 pt semibold; digits roll (rounded semibold monospaced); alarm icon shakes |
| call | `phone.fill`, "Incoming call" | drawn (Dynamic Island) | blurred album cover behind (blur 24, saturation 1.35); black pill 126×36 → `width*0.90`×96 with a spring (response 0.55, damping 0.74), corner `min(h/2, 46)`; cover 64 pt (corner `side*0.17`), "mobile" 15 pt white 0.6, artist name 22 pt semibold; buttons 58 pt `phone.down.fill` red `(1,0.23,0.19)` and `phone.fill` green `(0.19,0.82,0.35)` (rings/shakes every 2 s) |
| day | `calendar`, capitalised day name | drawn | gradient `(0.23,0.20,0.48)→(0.55,0.33,0.68)`; 7 calendar tiles "MON"…"SUN" with red header `(0.95,0.27,0.27)`, dates 8–14, corner `w*0.2`, slide to the day over t 0.15–1.25 |
| sea | `water.waves`, "The sea" | Maps aerial `-33.8915, 151.2790`, 900 m, pitch 55, heading 200 | slow zoom/drift |
| drive | `car.fill`, "On the road" | Maps aerial `-38.6640, 143.1035`, 900 m, pitch 68, heading 120 | blue route `(0.16,0.56,1)` over `(0.03,0.30,0.78)` drawn along a Catmull-Rom path, `location.north.fill` puck 37 pt |
| flight | `airplane`, "On the way" | Maps aerial `51.4710, -0.4870`, 900 m, pitch 60, heading 270 | slow zoom/drift |
| heart | `heart.fill`, "Heartbeat" | drawn | ECG on black with red grid, red `(1,0.18,0.33)`, 0.85 s beat, `heart.fill` 40 pt thumping |
| money | `creditcard.fill`, "Paid" | drawn | silver card (corner 13) rises, sheen, `wave.3.right`, "••••"; blue `(0.04,0.52,1)` ring + tick; "Done" 19 pt semibold |
| moon | `moon.fill`, "Full moon" | photo `CardMoon.jpg` (NASA) | rises on black with 70 stars, glow |
| snow | `snowflake`, "Snow" | photo `CardSnow.jpg` | 3 layers of falling flakes |
| fire | `flame.fill`, "Fire" | photo `CardFire.jpg` | flicker: screen-blended blurred copy, `0.5 sin 7.3t + 0.3 sin 12.9t + 0.2 sin 19.7t` |
| birthday | `birthday.cake.fill`, "Birthday" | photo `CardBirthday.jpg` | same flicker, gentler (depth 0.06) |
Local springs in `MessageCardArt.swift`: `spring(t, response) = 1 - exp(-w t)(1 + w t)`, `w = 2π/response` (critically damped).

**Pictures** (`MessageCardPictures`): `Aerial` default size `1_140 × 486`; places `1_200 × 800`. `MKMapSnapshotter` with `MKMapCamera(lookingAtCenter:fromDistance:pitch:heading:)`, `MKImageryMapConfiguration(elevationStyle: .realistic)`. Place defaults: `distance = 1_500.0`, `pitch = 62.0`, `heading = 20.0`, `symbol = "building.columns.fill"`. 50 places (`MessagePlace.all`; narrower names first, "L.A." special case). Keeps `kept = 12` pictures (LRU; the one on screen is the last to leave); failed fetches retried after `retry = 60.0` s. Every Maps picture carries the `apple.logo` + "Maps" mark (13 pt semibold, white 0.95, bottom-leading, padding 12) — attribution required. Windows: no MapKit; would need another aerial imagery provider with its own attribution/licence (owner approved Apple Maps specifically), or drop place/sea/drive/flight cards.


### A4. Instrumental breaks: typing dots (replaces the thinking orb)

Sources: `Sources/UI/InterludeDots.swift` (new), `Sources/UI/InstrumentalCue.swift` (orb fields removed). **Removed since TB179:** `ThinkingOrb.swift`, `ThinkingOrbEngine.swift`, `ThinkingOrbs-LICENSE.txt` and the "Break style" setting (commit d41c2ee9). Every layout now shows three large typing dots in the lyric colours in an instrumental break (not in Text messages, which has its own typing bubble (A1), nor in Book: `LyricLayerView.swift:597` `if !thread, !book`).
```swift
static let sizeFactor = 0.55   // dot diameter = clamp(baseSize * 0.55, 22...84) pt
static let minDot = 22.0
static let maxDot = 84.0
static let gap = 0.55          // between dots, in dots
static let hop = 0.5           // hop height, in dots
static let turn = 1.35         // one dot's whole turn (s)
static let stagger = 0.2       // each starts this long after the last
static let dimmest = 0.45      // 0.7 with increased contrast
// wave(i, t) = phase > 0 ? max(0, sin(2π·phase)) : 0, phase = (t - i*0.2)/1.35
static let attack = 0.06; static let release = 0.25          // audio follower (one-pole)
static let levelDotGrowth = 0.12; static let onsetDotGrowth = 0.25
// targets: level = clamp(rms*2.6 + bass*0.8), onset = clamp(pulse)
static let focusWindow = 2.0; static let focusScale = 0.86   // gather before the next line (≤ half the break)
static let enterScale = 0.55; static let exitScale = 0.30
static let neutralChroma = 0.03; static let neighbourHueStep = 0.4; static let neighbourMinChroma = 0.06
```
- Drawn in a `Canvas` `dot * 5.6` × `dot * 2.6`; centre spacing `dot * (1 + 0.55) * scale`; y offset `dot * 0.5 * (0.5 - wave) * scale` (none with Reduce Motion); dot opacity `dimmest + (1 - dimmest) * wave`; shadow radius `dot * 0.16`, y `dot * 0.05`, colour `.white.opacity(0.35)` on dark ink else `.black.opacity(0.25)`.
- Colours: `ink.interludeDots` (3 OKLab stops: primary and two neighbours ±0.4 rad hue, made readable), order `[stops[1], stops[0], stops[2]]`; fallback album accent ×3.
- Scale = `arrive × leave × tighten` (1 under Reduce Motion). Fade timings come from `WallpaperMotion.interludeIn`, `interludeInDelay`, `interludeOut` (not changed here).
- A11y: label "Instrumental break", value "N seconds until the next line".

### A5. Menu bar cover / wallpaper top strip ("Hide the menu bar when no windows are open")

Sources: `Sources/Desktop/MenuBarCover.swift` (pure rules), `Sources/Desktop/MenuBarCoverController.swift` (window), `Sources/UI/MenuBarStrip.swift` (what the strip draws), `Sources/Desktop/DesktopOptions.swift:101` (strings). Off by default (per notes; see FEATURES.md for the key).

**Strings** (General › On screen › More options, `DesktopInteractionRows`):
- Toggle: **"Show player on hover"**; caption on: "Rest the pointer in the middle of an uncovered desktop to show the player: what played, what plays now and next, and a search. Clicks elsewhere reach the desktop." / off: "The desktop never shows the player. Use the menu bar to control playback."
- Toggle: **"Hide the menu bar when no windows are open"**; caption "Move the pointer to the top edge to bring it back." with more text: "On each display with no app windows open, the wallpaper runs to the top of the screen. The menu bar comes back while the pointer or an open menu is there, and as soon as an app window opens. The microphone, camera and screen recording dots are hidden with it. Over music videos, Wavefield Original, Wavecore, Light 3D and Karaoke’s own backgrounds the top is black, fading into the picture. Your wallpaper keeps the menu bar."

**Rules** (`MenuBarCover`, `MenuBarCoverSession`):
```swift
static let smallestWindow: CGFloat = 40   // smaller windows/overlaps are helpers
static let faintest = 0.1                 // windows fainter than this don't count
static let menuGap: CGFloat = 16          // a menu/status panel starts within this below the bar
static let keepZone: CGFloat = 8          // pointer may stray this far below without the bar going
static let hold: TimeInterval = 0.8       // desktop must stay bare this long before covering
static let linger: TimeInterval = 0.5     // re-cover this long after pointer/menu leaves
```
A display is "bare" when Lunalyr's wallpaper is listed and no app window (normal level, or a floating one not spanning ≥95 % × 80 % of the display) shows there; under Stage Manager no display is bare while any app shows anywhere. Anything that ends eligibility uncovers at once; only covering waits.

**Window** (`MenuBarCoverController`): title `"Lunalyr menu bar cover"`, `level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)` ("Above the menu bar (24) and status items (25), below menus (101)"). Window list polled every `idleInterval = 2` s, `coveredInterval = 0.75` s while up, `waitingInterval = 0.15` s while changing.

**Motion** (`MenuBarCoverMotion`, `MenuBarCover.swift:188`):
```swift
static let tail: CGFloat = 28         // fade into the wallpaper below the bar
static let blackTail: CGFloat = 110   // where the strip is black (video / web page)
static let reveal: TimeInterval = 0.22
static let cover: TimeInterval = 0.42
static let reduced: TimeInterval = 0.18
// appearance: lift = height * revealed (0 with Reduce Motion), opacity = 1 - revealed
// edge mask: solid over the bar, then 17 stops: eased = t²(3-2t), opacity = (1-eased)·sqrt(1-eased)
```
**What the strip shows** (`MenuBarStripSource`): `.redrawn` for motion artwork, custom, album gradient, generated; `.mirrored` (GPU copy of the top rows of the wallpaper's own Metal frame) for shaders and native visualisers (web visualiser stand-ins too); `.black` for music videos, live web visualisers, Karaoke scenes/videos/dramas; `.none` for the user's own desktop picture (bar left alone). Over the chat screen: black, ending sharply (`tail 0`). Windows: no menu bar; the closest analogue is hiding/covering the taskbar on a bare monitor — likely skip, or treat as auto-hide taskbar (Mac-only feature).


### A6. Karaoke mode surfaces

Karaoke at TB179 had only the Stage look (`KaraokeStage.swift`). Everything below arrived in TB180–TB203. Older constant notes (the pre-round-3 outlined type, for example) live in the `work/karaoke-mode-renders/round2/build-notes/*.md` files outside the repo. Where those disagree with the values below, the values below (from HEAD) win.

#### A6.1 Type (`Sources/UI/KaraokeType.swift`, `KaraokeFont.swift`)
- Owner pick (30 Nov, option A): **no outline**; soft drop shadow only.
- Faces by role (system SF Pro **Rounded** at the weight, with a CoreText cascade):

| Role | Latin weight | Japanese | Korean | Chinese SC / TC |
|---|---|---|---|---|
| `.lyric` | `.heavy` | `HiraMaruProN-W4` | `AppleSDGothicNeo-Heavy` | `PingFangSC-Semibold` / `PingFangTC-Semibold` |
| `.reading` | `.bold` | `HiraMaruProN-W4` | `AppleSDGothicNeo-Bold` | `PingFangSC-Medium` / `PingFangTC-Medium` |
| `.translation` | `.semibold` | `HiraMaruProN-W4` | `AppleSDGothicNeo-Bold` | `PingFangSC-Medium` / `PingFangTC-Medium` |

- Cascade order by script: latin/japanese → [ja, ko, zh-Hans]; korean → [ko, ja, zh-Hans]; zh-Hans → [zh-Hans, ja, ko]; zh-Hant → [zh-Hant, ja, ko]. The script is kana → Japanese; hangul ≥ han → Korean; han → `NLLanguageRecognizer` constrained to SC or TC.
- Faux-bold: `embolden = ["HiraMaruProN-W4": 0.075, "PingFangSC-Semibold": 0.03, "PingFangTC-Semibold": 0.03]` em. Each glyph is unioned with a stroke of itself. Dense kanji get less: `emboldenShare` goes from 1 at density 5.5 to 0.25 at density 10, where density is the outline length divided by the size.
- Sizes are shares of the layer height (`KaraokeType.Size`): `stage 0.085`, `band 0.07`, `scroll 0.075`, `title 0.085`, `artist 0.045`, `corner 0.032`. Text messages in Karaoke uses `threadTypeShare = 0.068`. Type size is `max(12, (height * share * scale).rounded())`.
- Shares of a line: `reading 0.5`, `translation 0.4`, `backing 0.6`. Drops: `reading 0.64`, `translationGap 0.48`.
- Finish: `edge 0`, `shadowOpacity 0.65`, `shadowRadius 0.07` em, `shadowDrop 0.04` em (shadow-only), `sungWeight 0.012` em (sung letters filled out), `tracking 0.01` em.
- Panel "Font": **"Karaoke (Rounded)"** (help "SF Pro Rounded, with Hiragino Maru Gothic for Japanese") / **"My Lyric Font"**.
- Windows: Segoe UI Variable has no rounded design, so the closest is a bundled rounded face (for example M PLUS Rounded 1c, OFL, which also covers Japanese). The Mac faces are not redistributable. Mark this as a deliberate substitution.

#### A6.2 Looks (`KaraokeLook`: titles "Stage", "Neon", "Band", "Scroll", "Text messages")
Colours (`KaraokeStage.swift`, `KaraokeLooks.swift`, `KaraokeBacking.swift`):
```swift
static let karaokeBlue = Color(red: 0.16, green: 0.45, blue: 1.0)          // Stage sung colour
// stage(): unsung .white, unsungEdge Color(red: 0.03, green: 0.04, blue: 0.10), sungEdge .white
static let neonGlow = Color(red: 1.0, green: 0.22, blue: 0.62)
static let neonTube = Color(red: 1.0, green: 0.88, blue: 0.95)
static let bandGold = Color(red: 1.0, green: 0.78, blue: 0.24)
static var scrollDefault: (rest: Color, sung: Color) { (Perceptual.color(OKLab(l: LyricInk.sweepGrey, a: 0, b: 0)), .white) }
static let backingAqua = Color(red: 0.15, green: 0.82, blue: 0.85)          // backing: unsung Color(white: 0.86), sung aqua
// duet part sung colour: KaraokeRGB.coral = (1.0, 0.43, 0.36) unless the user picks one (`custom.karaoke.duetColour`)
```
- **Stage**: two rows in the lower third. The top row starts at the left margin and the bottom row ends at the right margin (`margin = 0.07` of width). A verse's first line always takes the top row. A hard-edged wipe runs word by word. Before stack-aware spacing, baselines are `pitch = type * (readings ? 1.85 : 1.42)` and `bottom = h - h*0.085 - (readings ? type*0.62 : 0) - footInset`.
- **Neon**: Stage's rows and timing, both rows centred.
  - Unsung letters are drawn as a white tube (stroke `size*0.055`) around a dark core (`Color(white: 0.06).opacity(0.85)`) over a black halo (stroke `size*0.2`, blur `size*0.09`, 0.75).
  - Sung letters get glow strokes `size*0.14` (blur 0.16) and `size*0.1` (blur 0.04) in `neonGlow`, a fill in `neonGlow`, then a tube stroke `size*0.05` in `neonTube`.
- **Band**: the sung line is centred on a dark band along the foot, with the next line smaller (`bandNextShare 0.62`) and dimmer (`white 0.62`) under it, rolling up into place.
  - Band height `bandShare = 0.27` × √scale.
  - Band gradient: black 0 → `0.88 × level` at `h*0.05` → `0.95 × level`.
  - Line placement: the main line sits at 0.50 of the band and the next at 0.82. Room above is `bandHeadroom 1.05`. The reading sits `bandReadingDrop 0.6` below.
  - White letters, sung gold, shadow 0.25.
- **Scroll** (Apple Music Sing style): the focus line is large on the left (`scrollMargin 0.075`; baseline at `h*0.70 - footInset`; room `w*0.62`).
  - The line before sits above it and the next two below, at `0.6` size. Pitches are `type*1.55` (big) and `type*0.6*1.6` (small).
  - Each sung word rises `liftHeight = 0.06` of the size. Shadow is 0.65.
  - Past lines are drawn sung at 0.55 opacity. The countdown badge is karaoke blue.
- **Text messages**: the A1 thread with the `karaokeGrey` style, always swept, with no section exits. The countdown runs 3-2-1 in the bubble.
- Schedule (`KaraokeSchedule`):

  | Constant | Value |
  |---|---|
  | `verseGap` | `5.0` |
  | `verseLead` | `2.5` |
  | `countFrom` | `3` |
  | `lead` | `1.9` ("DAM's measured 1.87 s") |
  | `shortestLead` | `0.6` |
  | `linger` | `1.0` |
  | `swap` | `0.12` |
  | `fadeIn` | `0.18` |
  | `swapOut` | `0.12` |
  | `fadeOut` | `0.35` |
  | `focusLead` (Band/Scroll) | `0.35` |
  | `verseFadeIn` | `0.3` |
  | `verseFadeOut` | `0.4` |
  | `rollDuration` | Band `0.38`, Scroll `0.45` |

#### A6.3 Countdown badge (`KaraokeCountdown.swift`)
One round badge per second (3, 2, 1) before each verse that counts in. It starts from the largest number that fits the room since the stage cleared, and shows nothing with under 1 s.
- Disc radius `type * 0.68 * scale`, in the look's sung colour (Scroll: karaoke blue), with a shadow of black 0.45, radius `type*0.08`, y `type*0.02`.
- White ring `type * 0.07`. Neon adds a glow stroke `type*0.14`, blur `type*0.16`.
- Pop: `scale = 1 + 0.18 * (1 - smoothstep(into / 0.16))` (`countPop = 0.16`). The last number fades over `countFade = 0.15` s after the line starts.
- Centre at `(x + type*0.68, baseline - type*1.12 - type*0.5)`.

#### A6.4 Backing vocals (`KaraokeBacking.swift`, `KaraokeBackingLane.swift`) and readings (`KaraokeReadings.swift`)
- Bracketed words `(`/`（` … `)`/`）` are lifted onto their own line, `backingDrop = reading ? type*0.62 + type*0.5*1.1 : type*0.66` under the lead, at size 0.6.
- Stage and Neon also have a **backing lane** above the rows. Lane type `size = 0.8` of the rows. It rises `1.55` type (`2.6` for Neon/Band). Lane lead time is `countFrom + 0.2` s.
- Readings stack constants: `translationAlone 0.58`, `backingAfterReading 0.55`, `backingAfterTranslation 0.58`, `backingAlone 0.66`, `leadDepth 0.22`, `readingInk 0.12`, `translationInk 0.10`, `backingInk 0.17`, `clearance 0.90`, `subStagger 0.06` s, `subRise 0.08`. The translation is set whole and never wiped.
- Panel "Readings": "Off" / "Romanisation" / "Translation" / "Both", with footnote "Romanisation uses Settings › Lyrics › Language".

#### A6.5 Voice-lit lyrics (`KaraokeVoiceLit.swift`; while Scoring listens)
A glow in the line's sung colour, drawn under the letters with a plus-lighter blend. It lights only what the sweep has passed and never moves the letters. (The word swell and pitch bend were removed on 3 Dec at the owner's word.)
```swift
static let floorDB = -40.0; static let ceilingDB = -10.0
static let attack = 0.06; static let release = 0.25; static let afterglow = 0.25
static let glowWidth: CGFloat = 0.34
static func glowOpacity(_ level: Double) -> Double { 0.22 + 0.58 * level }
static func glowRadius(_ level: Double) -> CGFloat { 0.07 + 0.09 * CGFloat(level) }
static let coreOpacity = 0.35; static let coreWidth: CGFloat = 0.12; static let coreRadius: CGFloat = 0.035
static let wordAttack = 0.12; static let sweepSoftness: CGFloat = 0.5
static let rippleAmplitude: CGFloat = 0.035; static let rippleWavelength: CGFloat = 0.55; static let shimmerDepth = 0.6
```
Reduce Motion: no ripple or shimmer.

#### A6.6 Title card (`KaraokeTitle.swift`)
Modes ("Title" menu): **"Intro, then corner"**, **"Intro only"**, **"Corner only"**, **"Off"**. Corner: "Corner: Top Left" / "Corner: Top Right". Help text: "Where the song’s title goes: a card through the intro, then small in a corner".
```swift
static let shortest = 2.0     // no card with under 2 s to the first line
static let clearance = 0.5    // gone 0.5 s before the first line comes in
static let fadeIn = 0.45; static let fadeOut = 0.5; static let rise = 0.8; static let cornerFade = 0.5
static let untimedCard = 8.0
static let titleBaseline: CGFloat = 0.43; static let artistDrop: CGFloat = 0.09
static let cornerSide: CGFloat = 0.035; static let cornerTop: CGFloat = 0.065
```
- The card is centred, with room `w*0.86`. It lifts `h*0.015` as it rises.
- A rule grows to `w*0.12` over `smoothstep((t - 0.2)/0.6)`, sitting at `baseline + h*0.034` with thickness `max(2, h*0.006)`. Its corner radius is 2, on a backing of radius 3 in the edge colour. It is drawn in the look's accent.
- Corner label is `"Title  ·  Artist"` at 0.92 opacity, with max width `w*0.45`.

#### A6.7 Backgrounds (`KaraokeScenes.swift`, `KaraokeVideoLoop.swift`, `Sources/Karaoke/Backdrop/*`)
Menu "Background" items, in order:
1. "Music Video, Else Dramas" (help "The song’s music video; while it has none, K-drama clips from YouTube, muted; else the scene below")
2. "Dramas" (help "Random parts of long K-drama compilations, streamed muted from YouTube, a new cut every 20–30 seconds")
3. "Scene Only"
4. "My Videos" (help "Videos from a folder you choose, muted, one after another")
5. "My Wallpaper" (help "The wallpaper you chose, as without Karaoke")
6. separator, then the scenes: "City at Night", "Rain on Glass", "Sunset Sea", "Aurora", "Highway"
7. separator, then "Choose Video Folder…"

Value labels: "Music Video", "Dramas", the scene title, the folder name or "My Videos", and "My Wallpaper".

Notes on each background type:
- Scenes are drawn in code. Each is a pure function of time and loops exactly: `period` is `240` s for the city and `60` s for the rest, at `framesPerSecond: Double = 30`. Reduce Motion runs at `0.1` speed.
- City colours: `warmWindow rgb(1, 0.82, 0.5)`, `coolWindow rgb(0.6, 0.8, 1)`. Highway colours: `highwayWhite rgb(1, 0.95, 0.85)`, `highwayRed rgb(1, 0.18, 0.15)`.
- Dramas jump every `20...30` s, by `jumpDistance 120` s (`KaraokeDramas.swift`).
- My Videos plays `mp4`, `mov` and `m4v` files, shuffled, muted, with aspect fill.

#### A6.8 Screen (`Sources/Desktop/KaraokeScreen.swift`)
- When Karaoke turns on, the display under the pointer (where it was switched on) is raised: its wallpaper window goes to `.screenSaver` level and covers the whole display, menu bar and Dock included. No system setting changes.
- Turning Full screen off on purpose holds until Karaoke goes off.
- Esc (keyCode 53) or the menu leaves. The raised window takes clicks.
- Menu "Full screen": "Off", a separator, then each display's name. Help: "Covers a display, menu bar and Dock too, with the karaoke screen". While raised, a caption reads "Covers the whole screen, menu bar and Dock too. Click it and press Esc, or turn it off here."
- Windows: borderless topmost window over the monitor's full bounds.

#### A6.9 Menu-bar panel with Karaoke on (`Sources/UI/MenuBar/MenuBarKaraoke.swift`)
Rows in order:

| # | Row | Value / items | Help or caption |
|---|---|---|---|
| 1 | Switch **"Karaoke"** | — | Help "Player switches to AirPlay while Karaoke is on". Accessibility hint: on "Returns the lyrics to their layout and the player you had", off "Shows the lyrics as karaoke, two lines at the foot, and follows AirPlay" |
| 2 | "Layout" › | the five looks | "How the karaoke lyrics are set" |
| 3 | "Font" › | see A6.1 | — |
| 4 | "Readings" › | see A6.4 | "Romanisation and translation under each karaoke line" |
| 5 | "Title" › | see A6.6 | see A6.6 |
| 6 | "Background" › | see A6.7 | — |
| 7 | "Full screen" › | see A6.8 | see A6.8 |
| 8 | Switch **"Scoring"** | — | "Scores your singing from the microphone: on the lines, on time, steady and expressive (there is no melody to check the notes against)" |
| 9 | "Microphones" › (only if Scoring or Hear mics is on) | "None", the one pick's name, or "N Mics" | "Pick each microphone to score or hear; use mics alone, such as a mixer's AUX send into a USB interface" |
| 10 | **"Karaoke Controls…"** | — | "Names, levels and effects for each mic, the karaoke settings and the top scores, in a window" |
| 11 | **"How to Sing Along…"** | — | — |

- Under row 9 sit the scoring status caption, then the privacy line "Listens only while Scoring or Hear mics is on. Nothing is recorded or leaves this Mac."
- Scoring status captions: "Pick at least one microphone to start scoring", "Waiting for microphone access…", "Listening", "Microphone access is off in System Settings › Privacy & Security › Microphone."
- After a separator: lyric timing, the music-video rows (only when the background is Music Video) and the Player row. After another separator: the toggles (Pause and Floating). There is no Hide lyrics, since Karaoke keeps its lyrics on.
- Hidden while Karaoke is on: Discord, Search and Queue, Open Lyric Card, Listen along, and the usual Layout list.
- Microphones menu (`KaraokeMicMenu`):
  - Heading "Microphones". Devices are listed with "\(name) · All Inputs", and interfaces as "\(name) (\(channels) inputs)" with one item per input.
  - Picks that are unplugged come last as "\(source) (not connected)". "No Microphones Found" shows when there are none.

#### A6.10 Karaoke Controls window (`Sources/UI/Karaoke/KaraokeControlsWindow.swift`, `KaraokeControlsView.swift`, `KaraokeControlsParts.swift`)
- Window: title **"Karaoke Controls"**, `contentSize 960×720`, `minimumSize 900×560`, `styleMask [.titled, .closable, .miniaturizable, .resizable]`, autosave `"custom.karaokeControlsWindow"`, background `Color.studio(.window)`.
- Layout: two columns. Left is `leftWidth = 500`, VStack spacing 22, padding leading 28 and trailing 24. A 1 pt separator rule (`Color.studio(.separator)`, bottom pad 16) divides them. Right is a VStack with spacing 26 and padding 24/28. Top padding is 24, bottom 20.

**Left column**
1. **"Now Playing"** section header.
   - Cover 56 pt with radius `LunalyrDesign.Radius.artwork`.
   - Title 15 pt semibold ("Nothing playing" when none). Subtitle "Play a song to sing along" when there is no track.
   - `play.fill`/`pause.fill` and `forward.fill` buttons, 15 pt, 30×22 (`forward.fill` help "Next track").
   - Progress capsule 4 pt high.
2. **"Scoring"** toggle with a caption (`KaraokeControlsCopy.scoring`):
   - "Off. Scores each song from the picked microphones while Karaoke is on."
   - "On, but not listening: no microphone is picked."
   - "Listens while Karaoke is on. Nothing is recorded or leaves this Mac."
   - "Listening to N microphone(s). Nothing is recorded or leaves this Mac."
   - "Listens to N microphones while a song with timed lyrics plays. Nothing is recorded or leaves this Mac."
3. **"Microphones"** header (value "N picked").
   - With none picked: `exclamationmark.triangle.fill` + "Pick at least one microphone to start scoring", and "Each mic is scored on its own and shows by its name on the screen."
   - Toggle **"Hear mics through this Mac"**, caption "Use headphones or speakers away from the mics. Bluetooth adds a delay."
   - Each mic row:
     - A 14 pt swatch circle with a white 0.6 border.
     - A name field 130 wide (placeholder "Mic N"), with the source line under it ("Mic 2 · Scarlett 4i4 · Input 2", "(not connected)").
     - A 10 pt level meter. Segments have corner radius 1.5 and run green → amber.
     - An "Effects" pop-up with "None", "Hall", "Room", "Stadium". Preset echo/reverb values: Room 0.10/0.25, Hall 0.20/0.35, Stadium 0.30/0.50.
     - A `minus` remove button.
     - Sliders "Volume", "Echo" and "Reverb" (0…1, "Off" at 0), HStack spacing 16, indented 24. Effects and sliders are disabled unless Hear mics is on.
   - **"Add Microphone"** with `chevron.right` (9 pt semibold) pops up the mic menu.
   - Mic swatches in pick order: `karaokeBlue`, `Color(hue: 0.49, saturation: 0.85, brightness: 0.92)`, `Color(hue: 0.75, saturation: 0.62, brightness: 1.0)`, `Color(hue: 0.56, saturation: 0.35, brightness: 1.0)`.
4. **"Cheer Pad"** (`KaraokeCheerSection.swift`), header value "sounds on this Mac".
   - Four tiles in an HStack with spacing 10. Each is 84 high, `RoundedRectangle(cornerRadius: 14, .continuous)` with fill `studio(.track)` (pressed `.separator`) and a 1 pt `.separator` border. Inside: the symbol at 26 pt semibold and the title at 13 pt semibold.
   - Tiles: Applause `hands.clap.fill`, Cheer `megaphone.fill`, Laugh `face.smiling.inverse`, Wow `sparkles`. They play bundled recordings `Cheer-<Title>.m4a`.
   - Slider "Sound volume", caption "Short sounds play through this Mac, mixed with the song. Off until you set a volume."
   - Row "Float on the TV" with emoji buttons 👏 🔥 ❤️ 😂 (24 pt, 44×44, circles). Caption "Emoji rise up the right edge of the TV for 3 seconds. Silent." (when Karaoke is off: "Emoji show on the karaoke screen while Karaoke is on.").
   - Toggle "Cheer when a score is 90 or more", caption "Plays Applause and floats 👏 🔥 as the end card shows the score." (burst 👏🔥👏🔥, 0.35 s apart).
   - Float lane (`KaraokeCheerLane`) runs x `0.885…0.965` of the width and y `0.585 → 0.10` of the height (`0.16` under a top-right title). Emoji size is `0.068` h and sway is `18/1080` h. Life `3.0` s; `popIn 0.28` from `0.55`; `fadeIn 0.12`; `fadeOut 0.6`; sway `0.55` Hz; tilt `8°`. At most `24` in the air.

**Right column**
1. **"Karaoke Settings"**: ChoiceMenus "Layout", "Font" ("Karaoke" / "My Lyric Font"), "Title", "Background", "Full screen" ("Off" + displays).
2. **"Song Melodies"** (`KaraokeMelodiesSection.swift`):
   - Caption "The pitch strip shows the notes ahead for songs it knows. Lunalyr learns a song’s tune when you sing it with the vocal audible. It saves notes, never sound, on this Mac."
   - Toggle **"Learn tunes while I listen"**, caption "Also learns songs you just play in Music or Spotify, with Karaoke off too. It hears only that app, and stops once it knows a song, after about \(KaraokeTune.mostTakes) plays. Uses a little more power; pauses in Low Power Mode."
   - Buttons:
     - "Add UltraStar Charts…" (help "Choose UltraStar .txt files, or a folder of them. Each is matched to songs by its title and artist.")
     - "Add for This Song…" (help "Choose the chart for the song playing now, even if its title is spelled another way")
     - "Find Charts on USDB" (opens `https://usdb.animux.de/`; help "Opens USDB, a community library of UltraStar charts, in your browser. It needs a free account.")
     - "Clear…" opens an alert "Clear every song melody?" / "The learned melodies and the added charts are removed from this Mac. Your original chart files stay where they are." with "Clear Melodies" (destructive) and "Cancel".
   - Status lines:
     - "Learning this song now."
     - "This song is already learned."
     - "This song: notes from your UltraStar chart."
     - "This song: notes learned from an earlier play."
     - "This song: your chart’s timing doesn’t fit this version, so it isn’t used." (+ " The notes learned from an earlier play are.")
     - "Lunalyr can’t hear your music yet. Choose Show Welcome Again… and allow System audio."
     - "Nothing is coming through from your music app. Check that Lunalyr is on under System Settings › Privacy & Security › Screen & System Audio Recording."
   - Count line "N learned, N charts". Open panel prompt "Add", message "Choose UltraStar charts (.txt), or a folder of them." / "Choose the UltraStar chart (.txt) for “title”." With no song playing: "Play the song first, then add its chart."
3. **"Top Scores"** header, value "last 30 days" (`keptDays = 30`).
   - Empty: "No scores yet. Each song’s score lands here when its card shows."
   - Rows: rank 13 pt semibold in a 14 wide column; score 15 pt bold monospaced in a 28 wide column; title, plus a "Tonight" capsule (10 pt semibold, accent background, padding 6/1); detail caption. Row padding is v4 h6. A new row gets an accent at 0.18 opacity with corner radius 6.
   - "Clear Ranking…" opens the alert "Clear the ranking?" / "Every score of the last 30 days is removed from this Mac. This can’t be undone." with "Clear Ranking" and "Cancel".

#### A6.11 Scoring on screen (`KaraokeScoreStrip.swift`, `KaraokeScoreCards.swift`, `KaraokeScoreMotion.swift`, `KaraokeScoreView.swift`)
**Live strip (design B, one shared grid)**
- Every mic sits on one note grid 2.5 octaves tall, leaning `7°`. Each mic is shown only by its colour, with no names while singing.
- Each mic's held notes are bars, the rest is a thin line, and a head dot carries its note name ("G3"). A voice outside the window shows as a chevron.
- With the tune known ahead, "now" moves to 0.42 and the notes ahead come in as pale bars. Otherwise the heard melody is a faint white reference line.
- Constants (shares of the layer):

  | Constant | Value |
  |---|---|
  | `left` | `0.035` |
  | `right` | `0.33` |
  | `top` | `0.05` |
  | `bottom` | `0.615` |
  | `lean` | `7.0` |
  | `now` | `0.84` |
  | `guidedNow` | `0.42` |
  | `guidePast` | `0.16` |
  | `guideAhead` | `0.42` |
  | `seconds` | `4.0` |
  | `gutter` | `0.055` |
  | `line` | `0.0032` (min 2 pt) |
  | `fresh` | `0.45` s |
  | `head` | `2.3` line widths |
  | `noteSize` | `0.026` |
  | `noteGap` | `10` px @1080p |
  | `noteSpacing` | `0.026` |
  | `guidedNoteLift` | `0.03` |
  | `barShare` | `0.8` |
  | `referenceOpacity` | `0.34` |
  | `referenceWidth` | `1.1` |
  | `referenceGap` | `0.12` s |
  | `popupSize` | `0.04` |
  | `popupStep` | `0.2` |
  | `popupLift` | `0.05` |

- Timeline (`KaraokeStripTimeline`):

  | Constant | Value |
  |---|---|
  | `lead` | `1.6` s before the first sung line |
  | `appearFade` | `0.30` |
  | `appearSlide` | `0.45` |
  | `appearFrom` | `-48` px |
  | `pop` | `0.28` |
  | `popFrom` | `0.4` |
  | `chevronIn` | `0.12` |
  | `chevronOut` | `0.16` |
  | `leaveAfter` | `0.6` |
  | `leave` | `0.25` |
  | `leaveTo` | `-32` |

**End card (D3 Editorial)**
- Laid out in 1080p px, scaled by height.
- Faces:
  - numbers: SF Pro `.thin` / `.light` / `.black`, monospaced digits
  - human words: New York italic (`.serif`)
  - labels: tracked caps
- Accent `Color(red: 0.45, green: 0.66, blue: 1.0)`.
- Scrim `0.42` with a vignette from `300` to `1150` px at `0.6`. Shadow `0.5` with radius `18`. Leader dots: `dot 4`, `pitch 14`, `0.45`. Margin `150`.
- Layout:

  | Constant | Value |
  |---|---|
  | `namesBaseline` | `215` |
  | `nameSize` | `34` |
  | `nameRule` | `40×3` |
  | `songBaseline` | `298` |
  | `songSize` | `56` |
  | `scoreBaseline` | `655` |
  | `scoreSize` | `400` |
  | "/100" | `0.23` of the score size |
  | `newBaseline` | `766` |
  | `footBaseline` | `818` |
  | ranking width | `738` |
  | ranking from right | `880` |
  | `headerBaseline` | `222` |
  | `firstRow` | `310` |
  | `rowPitch` | `110` |

- Strings: names joined by "  &  ", "Unknown Song", "/100", "New", "Top scores · last thirty days", "tonight". Footnote: "Performance score · melody estimated from the song" or "Performance score · no melody data".
- Timeline (`KaraokeCardTimeline`, start/duration in s):

  | Step | Start | Duration |
  |---|---|---|
  | `scrim` | 0 | 0.40 |
  | `names` | 0.15 | 0.45 |
  | `song` | 0.23 | 0.45 |
  | `countUp` | 0.30 | 1.20 |
  | `slash` | 1.45 | 0.30 |
  | `newRule` | 1.60 | 0.40 |
  | `newText` | 1.75 | 0.30 |
  | `footnote` | 1.90 | 0.30 |
  | `header` | 0.55 | 0.40 |
  | `light` | 2.15 | 0.30 |

  Rows start at 0.70, staggered 0.07, each lasting 0.40. Other values: `hold 6.0`, `settled 2.45`, `nameRise 24`, `rowRise 16`, `slashDrop 18`, `slashScale 0.12`, `newSlide 10`, `washPeak 0.22`.
- Curves: `easeOut = cubic-bezier(0.22, 1, 0.36, 1)`, `easeIn = cubic-bezier(0.3, 0, 1, 1)`.
- Exit (`KaraokeExit`): content `0.25`, scrim delay `0.10`, scrim `0.35`, lift `12`.
- Reduce Motion: every piece becomes a 180 ms smoothstep fade (`WallpaperMotion.reducedDissolve`).

**Night stats (N1 · Columns)**, shown between songs when more than one song has been sung tonight:
- Strings: "Night stats", "Each singer · last thirty days", "Up next", "Best", "New", "Up from N", "Set tonight" / "Set <day>", and the rows "Average", "Songs", "Range tonight".
- Layout: width `1620`, gap `96`, `bestSize 160`, rows at `[655, 718, 780]`.
- Timeline: `KaraokeStatsTimeline` (`KaraokeScoreMotion.swift:137–162`).



## Part B — tokens, onboarding, Guide, menu panel, Settings, Road, Book, sweep and word actions

Every value below is quoted from HEAD of `build/tb203`. "Changed since TB179" means changed in `git diff a0868de6..HEAD`. Paths are relative to the repository root. Where something wasn't found in source, this part says so.

---

### B1. Design tokens (`Sources/UI/Design/DesignTokens.swift`)

**Changed since TB179:** only `LunalyrDesign.Onboarding` changed.
- These eleven constants were removed: `sideInset 48`, `titleTop 40`, `messageWidth 480`, `heroWidth 392`, `previewWidth 280`, `choicesWidth 408`, `choicesHeight 148`, `framingThumb 112×76`, `readingsClip 144×93`, `extraPicture 196×64`, `discordStatus 190.5×33`.
- `discordBacking` (sRGB 0.169/0.176/0.192) was also removed.
- Onboarding's measurements now live in `Onstage` (see B2). The comment there points to an `Editorial` enum in `OnboardingEditorial.swift`, but that file isn't in `Sources/UI/Onboarding/` at HEAD, so treat the comment as stale.
- **Port action:** delete the old onboarding constants. Everything else is unchanged from TB179.

**Current token list**

| Group | Token | Value |
|---|---|---|
| Spacing | hairline / xSmall / small / medium / large / xLarge / xxLarge / section | 2 / 4 / 8 / 12 / 16 / 20 / 24 / 32 |
| Spacing | panel (menu-bar and floating panels) / window (Settings stage, onboarding) | 18 / 20 |
| Radius (all `.continuous`) | tag / badge / artwork / control / card / preview / panel | 5 / 6 / 8 / 10 / 14 / 18 / 12 |
| Size | sidebarIcon / artworkLarge / artworkSmall / minimumHitTarget / tileHeight | 20 / 56 / 40 / 28 / 68 |
| Layout | menuPanelWidth / inspectorWidth / stageBesideInspectorMinimum | 364 / 440 / 760 |
| Layout | settingsMaximum / onboarding | 1200×780 / 640×540 |
| Onboarding | layoutThumb / layoutStage | 96×56 / 360×210 |
| Motion | standard | `Animation.smooth(duration: 0.28)` |
| Motion | quick | `Animation.smooth(duration: 0.16)` |
| Motion | step | `Animation.spring(response: 0.42, dampingFraction: 0.9)` |
| Motion | reduced (replaces movement under Reduce Motion) | `Animation.easeInOut(duration: 0.18)` |

- Under Reduce Motion, `Motion.transition(edge)` becomes `.opacity`.
- Otherwise it is asymmetric: it moves in from `edge` with opacity and leaves towards the opposite edge with opacity.

**Type styles (`LunalyrTextStyle`).** These are semantic macOS styles.

| Style | Font | Notes |
|---|---|---|
| largeTitle | `.title.weight(.semibold)` | the comment says 22 pt |
| title | `.title2.weight(.semibold)` | 17 pt |
| groupTitle | `.subheadline.weight(.semibold)` | 11 pt, secondary |
| lyric | `.title3.weight(.semibold)` | 15 pt |
| body | `.body` | 13 pt |
| emphasis | `.body.weight(.semibold)` | |
| caption | `.subheadline` | 11 pt, secondary, wraps |
| footnote | `.footnote` | 10 pt, secondary, wraps |
| value | `.body.monospacedDigit()` | |

**Accent (violet), sRGB hex**

| Use | Light | Light + Increase Contrast | Dark | Dark + Increase Contrast |
|---|---|---|---|---|
| fill (`lunalyrAccent`) | 5B48D9 | 3F2FB5 | 6A57E8 | 6A57E8 |
| text (`lunalyrAccentText`, used by `.lunalyrTint()`) | 5B48D9 | 3F2FB5 | A89BFF | CFC7FF |

- `lunalyrContrastBorder` is clear normally. Under Increase Contrast it is white at alpha 0.55 in dark mode and black at alpha 0.55 in light mode.
- `.lunalyrProminent` is `.borderedProminent` tinted with `lunalyrAccent`.

**Status colours (`LunalyrPalette.text`).** Four values per status, in this order: light, light + IC, dark, dark + IC.

| Status | Symbol | Text colours |
|---|---|---|
| info | `info.circle.fill` | 4A39C4, 3627A0, B0A5FF, D2CBFF |
| success | `checkmark.circle.fill` | 12702F, 0E5A25, 5ED47A, 8BE8A0 |
| warning | `exclamationmark.triangle.fill` | 9C4600, 853C00, FFA94D, FFC285 |
| critical | `xmark.octagon.fill` | B42318, 9E1C12, FF958C, FFA9A1 |
| neutral | `circle.fill` | 5C5C5C, 444444, BDBDBD, D6D6D6 |

- **Fill hues:** info uses the accent fill; success 28A745; warning FF9500; critical FF3B30; neutral white in dark mode, black in light mode.
- **Fill alpha:** neutral is 0.08 dark / 0.05 light. Every other status is 0.16 dark / 0.10 light.
- **Border:** under Increase Contrast it is the text colour at alpha 0.75.
- **Spoken prefix:** warning is "Warning", critical is "Problem".

**`LunalyrModels` / `LunalyrNavigation` (changed since TB179)**
- `LunalyrModels` gained `soundAccess: SoundAccess`. The live app uses `.live`; tests use `.fixed()`.
- `LunalyrNavigation` gained `presentGuide: (GuideTopic?) -> Void`. Its default is `GuideWindowController.shared.show($0)`.
- It also gained `openGuide(_ topic:)`, which closes the menu-bar panel first and then presents the guide.
- `SystemSettingsPane.microphone` was added. It opens `Privacy_Microphone`, with the comment "Karaoke scoring and Hear mics".

---

### B2. Onboarding, direction C "Stage" (`Sources/UI/Onboarding/*`)

This was new in 2.3.0 (TB191), and TB198 and later changed it. Its design notes are in the header of `OnboardingStage.swift` (quoted):

```
//   window      640 x 540; the picture from the very top
//   page        40 pt from the sides, 22 pt under the picture
//   foot        Back and Continue, 66 pt: 10 above a 34-pt row, 22 below
//   progress    7 segments 22 x 3, 4 apart, centred 13 pt from the top
//   type        titles SF Pro Expanded semibold 24 (Welcome 26), kicker 10.5
//               expanded tracked 2; text SF Pro 13, small 12, captions 11.5
//   colours     ground #09090B, ink white, ink2 white 62% (78% with Increase
//               Contrast), hairlines white 12%, grouped rows white 6%,
//               accent #FFB89E (Continue's text is black on it)
// Every face ships with macOS. Pictures are never darkened: no scrim, no
// fade, no text on them.
```

**`Onstage` constants**

| Name | Value |
|---|---|
| ground | `hex(0x09090B)` |
| ink | `Color.white` |
| ink2 | white α 0.62 (0.78 with Increase Contrast) |
| rule | white α 0.12 (0.4 with Increase Contrast) |
| group | white α 0.06 |
| accent (peach) | `hex(0xFFB89E)` |
| unlit | white α 0.18 |
| side / pageTop / bareTop | 40 / 22 / 44 |
| segment | 22×3 |
| title(size) | `.system(size:, weight: .semibold).width(.expanded)`, i.e. SF Pro Expanded |
| headline | title(24) |
| kicker | `.system(size: 10.5, weight: .semibold).width(.expanded)`, tracking 1.6 (the Welcome kicker uses 2) |
| body / small / caption | system 13 / 12 / 11.5 |
| rowTitle | system 13 semibold |
| tab | system 12.5 |

**Picture height per step (`Onstage.picture`)**

| Step | Height (pt) |
|---|---|
| welcome | 340 |
| music | 0 |
| sound | 112 |
| look | 0 |
| lyrics | 170 |
| karaoke | 214 |
| extras | 0 |

**Window behaviour**
- The window is always dark: `.environment(\.colorScheme, .dark)`, and an `OnstageDarkWindow` NSView sets `.darkAqua`, or `.accessibilityHighContrastDarkAqua` under Increase Contrast. `.tint(Onstage.accent)`.
- Steps slide sideways with `Motion.transition(forward ? .trailing : .leading)` inside `withAnimation(Motion.standard)`. After that animation completes, VoiceOver focus moves to the step's title.
- **First launch:** the glass-logo intro `WelcomeGlass` (resource `WelcomeGlass.mp4`) plays once per launch. Its last frame holds for `hold = 0.35` s, then cross-fades into the welcome with `easeInOut(fade = 0.6)`. It doesn't play under Reduce Motion or when it has already played.

**Progress bar (`OnboardingProgress`)**
- 7 capsules, 22×3 each, with `HStack(spacing: 4)`, 13 pt from the top.
- Lit (peach) when `step <= current`, otherwise `unlit`.
- Animates with `Motion.standard`.
- VoiceOver reads "Step N of 7".

**Footer (`OnboardingFooter`)**
- Layout: HStack with spacing 10, trailing-aligned. Padding: horizontal 40, top 10, bottom 22, on the ground colour.
- **Back:** shown from step 2 onward. ⌘[. Help text: "Back to {previous title} (⌘[)".
- **Not the last step:** "Continue" pill, default action.
- **Last step, first run:** "Done" as a text button, with help "Close and leave Lunalyr in the menu bar". Then "Open Settings" as a pill, default action, with help `doneFirstRun`.
- **Last step, shown again later:** a single "Done" pill.
- Back, Done and Open Settings fade in and out with `Motion.quick`.
- **Pill (`OnstagePillStyle`):** SF Pro Expanded 13 semibold, black text on a peach Capsule. Horizontal padding 20, minWidth 112, minHeight 34. Brightness −0.08 while pressed; opacity 0.5 when disabled.
- **Text button:** system 13 medium in ink2 (ink while pressed), horizontal padding 10, minHeight 34.

**Components**
- **`OnstageTabs`:** words on a hairline row. Laid out with `OnstageFlow(spacing: 18, lineSpacing: 8)`. The chosen word is semibold in ink with a peach Capsule underline 2 pt high; the others are ink2. Padding below each word is 5. The row's hairline is 1 pt of `rule`. Selection changes animate with `Motion.quick`.
- **`OnstageTile`:**
  - The picture is clipped to radius 6 (continuous) and outlined with a 1 pt contrast border.
  - When chosen, a peach ring 2 pt wide sits at radius 9 with padding −4.
  - The label is system 11 (semibold when chosen), up to 2 lines, width = tile + 6, VStack spacing 6.
  - Pressed state is opacity 0.6.
- **`OnstageGroup`:** padding h14 / v12; a radius 10 continuous fill of `group`; a 1 pt contrast border.
- **`OnstageDivider`:** a 1 pt rule with vertical padding 10.
- **`OnstageSwitch`:** title in rowTitle, caption in caption/ink2; a `.switch` toggle at `.controlSize(.small)`.
- **`OnstageAsks`:** `Label(text, systemImage: "info.circle")` in caption/ink2.
- **`OnstageLabel`:** UPPERCASED kicker, tracking 1.6.

**Steps, in order, with exact copy (`OnboardingCopy` in `OnboardingFlow.swift`)**

Window title: "Welcome to Lunalyr". Step names, used for VoiceOver: Welcome, Your music, Sound & microphone, Look, Lyrics, Karaoke, Extras & menu bar.

**1. Welcome**
- Clip: `OnboardingWelcome` (mp4 plus a jpg still).
- Kicker: "LUNALYR", in the peach accent, tracking 2.
- Headline at 26: "Every word, right on time."
- Body, maxWidth 440: "Lyrics timed word by word on your desktop, over your wallpaper, a visualiser or the music video. With Sung sweep, each word fills with the cover’s colours as it’s sung."

**2. Your music** (no picture)
- Headline: "Let it see what’s playing".
- Text: `permissionNote` + " It only reads the song and its position, and controls playback only when you use its buttons."
- A group containing:
  - the per-player access list;
  - a divider;
  - a "Follow" row with the player picker (help: "Automatic follows whichever player is playing.");
  - the caption "Choosing one means Lunalyr never sends the other anything."
- `asksOnContinue` note.
- Two notes side by side, spacing 24:
  - "Other players";
  - "From iPhone or iPad": "Songs AirPlayed to this Mac, and apps in Control Center, get lyrics too while Player is Automatic."

**3. Sound & microphone** (new in 2.3)
- Clip: `OnboardingKaraokeStage`, focused at `UnitPoint(x: 0.3, y: 0.3)` (the pitch strip).
- Headline: "Let it hear the music".
- Text: "Two more things macOS asks about, both for features you can leave off. Audio stays on this Mac and is never recorded or uploaded."
- A group with two rows:
  - "System audio": "What this Mac plays, for the visualisers and Karaoke’s Pitch score."
  - "Microphone": "For Karaoke: scoring your singing, and Hear mics."
- Each row has "Allow Access…" (help: "macOS asks whether Lunalyr may use the {title}") or "Open Privacy Settings".
- Microphone states:
  - "Allowed." (`checkmark.circle.fill`)
  - "Not allowed. Turn it on in Privacy & Security › Microphone." (`xmark.octagon.fill`)
  - "macOS hasn’t asked yet. Allow Access asks now." (`questionmark.circle.fill`)
- System audio states:
  - "Allowed." (`checkmark.circle.fill`)
  - "Asked. If you didn’t allow it, turn it on in Privacy & Security › System Audio Recording Only." (`checkmark.circle`)
  - "macOS hasn’t asked yet. Allow Access asks now." (`questionmark.circle.fill`)
- Asks line: "macOS asks about {list} when you continue."
- Caption: "System audio is heard only for a visualiser wallpaper, Karaoke’s Pitch score, and learning tunes from your music app, which the Karaoke page can turn off. The microphone is heard only while Karaoke scores or Hear mics is on."
- Continue on this step calls `soundAccess.askUndecided()`. Source: `OnboardingSoundAccess.swift`.

**4. Look** (no picture)
- A live `LookPreview` with height 224 and top padding −6.
- Headline at 20: "Your look". To its right, tabs: Wallpaper / Layout / Typeface / Video.
- Part switches cross-fade (`.opacity`, `Motion.quick`).
- **Wallpaper:** tiles 56×35, spacing 8.
  - Import messages: "Importing…", "Couldn’t import that file. {message}".
  - Button: "Choose Another Image or Video…".
- **Layout:** tiles 80×50, spacing 12.
  - The first tile is Custom Mix: an SF Symbol `shuffle`, 17 semibold, on white α 0.07.
  - Then a "+N" box 48×50 (SF Pro Expanded 13 semibold, radius 6, white α 0.07), with help "{N} more in Settings".
  - Caption: the layout's `detail`, or "Custom Mix picks a layout to suit each song."
- **Typeface:** tiles 76×48. Sample text "Static on / the radio," at 14 in that face.
  - Caption: "The lyrics are set in it on the desktop and in the floating lyrics. All of it stays in Settings › Look."
- **Video:**
  - Switch "Play music videos as the wallpaper", caption "Muted, behind the lyrics. Videos in your Music library come first and need nothing sent. Songs without one show the look you picked."
  - Then "Search YouTube for videos" and "Framing".

**5. Lyrics**
- Clip: `OnboardingReadings` (aspect 960/620).
- Headline: "Read along", beside the small text "Synced for each song, with readings and translations under the line." (HStack, spacing 20).
- Grid (h24 / v14):
  - "Where they come from": "From Music’s own lyrics on this Mac and services such as LRCLIB, which receive only the song’s title, artist, album and length."
  - "Early or late?" with the shortcut labels; defaults "⌃⌥⌘[" / "⌃⌥⌘]".
  - "Readings": "How Japanese, Korean and Chinese lyrics sound, under the line or in its place." Then tabs from `RomanizationOptions.Display`, spacing 14.
  - Switch "Show translations", caption "When the lyrics include one, as bilingual LRC files do. Lyrics are never sent anywhere to be translated."
  - On macOS 15 and later, the machine-translation switch, caption "With Apple’s Translation, on this Mac."

**6. Karaoke**
- Clip: `OnboardingKaraokeStage` or `OnboardingKaraokeNeon`, chosen by tabs for `[.stage, .neon]`. The tabs only swap the clip; they set nothing.
- Headline: "Karaoke night".
- Text: "Switch Karaoke on in the menu bar and the lyrics go full screen on your TV or second display. Pick your mics to be scored; Hear mics and the Cheer pad are in Karaoke Controls."
- Small text: "Also {other look titles}, in the karaoke panel."
- `Label(..., systemImage: "airplayaudio")`: "From iPhone or iPad? Turn on Sing in Apple Music and AirPlay the song to this Mac."
- **New since TB198:** a Learn tunes switch, titled `KaraokeMelodiesCopy.learn`, with the caption "So Karaoke can show a song’s notes ahead. It hears only your music app and keeps notes, never sound: about 50 MB for a thousand songs." It is on by default.

**7. Extras & menu bar** (no picture)
- Headline: "Encore".
- Text: "Lunalyr lives in the menu bar, with no Dock icon. If the notch hides it, open Lunalyr from Applications."
- **Left column**, under the label "EXTRAS":
  - Switches:
    - "Desktop player" / "Appears when the pointer rests on the desktop."
    - "Floating lyrics" / "Lyrics over your apps: the menu bar’s Floating."
    - "Global shortcuts" / "Off by default. The keys are in Settings › General."
  - Discord block:
    - Title "Discord status", beside a picture 168×34.
    - Tabs: "Off" plus the `DiscordStatusChoice` titles, spacing 12.
    - Caption: "Talks only to the Discord app on this Mac."
  - Note "Lyric cards": "Open Lyric Card… in the menu bar makes a picture of the line to share."
- **Right column**, width 176, under the label "MENU BAR":
  - Still `OnboardingMenuPanel.jpg` at 138×230, radius 9, 1 pt rule border.
  - Switches "Line in menu bar" and "Launch at login".
  - Then "Every feature:" followed by a link button "Lunalyr Guide" (`GuideLinkStyle`), with help "Opens the guide beside the welcome. It’s in the menu-bar panel any time."

**Revision (`OnboardingRevision.swift`)**
- `current = 3`, `key = "custom.onboarding.revision"`.
  - Revision 2 was the 2.3 onboarding.
  - Revision 3 (TB198) was "learning tunes while listening, which is on unless turned off".
- `decide(hasOnboarded:seen:)` returns `.firstRun`, `.afterUpdate` (shown once; finishing just closes) or `.nothing`.

**Bundled media**
- In `Sources/Resources/Onboarding/`:
  - `OnboardingWelcome.mp4/.jpg`
  - `OnboardingKaraokeStage.mp4/.jpg`
  - `OnboardingKaraokeNeon.mp4/.jpg`
  - `OnboardingMenuPanel.jpg`
  - `OnboardingLayout-<composition>.jpg` for cutout, echo, fable, hinge, mosaic, portal, scattered, spoken, textMessages and torque, plus `book` and `road`, which were added in TB201/202.
- The same folder also has `OnboardingReadings.mp4/.jpg`, which didn't change since TB179.
- The glass-logo intro is `Sources/Resources/WelcomeGlass.mp4`.
- The old `OnboardingHero` and `OnboardingFloating` media were deleted.

---

### B3. Lunalyr Guide (`Sources/UI/Guide/`)

New in TB192. It is optional and never opens by itself.

**Entry points**
- The menu-bar panel's footer row "Lunalyr Guide" ⌘? (B4).
- Help menu.
- Settings › General: "Every feature, explained" with the button "Lunalyr Guide…" (B5).
- The welcome's last step.

**Window (`GuideWindow.swift`)**
- Title "Lunalyr Guide".
- Style mask: `[.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]`.
- Transparent title bar, title hidden, `backgroundColor = .black`, `tabbingMode = .disallowed`.
- Frame autosave name: `"custom.guideWindow"`.
- While open, the app switches to the `.regular` activation policy (a Dock icon). On close it returns to `.accessory`, unless another titled window that isn't a panel is still visible.
- It reuses the onboarding look: `OnstageDarkWindow`, `.tint(Onstage.accent)`, and the `Onstage` fonts and colours.

**`GuideLayout` (`GuideView.swift`)**

| Name | Value |
|---|---|
| window | 940×660 |
| minimum | 820×560 |
| sidebar | 228 |
| side | 44 |
| measure (text column max) | 620 |
| titleBar | 52 |
| heroMax | 430 |

**Sidebar**
- Background white α 0.025, with a 1 pt `rule` divider to its right.
- Title "Lunalyr Guide" in `Onstage.title(15)`, with padding h18 and top 52.
- Search field: SF Symbol `magnifyingglass` at 11 medium, text in `Onstage.small`, clear button `xmark.circle.fill`. Padding h9, height 28, radius 7 continuous, fill `group`, 1 pt rule border.
- No matches: "No page mentions “{query}”."
- Section labels are `OnstageLabel`, with padding h18 / top 14 / bottom 4.
- Rows: system 13 (semibold when chosen), minHeight 26, leading 18. The chosen row shows a peach Capsule 3×16 at leading 7.

**Page**
- Hero height is aspect-fit, up to 430.
- Title in `Onstage.title(28)`, then the lede.
- Padding: top `titleBar + 8` when there is no hero, otherwise 26; bottom 40.
- **"Next" link:** kicker label, then the topic title in `Onstage.title(15)` in peach, then `arrow.right` at 12 semibold in peach, above a 1 pt rule.
- **Tip:** `lightbulb` in peach.
- **Code block:** monospaced 12; padding h12 / v10; radius 8 fill black α 0.45; 1 pt rule border.
- **Key caps:** rounded design 12 medium; min 22×22; radius 5 fill white α 0.09.
- **Pictures:** radius 8 by default, 10 when beside text, 7 for layout thumbnails.
- **FAQ rows:** expand with `chevron.right`, animated with `Motion.quick`.
- **"place" rows:** `arrow.turn.down.right` at 11 semibold.
- **Link titles:**
  - "Open in Settings"
  - "Open System Settings"
  - "Open Karaoke Controls"
  - "Open the releases page"
  - "Report a bug"

**Sections and pages, in order (`GuideContent.swift`).** The ledes are quoted verbatim.

| Section | Page | Hero | Lede |
|---|---|---|---|
| Start here | Welcome to Lunalyr | clip welcome | "Play a song and Lunalyr puts its lyrics on your desktop, lighting each word as it is sung. Turn on Karaoke and the same Mac runs a sing-along night on your TV." |
| | Install and first launch | app icon (136×136) | "Lunalyr runs on macOS 14 Sonoma or later. Installing takes a minute; the first launch needs one extra click." |
| On your desktop | Layouts | — | "{count} ways to set the words, from calm to playful. Every layout works with every background." |
| | Text messages | still `GuideChatScreen` | "Text messages turns the lyrics into a chat thread, with typing dots and emoji reactions." |
| | How the words move | layout fable | "Every word is timed. How it arrives, what colour it turns and how it moves are yours to choose." |
| | Opening titles | — | "A new song opens like a music video: its title, artist and cover, set on the wallpaper before the first line." |
| | Backgrounds | clip karaokeStage | "Choose what sits behind the lyrics, separately for each monitor." |
| | Readings and translation | clip readings | "Lyrics in Japanese, Chinese or Korean can show how they’re read, and any song can show a translation." |
| Karaoke | Karaoke mode | clip karaokeStage; beside it `GuideMenuKaraoke` 200×398 | "Lunalyr turns into a karaoke machine for a TV or second display, with a countdown into every verse." |
| | Scoring and Karaoke Controls | clip karaokeNeon; picture `GuideKaraokeControls` 960:720 | "Score each singer, hear the mics through the Mac and keep the night in one window." |
| | Sing from your iPhone | — | "Karaoke follows AirPlay, so anyone can queue songs from Music on their phone." |
| Around your Mac | The menu-bar panel | — | "Click the crescent in the menu bar. Everything you change often is one click away." |
| | Floating lyrics | — | "Show the lyrics over your apps instead of on the desktop, for when your windows cover the wallpaper." |
| | The desktop player | still `GuidePlayer` | "A player on your desktop, under your windows, with search and the queue." |
| | Lyric cards | beside `GuideLyricCard` 300×303 | "Turn the line you’re hearing into a picture or a short clip in the song’s colours, ready to share." |
| | Discord and listening along | the Discord status picture | "Show friends what you’re singing, and let them listen with you." |
| | Keyboard shortcuts | — | "Show or hide the lyrics, nudge the timing and switch layouts without opening anything." |
| Lyrics and players | Where lyrics come from | — | "{N} lyric services, asked together. The best-timed lyrics win." |
| | Music apps | — | "Lunalyr follows the apps you already use." |
| Help | Accessibility | — | "Lunalyr follows the accessibility settings you already have." |
| | Permissions and privacy | — | "What Lunalyr may ask for, why, and what never leaves your Mac." |
| | Updating and uninstalling | — | "Lunalyr updates itself when you say so, and leaves nothing behind when you remove it." |
| | FAQ and troubleshooting | — | "Answers to what people ask most. Click a question to open it." |

- Short sidebar names that differ from the page title: "Welcome", "Scoring and controls", "Discord and listen along", "Shortcuts".
- **Stills:** `Sources/Resources/Guide/` holds `GuideChatScreen.jpg`, `GuideKaraokeControls.jpg`, `GuideLyricCard.jpg`, `GuideMenuKaraoke.jpg` and `GuidePlayer.jpg`.
- **Port note:** the Guide's text describes Mac features: Settings paths, macOS permissions and the menu-bar crescent. Windows needs its own copy of these strings.

---

### B4. Menu-bar panel (changed since TB179)

Files: `Sources/UI/MenuBarView.swift`, `Sources/UI/MenuBar/MenuBarFooter.swift`, `MenuBarWallpaperControls.swift`, `MenuPanelKit.swift`.

**`MenuPanel` constants (unchanged)**

| Name | Value |
|---|---|
| rowHeight | 24 |
| inset | 14 |
| verticalPadding | 6 |
| cornerRadius | 12 |
| rowFont | system 13 |
| labelFont | system 12 semibold |
| miniHeight | 20 |

The panel's width is still 364.

**Footer rows**, in order. Each is a `MenuPanelRow` with its key at the trailing edge.
1. "Lunalyr Guide", value "⌘?". `.keyboardShortcut("?", modifiers: .command)`. Help: "Every feature, explained: layouts, Karaoke, readings, shortcuts and help". **New in TB192.**
2. Settings…, value "⌘,".
3. "Check for Updates…"
4. "Quit Lunalyr", value "⌘Q".

**Body structure**
- **Karaoke off** (as before): `MenuBarLyricTiming` and `MenuBarWallpaperControls`, then `MenuBarToggles` and `MenuBarDiscordToggle`, a separator, `MenuBarPlayerRow` and `MenuBarLyricCardRow`. When listen-along is available, a separator and `MenuBarListenAlong` follow (a separator was added before it).
- **Karaoke on:** the middle of the panel is replaced by `MenuBarKaraokePanel` (in `Sources/UI/MenuBar/MenuBarKaraoke.swift`; see the Karaoke part of this spec).

**Toggles row**
- "Hide lyrics" is no longer shown while Karaoke is on. The comment says the karaoke screen *is* the lyrics, and mirroring's banner still offers "Show Anyway".
- Its states and hints are unchanged:
  - "Lyrics hidden while mirroring" / "Lyrics hidden"
  - "Hides the lyrics on every wallpaper"
  - "Shows the lyrics on every display until mirroring ends"
  - "Shows the lyrics again"
- The Karaoke tile is now `MenuBarKaraokeSwitch()`, which isn't shown inside the karaoke panel (`karaokePanel` flag).
- The "Player ›" submenu was moved into a reusable `MenuBarPlayerChoiceRow`. Its title is "Player", the value is the choice's title, and its help is "Which music player Lunalyr follows".

**Other rows, unchanged** (listed for reference)
- "Lyric timing" with `arrow.counterclockwise`
- Tap-to-sync and "Undo tap to sync"
- "Layout ›"
- "Video timing"
- "Search YouTube…" and "Open video on YouTube"
- Quick toggles "Pause" and "Floating"
- "Edit position…" / "Done placing lyrics"

**`MenuPanelMenuItem` additions** (for the Microphones submenu)
- `badge: String?`, shown as `NSMenuItemBadge`, e.g. "Mic 2".
- `greyed`: the title is drawn in `secondaryLabelColor` while still selectable, for an unplugged picked mic.
- `header(_:id:)`: a disabled item with the id prefix `"menu.header."`, rendered as `NSMenuItem.sectionHeader(title:)`.

---

### B5. Settings page UI changes since TB179

| Where | Change (exact strings) |
|---|---|
| Animation › Instrumental breaks (`Sources/Settings/Pages/AnimationPage.swift`) | The toggle "Show a glowing orb during instrumental breaks" became **"Show typing dots during instrumental breaks"** (key `custom.showInterludes`). The **"Orb style"** picker and its live 64×64 `OrbStylePreview` were **removed** (TB198, d41c2ee9). |
| Animation › new section **"Text messages"** | Shown when the layout is Text messages or Custom Mix (`automatic`). It holds a checkbox (`StudioCheckboxStyle`) **"Picture cards"** (`MessageCard.settingKey` = `custom.messageCards`). Caption: "A line about a place, the rain, a call and so on arrives with a picture. Views from above come from Apple Maps, which is sent only the spot to show." |
| General | `LabeledContent("Every feature, explained")` with the button **"Lunalyr Guide…"** (`.controlSize(.small)`). Help: "Open the guide: layouts, Karaoke, readings, shortcuts, permissions and help". |
| General › On screen (`Sources/Desktop/DesktopOptions.swift`, `DesktopInteractionRows`) | Toggle **"Hide the menu bar when no windows are open"** (key `custom.menuBarHiddenOnBareDesktop`). Caption: "Move the pointer to the top edge to bring it back." The "more" text is quoted in full below this table. |
| Extras (`Sources/Settings/LyricExtrasInspector.swift`) | The Hide lyrics control is `.disabled(extras.karaoke)`, with help `LunalyrExtras.karaokeKeepsLyrics`. |
| Timing (`Sources/Settings/Pages/TimingPage.swift`) | Captions now say "dots" instead of "orb": "…With Show typing dots during instrumental breaks on (Animation), a long gap after a line is shown as an instrumental break…"; "The dots are off, so this changes only QQ Music’s lyrics…". |
| About | The line crediting thinking-orbs (MIT) was removed. |
| Search keywords (`SettingsPage.swift`, `SettingsCatalogue.swift`) | "orb" became "dots". The catalogue gained entries for the karaoke keys (`custom.karaoke.*`), Picture cards, Hide the menu bar and "Lunalyr Guide…". |
| `EntranceSupport.swift` | Road joins Hinge, Portal and Mosaic as layouts that never read the entrance setting. Text messages and Book are listed as layouts that skip no entrance and draw none ("Book prints its words on the page and moves only its highlighter"). |
| `SettingsWindow.swift` | Closing Settings returns the app to `.accessory` only if no other window (for example Karaoke Controls) is open (`OnboardingWindowController.anotherWindowIsOpen(besides:)`). |

The "more" text for Hide the menu bar, verbatim: "On each display with no app windows open, the wallpaper runs to the top of the screen. The menu bar comes back while the pointer or an open menu is there, and as soon as an app window opens. The microphone, camera and screen recording dots are hidden with it. Over music videos, Wavefield Original, Wavecore, Light 3D and Karaoke’s own backgrounds the top is black, fading into the picture. Your wallpaper keeps the menu bar."

---

### B6. Road (`Sources/UI/StageLayouts/RoadLayout.swift`, `RoadLayer.swift`)

New in TB201; the trails were spaced out in TB202.
- **Title:** "Road".
- **Detail:** "Each word rushes up the road and lands big; earlier words slide back towards the horizon."
- **Group:** Bold (`.echo, .hinge, .torque, .road`). It is opt-in in Custom Mix rotation (`LyricLayoutRotation.optIn` = `[.textMessages, .road, .book]`; `ShippedDefaults` gives `"road": 0`).
- **Stage traits:** `fillsStage` and `carriesStage`. Its title transition is `.fade`. It ignores the entrance setting.

**Concept.** Words rush up from below the stage trailing headlight streaks and land big at the front, with a light pool under them. Earlier words recede towards a vanishing point and about 4–5 stay visible. A held word creeps forward. At a line change, the old line steps back and "crests" away. Every word is a flat billboard (scale and offset only, no 3D rotation), and everything is a pure function of song time.

**`RoadGeometry`**

| Constant | Value | Meaning |
|---|---|---|
| `horizonShare` | 0.34 | Horizon (vanishing point) at 34 % of the stage height. On a 72 %-tall centred stage that is about 38 % down the screen. |
| `frontShare` | 0.82 | Front line at 82 % of the stage height |
| `halfRoadShare` | 0.46 | Half the road's width as a share of the stage width |
| `depthRatio` | 1.6 | `scale(slot) = pow(1.6, -slot)` |
| `arrivalSlot` | -1.5 | A rush starts 1.5 steps in front of the front line |
| `rush` | 0.46 s | Rush time, divided by `lineSpeed` (capped at 3) |
| `heldCreep` | 0.16 steps | How far a held word creeps forward |
| `crestRun` | 2.6 steps | How far a line runs on over the crest |
| `crestTime` | 0.55 s | |
| `crestDelay` | 0.12 s | |
| `clearSlots` / `visibleSlots` | 3.4 / 4.8 | Fog: fully visible up to 3.4, gone by 4.8 (smoothstep) |
| `descent` | 0.24 | Of the word size |
| `laneShare` | 0.5 | |
| `duetSpread` | 0.35 | |
| `lateralReach` | 0.1...0.5 | Half-road widths. Function words get ×0.55. |
| `wordSurge` / `crestSurge` | 0.22 / 0.9 | |
| `streakGap` | 0.9 | Word sizes between streaks |

**Formulas (quoted)**
- Projection:
  ```swift
  CGPoint(x: frame.centre + CGFloat(across) * frame.halfRoad * k,
          y: frame.horizon + (frame.front - frame.horizon) * k)   // k = scale(slot)
  ```
- Arrival ease: quartic ease-out, no overshoot.
  ```swift
  let p = min(1, age / (rush / min(3, max(1, speed)))); let u = 1 - p; return 1 - u*u*u*u
  ```
- Lateral placement: a zig-zag. The side flips when `hash(seed, index*3+1) > 0.22`. The seed is per line, so seeking redraws the same picture.
- Widest word: `min(stage.width * 0.86, stage.width - 2*|across|*halfRoad)`.
- Road travel:
  ```swift
  cruise(energy) * time + Σ wordSurge*smoothstep((t-onset)/0.32) + Σ crestSurge*smoothstep((t-crest)/crestTime)
  // cruise = 1.1 + 1.6 * energy
  ```
- Crest lift: `sin²` over `crestTime * 1.6`, capped so that `min(1, lift) * 0.035` of the stage height.
- A word's own fade-in is `smoothstep(own / 0.35)`. Its streak is `pow(1 - own, 0.7) * smoothstep(own / 0.08)`.

**Word sizes by role** (`roadSize`): focal `unit * 2.5`, content `unit * 2.1`, function `unit * 1.55`.

**Word drawing**
- Shadow: `.lyricShadow(0.24, radius: max(3, size * 0.05), y: size * 0.02)`; scaled with anchor `.bottom`.
- The resting colour is the settled colour at opacity 0.86. A duet word's resting colour is its tint at 0.8.
- Supports the Sung sweep, tiles (highlight cards), action words and readings (gap `size * 0.04`).

**Duets**
- The main singer's lane is −1 (left), the duet singer's +1 (right), both or none 0. Placement is `lane * 0.5 + lateral * 0.35`.
- The second singer is drawn in a soft peach: `Color(.sRGB, red: 1.0, green: 0.80, blue: 0.70, opacity: 1)`. Only colour and side change; there are no name chips.
- The part arrives through the environment value `lyricLinePart`, which `LyricLayer.renderLyricLine` sets.

**Headlight streaks** (`RoadWordLight.lanes`)
- 2–4 beams, inset 10 % from each side, at least 0.9 word sizes apart.
- Two passes:
  - a blurred pass: `blur(radius: size * 0.06)`, thickness `size * 0.11`, strength 0.45;
  - a sharp pass: thickness `size * 0.022`, strength 0.9.
- Each beam's wobble is `0.55 + 0.45 * |sin(i * 2.3 + 0.7)|`.
- The light pool is a radial gradient squashed vertically ×0.16, with radius `width * 0.48` and stops at α 0.16 (0) and 0.06 (0.45).

**Line hand-over** (`Sources/UI/LyricPhraseRuns.swift`)
```swift
static func roadHandover(_ hand: StageCarry.Hand) -> Double { max(hand.boundary.nextOnset - lead, hand.laterStart) }
static let roadHandoverSpan = RoadGeometry.rush + RoadGeometry.crestDelay + RoadGeometry.crestTime
```

**Markings** (`RoadLayer.swift`, `RoadMarkings`)
- Options: `none` (default), `stars`, `lanes`. Key: `"custom.roadMarkings"`. **There's no Settings control for it.**
- Reach: `reach 1.19` of the stage height, `sideReach 0.125` of its width.
- Lanes: `dashLength 0.42` of a road unit.
- Stars: `starCount 240`, `starPace 1.6`, `starLength 0.9`.
- Frame rate stays "active" for Road only while markings are on.

**Reduce Motion:** `roadOwnsReduceMotion = false`, so Road uses the shared step dissolve.

**Release-compiler workaround** (`Sources/UI/StageLyricStyles.swift`):
```swift
// Erased: one more concrete branch here made the Release optimizer
// crash (Swift 6.4.2, "non-terminating conformance substitution").
case .road: AnyView(roadBody(runs: runs, shown: shown))
```

---

### B7. Book (`Sources/UI/StageLayouts/BookLayout.swift`, `BookLanguages.swift`)

New in TB201. TB202 and TB203 reworked it.
- **Title:** "Book".
- **Detail:** "A close-up of a book page: each line set in the prose, highlighted as it is sung."
- **Group:** Calm (`.scattered, .spoken, .book`). It is opt-in in rotation.
- **How it's drawn:** `LyricLayerView` draws `BookPageView` over the whole lyric layer instead of `currentLine`. The settings preview draws a single-line version (`Sources/UI/LyricComposition.swift`).

**Concept** (from the file header): "The lyrics as lines in an endless wall of print… each lyric line is set inside that prose, and as it is sung a highlighter swipes over its words… The camera is held by hand and, at each new line, whips several screens across the wall to where the next lyric sits. Sung lines stay highlighted." Everything is a pure function of the lines and the time.

**Typesetting (`BookMetrics`)**
- Face `"IowanOldStyle-Roman"`, italic `"IowanOldStyle-Italic"`. New York is the fallback if Iowan is missing.
- `column` 33 em, `leading` 1.42, `indent` 1.5, `margin` 7, `head` 6, `foot` 8.
- CJK and Korean leading is raised to at least 1.62.
- Ink box: `inkTop 0.78`, `inkBottom 0.26` em.
- The prose is written for Lunalyr (`BookProse.bridges`, `.leads`) and isn't copied from any book. It is translated per language in `BookLanguages.swift`.

**Languages (`BookLanguage`)**
- Detected from the song: kana means Japanese; hangul or han means Korean or Chinese; otherwise `NLLanguageRecognizer`.
- Languages: english, spanish, french, german, portuguese, japanese, simplifiedChinese, traditionalChinese, korean.

| Language | Face |
|---|---|
| ja | `"HiraMinProN-W3"` |
| zh-Hans | `"STSongti-SC-Regular"` |
| zh-Hant | `"STSongti-TC-Regular"` |
| ko | `"AppleMyungjo"` |
| Latin languages | Iowan (above) |

- CJK and Korean have no italic: the regular face is used.
- Japanese and Chinese are unspaced. They are set in character units with kinsoku, justified, with a hanging stop.
- The quote marks after a lead are 」 for Japanese, ” for Simplified Chinese and 」 for Traditional Chinese.

**Framing (`BookCamera.Framing.automatic`)**
- `stage.width < 1000 || stage.height < 560` selects `.paragraph`; anything larger is `.closeUp`.
- Type size:
  - closeUp: `min(stage.width / 25, stage.height / 14.2) * scale`
  - paragraph: `stage.width * 0.84 / column * min(scale, 1.2)`
- The user's lyric scale is clamped to 0.7–1.5.
- A long lyric fits 76 % of the view's width and 42 % of its height (zoom ≥ 0.3).

**Wall (`BookWall`)**
- Jumps between lyrics:
  - (±2 chunks, rows −30…30 step 3);
  - (±3 chunks, rows −20…20 step 4);
  - (0, ±40…70 rows step 6).
- `distance` 55...140 em between lyrics (2–5 screens).
- `reach` 4: past 4 chunks from the middle, jumps head back towards chunk 0.
- **Fast lines:**
  - `follow = 2.2` s: a line that starts within 2.2 s of the last is set 2–5 rows under it, the pair less than `together = 21.0` em across.
  - Moves to such lines: `quick = 2.2`, `quickest = 0.45`, `landing = 0.12`.
  - A move is quickened only if the target is within `near = 16.0` em: span = `max(0.45, min(1.6, Δstart * 0.5, start + 0.12 − previous.end))`.

**Camera (`BookCamera`)**

| Constant | Value |
|---|---|
| focusHeight | 0.46 (the sung line at 46 % of the stage height) |
| move | 1.6 s |
| lead | 0.9 s |
| overshoot | 6.0 em (one swing past the line, however far it came) |
| settle | 5.0 /s (critically damped back, no second swing) |
| damping (ζ) | 0.42 |
| omega | 7.0 rad/s |
| peak | `π / (ω√(1−ζ²))` |
| pullLead / pull | 0.35 / 0.5 s (focus pull) |

- Spring:
  ```swift
  1 - exp(-ζωt)·(cos(ω_d t) + ζ/√(1−ζ²)·sin(ω_d t))
  // plus (1 - spring(move)) * smoothstep(x) so it lands exactly at 1
  ```
- Zoom dip during a long move: `min(0.34, 0.0028 * distance) * 4p(1−p)`.
- **Hand-held sway (`hand(time, shake)`), quoted:**
  ```swift
  x: shake * (0.8*wander(t*0.11,1) + 0.4*wander(t*0.7,2) + 0.07*wander(t*1.9,3))
  y: shake * (0.5*wander(t*0.09,4) + 0.26*wander(t*0.75,5) + 0.05*wander(t*2.1,6))
  zoom: 1 + shake*0.02*wander(t*0.06,7)
  roll: shake * (0.5*wander(t*0.07,8) + 0.1*wander(t*0.9,9))   // degrees
  ```
  `wander` is seeded Catmull-Rom noise in −1…1. Focus also wanders: `+0.05 * wander(time*0.21, 10)`.
- The whole picture moves as **one** `transformEffect` (`BookCamera.frame`: scale, shift, roll about one point). Moving it with separate `scale`, `offset` and `rotation` modifiers pixel-snapped and jittered.
- **Breaks (`Roam`):** in a rest of at least `restGap = max(LyricPhraseRuns.breakGap, 3.2)` s, the camera drifts over the prose: `pace 4.0` em/s, `ease 1.2` s, `sway 5.0` em, `lean 24.0` em, `pullBack 0.05`. Reduce Motion holds on the last line. While roaming, Book is drawn at the active frame rate (`BookPage.roams`).
- Rests also come before the first line and after the last. They appear only in close-up framing.

**`BookLook` defaults**

| Field | Value |
|---|---|
| pastels | `BookHighlight.palette` |
| softness | 0.03 |
| near | 1.3 |
| softest | 0.22 |
| focusBand | 0.45 |
| tilt | 12 (degrees the page leans back) |
| shake | 1 |

`BookPageView.actionShare = 0.6`: action words play at 60 % strength on the page.

**Highlighter (`BookHighlight`)**
- `overhang 0.14` em; pen `lift 0.45` s; `restart 0.16` em.
- Progress follows Sung sweep timing, at an even pace across each word.
- **Palette** (OKLab: l, chroma, hue in radians; clipped):
  - yellow (0.94, 0.135, 1.78)
  - (0.87, 0.12, 0.95)
  - (0.85, 0.1, 6.05)
  - (0.9, 0.12, 2.45)
  - (0.87, 0.085, 3.85)
  - (0.85, 0.085, 5.15)
- `slots = 6`. `pastels(from: wallpaper)` takes the wallpaper's most colourful hues, softened to highlighters. A grey cover (chroma ≤ 0.035) uses the fixed set. In the app, `BookLook(pastels: cache.bookPastels(palette))`.
- **Per-line mark:** the colour slot comes from FNV-1a of the line's lowercased text plus a seed, so a returning chorus keeps its colour. It is never the same slot as the line before.
- **Mark kind:**
  - `roll < 0.62`: band
  - `< 0.84`: low swipe
  - otherwise: pen underline, inked at `OKLab(l: 0.52, chroma: min(0.14, c*1.3), hue)`
  - Sometimes a band is gone over twice.
- **Duets:** all marks are bands. The two singers take the pair of pastels furthest apart. A line sung by both is gone over in both colours (`double`). Colour only; no name chips.
- Backing vocals "(…)" are set in italic at ink strength 0.5 and never swiped (the pen lifts over them).
- **Paragraph framing** uses mode `.word`: only the word being sung is marked, fading out over 0.15 s once the next word starts.

**Ink (`BookInk`, TB202)**
- `soak 0.7` s.
- A word starts inking at `min(start − 0.75, place.start − 0.4 + 0.07*index)`.
- Each word has its own `Fade`, so neighbours differ: `fromLeft, fromRight, fromMiddle, fromEnds, scattered, fromTop, fromBottom`. The choice is `all[(|row|*5 + index*3) % 7]`.
- Letters fade one after another; each letter's share is `max(0.22, min(0.6, 2.4/count))`.
- `fromTop` and `fromBottom` use a LinearGradient mask instead (`sweep`, soft edge 0.35).
- The burnt-paper ink (TB202's 453e1af3) was **scrapped** in c6df7f71, along with its shaders.

**Readings and translations**
- **Readings** (`BookReading`): pencilled under each word in `"Noteworthy-Light"` at `size 0.4` em, `drop 0.58` em below the baseline. When a line can't be split by word, the reading spans the whole line. It inks in letter by letter.
- When readings are shown "in place of the line", the page is composed from the readings instead.
- **Translations** are pencilled above (`PencilNote`: size 0.38, slant −1.2°, pencil `Color(red: 0.33, green: 0.33, blue: 0.36)` at opacity 0.78).

**Credits (colophon)**
- Placed in a cleared wall chunk during the opening rest, or else the last rest. It arrives at 0.3 s.
- The role is set in small caps at `roleSize 0.62`. Gaps: `roleGap 1.0`, `creditGap 2.3`.
- Text strength is 0.62 for roles and 0.9 for names.

**Paper and light**
- `BookPaper.colour` = `Color(red: 0.957, green: 0.932, blue: 0.874)`.
- Scan `BookPaper.jpg` (ambientCG Paper001, CC0; licence in `Sources/Resources/Book/BookPaper-LICENSE.txt`). Its tile is 14 em, `grain 0.22`, sampled mirrored.
- Ink colour: `Color(red: 0.13, green: 0.115, blue: 0.10)`.
- `BookLight`:
  - a multiply radial gradient white → (0.93, 0.92, 0.9) → (0.74, 0.72, 0.7), centred at (0.36 + drift, 0.3) with radius 0.95 × max side;
  - a softLight warm lamp (1, 0.93, 0.82) at α 0.18, centred at (0.3 + drift, 0.2) with radius 0.6 × max side;
  - `drift = 0.03 * sin(2π t / 53)`.
- The paper is drawn outside the lens blur, with the same camera transform.

**Shaders at HEAD** (`Sources/UI/Shaders.metal`). These need an HLSL or WGSL port.
- `wlBookPaper(position, color, origin, scale, scan, tile, strength)`: two fBm cloud layers (`p*0.22` and `p*1.1+9`, the second ×0.6), multiplied as `shade = 1 + clouds*0.055 + grain*strength`.
- `wlBookLens(position, layer, focusY, band, far, near, softest, motion)`: depth of field.
  - The radius grows past `band` at rate `far` above the focus line and `near` below it, capped at `softest`.
  - It returns early when the radius is below 0.35 and the motion below 0.75.
  - 48 golden-angle taps, weighted `exp(-1.6k)`, with the disc rotated by IGN per pixel.
  - The motion smear uses even steps that are the same for every pixel.
  - `BookLens.shutter = 1/60`; longest smear 2.2 em.
- Removed during development and **not** at HEAD: `wlBookFocus`, `wlBookSpread`, `wlBookInk`, and `wlBookScorch`/`wlBookBurnInk`.

**The wallpaper pauses under Book**
- `LyricLayerView` sets `.preference(key: BookCoversWallpaper.self, value: book)`.
- `NowPlayingView` then sets `bookCovers`, which pauses the backgrounds (`backgroundPaused = renderingPaused || bookCovers`), sets their opacity to 0 and fills with `BookPaper.colour`, animated `.easeInOut(duration: 0.6)` (`backingFadeDuration`).
- The lyrics keep their own clock.
- **Port note:** stop the wallpaper render (shader, video or WebView) while Book shows. Don't just cover it.

---

### B8. Sung sweep, word actions, title card, CJK preview

**Sung sweep cover colours** (`Sources/UI/LyricColour.swift`, TB182)
- Description: "Grey lyrics fill with two close colours from the cover as each word or line is sung. Unsynced lyrics are white."
- `sweepPair(colours)`:
  - Returns nil when fewer than a third of the samples have chroma ≥ 0.035.
  - Otherwise `main` is the coloured sample with the most samples within 0.5 rad of its hue (ties go to the higher chroma).
  - Its partner is the nearest hue between 0.1 and 0.7 rad away. If there is none: `OKLab(l: min(0.95, main.l + 0.06), chroma: main.chroma * 0.9, hue: main.hue + 0.3)`.
- Pastel:
  ```swift
  sweepPastel(c) = OKLab(l: min(0.88, max(0.8, c.l)), chroma: min(0.065, max(0.05, c.chroma)), hue: c.hue)
  // sweepPastelChroma = 0.065
  ```
- A black-and-white cover sweeps to a faint blue: `(OKLab(l: 0.9, chroma: 0.04, hue: 4.3), OKLab(l: 0.87, chroma: 0.05, hue: 4.55))`.
- Each word fills with its place on the line between the two stops (2 stops). With Pastel on it uses `sweepStops`, otherwise `sweepRawStops`. Colours are kept readable with `keepingColour: true`.
- `ink.orb` was renamed `ink.interludeDots` (`InterludeDots.stops`), because the orbs were removed in TB198.

**Word actions**
- **Sunlight was removed** in TB196 (fbce9a69). The owner said it "looked generated". Its trigger words in every language, its cue and its glyph renderer are gone. "sun" and "sunshine" no longer trigger anything.
- **Moonlight** moved into its own file, `Sources/UI/WordActions/WordActionMoonlight.swift`. Its behaviour was approved on 23 Nov.
  ```swift
  moonSweep(t) = -0.35 + 1.75 * ss5((t - 0.06) / 1.05)
  moonLit(t, D) = ss5(t / 0.5) * (1 - ss5((t - (D - 0.8)) / 0.75))
  moonTint  = (0.80, 0.88, 1.0)
  moonSheen = (0.95, 0.98, 1.0)
  ```
  - Pose: `cool = 0.3*A*lit`, `glow = 0.3*lit*A`, `dy = -0.03*A*lit`, scale `1 + 0.025*A*lit` (anchorY 1).
  - Glyph:
    - Wash behind the sheen: `min(0.65, 0.62*passed*lit*A)`, where `passed = ss((sweep - along)/0.3)`.
    - Sheen band: `max(size*0.45, width*0.16)`, slanted `band*0.45` (mirrored for right-to-left words).
    - Gradient stops: 0 / 0.55 / 1 / 0.55 / 0 at 0, 0.35, 0.5, 0.65 and 1.
    - Sheen alpha: `min(0.97, 0.97*A*ss(lit/0.4))`.
  - Duration: `max(2.0, h + 1.0)`.
- **Stretch in unspaced scripts** (TB196, `WordAccents.swift`):
  ```swift
  static func share(of action: WordAction, in text: String) -> Double {
      guard action == .stretch, LyricRuns.writtenWithoutSpaces(text) else { return 1 }
      return min(1, 3 / Double(max(1, text.filter { !$0.isWhitespace }.count)))
  }
  ```
  It multiplies the action's strength (`steady = strength * share * …`).

**Next-word preview for CJK and Thai runs** (TB196, 9f862590, `Sources/UI/WordPresentation.swift`)
- A run of a script written without spaces used to count as a phrase, so it had no "Show next word" preview in Text messages, Spoken or Cutout. Its reading had no preview either.
- New parameter `inRuns: Bool`. A word is previewed if `LyricRuns.isPreviewWord(word.text) || (inRuns && LyricRuns.writtenWithoutSpaces(word.text))`.
- Reading shares now follow their syllable's opacity exactly: faint while previewed, then up with it (`LyricTypography.swift`).

**Opening title card** (`Sources/UI/OpeningTitle.swift`, TB192)
- `shadesCorner(karaoke:)` returns `!karaoke`: there's no dark corner shade behind the title card in Karaoke ("the black shade at the bottom is not useful").
- The card's words keep their own shadow.

**Not covered in this part:** Text messages, chat screen, message cards, `MenuBarStrip`, `InterludeDots` and the Karaoke surfaces. See the other part of this spec.
