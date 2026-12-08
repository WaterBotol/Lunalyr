# Text messages and the chat screen (Mac Test Builds 180–203)

Text messages (`textMessages`) is the Mac's own layout, ported as it is: the lyrics as a chat thread. Each sung line is
a bubble that shows whole, then fills with its words as they are sung. Backing vocals answer as replies. Reactions,
readings and translations ride on the bubbles. The song's credits reply among them, and a typing bubble fills long
gaps. It is opt-in in the layout rotation: Custom Mix leaves it out until its count is raised.

| Part | Mac | Windows |
|---|---|---|
| The thread's model: messages, replies, reactions, sides, typing, the dock's geometry | `TextThread` (TextMessagesLayout.swift) | `Lunalyr.Core.Compositions.TextThread` |
| Drawing the thread | `TextThreadView`, `ThreadBubbleView`, `ReactionFlightView`, `ThreadWordView`, `ThreadAvatar` | `TextThreadPainter` (`src/Lunalyr.Render/Compositions/Stage/`) |
| The lyric layer | `LyricLayer.textThread` (LyricLayerView.swift) | `TextMessagesLayer`, `TextMessagesFactory` |
| The chat screen's layout and words | `ChatScreen` (ChatScreen.swift) | `ChatScreenLayout`, `ChatChromeGeometry`, `RecentlyPlayed` (Core) |
| Its state and when it shows | `ChatScreenState`, `ChatScreen.shows(display:)` | `Lunalyr.Shell.ChatScreen.ChatScreenState`, `AppController.Chat` |
| The sidebar and header | `ChatChrome`, `ChatSidebar`, `ChatHeader` (ChatScreenView.swift) | `ChatChromePainter` (`src/Lunalyr.Render/Compositions/`) |
| The click-taking panels | `ChatChromeController` | `ChatChromeWindow` (`src/Lunalyr.App/ChatScreen/`), `AppHost.ChatScreen.cs` |
| Picture cards | `MessageCard`, `MessageCardPictures`, `MessageCardScene` (Test Build 199) | `MessageCard`, `MessageCardPictures` (Core), `MessageCardScene`, `MessageCardPhotos` (`src/Lunalyr.Render/Compositions/Stage/`) |
| Full screen | `ChatFullScreen`, `RaisedScreens` (Test Builds 192–203) | `Lunalyr.Shell.ChatScreen.ChatFullScreen`, `RaisedScreenWindow` (Platform), `AppHost.ChatScreen.cs` |

## The layer

The shared lyric stage runs underneath for everything a layout shares: the scene, the opening title, plain lyrics,
status text and Karaoke mode. It runs quieted: credits, the interlude dots and translations are off, since the thread
carries those itself. Text messages fills the stage (`StageGeometry.FillsStage`), so the stage sets no lines, and the
thread is drawn over it. Karaoke mode's Text messages look is WP1's; it uses `TextThreadPainter` with
`TextThread.Karaoke`.

## The chat screen

When the main display's desktop lyrics use Text messages, the wallpaper becomes a chat app's screen. This needs Karaoke
mode off and the wallpaper not paused.

- **Sidebar** (320 pt; folded to 76 pt of covers below 900 pt): the Mac's Up next becomes **Recently played**. The owner
  chose this on 7 Dec 2026, because Windows has no queue, search or Play next. It lists the song playing, with its line
  now, then the songs Lunalyr showed this session, newest first, up to 20. Each keeps its cover at 128 px. The rows
  show songs; they don't play them. Its button hides it, and the choice is kept in the settings
  (`chatScreenSidebar`, the Mac's `custom.chatScreen.sidebar`).
- **Header** (96 pt): the song's cover, ringed, with its name, artist and seek bar. Previous, play/pause and next sit at
  the right. The buttons and the seek bar send commands through `PlayerCommands`. A drag moves the wallpaper with it,
  and the seek is sent once, on release.
- **Chat**: the thread docks here, laid out as a chat app's conversation, with the song's cover as the singer's
  picture. The opening title is off, because the header names the song.

`ChatChromeWindow` keeps two opaque tool windows over the sidebar and header. They sit just above the desktop icons and
under every app's window, as the desktop player's card does, and they never take the keyboard. They also set
`TextThreadDock` from the same `ChatScreenLayout` call. The wallpaper's layer draws the panels plain beneath them and
docks its thread in the chat, so the two always agree. A taskbar along the top or foot is kept clear, as the Mac keeps
clear of its menu bar.

Differences from the Mac:

- The chat screen shows on the main display only.
- The wallpaper's background is covered by the panels, not re-fitted into the chat.
- Plain lyrics and status text keep the whole display's stage.
- The clock labels sit in fixed columns.
- Segoe Fluent Icons stand in for SF Symbols.

## Test Builds 192–203

- **Sides by verse.** The singer changes sides at every verse or chorus, in every song. Backing vocals, credits and a
  duet's second singer (`LyricLine.Part`) always reply from the other side, and switch with the singer. Right bubbles
  are violet and left ones grey. Backing replies are drawn at full size, and a reaction isn't repeated bubble after
  bubble.
- **Entrances and exits.** Bubbles rise in and leave as the Mac's do. Translations arrive as replies quoting their line,
  and romaji is swept word by word with the words.
- **The top edge.** The thread blurs little by little towards the top of the stage instead of being cut off. Windows
  draws the Mac's per-row blur as bands at most 6 px tall, each blurred at its middle row's strength.
- **Next-word preview** works in Japanese, Chinese and Thai runs, which have no spaces between words.
- **Picture cards.** A line that names something the cards know (rain, a time or an alarm, a call, a weekday, a heart,
  money, the moon, snow, fire, a birthday) can arrive as a card: a drawn or photographed picture over the line's words,
  with a caption. Cards are spaced out, need a stage at least `MessageCard.StageEms` tall, and stay ordinary bubbles if
  their picture isn't ready in time. The moon, snow, fire and birthday photographs ship in `Assets\MessageCards`. The
  views from above (places, sea, drives and flights) are left out, so Windows asks Apple Maps for nothing and goes online
  for nothing. That was the owner's choice. The setting is the Mac's `custom.messageCards` (`TextMessagesFactory`'s
  `messageCards`).
- **Full screen.** A display showing the chat screen goes full screen by itself. Its wallpaper is raised into
  `RaisedScreenWindow`, a borderless topmost pop-up over the display's whole bounds, taskbar included. The header and
  sidebar go above it, laid out from the very top with no taskbar room. The header ends with a full-screen button. That
  button, or Esc after clicking the chat, leaves full screen. A display left on purpose stays out, across launches,
  until its button is pressed again (`custom.chatScreen.fullScreenLeft`). With Your wallpaper, the chat is black, because
  the desktop picture can't show through.

### Full screen's engine seam (not implemented yet)

The wallpaper engine makes and owns its surface windows, so it can't yet draw one into a window it didn't make. That
is the same gap as Karaoke's full screen (`AttachKaraokeScreen`). Until it is filled, nothing is raised and the button
is hidden, and the chrome keeps clear of the taskbar as before. The seam is two partial methods in
`AppHost.ChatScreen.cs`, implemented beside the engine:

- `ChatScreenCanRaise(ref bool can)` sets `can` once `AttachChatScreen` works.
- `AttachChatScreen(RaisedScreenWindow window, MonitorInfo monitor, ref IDisposable? attachment)` must do all of the
  following:
  - Move the wallpaper surface of `monitor` into `window.Handle` as a child filling its client area. That area is the
    monitor's bounds in pixels; resize the swap chain to it and keep drawing at the display's frame rate.
  - Draw opaque while raised: Your wallpaper (a see-through layer) clears to black, not to transparent. The window is
    black behind its child anyway.
  - Never set the focus to the child or swallow keys there, so that Esc reaches the raised window once it is clicked.
    A click on the child activates the raised window, which keeps the focus itself. If the child belongs to the
    engine's thread, parenting it joins the two threads' input, so its window procedure must keep pumping.
  - Set `attachment` to an object whose `Dispose` moves the surface back under the desktop icons, sized as before.
    Leave `attachment` null if it can't, and nothing is raised.
  - Run on the UI thread, before the window shows.
- The attachment is always disposed before the window is closed, because closing the window would close its child.
  The engine needs no other change: the chat layer already lays out from `TextThreadDock`, which the chrome sets with
  no taskbar room while raised. One engine function taking the target window's handle can serve both this and
  `AttachKaraokeScreen`.

Differences from the Mac's full screen:

- Only the main display, as the chat screen shows only there.
- Esc works once the chat (the raised window) has been clicked. A click on the header or sidebar doesn't take the
  keyboard, so Esc doesn't work after it. On the Mac, the chrome's panels take Esc too.
- Segoe's FullScreen and BackToWindow arrows stand in for SF's `arrow.up.left.and.arrow.down.right` and
  `arrow.down.right.and.arrow.up.left`. Segoe's arrows run along the other diagonal.
- The choice is kept in the settings (`chatScreenFullScreenLeft`, the Mac's `custom.chatScreen.fullScreenLeft`).
- Not verified live.
