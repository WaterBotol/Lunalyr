using Lunalyr.App.Hosting;
using Lunalyr.App.Settings;
using Lunalyr.Platform.Audio;
using Lunalyr.Shell.Onboarding;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Animation;
using Windows.System;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Onboarding;

/// <summary>
/// The welcome's window (the Mac's OnboardingView and OnboardingWindow at Test Build 203, "Stage": 7cf6149), in WinUI.
/// Always dark, whatever Windows' theme: the step (its picture from the very top, under the see-through title bar, and
/// its page on the dark ground), the progress segments along the top, and Back and Continue at the foot (Done and Open
/// Settings at the end). A fixed 640 × 540 window with only a close button, built in code like the settings pages; the
/// choices it offers are the real settings. Steps slide sideways (a cross-fade with animation effects off).
/// <para>
/// The Mac window's bring-forward, activation and close plumbing (lines that trace back to the squashed Verso import)
/// is not translated: showing, quiet showing and closing follow this app's own pattern (<see cref="App.ShowSettings"/>,
/// the lyric card window). How it ends is reported once, when the window has closed.
/// </para>
/// Keys: Enter presses the primary button (Continue, Open Settings or Done) unless the focused control takes Enter
/// itself; Alt+Left is Back; Esc or the close button closes it early (which counts as finishing).
/// </summary>
internal sealed partial class OnboardingWindow : Window
{
    private readonly AppHost _host;
    private readonly OnboardingFlow _flow;
    private readonly OnboardingSoundAccess _sound;
    private readonly bool _capture;
    private readonly Func<bool> _isLaunchAtLoginOn;
    private readonly Func<bool, string?> _setLaunchAtLogin;
    private readonly Grid _root = new();
    private readonly Grid _stepHost = new();
    private readonly StackPanel _progress = new()
    {
        Orientation = Orientation.Horizontal, Spacing = Onstage.SegmentGap, HorizontalAlignment = HorizontalAlignment.Center,
        VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, Onstage.ProgressTop, 0, 0), IsHitTestVisible = false,
    };
    private readonly StackPanel _buttons = new() { Orientation = Orientation.Horizontal, Spacing = 10, HorizontalAlignment = HorizontalAlignment.Right, Height = Onstage.FootRow };
    private readonly List<SolidColorBrush> _segments = [];
    private readonly Border _footerBand;
    private SettingsContext? _ctx;
    private TextBlock? _stepTitle;
    private Button? _primary;
    private SettingsPreview? _preview;
    private OnboardingEnding? _ending;
    private bool _active;
    private bool _closed;

    /// <param name="page">The page a capture opens on: the look step's part, karaoke's look, or the glass logo opening.</param>
    internal OnboardingWindow(AppHost host, bool firstRun, OnboardingStep step, bool capture,
                              Func<bool> isLaunchAtLoginOn, Func<bool, string?> setLaunchAtLogin, OnboardingCapturePage? page = null)
    {
        _host = host;
        _capture = capture;
        _isLaunchAtLoginOn = isLaunchAtLoginOn;
        _setLaunchAtLogin = setLaunchAtLogin;
        Onstage.ReadHighContrast();
        _flow = new OnboardingFlow(firstRun, step, End)
        {
            LookPart = page?.LookPart ?? OnboardingLookPart.Wallpaper,
            KaraokeLook = page?.KaraokeLook ?? Lunalyr.Core.Compositions.KaraokeLook.Stage,
        };
        _flow.StepChanged += (_, change) => ShowStep(change.Forward, animate: true);
        // The microphone's switches are only read (the registry), and Windows Settings opens only from the row's button.
        _sound = new OnboardingSoundAccess(MicrophoneAccess.Allowed, OpenWindowsSettings);

        Title = OnboardingCopy.WindowTitle;
        ExtendsContentIntoTitleBar = true;
        if (AppWindow.Presenter is OverlappedPresenter presenter)
        {
            presenter.IsResizable = false;
            presenter.IsMaximizable = false;
            presenter.IsMinimizable = false;
        }
        AppWindow.ResizeClient(FittedSize(OnboardingCopy.WindowWidth, OnboardingCopy.WindowHeight));
        Centre();

        // ---- The step (its picture under the see-through title bar), the progress over it, the foot ----
        _root.Background = Onstage.Brush(Onstage.Ground);
        _root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        _root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        _stepHost.SizeChanged += (_, e) => _stepHost.Clip = new RectangleGeometry { Rect = new Windows.Foundation.Rect(0, 0, e.NewSize.Width, e.NewSize.Height) };
        _root.Children.Add(_stepHost);
        var titleBar = new Border { Height = 32, VerticalAlignment = VerticalAlignment.Top, Background = Onstage.Brush(Microsoft.UI.Colors.Transparent) };
        AutomationProperties.SetAccessibilityView(titleBar, AccessibilityView.Raw);
        _root.Children.Add(titleBar);
        SetTitleBar(titleBar);
        _root.Children.Add(_progress);

        _footerBand = new Border
        {
            Background = Onstage.Brush(Onstage.Ground), Padding = new Thickness(Onstage.Side, Onstage.FootTop, Onstage.Side, Onstage.FootBottom), Child = _buttons,
        };
        Grid.SetRow(_footerBand, 1);
        _root.Children.Add(_footerBand);

        // ---- Keys ----
        _root.KeyDown += OnKeyDown;
        var back = new KeyboardAccelerator { Key = VirtualKey.Left, Modifiers = VirtualKeyModifiers.Menu };
        back.Invoked += (_, e) =>
        {
            e.Handled = true;
            _flow.Back();
        };
        _root.KeyboardAccelerators.Add(back);
        _root.KeyboardAcceleratorPlacementMode = KeyboardAcceleratorPlacementMode.Hidden;

        Content = _root;
        ApplyTheme();
        BuildProgress(step, animate: false);
        Activated += (_, e) =>
        {
            _active = e.WindowActivationState != WindowActivationState.Deactivated;
            // Under the opening, the keyboard goes to it (Enter or Space skip it) once the window is active.
            if (_active && _introOverlay is { } intro) intro.Focus(FocusState.Programmatic);
            // Back from Windows Settings: the microphone's row reads the switches again (the Mac's didBecomeActive).
            if (_active && _flow.Step == OnboardingStep.Sound)
            {
                _sound.Refresh();
                _ctx?.QueueRefresh();
            }
            // The recordings play only in the active window (the Mac's controlActiveState).
            UpdateMotion();
        };
        // The look step's preview draws only while the window is visible.
        AppWindow.Changed += (_, e) =>
        {
            if (e.DidVisibilityChange || e.DidPresenterChange) _preview?.UpdateVisibility();
        };
        Closed += (_, _) => OnClosed();
        ShowStep(forward: true, animate: false);

        // The glass logo opening, once per launch on the welcome step; a capture asks for it by name.
        var glass = MutedVideo.Exists(OnboardingAssets.GlassVideo);
        if (capture ? page?.Opening == true && glass
            : !_host.QuietWindows && WelcomeGlass.OpensOnIntro(step, reduceMotion: !WindowsMotion.AnimationsEnabled(), s_glassPlayed, isUnitTesting: false, glass))
            StartIntro();
    }

    /// <summary>First run (Open Settings at the end) or shown again from Settings.</summary>
    public bool FirstRun => _flow.FirstRun;

    /// <summary>The window is open (shown, and not closed yet).</summary>
    public bool IsShown => !_closed && AppWindow.IsVisible;

    /// <summary>How it ended, raised once, after the window has closed (Closed when it was closed early).</summary>
    public event Action<OnboardingEnding>? Ended;

    /// <summary>The client area for <paramref name="widthDips"/> × <paramref name="heightDips"/>, cut to its display's work area.</summary>
    private Windows.Graphics.SizeInt32 FittedSize(double widthDips, double heightDips)
    {
        var work = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Primary).WorkArea;
        var (width, height) = Lunalyr.Shell.SmallWindowSize.Fit(widthDips, heightDips, Interop.Win32.GetDpiForSystem() / 96.0, work.Width, work.Height);
        return new Windows.Graphics.SizeInt32(width, height);
    }

    private void Centre()
    {
        var work = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Primary).WorkArea;
        var size = AppWindow.Size;
        AppWindow.Move(new Windows.Graphics.PointInt32(work.X + Math.Max(0, (work.Width - size.Width) / 2), work.Y + Math.Max(0, (work.Height - size.Height) / 2)));
    }

    /// <summary>
    /// Shows the window. <paramref name="quiet"/> (<c>--quiet-windows</c>, captures): shown without being activated and
    /// under every other window, so it never takes the foreground or the keyboard.
    /// </summary>
    internal void Open(bool quiet)
    {
        if (quiet)
        {
            AppWindow.Show(activateWindow: false);
            Interop.Win32.SendToBottom(Microsoft.UI.Win32Interop.GetWindowFromWindowId(AppWindow.Id));
        }
        else
        {
            AppWindow.Show(activateWindow: true);
            Activate();
        }
        _preview?.UpdateVisibility();
    }

    /// <summary>Opening it again (or Settings, while it is up) brings it forward; quietly, it is only shown.</summary>
    internal void BringForward(bool quiet) => Open(quiet);

    /// <summary>
    /// Dark whatever Windows' theme or Lunalyr's own (the Mac's OnstageDarkWindow), so WinUI's own controls (switches, menus,
    /// buttons) draw for the dark ground too, and the close button is drawn light.
    /// </summary>
    internal void ApplyTheme()
    {
        _root.RequestedTheme = ElementTheme.Dark;
        AppWindow.TitleBar.PreferredTheme = TitleBarTheme.Dark;
    }

    /// <summary>The song, the players or the settings changed elsewhere: the step on screen follows.</summary>
    internal void RefreshStatus() => _ctx?.QueueRefresh();

    /// <summary>Opens a Windows Settings page (the Sound step's Open Privacy Settings); never anything else.</summary>
    private async void OpenWindowsSettings(Uri page)
    {
        try
        {
            _host.Log.App.Info($"Welcome: opening Windows Settings at {page}.");
            if (!await Launcher.LaunchUriAsync(page)) _host.Log.App.Warn($"Windows Settings didn't open at {page}.");
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn($"Windows Settings couldn't be opened at {page}.", ex);
        }
    }

    // ---- Ending ----

    private void End(OnboardingEnding ending)
    {
        if (_closed) return;
        _ending = ending;
        Close();
    }

    private void OnClosed()
    {
        if (_closed) return;
        _closed = true;
        ReleaseStepMedia();
        FinishIntro();
        _ctx?.Detach();
        _preview?.Dispose();
        _preview = null;
        _importer = null;
        UnwatchPlayers();
        Ended?.Invoke(_ending ?? OnboardingEnding.Closed);
    }

    private void OnKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Handled) return;
        if (_introOverlay is not null && e.Key is VirtualKey.Enter or VirtualKey.Space)
        {
            // Under the opening, Enter (and Space) skip it rather than pressing Continue.
            e.Handled = true;
            if (!e.KeyStatus.WasKeyDown) EndIntro(TimeSpan.Zero);
            return;
        }
        if (e.Key == VirtualKey.Enter)
        {
            // A held Enter repeats: only a fresh press moves on, so holding it can't run through every step.
            if (e.KeyStatus.WasKeyDown) return;
            // Not taken by the focused control (a button presses itself): the primary button's.
            e.Handled = true;
            _flow.Press(_flow.DefaultButton);
        }
        else if (e.Key == VirtualKey.Escape)
        {
            e.Handled = true;
            Close();
        }
    }

    // ---- Steps ----

    /// <summary>Builds the step on screen, the progress and the buttons; slides it in from the side it came from.</summary>
    private void ShowStep(bool forward, bool animate)
    {
        var step = _flow.Step;
        ReleaseStepMedia();
        _ctx?.Detach();
        _preview?.SetActive(false);
        if (_preview?.View is FrameworkElement { Parent: Panel holder } previewView) holder.Children.Remove(previewView);

        _ctx = new SettingsContext(_host.Settings, DispatcherQueue, message => _host.Log.App.Info(message.Replace("in the window", "in the welcome", StringComparison.Ordinal)));
        var spread = BuildStep(step, _ctx);
        var leaving = _stepHost.Children.OfType<FrameworkElement>().ToList();
        _stepHost.Children.Add(spread);
        if (animate && !_capture) Slide(leaving, spread, forward);
        else foreach (var old in leaving) _stepHost.Children.Remove(old);

        BuildProgress(step, animate: animate && !_capture);
        BuildButtons(animate: animate && !_capture);
        if (_active && _introOverlay is null) _primary?.Focus(FocusState.Programmatic);
        if (animate) Onstage.Announce(_stepTitle, OnboardingCopy.Announcement(step));
        UpdateMotion();
    }

    /// <summary>
    /// The new step slides in from the side it came from as the old one slides out the other way, both fading (the Mac's
    /// move-and-fade over 0.28 s); with animation effects off, a 0.18 s cross-fade.
    /// </summary>
    private void Slide(IReadOnlyList<FrameworkElement> leaving, FrameworkElement arriving, bool forward)
    {
        var motion = AnimationsEnabled();
        var duration = motion ? Onstage.Standard : Onstage.Reduced;
        var width = Math.Max(1, _stepHost.ActualWidth > 0 ? _stepHost.ActualWidth : OnboardingCopy.WindowWidth);
        var board = new Storyboard();
        Add(arriving, from: motion ? (forward ? width : -width) : 0, to: 0, opacityFrom: 0, opacityTo: 1);
        foreach (var old in leaving)
        {
            old.IsHitTestVisible = false;
            AutomationProperties.SetAccessibilityView(old, AccessibilityView.Raw);
            Add(old, from: 0, to: motion ? (forward ? -width : width) : 0, opacityFrom: 1, opacityTo: 0);
        }
        board.Completed += (_, _) =>
        {
            foreach (var old in leaving) _stepHost.Children.Remove(old);
        };
        board.Begin();

        void Add(FrameworkElement element, double from, double to, double opacityFrom, double opacityTo)
        {
            var move = new TranslateTransform { X = from };
            element.RenderTransform = move;
            element.Opacity = opacityFrom;
            EasingFunctionBase ease = motion ? new ExponentialEase { Exponent = 5, EasingMode = EasingMode.EaseOut } : new SineEase { EasingMode = EasingMode.EaseInOut };
            if (motion)
            {
                var slide = new DoubleAnimation { From = from, To = to, Duration = new Duration(duration), EasingFunction = ease };
                Storyboard.SetTarget(slide, move);
                Storyboard.SetTargetProperty(slide, "X");
                board.Children.Add(slide);
            }
            var fade = new DoubleAnimation { From = opacityFrom, To = opacityTo, Duration = new Duration(duration), EasingFunction = ease };
            Storyboard.SetTarget(fade, element);
            Storyboard.SetTargetProperty(fade, "Opacity");
            board.Children.Add(fade);
        }
    }

    private static bool AnimationsEnabled() => WindowsMotion.AnimationsEnabled();

    /// <summary>
    /// Whether the step's pictures move now: a live window (not a capture or a quiet check), Windows' animation effects
    /// on, the window active, and the opening over.
    /// </summary>
    private bool MotionAllowed() =>
        _introOverlay is null && OnboardingClips.Plays(live: !_capture && !_host.QuietWindows, reduceMotion: !AnimationsEnabled(), windowActive: _active, isUnitTesting: false);

    /// <summary>Starts or stops the step's recordings and the Discord recording, as <see cref="MotionAllowed"/> says.</summary>
    private void UpdateMotion()
    {
        if (_closed) return;
        var plays = MotionAllowed();
        foreach (var clip in _clips) clip.Set(plays);
        try
        {
            if (plays) _discordRecording?.Play();
            else _discordRecording?.Stop();
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Debug($"The Discord status recording couldn't {(plays ? "play" : "stop")}: {ex.Message}");
        }
    }

    /// <summary>
    /// A thin segment per step along the top, those reached lit in peach (lighting over 0.28 s); one element to Narrator:
    /// "Step 2 of 7", with the step's name.
    /// </summary>
    private void BuildProgress(OnboardingStep current, bool animate)
    {
        if (_segments.Count == 0)
        {
            foreach (var _ in OnboardingSteps.All)
            {
                var brush = Onstage.Brush(Onstage.Unlit);
                _segments.Add(brush);
                _progress.Children.Add(new Border
                {
                    Width = Onstage.SegmentWidth, Height = Onstage.SegmentHeight, CornerRadius = new CornerRadius(Onstage.SegmentHeight / 2), Background = brush,
                });
            }
        }
        var board = new Storyboard();
        for (var i = 0; i < _segments.Count; i++)
        {
            var colour = i <= (int)current ? Onstage.Accent : Onstage.Unlit;
            if (!animate || !AnimationsEnabled() || _segments[i].Color == colour)
            {
                _segments[i].Color = colour;
                continue;
            }
            var light = new ColorAnimation { To = colour, Duration = new Duration(Onstage.Standard), EnableDependentAnimation = true };
            Storyboard.SetTarget(light, _segments[i]);
            Storyboard.SetTargetProperty(light, "Color");
            board.Children.Add(light);
        }
        if (board.Children.Count > 0) board.Begin();
        AutomationProperties.SetName(_progress, current.Position());
        AutomationProperties.SetHelpText(_progress, current.Title());
        AutomationProperties.SetAutomationControlType(_progress, AutomationControlType.Text);
        AutomationProperties.SetAccessibilityView(_progress, AccessibilityView.Content);
        foreach (var segment in _progress.Children) AutomationProperties.SetAccessibilityView(segment, AccessibilityView.Raw);
    }

    /// <summary>Back and Continue (Done and Open Settings on the last step) at the trailing edge, fading in with the step.</summary>
    private void BuildButtons(bool animate)
    {
        _buttons.Children.Clear();
        _primary = null;
        var all = _flow.Buttons;
        foreach (var kind in all)
        {
            var primary = kind == all[^1];
            var button = new Button { Content = OnboardingCopy.Label(kind), Style = Resource<Style>(primary ? "OnstagePill" : "OnstageTextButton") };
            var help = OnboardingCopy.Help(kind, _flow);
            AutomationProperties.SetName(button, OnboardingCopy.Label(kind));
            AutomationProperties.SetHelpText(button, help);
            ToolTipService.SetToolTip(button, help);
            button.Click += (_, _) => _flow.Press(kind);
            if (animate && AnimationsEnabled())
            {
                button.Opacity = 0;
                button.OpacityTransition = new ScalarTransition { Duration = Onstage.Quick };
                button.Loaded += (_, _) => button.Opacity = 1;
            }
            _buttons.Children.Add(button);
            if (primary) _primary = button;
        }
        if (_introOverlay is not null) foreach (var button in _buttons.Children.OfType<Button>()) button.IsEnabled = false;
    }

    // ---- Capture (checks) ----

    /// <summary>
    /// <c>--onboarding-capture</c>: once the step has settled (and the look step's preview has drawn), writes the window as
    /// a PNG with PrintWindow, logs whether it ever had the foreground, then runs <paramref name="then"/> (quit).
    /// </summary>
    internal void CaptureWhenSettled(string path, string name, Action then)
    {
        var started = DateTime.UtcNow;
        var timer = DispatcherQueue.CreateTimer();
        timer.Interval = TimeSpan.FromMilliseconds(250);
        timer.Tick += (_, _) =>
        {
            var waited = DateTime.UtcNow - started;
            // The look step's preview needs the wallpaper's controller and a few frames; the others only a layout pass.
            // The opening is caught with the glass formed, under a second into its 3.25 s video (it ends on the plain logo).
            var ready = _introOverlay is not null
                ? waited > TimeSpan.FromSeconds(1.2)
                : _flow.Step == OnboardingStep.Look
                ? (_host.Controller is not null && waited > TimeSpan.FromSeconds(4)) || waited > TimeSpan.FromSeconds(12)
                : (_host.Controller is not null && waited > TimeSpan.FromSeconds(2)) || waited > TimeSpan.FromSeconds(10);
            if (!ready) return;
            timer.Stop();
            _ctx?.Refresh();
            var hwnd = Microsoft.UI.Win32Interop.GetWindowFromWindowId(AppWindow.Id);
            try
            {
                var size = WindowCapture.WritePng(hwnd, path);
                _host.Log.App.Info(size is { } s
                    ? $"Welcome capture ({name}) written to {path} ({s.Width}×{s.Height}); foreground: {WindowCapture.IsForeground(hwnd)}{(_introVideo is { } video ? $"; the opening: {video.Describe()}" : "")}."
                    : $"Welcome capture ({name}) couldn't be drawn.");
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                _host.Log.App.Warn($"Couldn't write the welcome capture to {path}.", ex);
            }
            then();
        };
        timer.Start();
    }
}
