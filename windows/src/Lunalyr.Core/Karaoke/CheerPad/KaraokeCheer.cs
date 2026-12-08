// The Cheer pad (Karaoke Controls › Cheer Pad): four sound tiles, four silent emoji that float up the TV, and an
// automatic cheer when the end card shows a score of 90 or more. Sounds and emoji are separate, so a room can have
// either without the other. Ported from the Mac's KaraokeCheer.swift and KaraokeCheerPlayer.swift's protocol and
// silent player (b9f8b37; Test Builds 180–191, Lunalyr's own lines).
//
// The emoji are drawn on the karaoke screen (Render's KaraokeCheerLayer) from the board's floats and the wall clock
// alone, so any frame is a pure function of its time. The board is written on the UI thread and read on the render
// thread: it swaps an immutable array under a lock.

using Lunalyr.Core.Compositions;

namespace Lunalyr.Core.Karaoke.CheerPad;

/// <summary>One emoji in the air: what, when it was sent (wall clock, s) and its place in the lane.</summary>
/// <param name="Seed">0 ..&lt; 1: where in the lane it rises, and its sway's phase.</param>
public readonly record struct KaraokeCheerFloat(int Id, string Emoji, double Born, double Seed);

/// <summary>A float's pose: its centre, its scale against the lane's size, opacity and tilt (degrees).</summary>
public readonly record struct KaraokeCheerPose(double X, double Y, double Scale, double Opacity, double Tilt);

/// <summary>
/// Where the emoji rise: a lane at the right edge of the layer, its foot kept above the lyric rows and its head below
/// the corner title.
/// </summary>
public readonly record struct KaraokeCheerLane
{
    /// <summary>The lane, as shares of the width.</summary>
    public const double Left = 0.885, Right = 0.965;
    /// <summary>The path, as shares of the height: from <see cref="From"/> up to <see cref="To"/>.</summary>
    public const double From = 0.585, To = 0.10;
    /// <summary>Where the lane stops with the corner title top right.</summary>
    public const double ToUnderTitle = 0.16;
    public const double SizeShare = 0.068;
    /// <summary>±18 px at 1080p.</summary>
    public const double SwayShare = 18.0 / 1080;
    /// <summary>Room kept between an emoji's ink and the lyrics' (share of height).</summary>
    public const double GapShare = 0.012;
    /// <summary>Half an emoji's ink, tilted and at full size, against its size.</summary>
    public const double InkHalf = 0.56;
    /// <summary>Band's band, as a share of the layer's height at the shipped size (Render's <c>KaraokeStage.BandShare</c>).</summary>
    public const double BandShare = 0.27;

    /// <summary>The emoji's centre runs between these (before its sway).</summary>
    public double MinX { get; }
    public double MaxX { get; }
    /// <summary>The centre starts at <see cref="Bottom"/> and rises to <see cref="Top"/>.</summary>
    public double Bottom { get; }
    public double Top { get; }
    /// <summary>The emoji's size, and its sway either side.</summary>
    public double Size { get; }
    public double Sway { get; }

    /// <summary>
    /// The lane in a layer <paramref name="width"/> by <paramref name="height"/>. <paramref name="lyricTop"/> is the highest
    /// the lyric rows' ink reaches in the lane's columns (null: none there), and the lane's foot stays above it; the head
    /// stops lower under a title in the top-right corner.
    /// </summary>
    public KaraokeCheerLane(double width, double height, double? lyricTop, bool titleTopRight = false, double topInset = 0)
    {
        Size = height * SizeShare;
        Sway = height * SwayShare;
        // On a screen narrower than 16:9 the emoji (sized by the height) would sway past the right edge: the lane's far
        // side comes in.
        MaxX = Math.Min(width * Right, width - Sway - Size * InkHalf);
        MinX = Math.Min(width * Left, MaxX);
        Top = height * (titleTopRight ? ToUnderTitle : To) + topInset;
        var foot = height * From;
        if (lyricTop is { } lyrics) foot = Math.Min(foot, lyrics - height * GapShare - Size * InkHalf);
        // Lyrics set very high leave no room to rise: the emoji fade where they are rather than cross the words.
        Bottom = Math.Max(Top, foot);
    }

    /// <summary>Whether Stage or Neon sets its rows wider apart: a song with readings or backing lines.</summary>
    public static bool Spaced(KaraokeSchedule schedule, Func<int, bool> hasReading)
    {
        ArgumentNullException.ThrowIfNull(schedule);
        ArgumentNullException.ThrowIfNull(hasReading);
        return schedule.Backing.Count > 0 || schedule.Lines.Any(l => hasReading(l.Row));
    }

    /// <summary>
    /// The highest the lyrics' ink reaches in the lane's columns, for <paramref name="look"/> in a layer
    /// <paramref name="height"/> tall at karaoke's <paramref name="scale"/> (<see cref="KaraokeLayout.Scale(double)"/>): the
    /// top row's capitals (and kanji, with their edge) for Stage, its glow for Neon, the band's soft top for Band. Scroll's
    /// lines end short of the lane, and Text messages' thread fills the layer: null. <paramref name="plan"/> is the song's
    /// row spacing as the stage set it, when known. A song with backing words on their own <paramref name="lane"/> (Stage,
    /// Neon, Band; <see cref="KaraokeBackingLane"/>) reaches up to the lane's capitals, Band's band over it (the Mac's
    /// db72d4b and 47c23fb).
    /// </summary>
    public static double? LyricTop(KaraokeLook look, double height, double scale, bool spaced, KaraokeStackPlan? plan = null, bool lane = false)
    {
        var type = TypeSize(look, height, scale);
        double TopRow() => plan is not null
            ? plan.Baselines(height, type, 0).Top
            : KaraokeLayout.Baselines(height, type, spaced, 0).Top;
        var laneTop = lane && KaraokeBackingLane.HasLane(look)
            ? type * (KaraokeBackingLane.Rise(look) + KaraokeBackingLane.Size * 0.9) : 0;
        switch (look)
        {
            case KaraokeLook.Stage:
                return TopRow() - Math.Max(type * 0.9, laneTop);
            case KaraokeLook.Neon:
                return TopRow() - Math.Max(type * 1.0, laneTop);
            case KaraokeLook.Band:
                var bandTop = height * (1 - BandShare * Math.Sqrt(Math.Max(0, scale)));
                // The band reaches over a backing lane.
                if (lane && plan is not null)
                {
                    var main = KaraokeLayout.BandMain(bandTop, height, type, plan);
                    return Math.Min(bandTop, main - type * (KaraokeBackingLane.Rise(KaraokeLook.Band) + KaraokeBackingLane.Size * 1.15))
                           - height * 0.05;
                }
                return bandTop - height * 0.05;
            default:
                return null;
        }
    }

    /// <summary><paramref name="look"/>'s type size at karaoke's <paramref name="scale"/> (the Mac's <c>KaraokeStage.typeSize</c>).</summary>
    public static double TypeSize(KaraokeLook look, double height, double scale)
    {
        var share = look switch
        {
            KaraokeLook.Band => KaraokeType.Size.Band,
            KaraokeLook.Scroll => KaraokeType.Size.Scroll,
            _ => KaraokeType.Size.Stage,
        };
        return Math.Max(KaraokeLayout.SmallestType, Math.Round(share * Math.Max(0, height) * scale, MidpointRounding.AwayFromZero));
    }
}

/// <summary>The float's motion, a pure function of its age.</summary>
public static class KaraokeCheerMotion
{
    /// <summary>Each float lives 3 s and never loops.</summary>
    public const double Life = 3.0;
    public const double PopIn = 0.28, PopFrom = 0.55, FadeIn = 0.12, FadeOut = 0.6, SwayHz = 0.55, Tilt = 8.0;
    /// <summary>Reduce Motion: a fade in at a fixed spot, a hold, a fade out.</summary>
    public const double CalmIn = 0.18, CalmHold = 1.2, CalmOut = 0.18;
    public const double CalmLife = CalmIn + CalmHold + CalmOut;

    public static double LifeFor(bool reduceMotion) => reduceMotion ? CalmLife : Life;

    /// <summary>The rise along the path at <paramref name="u"/> (0…1 of the life): 1 − (1 − u)^1.4.</summary>
    public static double Rise(double u)
    {
        var t = Math.Clamp(u, 0, 1);
        return 1 - Math.Pow(1 - t, 1.4);
    }

    /// <summary>Where a float <paramref name="age"/> seconds old is drawn, or null before it is sent and after it has gone.</summary>
    public static KaraokeCheerPose? Pose(double age, double seed, in KaraokeCheerLane lane, bool reduceMotion)
    {
        if (!(age >= 0) || age >= LifeFor(reduceMotion)) return null;
        var x = lane.MinX + (lane.MaxX - lane.MinX) * seed;
        if (reduceMotion)
        {
            // A fixed spot in the lane, spread by the seed so floats sent together don't sit on one another.
            var spot = 0.2 + 0.6 * Fract(seed * 7.31);
            var calmY = lane.Bottom + (lane.Top - lane.Bottom) * spot;
            var calm = Math.Min(1, age / CalmIn) * Math.Min(1, (CalmLife - age) / CalmOut);
            return new KaraokeCheerPose(x, calmY, 1, Math.Max(0, calm), 0);
        }
        var y = lane.Bottom + (lane.Top - lane.Bottom) * Rise(age / Life);
        var phase = 2 * Math.PI * (SwayHz * age + seed * 3);
        var pop = Math.Min(1, age / PopIn);
        var scale = PopFrom + (1 - PopFrom) * (1 - Math.Pow(1 - pop, 3));
        var opacity = Math.Min(1, age / FadeIn) * Math.Min(1, (Life - age) / FadeOut);
        return new KaraokeCheerPose(x + lane.Sway * Math.Sin(phase), y, scale, Math.Max(0, opacity), Tilt * Math.Cos(phase));
    }

    /// <summary>The <paramref name="n"/>th float's seed: golden-ratio steps, so floats sent one after another take different places in the lane.</summary>
    public static double Seed(int n) => Fract(0.5 + n * 0.618_033_988_75);

    public static double Fract(double x) => x - Math.Floor(x);
}

/// <summary>The emoji in the air, shared by every karaoke surface. Written on the UI thread, read on the render thread.</summary>
public sealed class KaraokeCheerBoard
{
    /// <summary>At most this many at once; another drops the oldest.</summary>
    public const int Cap = 24;

    private readonly Lock _gate = new();
    private KaraokeCheerFloat[] _floats = [];
    private int _sent;

    /// <summary>The floats, oldest first (a snapshot).</summary>
    public IReadOnlyList<KaraokeCheerFloat> Floats => Volatile.Read(ref _floats);

    /// <summary>Raised after each <see cref="Add"/> (on the adding thread).</summary>
    public event Action? Changed;

    /// <summary>Sends <paramref name="emoji"/> up the lane at <paramref name="time"/> (wall clock; may be a moment ahead, for a burst).</summary>
    public void Add(string emoji, double time)
    {
        ArgumentNullException.ThrowIfNull(emoji);
        lock (_gate)
        {
            var next = _floats.Where(f => f.Born + KaraokeCheerMotion.Life > time).ToList();
            next.Add(new KaraokeCheerFloat(_sent, emoji, time, KaraokeCheerMotion.Seed(_sent)));
            _sent++;
            if (next.Count > Cap) next.RemoveRange(0, next.Count - Cap);
            Volatile.Write(ref _floats, [.. next]);
        }
        Changed?.Invoke();
    }

    /// <summary>The floats drawn at <paramref name="time"/>.</summary>
    public IReadOnlyList<KaraokeCheerFloat> Alive(double time, bool reduceMotion)
    {
        var life = KaraokeCheerMotion.LifeFor(reduceMotion);
        return [.. Floats.Where(f => time >= f.Born && time < f.Born + life)];
    }

    /// <summary>When the last float ends, or null with none.</summary>
    public double? End(bool reduceMotion)
    {
        var floats = Floats;
        return floats.Count == 0 ? null : floats.Max(f => f.Born) + KaraokeCheerMotion.LifeFor(reduceMotion);
    }
}

/// <summary>
/// Decides when the automatic cheer goes off: once per song, as its result arrives (the end card coming in), when the
/// score is <see cref="Threshold"/> or more and the switch is on. A song starting (no result) arms it again.
/// </summary>
public struct KaraokeAutoCheerGate : IEquatable<KaraokeAutoCheerGate>
{
    public const int Threshold = 90;
    private bool _spent;

    /// <summary>Feed it every published result's score (null: no result yet). True when the cheer should go off now.</summary>
    public bool Observe(int? total, bool enabled)
    {
        if (total is null)
        {
            _spent = false;
            return false;
        }
        if (_spent) return false;
        _spent = true;
        return enabled && total >= Threshold;
    }

    public readonly bool Equals(KaraokeAutoCheerGate other) => _spent == other._spent;
    public override readonly bool Equals(object? obj) => obj is KaraokeAutoCheerGate other && Equals(other);
    public override readonly int GetHashCode() => _spent.GetHashCode();
    public static bool operator ==(KaraokeAutoCheerGate left, KaraokeAutoCheerGate right) => left.Equals(right);
    public static bool operator !=(KaraokeAutoCheerGate left, KaraokeAutoCheerGate right) => !left.Equals(right);
}

/// <summary>
/// Plays the Cheer pad's sounds (the Mac's <c>KaraokeCheerPlaying</c>). The app's is Lunalyr.Platform.Windows'
/// <c>CheerPlayer</c> (WASAPI, made at the first sound); everything else, tests included, gets
/// <see cref="KaraokeCheerSilentPlayer"/>.
/// </summary>
public interface IKaraokeCheerPlayer
{
    /// <summary>Plays <paramref name="sound"/> once at <paramref name="volume"/> (0…1). Nothing at 0.</summary>
    void Play(KaraokeCheerSound sound, double volume);
}

/// <summary>Plays nothing; remembers each request (the tests' fake, and the player whenever audio isn't allowed).</summary>
public sealed class KaraokeCheerSilentPlayer : IKaraokeCheerPlayer
{
    private readonly List<(KaraokeCheerSound Sound, double Volume)> _played = [];

    public IReadOnlyList<(KaraokeCheerSound Sound, double Volume)> Played => _played;

    public void Play(KaraokeCheerSound sound, double volume) => _played.Add((sound, volume));
}

/// <summary>The Cheer pad: sounds at the Cheer volume, emoji on the board, and the automatic cheer. Used on the UI thread.</summary>
public sealed class KaraokeCheer
{
    /// <summary>The four silent emoji, with their spoken names.</summary>
    public static readonly IReadOnlyList<(string Emoji, string Name)> Emoji =
    [
        ("👏", "clapping hands"), ("🔥", "fire"), ("❤️", "heart"), ("😂", "tears of joy"),
    ];
    /// <summary>The automatic cheer: Applause, and 👏 🔥 floated in turn.</summary>
    public const KaraokeCheerSound AutoSound = KaraokeCheerSound.Applause;
    public static readonly IReadOnlyList<string> AutoBurst = ["👏", "🔥", "👏", "🔥"];
    /// <summary>Seconds between the burst's floats.</summary>
    public const double BurstStep = 0.35;

    private readonly Func<double> _volume;
    private readonly Func<bool> _auto;
    private readonly Func<double> _now;
    private readonly Func<IKaraokeCheerPlayer> _makePlayer;
    private IKaraokeCheerPlayer? _player;
    private KaraokeAutoCheerGate _gate;

    /// <param name="volume">The Cheer volume now (settings' <c>KaraokeCheerVolume</c>).</param>
    /// <param name="auto">Cheer when a score is 90 or more (settings' <c>KaraokeCheerAuto</c>).</param>
    /// <param name="now">The wall clock (s), the clock the board's floats are on.</param>
    /// <param name="makePlayer">Makes the player, at the first sound.</param>
    public KaraokeCheer(Func<double> volume, Func<bool> auto, Func<double> now, Func<IKaraokeCheerPlayer> makePlayer,
                        KaraokeCheerBoard? board = null)
    {
        _volume = volume ?? throw new ArgumentNullException(nameof(volume));
        _auto = auto ?? throw new ArgumentNullException(nameof(auto));
        _now = now ?? throw new ArgumentNullException(nameof(now));
        _makePlayer = makePlayer ?? throw new ArgumentNullException(nameof(makePlayer));
        Board = board ?? new KaraokeCheerBoard();
    }

    public KaraokeCheerBoard Board { get; }

    /// <summary>A tile: plays <paramref name="sound"/> at the Cheer volume (nothing while it is Off).</summary>
    public void Play(KaraokeCheerSound sound)
    {
        var volume = _volume();
        if (!(volume > 0.005)) return;
        _player ??= _makePlayer();
        _player.Play(sound, Math.Min(volume, 1));
    }

    /// <summary>An emoji button: floats <paramref name="emoji"/> up the TV. Silent.</summary>
    public void Float(string emoji) => Board.Add(emoji, _now());

    /// <summary>A song's score as it arrives (null: none yet, a song starting).</summary>
    public void Scored(int? total)
    {
        if (!_gate.Observe(total, _auto())) return;
        Play(AutoSound);
        var start = _now();
        for (var i = 0; i < AutoBurst.Count; i++) Board.Add(AutoBurst[i], start + i * BurstStep);
    }
}
