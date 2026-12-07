// Karaoke mode's seams in the host (Mac Test Builds 180–191): the parts with windows, devices or both start once the
// controller exists and stop before it is disposed, each in its own AppHost.<Part>.cs file:
//   Chat screen's click-taking chrome            StartChatScreen / StopChatScreen            AppHost.ChatScreen.cs
//   Karaoke full screen (a topmost window)       StartKaraokeScreen / StopKaraokeScreen      AppHost.KaraokeScreen.cs
//   Scoring (WASAPI capture of the picked mics)  StartKaraokeScoring / StopKaraokeScoring    AppHost.KaraokeScoring.cs
//   Karaoke Controls, Hear mics, the Cheer pad   StartKaraokeControls / StopKaraokeControls  AppHost.KaraokeControls.cs
// Start hooks run on the start-up thread (not the UI thread: post UI work with _tray.Post); stop hooks at shutdown, off
// the UI thread, before the controller is disposed. The tray's karaoke rows reach the parts through the properties below.

using Lunalyr.Shell;
using Lunalyr.Shell.Karaoke;

namespace Lunalyr.App.Hosting;

internal sealed partial class AppHost
{
    /// <summary>The Microphones row's source (the scoring part sets it), or null: the row isn't shown.</summary>
    internal IKaraokeMicrophones? KaraokeMicrophones
    {
        get
        {
            IKaraokeMicrophones? microphones = null;
            FindKaraokeMicrophones(ref microphones);
            return microphones;
        }
    }

    /// <summary>The Full screen row's source (the full-screen part sets it), or null: the row isn't shown.</summary>
    internal IKaraokeFullScreen? KaraokeFullScreen
    {
        get
        {
            IKaraokeFullScreen? screen = null;
            FindKaraokeFullScreen(ref screen);
            return screen;
        }
    }

    /// <summary>Karaoke Controls… (the panel's row): the window, or brought forward. UI thread.</summary>
    internal void ShowKaraokeControls()
    {
        var shown = false;
        ShowKaraokeControlsWindow(ref shown);
        if (!shown) _log.Info("Karaoke Controls isn't in this build yet.");
    }

    /// <summary>Whether this build has the Karaoke Controls window (the panel shows its row only then).</summary>
    internal bool HasKaraokeControls
    {
        get
        {
            var has = false;
            HaveKaraokeControls(ref has);
            return has;
        }
    }

    /// <summary>Starts every karaoke part (after the music video, before Discord).</summary>
    private void StartKaraoke(AppController controller)
    {
        StartChatScreen(controller);
        StartKaraokeScreen(controller);
        StartKaraokeScoring(controller);
        StartKaraokeControls(controller);
    }

    /// <summary>Stops every karaoke part, the last started first.</summary>
    private void StopKaraoke()
    {
        StopKaraokeControls();
        StopKaraokeScoring();
        StopKaraokeScreen();
        StopChatScreen();
    }

    partial void StartChatScreen(AppController controller);
    partial void StopChatScreen();

    partial void StartKaraokeScreen(AppController controller);
    partial void StopKaraokeScreen();
    partial void FindKaraokeFullScreen(ref IKaraokeFullScreen? screen);

    partial void StartKaraokeScoring(AppController controller);
    partial void StopKaraokeScoring();
    partial void FindKaraokeMicrophones(ref IKaraokeMicrophones? microphones);

    partial void StartKaraokeControls(AppController controller);
    partial void StopKaraokeControls();

    /// <summary>Shows (or brings forward) the Karaoke Controls window and sets <paramref name="shown"/>. UI thread.</summary>
    partial void ShowKaraokeControlsWindow(ref bool shown);

    /// <summary>Sets <paramref name="has"/> when this build has the Karaoke Controls window.</summary>
    partial void HaveKaraokeControls(ref bool has);
}
