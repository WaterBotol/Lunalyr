using Lunalyr.Shell.Settings;
using Microsoft.UI.Xaml;

namespace Lunalyr.App.Tray;

// The tray panel's karaoke rows (the Mac's MenuBarKaraokeRows, MenuBarKaraoke.swift, Test Builds 180–191), shown under
// the switches while Karaoke is on. The Microphones and Full screen rows come from AppHost's IKaraokeMicrophones and
// IKaraokeFullScreen, and Karaoke Controls… from AppHost.ShowKaraokeControls (AppHost.Karaoke.cs).
public sealed partial class TrayFlyout
{
    /// <summary>The karaoke rows follow the settings (and show only while Karaoke is on).</summary>
    private void RefreshKaraokePanel(AppSettings settings)
    {
        KaraokePanel.Visibility = settings.Karaoke && KaraokePanel.Children.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
    }
}
