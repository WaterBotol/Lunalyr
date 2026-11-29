using Lunalyr.App.Extras;

namespace Lunalyr.App;

public partial class App
{
    private KaraokeGuideWindow? _karaokeGuide;

    /// <summary>The Karaoke how-to, or brought forward if open (the Mac's one window per app).</summary>
    internal void ShowKaraokeGuide()
    {
        try
        {
            if (_karaokeGuide is not { IsOpen: true }) _karaokeGuide = new KaraokeGuideWindow(_host);
            _karaokeGuide.Open(_host.QuietWindows);
        }
        catch (Exception ex)
        {
            // The how-to not opening must not take Lunalyr down; Karaoke works without it.
            _host.ReportCrash(ex, "Karaoke how-to window", fatal: false);
        }
    }
}
