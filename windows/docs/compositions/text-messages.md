# Text messages and the chat screen (Mac Test Builds 180–191)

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

## The layer

The shared lyric stage runs underneath for everything a layout shares: the scene, the opening title, plain lyrics,
status text and Karaoke mode. It runs quieted: credits, the interlude orb and translations are off, since the thread
carries those itself. Text messages fills the stage (`StageGeometry.FillsStage`), so the stage sets no lines, and the
thread is drawn over it. Karaoke mode's Text messages look is WP1's; it uses `TextThreadPainter` with
`TextThread.Karaoke`.

## The chat screen

When the main display's desktop lyrics use Text messages, the wallpaper becomes a chat app's screen. This needs Karaoke
mode off and the wallpaper not paused.

- **Sidebar** (320 pt; folded to 76 pt of covers below 900 pt): the Mac's Up next becomes **Recently played**. The owner
  chose this on 7 Dec 2026, because Windows has no queue, search or Play next. It lists the song playing, with its line
  now, then the songs Lunalyr showed this session, newest first, up to 20. Each keeps its cover at 128 px. The rows
  show songs; they don't play them. Its button hides it. The setting is kept for the session until the settings have
  the Mac's `custom.chatScreen.sidebar`.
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
