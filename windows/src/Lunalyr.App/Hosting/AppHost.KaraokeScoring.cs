// Karaoke scoring in the host (Mac Test Builds 180–191): the picked microphones through WASAPI, the PC's audio through
// System audio's capture (a listener), the voice separator when this build has one, and the UltraStar charts kept in
// %LOCALAPPDATA%\Lunalyr\Melodies (Song Melodies). Nothing opens under --demo or --no-playback: one gate closes the
// microphones and the PC's audio alike.

using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Karaoke.Tunes;
using Lunalyr.Core.Playback;
using Lunalyr.Platform.Audio;
using Lunalyr.Shell;
using Lunalyr.Shell.Karaoke;

namespace Lunalyr.App.Hosting;

internal sealed partial class AppHost
{
    private KaraokeScoringService? _karaokeScoring;
    private WasapiMicrophones? _microphones;

    /// <summary>Whether this run may open a microphone or listen to the PC's audio for scoring.</summary>
    private bool KaraokeAudioAllowed => !_options.Demo && !PlaybackGuard.Process.IsBlocked;

    partial void StartKaraokeScoring(AppController controller)
    {
        var microphones = new WasapiMicrophones(Log, () => KaraokeAudioAllowed);
        IVoiceSeparator? separator = null;
        FindVoiceSeparator(ref separator);
        var service = new KaraokeScoringService(new KaraokeScoringService.Wiring
        {
            Settings = () => _settings.Current,
            UpdateSettings = change => _settings.Update(change),
            Song = controller.KaraokeScoringSong,
            MakeInput = microphones.MakeInput,
            Devices = microphones,
            Music = _systemAudio?.KaraokeMusic(() => KaraokeAudioAllowed),
            Separator = separator,
            Guides = new KaraokeTuneStore(Path.Combine(DataRoot, "Melodies")),
            Log = Log,
        });
        _microphones = microphones;
        _karaokeScoring = service;
        controller.UseKaraokeScoring(service);
        service.Start();
        if (!KaraokeAudioAllowed) _log.Info("Karaoke scoring: microphones and the PC's audio stay closed in this run (--demo or --no-playback).");
        if (separator is null) _log.Debug("Karaoke scoring: no voice separator in this build; Pitch uses Key fit alone.");
    }

    partial void StopKaraokeScoring()
    {
        _controller?.UseKaraokeScoring(null);
        _karaokeScoring?.Dispose();
        _karaokeScoring = null;
        _microphones?.CloseAll();
        _microphones = null;
    }

    partial void FindKaraokeMicrophones(ref IKaraokeMicrophones? microphones) => microphones ??= _karaokeScoring;

    /// <summary>The voice separator for scoring's reference melody (the SCNet port sets it when this build has it).</summary>
    partial void FindVoiceSeparator(ref IVoiceSeparator? separator);
}
