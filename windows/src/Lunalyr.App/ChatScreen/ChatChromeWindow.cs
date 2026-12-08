// The chat screen's click-taking chrome (the Mac's ChatChromeController in ChatChromeController.swift, Test Builds
// 180–191, and its full screen from Test Builds 192–203): Lunalyr's own code, ported. Windows has no search box, so the
// windows never take the keyboard (Esc reaches a full-screen chat screen through its raised window, once it is clicked).

using System.Runtime.InteropServices;
using Lunalyr.App.Player;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics;
using Lunalyr.Platform.Desktop;
using Lunalyr.Render.Compositions;
using Lunalyr.Render.Compositions.Stage;
using Lunalyr.Shell;
using Lunalyr.Shell.Player;
using Vortice.DirectWrite;

namespace Lunalyr.App.ChatScreen;

/// <summary>
/// Makes the chat screen's sidebar and header clickable, as the desktop player's card makes the player: while the main
/// display's wallpaper is the chat screen, one window covers the sidebar and one the header, where
/// <see cref="ChatScreenLayout"/> puts them, just above the desktop icons (where the player's card sits) and under every
/// app's window. They are opaque and always shown while the chat screen is, drawing their part over the wallpaper's own
/// (the wallpaper draws the panels beneath), and they set where the wallpaper's thread docks (<see cref="TextThreadDock"/>)
/// from the same layout, so the two never disagree.
/// </summary>
/// <remarks>Everything runs on the UI thread (the tray's). A command goes to the player only for a click on a button or
/// the seek bar, through <see cref="PlayerCommands"/>.</remarks>
internal sealed unsafe partial class ChatChromeWindow : IDisposable
{
    public const string WindowTitle = "Lunalyr chat screen";
    private const nuint TickTimer = 1;
    private const uint TickMs = 250;

    private static ChatChromeWindow? s_instance;

    private readonly Func<AppController?> _controller;
    private readonly PlayerCommands _commands;
    private readonly Action<Action> _post;
    private readonly CategoryLogger _log;
    private readonly Part _sidebar, _header;
    private readonly IDWriteFactory _dwrite = DWrite.DWriteCreateFactory<IDWriteFactory>(Vortice.DirectWrite.FactoryType.Shared);
    private bool _started, _showing, _disposed, _raised;
    private ChatScreenParts _parts;
    private double _scale = 1;
    private int _originX, _originY;
    private int _ticks;

    // Input.
    private ChatChromePart _pressed;
    private Part? _pressedIn;
    private double? _dragging;

    /// <summary>One of the two windows: its surface, painter and place.</summary>
    private sealed class Part(string name, CategoryLogger log)
    {
        public CardSurface Surface { get; } = new($"Lunalyr.Chat{name}.{Environment.ProcessId}", log);
        public ChatChromePainter? Painter;
        public RectD Rect;
        public bool Visible;
        public object? DrawnKey;
    }

    public ChatChromeWindow(Func<AppController?> controller, PlayerCommands commands, Action<Action> post, Logger logger)
    {
        _controller = controller;
        _commands = commands;
        _post = post;
        _log = logger.App;
        _sidebar = new Part("Sidebar", logger.App);
        _header = new Part("Header", logger.App);
    }

    /// <summary>Raised when the window procedure throws (it never lets an exception reach Windows).</summary>
    public Action<Exception>? OnError { get; init; }

    /// <summary>The sidebar was hidden or shown with its button: the host saves the choice (<c>ChatScreenSidebar</c>).</summary>
    public Action<bool>? SidebarChosen { get; init; }

    /// <summary>Creates the (hidden) windows and follows the chat screen's state. UI thread.</summary>
    public void Start()
    {
        if (s_instance is not null) throw new InvalidOperationException("Only one chat screen per process.");
        s_instance = this;
        foreach (var part in (Part[])[_sidebar, _header])
        {
            part.Surface.CreateWindow(&WndProc);
            var hwnd = part.Surface.Hwnd;
            // Square, and no border: the panels meet the wallpaper's edges.
            var square = DWMWCP_DONOTROUND;
            PlayerNative.DwmSetWindowAttribute(hwnd, PlayerNative.DWMWA_WINDOW_CORNER_PREFERENCE, &square, sizeof(int));
            part.Surface.SetBorderColour(0xFFFFFFFE);
            SetWindowText(hwnd, WindowTitle);
        }
        _started = true;
        Update();
    }

    /// <summary>The chat screen's state changed (any thread).</summary>
    public void StateChanged() => _post(() =>
    {
        if (!_disposed) Update();
    });

    // ---- Placing ----------------------------------------------------------------------------------------------------

    /// <summary>Shows, moves or hides the windows, and docks or undocks the wallpaper's thread, as the state says now.</summary>
    private void Update()
    {
        if (!_started || _disposed) return;
        var chat = _controller()?.Chat;
        if (chat is not { Showing: true })
        {
            Hide();
            return;
        }
        var monitor = PlayerNative.MonitorFromPoint(default, MONITOR_DEFAULTTOPRIMARY);
        var info = new PlayerNative.MONITORINFO { cbSize = (uint)sizeof(PlayerNative.MONITORINFO) };
        if (monitor == 0 || !PlayerNative.GetMonitorInfo(monitor, ref info))
        {
            Hide();
            return;
        }
        _scale = PlayerNative.GetDpiForMonitor(monitor, 0, out var dpi, out _) == 0 && dpi > 0 ? dpi / 96.0 : 1;
        var bounds = info.rcMonitor;
        var work = info.rcWork;
        _originX = bounds.Left;
        _originY = bounds.Top;
        // The taskbar's room along the top and the foot: the parts keep clear of it, as the Mac's keep below its menu bar;
        // full screen, over a raised wallpaper, there is no taskbar to keep clear of (the Mac's top 0).
        var raised = Raise?.Raised == true;
        if (_raised && !raised) Unpin();
        _raised = raised;
        var top = raised ? 0 : Math.Max(0, work.Top - bounds.Top) / _scale;
        var bottom = raised ? 0 : Math.Max(0, bounds.Bottom - work.Bottom) / _scale;
        var shown = chat.SidebarShown;
        _parts = ChatScreenLayout.Layout((bounds.Right - bounds.Left) / _scale, (bounds.Bottom - bounds.Top) / _scale, top, shown, bottom);
        Place(_sidebar, _parts.Sidebar);
        Place(_header, _parts.Header);
        TextThreadDock.Set(new ChatDock(shown, top, bottom));
        if (!_showing)
        {
            _showing = true;
            _log.Info("Chat screen: on the main display.");
            PlayerNative.SetTimer(_header.Surface.Hwnd, TickTimer, TickMs, 0);
        }
        Draw(force: true);
    }

    private void Place(Part part, RectD? rect)
    {
        var hwnd = part.Surface.Hwnd;
        if (rect is not { Width: > 0, Height: > 0 } r)
        {
            if (part.Visible) PlayerNative.ShowWindow(hwnd, PlayerNative.SW_HIDE);
            part.Visible = false;
            OwnWindows.Remove(hwnd);
            return;
        }
        part.Rect = r;
        var (left, topPx, right, bottomPx) = ChatScreenLayout.Pixels(r, _scale, _originX, _originY);
        OwnWindows.Add(hwnd);
        PlayerNative.SetWindowPos(hwnd, Above(hwnd), left, topPx, right - left, bottomPx - topPx,
            PlayerNative.SWP_NOACTIVATE | PlayerNative.SWP_NOOWNERZORDER);
        part.Surface.EnsureSize(right - left, bottomPx - topPx);
        part.DrawnKey = null;
        if (!part.Visible) PlayerNative.ShowWindow(hwnd, PlayerNative.SW_SHOWNOACTIVATE);
        part.Visible = true;
    }

    /// <summary>The main display's full screen (the header's button and the raised window), or null: none. Set before <see cref="Start"/>.</summary>
    public IChatScreenRaise? Raise { get; set; }

    /// <summary>
    /// Where a part goes in the z-order: above everything while the display is raised (over its raised window, the Mac's
    /// screen-saver level + 1), else just above the desktop.
    /// </summary>
    private nint Above(nint self) => _raised ? HwndTopmost : AboveDesktop(self);

    /// <summary>The raised window came forward (a click on the chat): the parts go back above it. UI thread.</summary>
    public void Restack()
    {
        if (_disposed || !_showing || !_raised) return;
        foreach (var part in (Part[])[_sidebar, _header])
            if (part.Visible)
                PlayerNative.SetWindowPos(part.Surface.Hwnd, HwndTopmost, 0, 0, 0, 0,
                    PlayerNative.SWP_NOMOVE | PlayerNative.SWP_NOSIZE | PlayerNative.SWP_NOACTIVATE | PlayerNative.SWP_NOOWNERZORDER);
    }

    /// <summary>Out of full screen: the parts stop being topmost (they go back above the desktop as they are placed).</summary>
    private void Unpin()
    {
        foreach (var part in (Part[])[_sidebar, _header])
            if (part.Surface.Hwnd != 0)
                PlayerNative.SetWindowPos(part.Surface.Hwnd, HwndNoTopmost, 0, 0, 0, 0,
                    PlayerNative.SWP_NOMOVE | PlayerNative.SWP_NOSIZE | PlayerNative.SWP_NOACTIVATE | PlayerNative.SWP_NOOWNERZORDER);
    }

    /// <summary>The window to sit under: the one just above the desktop, so app windows stay above the chrome.</summary>
    private static nint AboveDesktop(nint self)
    {
        var desktop = PlayerNative.FindWindow("Progman", null);
        var above = desktop == 0 ? 0 : PlayerNative.GetWindow(desktop, PlayerNative.GW_HWNDPREV);
        return above == self ? 0 : above;
    }

    private void Hide()
    {
        TextThreadDock.Set(null);
        if (!_showing) return;
        _showing = false;
        _log.Info("Chat screen: off.");
        PlayerNative.KillTimer(_header.Surface.Hwnd, TickTimer);
        CancelDrag();
        if (_raised) Unpin();
        _raised = false;
        foreach (var part in (Part[])[_sidebar, _header])
        {
            if (part.Visible) PlayerNative.ShowWindow(part.Surface.Hwnd, PlayerNative.SW_HIDE);
            part.Visible = false;
            OwnWindows.Remove(part.Surface.Hwnd);
            // The device is let go while hidden; it is made again when the chat screen comes back.
            part.Painter?.Dispose();
            part.Painter = null;
            part.Surface.ReleaseDevice();
        }
    }

    // ---- Drawing ----------------------------------------------------------------------------------------------------

    private PlayerNow? _now;

    /// <summary>What the chrome shows now, from the player as the controller reads it and Recently played.</summary>
    private ChatChromeView View()
    {
        var controller = _controller();
        var now = _now = controller?.ReadPlayer();
        var recent = controller?.Chat.Recent.Songs ?? [];
        var shown = controller?.Chat.SidebarShown ?? true;
        var full = Raise?.Button;
        if (now is not { HasSong: true })
            return new ChatChromeView { Recent = recent, SidebarShown = shown, CanControl = false, FullScreen = full };
        var position = _dragging ?? (double.IsFinite(now.Position) ? now.Position : 0);
        // A song with a length (the Mac's: not a stream).
        var seeks = now.HasTimeline && now.Duration > 0;
        return new ChatChromeView
        {
            Playing = new ChatSong(now.Title!, now.Artist ?? "", now.Cover),
            Line = LineAt(now.Lyrics, now.Position + now.LyricOffset),
            IsPlaying = now.IsPlaying,
            Position = position,
            Duration = seeks ? now.Duration : 0,
            CanControl = now.Capabilities.CanPlayPause,
            Recent = recent,
            SidebarShown = shown,
            FullScreen = full,
        };
    }

    /// <summary>The line sung at <paramref name="time"/> (the Mac's <c>activeLineIndex(at:)</c>), or null.</summary>
    internal static string? LineAt(LyricResult? lyrics, double time)
    {
        if (lyrics is not LyricResult.Synced { Lines: { Count: > 0 } lines } || !double.IsFinite(time)) return null;
        string? found = null;
        foreach (var line in lines)
        {
            if (line.Start > time) break;
            found = line.IsInstrumental ? null : line.Text;
        }
        return found;
    }

    /// <summary>Draws each part whose look changed (the header each tick while its seek bar moves).</summary>
    private void Draw(bool force = false)
    {
        if (!_showing) return;
        var view = View();
        var sidebarKey = (view.Playing?.Title, view.Playing?.Artist, view.Playing?.Cover, view.Line, view.Recent.Count,
            view.Recent.Count > 0 ? view.Recent[0] : null, _parts.Compact);
        var headerKey = (view.Playing?.Title, view.Playing?.Artist, view.Playing?.Cover, view.IsPlaying,
            ChatScreenLayout.Clock(view.Position), Math.Round(view.Position / Math.Max(1, view.Duration) * 520), view.Duration,
            view.CanControl, view.SidebarShown, _pressed, view.FullScreen);
        if (_parts.Sidebar is { } side && _sidebar.Visible && (force || !Equals(_sidebar.DrawnKey, sidebarKey)))
            Paint(_sidebar, painter => painter.DrawSidebar(view, side with { X = 0, Y = 0 }, _parts.Compact, (float)_scale), sidebarKey);
        if (_header.Visible && (force || !Equals(_header.DrawnKey, headerKey)))
            Paint(_header, painter => painter.DrawHeader(view, _parts.Header with { X = 0, Y = 0 }, (float)_scale), headerKey);
    }

    private void Paint(Part part, Action<ChatChromePainter> draw, object key)
    {
        var (left, top, right, bottom) = ChatScreenLayout.Pixels(part.Rect, _scale);
        part.Surface.EnsureSize(right - left, bottom - top);
        if (part.Surface.Dc is not { } dc) return;
        part.Painter ??= new ChatChromePainter(dc, _dwrite);
        var ok = part.Surface.Draw(context =>
        {
            context.Clear(new Vortice.Mathematics.Color4(0, 0, 0, 1));
            draw(part.Painter);
        });
        if (ok)
        {
            part.DrawnKey = key;
            return;
        }
        // The device was lost: the painter's bitmaps and brush go with it.
        part.Painter.Dispose();
        part.Painter = null;
    }

    // ---- Window procedure -------------------------------------------------------------------------------------------

    [UnmanagedCallersOnly]
    private static nint WndProc(nint hwnd, uint msg, nuint wParam, nint lParam)
    {
        var self = s_instance;
        var part = self is null ? null : hwnd == self._sidebar.Surface.Hwnd ? self._sidebar : hwnd == self._header.Surface.Hwnd ? self._header : null;
        if (self is null || part is null) return PlayerNative.DefWindowProc(hwnd, msg, wParam, lParam);
        try
        {
            return self.OnMessage(part, hwnd, msg, wParam, lParam);
        }
        catch (Exception ex)
        {
            try
            {
                self.OnError?.Invoke(ex);
            }
            catch (Exception)
            {
                // Nothing more can be done inside a window procedure.
            }
            return 0;
        }
    }

    private nint OnMessage(Part part, nint hwnd, uint msg, nuint wParam, nint lParam)
    {
        switch (msg)
        {
            case PlayerNative.WM_TIMER when wParam == TickTimer:
                // Explorer can restack the desktop's windows: every few seconds the chrome goes back above it.
                if (++_ticks % 12 == 0)
                    foreach (var p in (Part[])[_sidebar, _header])
                        if (p.Visible)
                            PlayerNative.SetWindowPos(p.Surface.Hwnd, Above(p.Surface.Hwnd), 0, 0, 0, 0,
                                PlayerNative.SWP_NOMOVE | PlayerNative.SWP_NOSIZE | PlayerNative.SWP_NOACTIVATE | PlayerNative.SWP_NOOWNERZORDER);
                Draw();
                return 0;

            case PlayerNative.WM_ERASEBKGND:
                return 1;

            case PlayerNative.WM_PAINT:
                ValidateRect(hwnd, 0);
                part.DrawnKey = null;
                Draw();
                return 0;

            case PlayerNative.WM_MOUSEACTIVATE:
                // A click acts without bringing Lunalyr forward: the app in front keeps the keyboard (no search box here).
                return (nint)PlayerNative.MA_NOACTIVATE;

            case PlayerNative.WM_SETCURSOR:
                PlayerNative.SetCursor(PlayerNative.LoadCursor(0, (nint)(Hit(part, Cursor(hwnd)) == ChatChromePart.None
                    ? PlayerNative.IDC_ARROW : PlayerNative.IDC_HAND)));
                return 1;

            case PlayerNative.WM_LBUTTONDOWN:
            case PlayerNative.WM_LBUTTONDBLCLK:
                MouseDown(part, hwnd, Point(lParam));
                return 0;

            case PlayerNative.WM_MOUSEMOVE:
                if (_dragging is not null && _pressedIn == part) Drag(Point(lParam));
                return 0;

            case PlayerNative.WM_LBUTTONUP:
                MouseUp(part, Point(lParam));
                return 0;

            case PlayerNative.WM_CAPTURECHANGED:
                // Capture taken away mid-press (a system dialog, Alt+Tab): nothing is sent. (A release lets it go itself.)
                if (lParam != hwnd && _pressed != ChatChromePart.None) CancelDrag();
                return 0;

            case PlayerNative.WM_DISPLAYCHANGE:
            case PlayerNative.WM_DPICHANGED:
            case PlayerNative.WM_SETTINGCHANGE:
                // A display, its scale or the taskbar moved: the main display may be another now. The controller learns
                // the displays a moment later (the host's own display handling), so look again then too.
                if (part == _header) Relayout();
                return msg == PlayerNative.WM_SETTINGCHANGE ? PlayerNative.DefWindowProc(hwnd, msg, wParam, lParam) : 0;

            case PlayerNative.WM_SYSCOMMAND:
                // SC_KEYMENU would open a menu the chrome doesn't have.
                if (((uint)wParam & 0xFFF0) == 0xF100) return 0;
                break;
        }
        return PlayerNative.DefWindowProc(hwnd, msg, wParam, lParam);
    }

    private Timer? _relayout;

    private void Relayout()
    {
        _controller()?.RefreshChatScreen();
        Update();
        _relayout ??= new Timer(_ => _post(() =>
        {
            if (_disposed) return;
            _controller()?.RefreshChatScreen();
            Update();
        }), null, Timeout.Infinite, Timeout.Infinite);
        _relayout.Change(TimeSpan.FromSeconds(2.5), Timeout.InfiniteTimeSpan);
    }

    // ---- Pointer ----------------------------------------------------------------------------------------------------

    private (double X, double Y) Point(nint lParam) => (PlayerNative.LoWord(lParam) / _scale, PlayerNative.HiWord(lParam) / _scale);

    private (double X, double Y) Cursor(nint hwnd)
    {
        if (!PlayerNative.GetCursorPos(out var point) || !GetWindowRect(hwnd, out var rect)) return (-1, -1);
        return ((point.X - rect.Left) / _scale, (point.Y - rect.Top) / _scale);
    }

    private ChatChromePart Hit(Part part, (double X, double Y) at)
    {
        if (part == _sidebar) return ChatChromeGeometry.SidebarHit(part.Rect.Width, _parts.Compact, at.X, at.Y);
        var now = _now;
        var seeks = now is { HasSong: true, HasTimeline: true, Duration: > 0 } && now.Capabilities.CanSeek;
        var artist = !string.IsNullOrEmpty(now?.Artist);
        var hit = ChatChromeGeometry.HeaderHit(part.Rect.Width, part.Rect.Height, !(_controller()?.Chat.SidebarShown ?? true), artist,
            seeks, at.X, at.Y, fullScreen: Raise?.Button is not null);
        return hit switch
        {
            ChatChromePart.PlayPause when now?.Capabilities.CanPlayPause != true => ChatChromePart.None,
            ChatChromePart.Previous when now?.Capabilities.CanSkipPrevious != true => ChatChromePart.None,
            ChatChromePart.Next when now?.Capabilities.CanSkipNext != true => ChatChromePart.None,
            _ => hit,
        };
    }

    private void MouseDown(Part part, nint hwnd, (double X, double Y) at)
    {
        var hit = Hit(part, at);
        if (hit == ChatChromePart.None) return;
        _pressed = hit;
        _pressedIn = part;
        PlayerNative.SetCapture(hwnd);
        if (hit == ChatChromePart.Seek) Drag(at);
    }

    /// <summary>The seek bar dragged: the bar and the wallpaper follow the pointer; nothing is sent until the release.</summary>
    private void Drag((double X, double Y) at)
    {
        if (_now is not { Duration: > 0 } now) return;
        var track = ChatChromeGeometry.SeekTrack(_header.Rect.Height, !(_controller()?.Chat.SidebarShown ?? true), !string.IsNullOrEmpty(now.Artist));
        _dragging = ChatChromeGeometry.SeekShare(track, at.X) * now.Duration;
        _controller()?.SetScrubPreview(_dragging.Value);
        Draw();
    }

    private void MouseUp(Part part, (double X, double Y) at)
    {
        var pressed = _pressed;
        var inside = _pressedIn == part && Hit(part, at) == pressed;
        var seekTo = _dragging;
        _pressed = ChatChromePart.None;
        _pressedIn = null;
        if (PlayerNative.GetCapture() != 0) PlayerNative.ReleaseCapture();
        switch (pressed)
        {
            case ChatChromePart.Seek when seekTo is not null:
                // The one seek, on release, to where the pointer let go.
                if (part == _header) Drag(at);
                Run("seek", _commands.SeekAsync(_dragging ?? seekTo.Value), then: () =>
                {
                    _dragging = null;
                    _controller()?.ClearScrubPreview();
                    Draw(force: true);
                });
                return;
            case ChatChromePart.HideSidebar when inside:
                if (_controller()?.Chat is { } hide) hide.SidebarShown = false;
                SidebarChosen?.Invoke(false);
                break;
            case ChatChromePart.ShowSidebar when inside:
                if (_controller()?.Chat is { } show) show.SidebarShown = true;
                SidebarChosen?.Invoke(true);
                break;
            case ChatChromePart.FullScreen when inside:
                Raise?.Toggle();
                break;
            case ChatChromePart.Previous when inside:
                Run("previous", _commands.SkipAsync(forward: false));
                break;
            case ChatChromePart.Next when inside:
                Run("next", _commands.SkipAsync(forward: true));
                break;
            case ChatChromePart.PlayPause when inside:
                Run(_now?.IsPlaying == true ? "pause" : "play", _commands.PlayPauseAsync(_now?.IsPlaying == true));
                break;
        }
        Draw();
    }

    private void CancelDrag()
    {
        _pressed = ChatChromePart.None;
        _pressedIn = null;
        if (_dragging is null) return;
        _dragging = null;
        _controller()?.ClearScrubPreview();
    }

    /// <summary>Waits for a command off the UI thread; a refusal is logged (the chrome has no note line).</summary>
    private void Run(string name, Task<CommandResult> command, Action? then = null)
    {
        void Done(CommandResult result)
        {
            if (!result.Ok && result.Note is { } note) _log.Info($"Chat screen: {name}: {note}");
            then?.Invoke();
        }
        if (command.IsCompleted)
        {
            Done(command.IsCompletedSuccessfully ? command.Result : new CommandResult(CommandOutcome.Refused, null));
            return;
        }
        command.ContinueWith(task => _post(() =>
        {
            if (!_disposed) Done(task.IsCompletedSuccessfully ? task.Result : new CommandResult(CommandOutcome.Refused, null));
        }), TaskScheduler.Default);
    }

    // ---- Native -----------------------------------------------------------------------------------------------------

    private const uint MONITOR_DEFAULTTOPRIMARY = 1;
    private static readonly nint HwndTopmost = -1, HwndNoTopmost = -2;
    private const int DWMWCP_DONOTROUND = 1;

    [LibraryImport("user32")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool ValidateRect(nint hwnd, nint rect);

    [LibraryImport("user32", EntryPoint = "SetWindowTextW", StringMarshalling = StringMarshalling.Utf16)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool SetWindowText(nint hwnd, string text);

    [LibraryImport("user32")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool GetWindowRect(nint hwnd, out PlayerNative.RECT rect);

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        _relayout?.Dispose();
        TextThreadDock.Set(null);
        if (_dragging is not null) _controller()?.ClearScrubPreview();
        foreach (var part in (Part[])[_sidebar, _header])
        {
            if (part.Surface.Hwnd != 0)
            {
                PlayerNative.KillTimer(part.Surface.Hwnd, TickTimer);
                OwnWindows.Remove(part.Surface.Hwnd);
            }
            part.Painter?.Dispose();
            part.Painter = null;
            part.Surface.Dispose();
        }
        _dwrite.Dispose();
        if (s_instance == this) s_instance = null;
    }
}

/// <summary>
/// The main display's full-screen chat screen, as the chrome sees it (AppHost.ChatScreen.cs): its header button and
/// whether the display is raised now. UI thread.
/// </summary>
internal interface IChatScreenRaise
{
    /// <summary>The button: null hides it (nothing can be raised), else whether full screen is on for the display.</summary>
    bool? Button { get; }

    /// <summary>The display is raised now: its wallpaper fills a window over the taskbar, and the parts go above it.</summary>
    bool Raised { get; }

    /// <summary>The button pressed: in or out of full screen.</summary>
    void Toggle();
}
