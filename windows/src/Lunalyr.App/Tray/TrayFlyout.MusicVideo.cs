using Lunalyr.App.MusicVideo;
using Lunalyr.Core.MusicVideo;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.System;

namespace Lunalyr.App.Tray;

// The tray flyout's music video rows: the Mac's MenuBarWallpaperControls (Open video on YouTube, Search YouTube…, Tap to
// sync, Video earlier and Video later, "Video timing: +x s" and the tap's note; Lunalyr's own lines), shown while Music
// video is the wallpaper and a song plays. (Align…, which lined the video up by dragging its own bar, went with the Mac's
// 7d536c0: Earlier, Later and Tap to sync set a video's timing.)
public sealed partial class TrayFlyout
{
    private HyperlinkButton? _openVideo, _searchVideo;
    private Button? _videoTap, _videoEarlier, _videoLater;
    private TextBlock? _videoTiming, _videoNote;

    private static MusicVideoController? Video => MusicVideoUi.Controller;

    private void SetUpMusicVideo()
    {
        var links = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        _openVideo = new HyperlinkButton { Content = "Open video on YouTube", Padding = new Thickness(0, 2, 0, 2) };
        ToolTipService.SetToolTip(_openVideo, "Opens the video in your browser at the song’s position");
        _openVideo.Click += (_, _) =>
        {
            if (Video?.CurrentWatchUrl is { } url && MusicVideoUi.OpenUrl is { } open)
            {
                open(url);
                Hide();
            }
        };
        _searchVideo = new HyperlinkButton { Content = "Search YouTube…", Padding = new Thickness(0, 2, 0, 2) };
        ToolTipService.SetToolTip(_searchVideo, "Search YouTube for this song and pick the video to use");
        _searchVideo.Click += (_, _) =>
        {
            Hide();
            _host.OpenMusicVideoSearch();
        };
        links.Children.Add(_openVideo);
        links.Children.Add(_searchVideo);
        MusicVideoPanel.Children.Add(links);

        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        _videoTap = SmallButton("Tap to sync", "Click, then press any key the moment the singing starts in the video", () => Video?.TapSyncButton());
        _videoEarlier = SmallButton("Earlier", "The video lags the music: show it a quarter second sooner (kept for this video)", () => Video?.VideoEarlier());
        _videoLater = SmallButton("Later", "The video runs ahead of the music: show it a quarter second later (kept for this video)", () => Video?.VideoLater());
        AutomationProperties.SetName(_videoEarlier, "Video earlier");
        AutomationProperties.SetName(_videoLater, "Video later");
        row.Children.Add(_videoTap);
        row.Children.Add(_videoEarlier);
        row.Children.Add(_videoLater);
        MusicVideoPanel.Children.Add(row);

        _videoTiming = new TextBlock { Style = (Style)Root.Resources["Caption"] };
        _videoNote = new TextBlock { Style = (Style)Root.Resources["Caption"], TextWrapping = TextWrapping.Wrap };
        AutomationProperties.SetLiveSetting(_videoNote, AutomationLiveSetting.Polite);
        MusicVideoPanel.Children.Add(_videoTiming);
        MusicVideoPanel.Children.Add(_videoNote);

        // Tap to sync takes a plain key pressed in the panel while it waits (as in Settings).
        // Before any control sees it (PreviewKeyDown): Space or Enter on a focused button never taps and presses it too.
        Root.AddHandler(UIElement.PreviewKeyDownEvent, new KeyEventHandler((_, e) =>
        {
            if (Video is not { } video) return;
            if (video.TapState is MusicVideoTapState.Armed
                     && video.TapKey((int)e.Key, Down(VirtualKey.Control) || Down(VirtualKey.Menu) || Down(VirtualKey.LeftWindows) || Down(VirtualKey.RightWindows),
                         e.KeyStatus.WasKeyDown, e.OriginalSource is TextBox)) e.Handled = true;
        }), handledEventsToo: true);
    }

    private static bool Down(VirtualKey key) =>
        Microsoft.UI.Input.InputKeyboardSource.GetKeyStateForCurrentThread(key).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);

    private Button SmallButton(string text, string help, Action click)
    {
        var button = new Button { Content = text, Padding = new Thickness(10, 4, 10, 5) };
        ToolTipService.SetToolTip(button, help);
        AutomationProperties.SetHelpText(button, help);
        button.Click += (_, _) => click();
        return button;
    }

    /// <summary>The rows, from the controller and the settings.</summary>
    private void RefreshMusicVideo()
    {
        var video = Video;
        var shown = video is not null && _host.Settings.Current.BackgroundMode == "musicVideo" && video.HasSong;
        MusicVideoPanel.Visibility = shown ? Visibility.Visible : Visibility.Collapsed;
        if (!shown || video is null) return;
        _openVideo!.Visibility = video.ShowingYouTubeId is not null && MusicVideoUi.OpenUrl is not null ? Visibility.Visible : Visibility.Collapsed;
        _searchVideo!.Visibility = MusicVideoUi.Keys is not null ? Visibility.Visible : Visibility.Collapsed;
        var canTap = video.CanTapSync;
        _videoTap!.Content = MusicVideoTapSync.ButtonTitle(video.TapState);
        _videoTap.IsEnabled = canTap;
        _videoEarlier!.IsEnabled = _videoLater!.IsEnabled = canTap;
        _videoTiming!.Text = $"Video timing: {MusicVideoTiming.Format(video.CurrentOffset)}";
        _videoNote!.Text = MusicVideoTapSync.Note(video.TapState) ?? "";
        _videoNote.Visibility = _videoNote.Text.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
    }
}
