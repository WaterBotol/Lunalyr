// The contract between the render engine and what it draws. The engine owns devices, swap chains, monitors and
// frame pacing; layers (one background, one lyric composition, later visualisers, credits, interludes) only draw.
// Everything a layer needs each frame arrives in FrameContext and a SceneSnapshot; layers never read settings,
// players or the network themselves, so they can be tested and previewed with made-up scenes.

using System.Numerics;
using Lunalyr.Core.Lyrics;
using Vortice.Direct2D1;
using Vortice.DirectWrite;

namespace Lunalyr.Render.Scene;

/// <summary>Album colours for the current track (or the default palette when there's no artwork).</summary>
/// <param name="Base">Darkest, dominant background colour, linear-light premultiplied-friendly sRGB 0..1.</param>
/// <param name="Accents">2–5 accent colours from the artwork, most prominent first.</param>
/// <param name="Text">Lyric text colour chosen for contrast against the palette.</param>
/// <param name="Highlight">Colour for the sung/active word highlight.</param>
public sealed record Palette(Vector4 Base, IReadOnlyList<Vector4> Accents, Vector4 Text, Vector4 Highlight)
{
    /// <summary>
    /// The cover's nine colours (3×3 grid, row by row, gamma-encoded sRGB), which the compositions' lyric ink drifts
    /// through (the Mac's Album drift). Empty for a palette not made from a cover: the ink then uses its own pastels.
    /// </summary>
    public IReadOnlyList<Vector3> ArtworkStops { get; init; } = [];

    /// <summary>
    /// The relative luminance the lyric ink is made readable against: the background behind the stage, its scrim and
    /// the text backing (see <c>LyricBackdrop</c>).
    /// </summary>
    public double TextBackdrop { get; init; } = 0.08;

    /// <summary>
    /// The luminance behind the lyrics before the automatic text backing, which turns the lyrics dark on a light wallpaper
    /// (LyricInkInputs.Unbacked); null where the lyrics have a shade of their own (floating lyrics, lyric cards).
    /// </summary>
    public double? TextUnbacked { get; init; }

    public static Palette Default { get; } = new(
        new Vector4(0.106f, 0.063f, 0.208f, 1),
        [new(0.482f, 0.247f, 0.894f, 1), new(0.894f, 0.341f, 0.180f, 1), new(0.180f, 0.525f, 0.671f, 1), new(0.949f, 0.757f, 0.306f, 1)],
        new Vector4(1, 1, 1, 1),
        new Vector4(1, 1, 1, 1));
}

/// <summary>What is playing and what to show, as one immutable snapshot. The app swaps in a new one on change.</summary>
public sealed record SceneSnapshot
{
    public string? Title { get; init; }
    public string? Artist { get; init; }

    /// <summary>The chosen lyrics, or null while looking up / when none were found.</summary>
    public LyricResult? Lyrics { get; init; }

    /// <summary>
    /// Readings per line index (romanisation), one string per line, when shown; empty when off. Kept for layers that
    /// draw a reading per line; <see cref="WordReadings"/> has the same readings word by word.
    /// </summary>
    public IReadOnlyDictionary<int, string> Readings { get; init; } = new Dictionary<int, string>();

    /// <summary>
    /// Readings per line index as <c>LyricRomanizer.Readings</c> works them out (the Mac's <c>romanized</c>), made for
    /// <see cref="LyricStyle.Readings"/>: with <see cref="ReadingPlacement.Below"/> one reading per word of
    /// <c>line.Words</c> (or a single word spanning the line, for a reading that cannot be split by word); with
    /// <see cref="ReadingPlacement.Instead"/> the words to show in the line's place. Empty when off or not worked out
    /// yet; a line missing here falls back to <see cref="Readings"/>. <c>Lunalyr.Core.Compositions.LineReadings</c>
    /// and <c>RollingSong</c> turn an entry into what a stage draws.
    /// </summary>
    public IReadOnlyDictionary<int, IReadOnlyList<LyricWord>> WordReadings { get; init; } = new Dictionary<int, IReadOnlyList<LyricWord>>();

    /// <summary>
    /// The readings worked out for a placement other than the edited style's, for a surface whose own style shows them so
    /// (Desktop and Floating, or two monitors, showing readings differently); the renderer gives that surface these in
    /// place of <see cref="Readings"/> and <see cref="WordReadings"/>. Empty when every surface shows them alike.
    /// </summary>
    public IReadOnlyDictionary<ReadingPlacement, SceneReadings> OtherReadings { get; init; } = SceneReadings.None;

    public Palette Palette { get; init; } = Palette.Default;

    /// <summary>The composition's own settings (font, size, reveal style…), opaque to the engine.</summary>
    public LyricStyle Style { get; init; } = LyricStyle.Default;

    /// <summary>Calm status text to show instead of lyrics ("No lyrics found", "Offline"…), or null.</summary>
    public string? Status { get; init; }

    /// <summary>
    /// <see cref="Status"/> is a verdict that this song has no lyrics to show (none found, offline, a stream, lookups
    /// off…), not a wait: the stage shows it as <see cref="LyricStyle.NoLyrics"/> says. False for "Looking up lyrics…".
    /// </summary>
    public bool NoneFound { get; init; }

    /// <summary>
    /// The track's length in seconds, when the player gives one: an instrumental break after the last line then shows
    /// how far it has to go, as other breaks do. Null when unknown (the break is open-ended).
    /// </summary>
    public double? Duration { get; init; }

    /// <summary>
    /// The system asks for less motion (Windows' "Animation effects" turned off; the Mac's Reduce Motion). Every layer
    /// honours it as the Mac does: entrances, swells, drifts and travel become plain fades, layout steps short
    /// dissolves, the lyric colours drift ten times slower, the colour field's ambient motion runs at 15% and the
    /// colour-only gradient holds still. Read from the system by the app, never changed by it; false by default.
    /// </summary>
    public bool ReduceMotion { get; init; }

    /// <summary>
    /// Karaoke mode (the Mac's <c>custom.karaoke</c>, Test Build 178), app-wide: a synced-lyrics scene is drawn as the
    /// karaoke stage over the whole lyric layer, on the wallpaper and the floating lyrics, in place of the layout (which
    /// is left as it is and comes back when this is off). Plain, missing, loading and idle scenes and the title card are
    /// drawn as ever. Off by default.
    /// </summary>
    public bool Karaoke { get; init; }

    /// <summary>
    /// Karaoke's own choices (the Mac's <c>KaraokeOptions</c>, Test Builds 180–191): the look, the title, the font,
    /// readings, duet parts and voice-lit. Read only while <see cref="Karaoke"/> is on.
    /// </summary>
    public Lunalyr.Core.Compositions.KaraokeSceneOptions KaraokeOptions { get; init; } = Lunalyr.Core.Compositions.KaraokeSceneOptions.Default;

    /// <summary>What the karaoke background is doing (scenes, My videos, dramas); <see cref="KaraokeBackdropState.None"/> otherwise.</summary>
    public KaraokeBackdropState KaraokeBackdrop { get; init; } = KaraokeBackdropState.None;

    /// <summary>What the karaoke stage draws over its lyrics (scores, cards, cheers); <see cref="KaraokeOverlayState.None"/> otherwise.</summary>
    public KaraokeOverlayState KaraokeOverlay { get; init; } = KaraokeOverlayState.None;

    /// <summary>
    /// The singer's voice while karaoke scoring listens (voice-lit lyrics read it each frame), or null. The same object
    /// for as long as scoring runs; its samples change, the scene doesn't.
    /// </summary>
    public Lunalyr.Core.Karaoke.IKaraokeLiveVoice? KaraokeVoice { get; init; }

    /// <summary>
    /// The Wallpaper page's adjustments (motion speed, colour richness, darkening, text backing, pattern visibility),
    /// read by the backgrounds every frame so a slider applies at once. Neutral by default.
    /// </summary>
    public WallpaperAdjustments Adjustments { get; init; } = WallpaperAdjustments.Default;

    // ---- The song's opening title (LyricStyle.OpeningTitle) ----

    /// <summary>The album the track is on, as the player reports it, or null.</summary>
    public string? Album { get; init; }

    /// <summary>
    /// Which track this is (the player's track key), or null. The engine uses it to tell a song seen from its start
    /// from one joined part-way (<see cref="FrameContext.SongJoined"/>); looking the same song up again keeps it.
    /// </summary>
    public string? TrackKey { get; init; }

    /// <summary>
    /// The title's reading, capitalised as a title ("Yoru ni Kakeru"), when readings are shown and the title needs one;
    /// null otherwise or until worked out. The opening title sets it under the title.
    /// </summary>
    public string? TitleReading { get; init; }

    /// <summary>
    /// The song's cover as the opening title draws it (decoded off the render thread), or null when the player shares
    /// none or it is not read yet. Never the previous song's.
    /// </summary>
    public Lunalyr.Core.Colour.CoverArt? Cover { get; init; }

    /// <summary>
    /// The song's cover is still being read: the opening title keeps its place, empty, for a while, so its words don't
    /// move when it comes (the Mac's 297b2f2).
    /// </summary>
    public bool CoverPending { get; init; }

    /// <summary>
    /// The album's animated cover (a looping, silent video file) for the opening title to play in the cover's place,
    /// whatever Use animated covers says (the Mac's 134455a): only the playing song's own; null for none.
    /// </summary>
    public string? MotionCover { get; init; }
}

/// <summary>Settings shared by the lyric compositions. Each composition reads what applies to it.</summary>
public sealed record LyricStyle
{
    public static LyricStyle Default { get; } = new();

    /// <summary>Font family for lyrics (a system family name).</summary>
    public string FontFamily { get; init; } = "Segoe UI Variable Display";

    /// <summary>Lyric size relative to the monitor's height (the Mac's slider maps onto this).</summary>
    public float SizeFraction { get; init; } = 0.075f;

    /// <summary>Reveal style, as the Mac's `WordArrival` raw values: "automatic", "fade" (Soft focus), "lift" (Float up), "pop", "orbit", "glide", "unfold", "cutoutFold", "cutoutSlide", "cutoutHighlight", "satinRibbon", "splitInk", "mix".</summary>
    public string Reveal { get; init; } = "fade";

    /// <summary>Show readings below the lyric, instead of it, or not at all.</summary>
    public ReadingPlacement Readings { get; init; } = ReadingPlacement.Below;

    /// <summary>
    /// Show a line's translation under it, when the lyrics came with one (the Mac's <c>custom.showTranslations</c>).
    /// Off by default here so scenes made without it draw as before; the app's setting defaults to on, as the Mac's does.
    /// </summary>
    public bool Translations { get; init; }

    /// <summary>
    /// A floating window's see-through margin round its box, in pixels: the stage is laid out in the box and may draw
    /// into the margin (the Mac's 7e2b22b9). 0 elsewhere.
    /// </summary>
    public double FloatingInset { get; init; }

    /// <summary>
    /// The floating song title card's own window (the Mac's b11a1ab3): the stage draws only the song's title card, the
    /// desktop's stacked card scaled to the window's box, or one row when that box is too small for it.
    /// </summary>
    public bool FloatingTitleOnly { get; init; }

    /// <summary>
    /// With <see cref="FloatingTitleOnly"/>: the card settled, whatever the song's clock (the Settings picture's, the
    /// Mac's FloatingScene: an <c>OpeningTitleCard</c> at age 10, not leaving, full size, still).
    /// </summary>
    public bool FloatingTitleSettled { get; init; }

    /// <summary>Where a shown translation sits (the Mac's <c>custom.translationPlacement</c>): under its line by default.</summary>
    public Core.Compositions.TranslationPlacement TranslationPlacement { get; init; }

    /// <summary>
    /// Show the song's credits on the wallpaper: its "Title - Artist" as it starts, then any production credits that
    /// came with the lyrics, one after another in a band at the top or foot of the stage (the Mac's credits layer,
    /// <c>custom.creditsLayer</c>). Off by default here so scenes made without it draw as before; the app's setting
    /// defaults to on, as the Mac's does.
    /// </summary>
    public bool Credits { get; init; }

    /// <summary>Three dots during instrumental breaks (the Mac's <c>custom.showInterludes</c>).</summary>
    public bool Interludes { get; init; } = true;

    /// <summary>
    /// How present word animations are (Mac queue item 5): 1 is the look before 15 Nov 2026; above it, words travel
    /// further in, swell and glow more while sung, and drift further out. 2, the stronger sample, is what the user chose.
    /// </summary>
    public double WordPresence { get; init; } = Lunalyr.Core.Motion.WordPresence.Chosen;

    /// <summary>"Show symbols beside listed words" (the Mac's ad5a6a6): a small symbol beside a listed word of a word-timed line.</summary>
    public bool WordSymbols { get; init; } = true;

    /// <summary>"Animate listed action words" (the Mac's cba108f): a short motion on a listed action word as it is sung.</summary>
    public bool ActionWords { get; init; } = true;

    /// <summary>
    /// "Action word strength" as an amount (the Mac's custom.actionWords.strength): 0.2 Subtle, 0.5 Middle, 1 Wild.
    /// The redone action words (the Mac's 16 Nov 2026 work) scale their motion by it.
    /// </summary>
    public double ActionStrength { get; init; } = 1.0;

    /// <summary>The word symbol and action word lists (shared by both surfaces).</summary>
    public Lunalyr.Core.Compositions.WordAccentLists WordLists { get; init; } = Lunalyr.Core.Compositions.WordAccentLists.Defaults;

    /// <summary>
    /// Where highlight tiles take their colour from, as the Mac's <c>LyricHighlightMode</c> raw values: "complement"
    /// (opposite the lyric colour; the default), "album" (the cover's richest colour) or "custom"
    /// (<see cref="HighlightCustom"/>). Tiles are drawn with the "cutoutHighlight" reveal and behind the artist's name in
    /// the opening credit.
    /// </summary>
    public string HighlightMode { get; init; } = "complement";

    /// <summary>The custom highlight colour as <c>#RRGGBB</c> (the Mac's <c>custom.lyricHighlightCustom</c>).</summary>
    public string HighlightCustom { get; init; } = "#FF92A3";

    /// <summary>
    /// The song's opening title as it starts: title, artist, album and the title's reading, low on the left, gone before
    /// the first line is sung (the Mac's <c>custom.openingTitle</c>). Off by default here so scenes made without it draw
    /// as before; the app's setting defaults to on, as the Mac's does.
    /// </summary>
    public bool OpeningTitle { get; init; }

    /// <summary>The album cover beside the opening title, when the song has one (the Mac's <c>custom.openingTitleCover</c>).</summary>
    public bool OpeningTitleCover { get; init; } = true;

    /// <summary>
    /// Song title › Whole song (the Mac's <c>custom.openingTitleAlways</c>): the card stays for the whole song,
    /// resting at <see cref="OpeningTitleStrength"/> once the ordinary card would have left; in the floating window, a
    /// compact row above the lyrics, which make room for it.
    /// </summary>
    public bool OpeningTitleKeep { get; init; }

    /// <summary>"Title strength": how strong a kept title stays once it has rested, 0.3–1 (the Mac's <c>custom.openingTitleStrength</c>).</summary>
    public double OpeningTitleStrength { get; init; } = Lunalyr.Core.Compositions.OpeningTitle.RestOpacity;

    /// <summary>Where the title card sits on the desktop and how large (the Mac's <c>custom.openingTitleLeft/Lift/Scale</c>).</summary>
    public Lunalyr.Core.Compositions.OpeningTitlePlacement OpeningTitlePlacement { get; init; } = Lunalyr.Core.Compositions.OpeningTitlePlacement.Standard;

    /// <summary>Where the floating window's title row sits (the Mac's <c>custom.floatingTitleCentre/Edge/Scale</c>).</summary>
    public Lunalyr.Core.Compositions.OpeningTitleRow OpeningTitleRow { get; init; } = Lunalyr.Core.Compositions.OpeningTitleRow.Standard;

    /// <summary>The title card's colours: white, or the user's own per line (the Mac's <c>OpeningTitle.Colours</c>, 43ce914).</summary>
    public Lunalyr.Core.Compositions.OpeningTitleColours OpeningTitleColours { get; init; } = Lunalyr.Core.Compositions.OpeningTitleColours.White;

    // ---- Milestone 5: the Scattered family's own settings, the custom mix and an entrance per layout ----

    /// <summary>How far the constellations throw their words apart, 0.4–1.8 (the Mac's "Spread", <c>constellationSpread</c>).</summary>
    public double ConstellationSpread { get; init; } = Lunalyr.Core.Compositions.ConstellationLayout.DefaultSpread;

    /// <summary>The constellations' hairlines, 0–0.6; 0 draws none (the Mac's "Links", <c>constellationLinkOpacity</c>).</summary>
    public double ConstellationLinkOpacity { get; init; } = Lunalyr.Core.Compositions.ConstellationLayout.DefaultLinkOpacity;

    /// <summary>How present Echo's repeats are, 0–1.8; 0 draws none (the Mac's "Repeats", <c>echoStrength</c>).</summary>
    public double EchoStrength { get; init; } = Lunalyr.Core.Compositions.EchoBackdrop.DefaultStrength;

    /// <summary>
    /// The custom mix's entrances (the Mac's <c>custom.wordEntranceMix</c>, its raw values), used when a reveal is
    /// "mix" without a list of its own. Null is the Mac's default mix (Soft focus, Float up, Cutout · Fold); an empty
    /// list leaves each layout its own entrance.
    /// </summary>
    public ValueList? MixEntrances { get; init; }

    /// <summary>
    /// A reveal per composition id ("editorial", "scattered"…), the Mac's <c>custom.wordArrivalByStyle</c>: a layout
    /// listed here uses its own entrance instead of <see cref="Reveal"/>. Empty by default.
    /// </summary>
    public ValueMap RevealByLayout { get; init; } = ValueMap.Empty;

    /// <summary>
    /// What the stage shows once a song turns out to have no lyrics (<see cref="SceneSnapshot.NoneFound"/>): a short
    /// note that fades after a few seconds, the song's title and artist, or nothing (the Mac's <c>noLyrics</c>).
    /// </summary>
    public Lunalyr.Core.Motion.NoLyricsDisplay NoLyrics { get; init; } = Lunalyr.Core.Motion.NoLyricsDisplay.Notice;

    /// <summary>
    /// The floating lyrics' text size in points, set only on the floating window's scene (the engine derives it); null
    /// on the wallpaper and in previews of it, where the size follows the screen. With it the stage fills nearly the
    /// whole window (<c>ViewportMetrics.ForText</c>) and the opening title takes the middle, compact.
    /// </summary>
    public double? FloatingTextSize { get; init; }

    // ---- The last of the Lyric style page: backing vocals, typography, colour, reveal and preview ----

    /// <summary>
    /// Bracketed backing words of word-timed lines are lifted out of the lead and drawn small and soft behind it (the
    /// Mac's <c>custom.backingVocalsLayer</c>). Off, they stay in the line as sung.
    /// </summary>
    public bool BackingVocals { get; init; } = true;

    /// <summary>
    /// The composition id backing words (and credits) animate in, one of Scattered, Constellation, Constellation +
    /// Editorial, Echo and Editorial (the Mac's <c>custom.backingVocalStyle</c>); null follows the lead's layout.
    /// </summary>
    public string? BackingStyle { get; init; }

    /// <summary>"Add Editorial typography": a second, contrasting face in every layout (the Mac's <c>custom.editorialTypography</c>).</summary>
    public bool EditorialTypography { get; init; }

    /// <summary>How many words take the second face with <see cref="EditorialTypography"/>, 0–1 (the Mac's <c>custom.editorialAmount</c>).</summary>
    public double EditorialAmount { get; init; } = 1;

    /// <summary>Synced words take a mix of typefaces, picked per word (the Mac's <c>custom.randomizeLyricFonts</c>).</summary>
    public bool RandomFonts { get; init; }

    /// <summary>How the lyric text is coloured (the Mac's <c>custom.lyricColourMode</c>).</summary>
    public Lunalyr.Core.Colour.LyricColourMode ColourMode { get; init; } = Lunalyr.Core.Colour.LyricColourModes.DefaultMode;

    /// <summary>How fast the drifting colours move, 0.25–2 (the Mac's <c>custom.lyricColourSpeed</c>).</summary>
    public double ColourSpeed { get; init; } = 1;

    /// <summary>Neutral (0) to vivid (2) (the Mac's <c>custom.lyricColourStrength</c>).</summary>
    public double ColourStrength { get; init; } = 1;

    /// <summary>The custom gradient's colours, <c>#RRGGBB</c> (the Mac's <c>custom.lyricColourCustom</c>).</summary>
    public ValueList ColourCustom { get; init; } = new(Lunalyr.Core.Colour.LyricColourOptions.DefaultCustom);

    /// <summary>
    /// Every colour mode's colours eased to pastel (on by default; the Mac's <c>custom.lyricColourPastel</c>, which there
    /// covers only the custom gradient). Off keeps them as picked or as the cover gives them, lightened only as far as
    /// Windows' light ink and the contrast floor need.
    /// </summary>
    public bool ColourPastel { get; init; } = true;

    /// <summary>Composition ids whose sung words are not revealed one by one ("Reveal sung words" off). Empty by default.</summary>
    public ValueList NoWordReveal { get; init; } = ValueList.Empty;

    /// <summary>Composition ids without the faint next-word preview. Empty by default.</summary>
    public ValueList NoNextWordPreview { get; init; } = ValueList.Empty;

    /// <summary>Seconds before a word its faint preview appears, 0.15–1.25 (the Mac's <c>custom.nextWordPreviewLead</c>).</summary>
    public double PreviewLead { get; init; } = 0.45;

    /// <summary>How composition <paramref name="kind"/> reveals its words and previews the next one.</summary>
    public Lunalyr.Core.Motion.WordRevealOptions RevealOptionsFor(Lunalyr.Core.Compositions.CompositionKind kind)
    {
        var id = Lunalyr.Core.Compositions.CompositionTraits.Id(kind);
        return new(!NoWordReveal.Contains(id), !NoNextWordPreview.Contains(id), PreviewLead);
    }

    /// <summary>The reveal id composition <paramref name="compositionId"/> uses.</summary>
    public string RevealFor(string compositionId) =>
        RevealByLayout.TryGetValue(compositionId, out var reveal) ? reveal : Reveal;

    /// <summary>
    /// The entrance a composition makes its words with: its reveal (<see cref="RevealFor"/>), and for a custom mix
    /// named without a list, <see cref="MixEntrances"/>.
    /// </summary>
    public Lunalyr.Core.Compositions.EntranceChoice EntranceFor(Lunalyr.Core.Compositions.CompositionKind kind)
    {
        var reveal = RevealFor(Lunalyr.Core.Compositions.CompositionTraits.Id(kind));
        var choice = Lunalyr.Core.Compositions.EntranceChoice.Parse(reveal);
        if (choice.Selected != Lunalyr.Core.Compositions.WordArrival.Mix || MixEntrances is null || reveal.Contains(':')) return choice;
        return Lunalyr.Core.Compositions.EntranceChoice.Parse("mix:" + string.Join(",", MixEntrances));
    }
}

public enum ReadingPlacement { Off, Below, Instead }

/// <summary>One placement's readings: per line, and word by word (as <see cref="SceneSnapshot.Readings"/> and <see cref="SceneSnapshot.WordReadings"/>).</summary>
public sealed record SceneReadings(IReadOnlyDictionary<int, string> Lines, IReadOnlyDictionary<int, IReadOnlyList<LyricWord>> Words)
{
    public static IReadOnlyDictionary<ReadingPlacement, SceneReadings> None { get; } = new Dictionary<ReadingPlacement, SceneReadings>();
}

/// <summary>Per-frame inputs for a layer. Valid only during <see cref="IRenderLayer.Render"/>.</summary>
public readonly struct FrameContext
{
    public required ID2D1DeviceContext Dc { get; init; }
    public required IDWriteFactory DWrite { get; init; }
    public required ID2D1Factory1 D2DFactory { get; init; }

    /// <summary>Surface size in physical pixels (the device context draws at 96 DPI = 1 unit per pixel).</summary>
    public required Vector2 Size { get; init; }

    /// <summary>Monitor DPI scale (1.0 at 96 DPI). Use it for anything specified in "points" (blur radii, strokes).</summary>
    public required float Scale { get; init; }

    /// <summary>Monotonic wall-clock seconds since the engine started (for ambient motion).</summary>
    public required double WallSeconds { get; init; }

    /// <summary>Song position in seconds, offsets already applied (global, per-song). NaN when nothing is playing.</summary>
    public required double SongSeconds { get; init; }

    public required bool IsPlaying { get; init; }

    public required SceneSnapshot Scene { get; init; }

    /// <summary>Seconds since the previous frame on this surface (clamped to 0..0.25).</summary>
    public required double DeltaSeconds { get; init; }

    /// <summary>
    /// The engine's allowance for work done ahead of time (one piece per render pass across all surfaces). Null when
    /// rendering offscreen (previews, tests): then ahead-of-time work is always allowed.
    /// </summary>
    public Pacing.AheadWork? AheadWork { get; init; }

    /// <summary>
    /// The song time at which the engine first saw the scene's track (<see cref="SceneSnapshot.TrackKey"/>): 0 for a
    /// song seen from its start, or once playback is back at its start (the Mac's <c>OpeningTitleMemory.joined</c>).
    /// The opening title is brief for a song joined part-way. 0 when not set.
    /// </summary>
    public double SongJoined { get; init; }

    /// <summary>
    /// This surface is on the main display (the primary monitor). Only that one has YouTube's player window beneath it, so
    /// the music video's YouTube layer is see-through there alone. False offscreen.
    /// </summary>
    public bool IsMainDisplay { get; init; }

    /// <summary>
    /// A power constraint is in force (Low power visuals, Energy saver or a battery choice): frame-to-frame extras such
    /// as the music video's glow sample less often.
    /// </summary>
    public bool PowerSaving { get; init; }

    /// <summary>
    /// The lyrics are not drawn on this surface: they float over the apps instead (the Mac's <c>drawsLyrics</c> false).
    /// A background's text backing then stays away, as there is nothing to back.
    /// </summary>
    public bool LyricsElsewhere { get; init; }

    /// <summary>
    /// The luminance measured behind the lyric stage by the background drawn under it (an imported picture, "Your
    /// wallpaper"), under its scrim and before the text backing; null when the background doesn't measure. The lyric
    /// layer turns dark on it (dark lyrics).
    /// </summary>
    public double? StageUnbacked { get; init; }
}

/// <summary>A background that measures how bright it is behind the lyric stage (dark lyrics' switch).</summary>
public interface IMeasuredStage
{
    /// <summary>Under its scrim, before the text backing; null until measured.</summary>
    double? StageUnbacked { get; }
}

/// <summary>
/// Something drawn on every wallpaper surface each frame. One instance per surface (per monitor), created by an
/// <see cref="IRenderLayerFactory"/>. All calls come from the render thread.
/// </summary>
public interface IRenderLayer : IDisposable
{
    /// <summary>Create device resources (brushes, text formats). Called after device creation or loss.</summary>
    void CreateResources(ID2D1DeviceContext dc, IDWriteFactory dwrite, Vector2 size, float scale);

    /// <summary>The surface changed size or DPI.</summary>
    void Resize(Vector2 size, float scale);

    /// <summary>Draw one frame. Must not throw for bad data; log and draw nothing instead.</summary>
    void Render(in FrameContext frame);

    /// <summary>Release device resources (device lost or surface going away). Dispose also calls this.</summary>
    void ReleaseResources();

    /// <summary>True while the layer is animating and needs frames even when nothing else changes.</summary>
    bool IsAnimating { get; }
}

/// <summary>Creates a layer for one surface. Registered by id, e.g. "gradient", "editorial", "spoken".</summary>
public interface IRenderLayerFactory
{
    string Id { get; }
    IRenderLayer Create();
}
