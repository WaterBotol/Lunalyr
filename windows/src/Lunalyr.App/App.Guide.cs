using Lunalyr.App.Guide;
using Lunalyr.App.Tray;
using Lunalyr.Shell.Guide;

namespace Lunalyr.App;

public partial class App
{
    private GuideWindow? _guide;

    /// <summary>
    /// Opening the Lunalyr Guide (the Mac's <c>LunalyrNavigation.openGuide</c>): Settings › General's Lunalyr Guide…, and
    /// later the tray panel's row and the welcome's last step. Only ever from the person's click.
    /// </summary>
    internal static GuideNavigation GuideNavigation { get; } = new(topic => (Current as App)?.ShowGuide(topic));

    /// <summary>The guide, at <paramref name="topic"/> when one is given, or brought forward and turned to it if open.</summary>
    private void ShowGuide(GuideTopic? topic)
    {
        try
        {
            if (_guide is not { IsOpen: true }) _guide = new GuideWindow(_host, page => ShowSettings(page), ShellUrlLauncher.Instance.Launch);
            _guide.Open(topic, _host.QuietWindows);
        }
        catch (Exception ex)
        {
            // The guide not opening must not take Lunalyr down.
            _host.ReportCrash(ex, "Lunalyr Guide window", fatal: false);
        }
    }
}
