// Karaoke's drama backdrop, ported from the Mac's KaraokeDramas.swift (Test Build 186, b165366; Lunalyr's own lines, none
// from a99fd65): a song with no music video gets what coin-karaoke rooms show, a muted random part of a long official
// K-drama compilation (or the music-stage one) in YouTube's embedded player. Six fixed videos the owner approved; nothing is
// searched for. Every 20–30 seconds it cuts to another random part, of the same video or another. It runs on its own clock,
// never the song's, and is never the song's music video: MusicVideoController knows nothing of it. This file holds the
// pure parts: the list, the picks, the back-off, the crop that hides the burnt-in captions, which background shows where,
// and why the dramas move or hold still. The reel is KaraokeDramaReel.cs, the player's steering KaraokeDramaDirector.cs.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.MusicVideo;

namespace Lunalyr.Core.Karaoke.Backdrop;

/// <summary>One compilation: its YouTube id and its length in seconds (from the research; the player's own length replaces it once known).</summary>
public readonly record struct KaraokeDrama(string Id, double Length);

/// <summary>The approved compilations (Mac <c>KaraokeDramas</c>).</summary>
public static class KaraokeDramas
{
    /// <summary>The six picks, about 30 hours in all, from four broadcasters.</summary>
    public static IReadOnlyList<KaraokeDrama> Reel { get; } =
    [
        new("hMMaBM8An9I", 9 * 3600 + 3 * 60 + 29), // Suspicious Partner, SBS Catch
        new("hoRevaSstRk", 5 * 3600 + 24 * 60 + 25), // Fight for My Way, KBS Drama
        new("V76hpyni9Ms", 4 * 3600 + 49 * 60 + 43), // Descendants of the Sun, KBS Drama
        new("f0pFofzPNt8", 3 * 3600 + 50 * 60 + 2), // Hotel del Luna, Diggle (CJ ENM)
        new("p4M7kTa2vnw", 2 * 3600 + 24 * 60 + 37), // Lovely Runner, tvN D ENT
        new("FZSLWGqF4P0", 1 * 3600 + 57 * 60 + 31), // Show! Music Core 2026 H1 stages, MBCkpop
    ];

    /// <summary>
    /// YouTube's oEmbed address for a video: the one check made per video. The same address the music video asks for a
    /// video's shape (<see cref="YouTubeVideoShape.Url"/>), so the app's HTTP client already allows it. Null for a bad id.
    /// </summary>
    public static Uri? OEmbedUrl(string videoId) => YouTubeVideoShape.Url(videoId);
}

/// <summary>Which compilation, where in it, and when to cut away (Mac <c>KaraokeDramaPick</c>). Pure: the random numbers come from the caller.</summary>
public static class KaraokeDramaPick
{
    /// <summary>Never this close to a video's start or end (title cards, credits, end screens).</summary>
    public const double Edge = 180;

    /// <summary>How long a part plays before the cut to the next one: 20 to 30 seconds.</summary>
    public const double JumpEveryLower = 20, JumpEveryUpper = 30;

    /// <summary>A cut within the same video lands at least this far from where it was.</summary>
    public const double JumpDistance = 120;

    /// <summary>The chance that a cut goes to another video (when there is one).</summary>
    public const double OtherVideoChance = 0.5;

    /// <summary>A video from <paramref name="candidates"/>, never <paramref name="last"/> unless it is the only one; null from none.</summary>
    public static string? Video(IReadOnlyList<string> candidates, string? last, Random random)
    {
        var fresh = candidates.Where(c => c != last).ToList();
        var from = fresh.Count == 0 ? candidates : fresh;
        return from.Count == 0 ? null : from[random.Next(from.Count)];
    }

    /// <summary>Where a part may start in a video of <paramref name="length"/> seconds: clear of the first and last <see cref="Edge"/>; the middle of a video too short for that.</summary>
    public static (double Lower, double Upper) Bounds(double length)
    {
        if (!double.IsFinite(length) || length <= 0) return (0, 0);
        if (length <= 2 * Edge) return (length / 2, length / 2);
        return (Edge, length - Edge);
    }

    /// <summary>A start point inside <see cref="Bounds"/>; at least <see cref="JumpDistance"/> from <paramref name="current"/> when it can be (a few draws, then the last one).</summary>
    public static double Start(double length, Random random, double? current = null)
    {
        var (lower, upper) = Bounds(length);
        if (!(upper > lower)) return lower;
        var pick = Between(lower, upper, random);
        if (current is { } now && double.IsFinite(now))
        {
            for (var i = 0; i < 8 && Math.Abs(pick - now) < JumpDistance; i++) pick = Between(lower, upper, random);
        }
        return pick;
    }

    /// <summary>How long the next part plays.</summary>
    public static double JumpDelay(Random random) => Between(JumpEveryLower, JumpEveryUpper, random);

    /// <summary>Whether a cut goes to another video: never when there is no other.</summary>
    public static bool CutsToAnotherVideo(int others, Random random) => others > 0 && random.NextDouble() < OtherVideoChance;

    private static double Between(double lower, double upper, Random random) => lower + (upper - lower) * random.NextDouble();
}

/// <summary>How fast failures are retried, so a run of errors never loops quickly (Mac <c>KaraokeDramaBackoff</c>).</summary>
public static class KaraokeDramaBackoff
{
    /// <summary>After <paramref name="failuresInARow"/> failures in a row (the first is 1), the next video is tried this long after: 1, 2, 4, 8 … seconds, at most 5 minutes.</summary>
    public static double RetryDelay(int failuresInARow)
    {
        if (failuresInARow <= 0) return 0;
        return Math.Min(300, Math.Pow(2, Math.Min(failuresInARow - 1, 20)));
    }

    /// <summary>
    /// A video that failed to load (not refused: offline, no answer in time, player error 5) rests this long before it is
    /// tried again: 2, 4, 8 … minutes after its first, second, third failure, at most 30 minutes.
    /// </summary>
    public static double Rest(int failures) => Math.Min(1800, 120 * Math.Pow(2, Math.Max(0, Math.Min(failures - 1, 10))));
}

/// <summary>A rectangle, top-left origin (y down), in the container's units.</summary>
public readonly record struct KaraokeRect(double X, double Y, double Width, double Height)
{
    public static KaraokeRect Zero { get; } = default;

    public double MaxX => X + Width;
    public double MaxY => Y + Height;
    public double MidX => X + Width / 2;

    public KaraokeRect Intersection(KaraokeRect other)
    {
        var x = Math.Max(X, other.X);
        var y = Math.Max(Y, other.Y);
        var right = Math.Min(MaxX, other.MaxX);
        var bottom = Math.Min(MaxY, other.MaxY);
        return right > x && bottom > y ? new KaraokeRect(x, y, right - x, bottom - y) : Zero;
    }
}

/// <summary>
/// Where the 16:9 player sits on the screen (Mac <c>KaraokeDramaCrop</c>). The compilations burn their captions into the
/// bottom of the picture, so the player is drawn large enough that its bottom <see cref="CaptionShare"/> falls below the
/// screen's foot. It is anchored to the top: everything it has to lose beyond that comes off the bottom too (a 21:9
/// screen loses more there), except YouTube's title strip, which comes back after every cut and is pushed just off the top
/// (<see cref="TitleStrip"/>), as a filled music video pushes it off with its overscan.
/// </summary>
public static class KaraokeDramaCrop
{
    /// <summary>The share of the picture's height cut off the bottom.</summary>
    public const double CaptionShare = 0.16;

    /// <summary>Points of the player above the screen's top edge: YouTube's title and channel strip (<see cref="MusicVideoOverlayMask.TopBand"/>).</summary>
    public const double TitleStrip = MusicVideoOverlayMask.TopBand;

    public const double Aspect = MusicVideoFramings.YouTubeAspect;

    /// <summary>
    /// The player's frame in a container of <paramref name="width"/> × <paramref name="height"/> (top-left origin; it runs
    /// past the container's edges, which clip it): the smallest 16:9 frame that covers the container with
    /// <paramref name="titleStrip"/> above it and at least <see cref="CaptionShare"/> of its height below it, centred across.
    /// On Windows the container is in pixels, so the strip is <see cref="TitleStrip"/> times the display's scale.
    /// </summary>
    public static KaraokeRect PlayerRect(double width, double height, double titleStrip = TitleStrip)
    {
        if (!double.IsFinite(width) || !double.IsFinite(height) || width <= 0 || height <= 0) return KaraokeRect.Zero;
        var playerHeight = Math.Max(width / Aspect, (height + titleStrip) / (1 - CaptionShare));
        var playerWidth = playerHeight * Aspect;
        return new KaraokeRect((width - playerWidth) / 2, -titleStrip, playerWidth, playerHeight);
    }

    /// <summary>The part of the picture on screen, as shares of its width and height (top-left origin).</summary>
    public static KaraokeRect VisibleShare(double width, double height, double titleStrip = TitleStrip)
    {
        var player = PlayerRect(width, height, titleStrip);
        if (player.Width <= 0 || player.Height <= 0) return KaraokeRect.Zero;
        var seen = player.Intersection(new KaraokeRect(0, 0, width, height));
        return new KaraokeRect((seen.X - player.X) / player.Width, (seen.Y - player.Y) / player.Height,
            seen.Width / player.Width, seen.Height / player.Height);
    }
}

/// <summary>What Karaoke shows behind the lyrics (Mac <c>KaraokeBackdrop.Pick</c>).</summary>
public enum KaraokeBackdropPick
{
    MusicVideo,
    /// <summary>The song's video is still being looked for.</summary>
    MusicVideoPending,
    Dramas,
    Scene,
    MyVideos,
    /// <summary>The wallpaper as chosen, Karaoke's own background left out.</summary>
    Wallpaper,
}

/// <summary>Which background, where (Mac <c>KaraokeBackdrop</c>).</summary>
public static class KaraokeBackdrop
{
    /// <summary>
    /// The fallback order. "Music Video, Else Dramas": the song's own music video when one was found; while it is looked
    /// for, the stand-in (or the dramas, when they are on screen already, so a song change doesn't blink); else the
    /// dramas; else the scene. "Dramas" always uses the compilations, else the scene.
    /// </summary>
    public static KaraokeBackdropPick Pick(KaraokeBackground background, bool musicVideo, bool awaitingMusicVideo, bool dramas,
        bool dramasOnScreen, bool myVideosUsable) => background switch
    {
        KaraokeBackground.Wallpaper => KaraokeBackdropPick.Wallpaper,
        KaraokeBackground.Scene => KaraokeBackdropPick.Scene,
        KaraokeBackground.MyVideos => myVideosUsable ? KaraokeBackdropPick.MyVideos : KaraokeBackdropPick.Scene,
        KaraokeBackground.Dramas => dramas ? KaraokeBackdropPick.Dramas : KaraokeBackdropPick.Scene,
        _ when musicVideo => KaraokeBackdropPick.MusicVideo,
        _ when awaitingMusicVideo => dramas && dramasOnScreen ? KaraokeBackdropPick.Dramas : KaraokeBackdropPick.MusicVideoPending,
        _ => dramas ? KaraokeBackdropPick.Dramas : KaraokeBackdropPick.Scene,
    };

    /// <summary>
    /// Whether <paramref name="display"/> plays the dramas. YouTube lets one embedded player play by itself at a time, so
    /// only one display does: the raised karaoke screen; else where the music video would show, the display picked for
    /// videos (<paramref name="displayPickedForVideos"/>) or the main display among several. Every other display shows
    /// the scene. Null is never a display (the Settings preview).
    /// </summary>
    public static bool ShowsDramas(string? display, string? karaokeScreen, bool showsMusicVideoHere, bool displayPickedForVideos,
        string main)
    {
        if (display is null) return false;
        if (karaokeScreen is not null) return display == karaokeScreen;
        if (!showsMusicVideoHere) return false;
        if (displayPickedForVideos) return true;
        return display == main;
    }
}

/// <summary>
/// Why the dramas move or hold still (Mac <c>KaraokeDramaPause</c>): as the music video, they hold while the music is
/// paused (Karaoke pauses it at each song's end, KaraokeSongEnd), while the wallpaper is paused or covered, and while
/// their layer fades out.
/// </summary>
public static class KaraokeDramaPause
{
    public static MusicVideoHold Hold(bool surfacePaused, bool musicPlaying, bool current)
    {
        if (!current) return MusicVideoHold.Outgoing;
        if (surfacePaused) return MusicVideoHold.WallpaperPaused;
        return musicPlaying ? MusicVideoHold.Live : MusicVideoHold.UserPaused;
    }

    /// <summary>The holds that keep a picture on screen rather than moving (the Mac's <c>MusicVideoHold.keepsFrame</c>).</summary>
    public static bool KeepsFrame(MusicVideoHold hold) =>
        hold is MusicVideoHold.UserPaused or MusicVideoHold.WallpaperPaused or MusicVideoHold.Outgoing;
}
