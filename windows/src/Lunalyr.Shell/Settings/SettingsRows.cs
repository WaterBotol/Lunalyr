using Lunalyr.Shell.Cards;
using Lunalyr.Shell.Extras;
using Lunalyr.Shell.Guide;
using K = Lunalyr.Shell.Settings.SettingsRowKind;

namespace Lunalyr.Shell.Settings;

/// <summary>
/// Every row of the Settings pages, page by page in the order each page shows them: what the pages build (through
/// SettingsKit.Row and Note) and what SettingsRowsTests compares with the Mac's pages (a fixture taken from
/// port/mac-tb203). Section "Picture" and "Monitor" are the rows at the top of a page, where the Mac has its canvas.
/// Captions are the Mac's words, with "this PC" for "this Mac" and the tray for the menu bar.
/// </summary>
public static class SettingsRows
{
    private const string Dyn = SettingsRow.Dynamic;

    public static class Wallpaper
    {
        private const string P = "Wallpaper";
        public static readonly SettingsRow Monitor = new("Wallpaper.Monitor", P, "Monitor", FloatingCopy.Monitor, K.Menu);
        public static readonly SettingsRow Shows = new("Wallpaper.Shows", P, "Monitor", "This monitor shows", K.Menu);
        public static readonly SettingsRow EveryMonitor = new("Wallpaper.EveryMonitor", P, "Monitor", "Every monitor", K.Action, FloatingCopy.CopyToAllMessage);
        public static readonly SettingsRow Type = new("Wallpaper.Type", P, "Picture", "Wallpaper type", K.Tiles);

        /// <summary>The adjustments at the foot of each drawn type's section: Darkening shown, the rest under More options.</summary>
        public sealed record Adjustments(SettingsRow Darkening, SettingsRow? MotionSpeed, SettingsRow? ColourRichness,
                                         SettingsRow? PatternVisibility, SettingsRow Reset);

        private static Adjustments For(string section, string id, bool moves, bool pattern = false) => new(
            new($"Wallpaper.{id}.Darkening", P, section, "Darkening", K.Slider),
            moves ? new($"Wallpaper.{id}.MotionSpeed", P, section, "Motion speed", K.Slider, More: true) : null,
            moves ? new($"Wallpaper.{id}.ColourRichness", P, section, "Colour richness", K.Slider, More: true) : null,
            pattern ? new($"Wallpaper.{id}.PatternVisibility", P, section, "Pattern visibility", K.Slider, More: true) : null,
            new($"Wallpaper.{id}.Reset", P, section, "Reset Adjustments", K.Action, More: true));

        public static readonly SettingsRow MixEffect = new("Wallpaper.MixEffect", P, "Custom Mix", "GPU effect", K.Menu);
        public static readonly SettingsRow MixPattern = new("Wallpaper.MixPattern", P, "Custom Mix", "Pattern", K.Menu, SettingsCopy.MatchTheMusicPicks);
        public static readonly Adjustments MixAdjustments = For("Custom Mix", "MixAdjustments", moves: true);
        public static readonly SettingsRow Effect = new("Wallpaper.Effect", P, "GPU effects", "GPU effect", K.Menu);
        public static readonly Adjustments EffectAdjustments = For("GPU effects", "EffectAdjustments", moves: true);
        public static readonly SettingsRow Pattern = new("Wallpaper.Pattern", P, "Line patterns", "Pattern", K.Menu);
        public static readonly Adjustments PatternAdjustments = For("Line patterns", "PatternAdjustments", moves: true, pattern: true);
        public static readonly SettingsRow Scene = new("Wallpaper.Scene", P, "Visualiser", "Scene", K.Menu, Dyn);
        public static readonly SettingsRow SceneColours = new("Wallpaper.SceneColours", P, "Visualiser", "Colours", K.Menu);
        public static readonly SettingsRow BeatPunch = new("Wallpaper.BeatPunch", P, "Visualiser", "Beat punch", K.Slider, Dyn);
        public static readonly Adjustments VisualiserAdjustments = For("Visualiser", "VisualiserAdjustments", moves: true);
        public static readonly SettingsRow YourWallpaper = new("Wallpaper.YourWallpaper", P, "Your wallpaper", SettingsCopy.YourWallpaper, K.Info,
            SettingsCopy.YourWallpaperPreview);
        public static readonly SettingsRow File = new("Wallpaper.File", P, "Image or video", "File", K.Action, Dyn, Button: "Choose…");
        public static readonly SettingsRow Placement = new("Wallpaper.Placement", P, "Image or video", "Placement", K.Menu, Dyn);
        public static readonly Adjustments ImportedAdjustments = For("Image or video", "ImportedAdjustments", moves: false);
        public static readonly SettingsRow SearchYouTube = new("Wallpaper.SearchYouTube", P, "Music video", "Search YouTube for videos", K.Toggle,
            Onboarding.OnboardingCopy.YouTubePrivacy);
        public static readonly SettingsRow SearchWith = new("Wallpaper.SearchWith", P, "Music video", "Search YouTube with", K.Menu, More: true);
        public static readonly SettingsRow ApiKey = new("Wallpaper.ApiKey", P, "Music video", "YouTube Data API key", K.Field, More: true);
        public static readonly SettingsRow VideoFile = new("Wallpaper.VideoFile", P, "Music video", "Video file", K.Action,
            "A music video on this PC for the playing song; tried first, and nothing is sent anywhere.", More: true);
        public static readonly SettingsRow YouTubeLink = new("Wallpaper.YouTubeLink", P, "Music video", "YouTube link", K.Field, More: true);
        public static readonly SettingsRow VideoTiming = new("Wallpaper.VideoTiming", P, "Music video", "Video timing", K.Action,
            "For this song: how far into the video the song begins. Set it with Tap to sync or the nudges.", More: true);
        public static readonly SettingsRow WithoutVideo = new("Wallpaper.WithoutVideo", P, "Music video", "Without a video", K.Menu, More: true);
        public static readonly SettingsRow VideoDimming = new("Wallpaper.VideoDimming", P, "Music video", "Video dimming", K.Slider, More: true);
        public static readonly SettingsRow VideoBlur = new("Wallpaper.VideoBlur", P, "Music video", "Video blur", K.Slider, More: true);
        public static readonly SettingsRow Framing = new("Wallpaper.Framing", P, "Music video", "Framing", K.Menu,
            "Fill the screen crops the video’s edges. Show the whole video fits it inside the screen, with a blurred copy of the cover in the space around it.",
            More: true);
        public static readonly Adjustments VideoAdjustments = For("Music video", "VideoAdjustments", moves: false);
        public static readonly SettingsRow AlbumGradient = new("Wallpaper.AlbumGradient", P, "Colour only", "Album gradient", K.Toggle,
            SettingsCopy.AlbumGradientCaption);
        public static readonly Adjustments ColourOnlyAdjustments = For("Colour only", "ColourOnlyAdjustments", moves: true);
        public static readonly SettingsRow SystemAudio = new("Wallpaper.SystemAudio", P, "Music response", "System audio", K.Toggle, Dyn);
        public static readonly SettingsRow Sensitivity = new("Wallpaper.Sensitivity", P, "Music response", "Sensitivity", K.Slider, More: true);
        public static readonly SettingsRow AudioSetup = new("Wallpaper.AudioSetup", P, "Music response", "Audio setup and diagnostics", K.List,
            "Live levels from the analysis; nothing is recorded.", More: true);

        internal static IEnumerable<SettingsRow> All()
        {
            SettingsRow[] head = [Monitor, Shows, EveryMonitor, Type];
            foreach (var row in head) yield return row;
            foreach (var row in Section([MixEffect, MixPattern], MixAdjustments)) yield return row;
            foreach (var row in Section([Effect], EffectAdjustments)) yield return row;
            foreach (var row in Section([Pattern], PatternAdjustments)) yield return row;
            foreach (var row in Section([Scene, SceneColours, BeatPunch], VisualiserAdjustments)) yield return row;
            yield return YourWallpaper;
            foreach (var row in Section([File, Placement], ImportedAdjustments)) yield return row;
            foreach (var row in Section([SearchYouTube], VideoAdjustments, [SearchWith, ApiKey, VideoFile, YouTubeLink, VideoTiming,
                         WithoutVideo, VideoDimming, VideoBlur, Framing])) yield return row;
            foreach (var row in Section([AlbumGradient], ColourOnlyAdjustments)) yield return row;
            yield return SystemAudio;
            yield return Sensitivity;
            yield return AudioSetup;
        }

        private static IEnumerable<SettingsRow> Section(SettingsRow[] own, Adjustments adjustments, SettingsRow[]? more = null)
        {
            foreach (var row in own) yield return row;
            yield return adjustments.Darkening;
            foreach (var row in more ?? []) yield return row;
            foreach (var row in new[] { adjustments.MotionSpeed, adjustments.ColourRichness, adjustments.PatternVisibility })
                if (row is not null) yield return row;
            yield return adjustments.Reset;
        }
    }

    public static class Text
    {
        private const string P = "Text";
        public static readonly SettingsRow Editing = new("Text.Editing", P, "Picture", "Editing", K.Menu);
        public static readonly SettingsRow Layout = new("Text.Layout", P, "Picture", "Layout", K.Menu);
        public static readonly SettingsRow RotateLayouts = new("Text.RotateLayouts", P, "Picture", "Change layout every song", K.Toggle);
        public static readonly SettingsRow ThisDisplay = new("Text.ThisDisplay", P, FloatingCopy.DisplaysTitle, "This display", K.Menu,
            "Each monitor has its own look: pick one at the top of the picture. Its desktop lyrics use its Desktop style and its floating lyrics its Floating style.");
        public static readonly SettingsRow UseRemembered = new("Text.UseRemembered", P, "Style", "Use remembered styles", K.Toggle);
        public static readonly SettingsRow Remembered = new("Text.Remembered", P, "Style", "Remembered styles", K.Action, Dyn);
        public static readonly SettingsRow Rotation = new("Text.Rotation", P, "Style", "Layouts in the rotation", K.List,
            "Songs in a row per layout. 0 leaves one out.", More: true);
        public static readonly SettingsRow LyricSize = new("Text.LyricSize", P, "Size and place", "Lyric size", K.Slider);
        public static readonly SettingsRow FloatingSize = new("Text.FloatingSize", P, "Size and place", "Size", K.Menu);
        public static readonly SettingsRow Place = new("Text.Place", P, "Size and place", "Place", K.Tiles,
            "Clicks pass through the lyrics. Edit position lets you drag them; Done locks them again.");
        public static readonly SettingsRow TextSize = new("Text.TextSize", P, "Size and place", "Text size", K.Slider, More: true);
        public static readonly SettingsRow EditPosition = new("Text.EditPosition", P, "Size and place", "Edit position…", K.Action, More: true);
        public static readonly SettingsRow ResetSize = new("Text.ResetSize", P, "Size and place", "Reset size", K.Action, More: true);
        public static readonly SettingsRow Typeface = new("Text.Typeface", P, "Typeface", "Typeface", K.Menu, Dyn);
        public static readonly SettingsRow InstalledFamily = new("Text.InstalledFamily", P, "Typeface", "Installed family", K.List);
        public static readonly SettingsRow Randomise = new("Text.Randomise", P, "Typeface", "Randomise lyric fonts", K.Toggle, LyricStyleCopy.Randomise);
        public static readonly SettingsRow Editorial = new("Text.Editorial", P, "Typeface", "Mix in a second typeface", K.Toggle, Dyn);
        public static readonly SettingsRow EditorialAmount = new("Text.EditorialAmount", P, "Typeface", "How much", K.Slider);
        public static readonly SettingsRow Colour = new("Text.Colour", P, "Colour", "Colour", K.Menu, Dyn);
        public static readonly SettingsRow Highlight = new("Text.Highlight", P, "Colour", "Highlight colour", K.Menu, Dyn);
        public static readonly SettingsRow ColourStrength = new("Text.ColourStrength", P, "Colour", "Colour strength", K.Slider, More: true);
        public static readonly SettingsRow ColourSpeed = new("Text.ColourSpeed", P, "Colour", "Colour speed", K.Slider, More: true);
        public static readonly SettingsRow YourColours = new("Text.YourColours", P, "Colour", "Your colours", K.Colour, More: true);
        public static readonly SettingsRow Pastel = new("Text.Pastel", P, "Colour", "Make the colours pastel", K.Toggle, Dyn, More: true);
        public static readonly SettingsRow PastelNote = new("Text.PastelNote", P, "Colour", "Text backing keeps pastels readable on bright wallpapers.", K.Note, More: true);
        public static readonly SettingsRow YourHighlight = new("Text.YourHighlight", P, "Colour", "Your highlight colour", K.Colour, More: true);
        public static readonly SettingsRow HighlightNote = new("Text.HighlightNote", P, "Colour", "Used for Cutout labels and tiles.", K.Note, More: true);
        public static readonly SettingsRow AutomaticBacking = new("Text.AutomaticBacking", P, "Readability", "Automatic text backing", K.Toggle, Dyn);
        public static readonly SettingsRow TextBacking = new("Text.TextBacking", P, "Readability", "Text backing", K.Slider, More: true);
        public static readonly SettingsRow Shade = new("Text.Shade", P, "Readability", "Shade behind lyrics", K.Slider, More: true);
        public static readonly SettingsRow Fade = new("Text.Fade", P, "Readability", "Fade when the pointer is over them", K.Toggle, More: true);
        public static readonly SettingsRow SongTitle = new("Text.SongTitle", P, "Shown with the lyrics", "Song title", K.Menu);
        public static readonly SettingsRow AlbumCover = new("Text.AlbumCover", P, "Shown with the lyrics", "Show the album cover", K.Toggle);
        public static readonly SettingsRow OwnTitleColours = new("Text.OwnTitleColours", P, "Shown with the lyrics", "Use my own title colours", K.Toggle);
        public static readonly SettingsRow TitleColours = new("Text.TitleColours", P, "Shown with the lyrics", "Title, artist and album colours", K.Colour);
        public static readonly SettingsRow TitleCard = new("Text.TitleCard", P, "Shown with the lyrics", "Show the song title card", K.Toggle);
        public static readonly SettingsRow ResetTitle = new("Text.ResetTitle", P, "Shown with the lyrics", "Reset title position", K.Action);
        public static readonly SettingsRow Credits = new("Text.Credits", P, "Shown with the lyrics", "Show credits in the background", K.Toggle);
        public static readonly SettingsRow BackingVocals = new("Text.BackingVocals", P, "Shown with the lyrics", "Backing vocals in the background", K.Toggle);
        public static readonly SettingsRow TitleStrength = new("Text.TitleStrength", P, "Shown with the lyrics", "Title strength", K.Slider, More: true);
        public static readonly SettingsRow BackingStyle = new("Text.BackingStyle", P, "Shown with the lyrics", "Backing vocals animate like", K.Menu, More: true);

        internal static SettingsRow[] All =>
        [
            Editing, Layout, RotateLayouts, ThisDisplay, UseRemembered, Remembered, Rotation, LyricSize, FloatingSize, Place,
            TextSize, EditPosition, ResetSize, Typeface, InstalledFamily, Randomise, Editorial, EditorialAmount, Colour,
            Highlight, ColourStrength, ColourSpeed, YourColours, Pastel, PastelNote, YourHighlight, HighlightNote,
            AutomaticBacking, TextBacking, Shade, Fade, SongTitle, AlbumCover, OwnTitleColours, TitleColours, TitleCard,
            ResetTitle, Credits, BackingVocals, TitleStrength, BackingStyle,
        ];
    }

    public static class Animation
    {
        private const string P = "Animation";
        public static readonly SettingsRow Entrance = new("Animation.Entrance", P, "Word entrances", "Entrance", K.Menu, Dyn);
        public static readonly SettingsRow Mixed = new("Animation.Mixed", P, "Word entrances", "Mixed entrances", K.List);
        public static readonly SettingsRow Reveal = new("Animation.Reveal", P, "Word entrances", "Reveal sung words", K.Toggle);
        public static readonly SettingsRow Preview = new("Animation.Preview", P, "Word entrances", "Faint next-word preview", K.Toggle, Dyn);
        public static readonly SettingsRow PreviewLead = new("Animation.PreviewLead", P, "Word entrances", "Preview lead", K.Slider, More: true);
        public static readonly SettingsRow Repeats = new("Animation.Repeats", P, "Word entrances", "Repeats", K.Slider, More: true);
        public static readonly SettingsRow EchoNote = new("Animation.EchoNote", P, "Word entrances", "Echo uses this when Custom Mix picks it.", K.Note, More: true);
        public static readonly SettingsRow Spread = new("Animation.Spread", P, "Word entrances", "Constellation spread", K.Slider, More: true);
        public static readonly SettingsRow Links = new("Animation.Links", P, "Word entrances", "Constellation links", K.Slider, More: true);
        public static readonly SettingsRow Dots = new("Animation.Dots", P, "Instrumental breaks", "Show typing dots during instrumental breaks", K.Toggle);
        public static readonly SettingsRow Symbols = new("Animation.Symbols", P, "Word symbols and actions", "Show symbols beside listed words", K.Toggle);
        public static readonly SettingsRow Actions = new("Animation.Actions", P, "Word symbols and actions", "Animate listed action words", K.Toggle);
        public static readonly SettingsRow Strength = new("Animation.Strength", P, "Word symbols and actions", "Action word strength", K.Menu);
        public static readonly SettingsRow SymbolList = new("Animation.SymbolList", P, "Word symbols and actions", "Word symbol list", K.List,
            "At most two symbols a line, each shown once.", More: true);
        public static readonly SettingsRow ActionList = new("Animation.ActionList", P, "Word symbols and actions", "Action word list", K.List,
            "One action word a line, in English and other common languages.", More: true);

        /// <summary>Word entrances' More options title (the Mac's AnimationPage.tuningTitle): named for what it holds when it
        /// holds a layout's own sliders; null for the plain More options.</summary>
        public static string? TuningTitle(bool preview, bool layouts) =>
            !layouts ? null : preview ? "Preview and layout fine-tuning" : "Layout fine-tuning";

        internal static SettingsRow[] All =>
            [Entrance, Mixed, Reveal, Preview, PreviewLead, Repeats, EchoNote, Spread, Links, Dots, Symbols, Actions, Strength, SymbolList, ActionList];
    }

    public static class Covers
    {
        private const string P = "Animated covers";
        public static readonly SettingsRow Use = new("Covers.Use", P, "-", "Use animated covers", K.Toggle, "Apple Music’s motion artwork, behind Custom Mix.");
        public static readonly SettingsRow Placement = new("Covers.Placement", P, "Picture", "Placement", K.Menu);
        public static readonly SettingsRow Exclude = new("Covers.Exclude", P, "Framing", "Exclude this album", K.Toggle, Dyn);
        public static readonly SettingsRow Softening = new("Covers.Softening", P, "Framing", "Softening", K.Slider, More: true);
        public static readonly SettingsRow Excluded = new("Covers.Excluded", P, "Framing", "Excluded albums", K.List, More: true);

        /// <summary>The banner while animated covers are on and the wallpaper isn't Custom Mix (the Mac's CoversPage).</summary>
        public const string BannerTitle = "Covers play with Custom Mix";
        public static string BannerMessage(string wallpaper) => $"The wallpaper is {wallpaper} now, so animated covers don’t show.";
        public const string BannerButton = "Use Custom Mix";
        public const string BannerHelp = "Switch the wallpaper to Custom Mix, where animated covers play";

        internal static SettingsRow[] All => [Use, Placement, Exclude, Softening, Excluded];
    }

    public static class Timing
    {
        private const string P = "Timing & sources";
        /// <summary>The page's two columns (the Mac's ThemedSplitForm).</summary>
        public const string ThisSong = "This song";
        public const string EverySong = "Every song";
        public static readonly SettingsRow TapToSync = new("Timing.TapToSync", P, "Lyric timing", "Tap to sync lyrics…", K.Action);
        public static readonly SettingsRow SongOffset = new("Timing.SongOffset", P, "Lyric timing", "Song offset", K.Slider, "Positive offsets bring lyrics in earlier.");
        public static readonly SettingsRow BackToAutomatic = new("Timing.BackToAutomatic", P, "Lyrics", "Back to automatic", K.Action, More: true);
        public static readonly SettingsRow SearchForm = new("Timing.SearchForm", P, "Find lyrics", "Search for other lyrics", K.Field,
            "Ask every enabled source with your own title and artist.");
        public static readonly SettingsRow Import = new("Timing.Import", P, "Find lyrics", "Import LRC or TTML…", K.Action, More: true);
        public static readonly SettingsRow ChooseBy = new("Timing.ChooseBy", P, "Sources", "Choose by", K.Menu, Dyn);
        public static readonly SettingsRow Ranking = new("Timing.Ranking", P, "Sources",
            "Word-by-word timing wins over line timing. Within each, Music’s own lyrics and LRCLIB come first.", K.Note);
        public static readonly SettingsRow SourceList = new("Timing.SourceList", P, "Sources", "Sources in priority order", K.List);
        public static readonly SettingsRow Restore = new("Timing.Restore", P, "Sources", "Restore recommended order", K.Action, "Online sources receive song metadata.");
        public static readonly SettingsRow Aliases = new("Timing.Aliases", P, "Sources", "Search under other names", K.Toggle,
            "Asks again as “米津玄師” when “Kenshi Yonezu” finds nothing.", More: true);
        public static readonly SettingsRow WhenNone = new("Timing.WhenNone", P, "Sources", "When none are found", K.Menu,
            "What shows for a song without synced lyrics.", More: true);
        public static readonly SettingsRow Folder = new("Timing.Folder", P, "Sources", "Lyrimuse lyrics folder", K.Info, Dyn, More: true);
        public static readonly SettingsRow GlobalOffset = new("Timing.GlobalOffset", P, "Advanced timing", "Global offset", K.Slider,
            "Moves every song’s lyrics; the song offset adds to it.", More: true);
        public static readonly SettingsRow Pauses = new("Timing.Pauses", P, "Advanced timing", "Treat long pauses as instrumental", K.Toggle,
            "A long gap after a line shows as a break, not a held line.", More: true);

        internal static SettingsRow[] All =>
            [TapToSync, SongOffset, BackToAutomatic, SearchForm, Import, ChooseBy, Ranking, SourceList, Restore, Aliases, WhenNone, Folder, GlobalOffset, Pauses];
    }

    public static class Readings
    {
        private const string P = "Romanisation & translation";
        public static readonly SettingsRow StyleNote = new("Readings.StyleNote", P, "Romanisation", Dyn, K.Note);
        public static readonly SettingsRow Display = new("Readings.Display", P, "Romanisation", "Display", K.Menu);
        public static readonly SettingsRow Language = new("Readings.Language", P, "Romanisation", "Language", K.Menu);
        public static readonly SettingsRow TimingNote = new("Readings.TimingNote", P, "Romanisation", "Readings follow the original timing.", K.Note);
        public static readonly SettingsRow CantoneseNote = new("Readings.CantoneseNote", P, "Romanisation", "Cantonese shows only readings from the source.", K.Note);
        public static readonly SettingsRow Tones = new("Readings.Tones", P, "Romanisation", "Keep tone marks and accents", K.Toggle, More: true);
        public static readonly SettingsRow Saved = new("Readings.Saved", P, "Romanisation", "Prefer saved readings", K.Toggle, More: true);
        public static readonly SettingsRow Import = new("Readings.Import", P, "Romanisation", "Import Readings from LRC…", K.Action, More: true);
        public static readonly SettingsRow GuidesNote = new("Readings.GuidesNote", P, "Romanisation", "Saved readings are pronunciation guides.", K.Note, More: true);
        public static readonly SettingsRow KanaNote = new("Readings.KanaNote", P, "Romanisation", "Japanese readings are matched to the lyric’s kana.", K.Note, More: true);
        public static readonly SettingsRow Show = new("Readings.Show", P, "Translation", TranslationsCopy.Title, K.Toggle);
        public static readonly SettingsRow Placement = new("Readings.Placement", P, "Translation", TranslationsCopy.PlacementTitle, K.Menu);
        public static readonly SettingsRow SourceNote = new("Readings.SourceNote", P, "Translation", "From the lyric source.", K.Note);

        /// <summary>The note over Romanisation: which style Display changes (the Mac's ReadingsPage.styleNote).</summary>
        public static string StyleNoteText(bool floating) => floating
            ? "Display changes the Floating style; the desktop keeps its own. The rest applies to both."
            : "Display changes the Desktop style; the Floating style keeps its own. The rest applies to both.";

        internal static SettingsRow[] All => [StyleNote, Display, Language, TimingNote, CantoneseNote, Tones, Saved, Import, GuidesNote, KanaNote, Show, Placement, SourceNote];
    }

    public static class General
    {
        private const string P = "General";
        public static readonly SettingsRow Player = new("General.Player", P, "Music players", "Player", K.Menu, "Automatic follows whichever player is playing.");
        public static readonly SettingsRow ReceiveAirPlay = new("General.ReceiveAirPlay", P, "Music players", MusicPlayersCopy.ReceiveAirPlay, K.Toggle,
            MusicPlayersCopy.ReceiveAirPlayDescription);
        public static readonly SettingsRow ReadsOnly = new("General.ReadsOnly", P, "Music players", "Lunalyr only reads the song and its position.", K.Note, More: true);
        public static readonly SettingsRow HideLyrics = new("General.HideLyrics", P, "On screen", LyricsOnScreenCopy.HideLyrics, K.Toggle);
        public static readonly SettingsRow Karaoke = new("General.Karaoke", P, "On screen", LyricsOnScreenCopy.Karaoke, K.Toggle, Dyn);
        public static readonly SettingsRow SingAlong = new("General.SingAlong", P, "On screen", KaraokeGuideCopy.Reopen, K.Action);
        public static readonly SettingsRow PauseWallpaper = new("General.PauseWallpaper", P, "On screen", "Pause wallpaper", K.Toggle,
            "Freezes every wallpaper until you resume.");
        public static readonly SettingsRow TrayLyric = new("General.TrayLyric", P, "On screen", ExtrasCopy.TrayTitle, K.Toggle);
        public static readonly SettingsRow HideWhileMirroring = new("General.HideWhileMirroring", P, "On screen", LyricsOnScreenCopy.HideWhileMirroring,
            K.Toggle, Dyn, More: true);
        public static readonly SettingsRow LongestLine = new("General.LongestLine", P, "On screen", ExtrasCopy.LongestLine, K.Slider,
            "Follows Hide lyrics and Pause.", More: true);
        public static readonly SettingsRow PlayerOnHover = new("General.PlayerOnHover", P, "On screen", "Show player on hover", K.Toggle, Dyn, More: true);
        public static readonly SettingsRow FollowAnimationEffects = new("General.FollowAnimationEffects", P, "On screen", "Follow Windows’ Animation effects", K.Toggle,
            "On: with Animation effects off in Windows, lyrics keep still and the music video shows a still. Off: Lunalyr animates anyway. Visualiser beat flashes always follow Windows.",
            More: true);
        public static readonly SettingsRow LaunchAtLogin = new("General.LaunchAtLogin", P, "App", "Launch at login", K.Toggle, Dyn);
        public static readonly SettingsRow AutomaticUpdates = new("General.AutomaticUpdates", P, "App", "Check for updates automatically", K.Toggle,
            "Once a day. It never installs one without asking.");
        public static readonly SettingsRow AppTheme = new("General.AppTheme", P, "App", "App theme", K.Menu, Dyn);
        public static readonly SettingsRow Version = new("General.Version", P, "App", "Lunalyr version", K.Action, Dyn, More: true, Button: "Check for Updates…");
        public static readonly SettingsRow Guide = new("General.Guide", P, "App", "Every feature, explained", K.Action, More: true, Button: GuideCopy.SettingsButton);
        public static readonly SettingsRow Welcome = new("General.Welcome", P, "App", "Music players, a look and the tray", K.Action, More: true,
            Button: "Show Welcome Again…");
        public static readonly SettingsRow About = new("General.About", P, "App", "Version, credits and licences", K.Action, More: true, Button: "About Lunalyr…");

        internal static SettingsRow[] All =>
        [
            Player, ReceiveAirPlay, ReadsOnly, HideLyrics, Karaoke, SingAlong, PauseWallpaper, TrayLyric, HideWhileMirroring,
            LongestLine, PlayerOnHover, FollowAnimationEffects, LaunchAtLogin, AutomaticUpdates, AppTheme, Version, Guide, Welcome, About,
        ];
    }

    public static class Share
    {
        private const string P = "Discord & sharing";
        public static readonly SettingsRow Discord = new("Share.Discord", P, "Discord", ExtrasCopy.DiscordTitle, K.Toggle, ExtrasCopy.DiscordCaption);
        public static readonly SettingsRow Connection = new("Share.Connection", P, "Discord", ExtrasCopy.Connection, K.Info, Dyn);
        public static readonly SettingsRow StatusShows = new("Share.StatusShows", P, "Discord", ExtrasCopy.StatusShows, K.Menu);
        public static readonly SettingsRow ShowLyric = new("Share.ShowLyric", P, "Discord", ExtrasCopy.ShowLyric, K.Toggle, More: true);
        public static readonly SettingsRow Cover = new("Share.Cover", P, "Discord", ExtrasCopy.ShowCover, K.Toggle, ExtrasCopy.CoverCaption, More: true);
        public static readonly SettingsRow Progress = new("Share.Progress", P, "Discord", ExtrasCopy.ShowProgress, K.Toggle, More: true);
        public static readonly SettingsRow SongButton = new("Share.SongButton", P, "Discord", ExtrasCopy.ShowSongButton, K.Toggle, ExtrasCopy.SongButtonCaption, More: true);
        public static readonly SettingsRow GetButton = new("Share.GetButton", P, "Discord", ExtrasCopy.ShowGetButton, K.Toggle, More: true);
        public static readonly SettingsRow Paused = new("Share.Paused", P, "Discord", ExtrasCopy.KeepWhilePaused, K.Toggle, More: true);
        public static readonly SettingsRow Lead = new("Share.Lead", P, "Discord", ExtrasCopy.LyricLead, K.Slider, ExtrasCopy.LyricLeadCaption, More: true);
        public static readonly SettingsRow CardLayout = new("Share.CardLayout", P, "Lyric card", LyricCardCopy.LayoutTitle, K.Menu);
        public static readonly SettingsRow Card = new("Share.Card", P, "Lyric card", LyricCardCopy.RowTitle, K.Action, LyricCardCopy.RowCaption, Button: "Open Lyric Card…");

        internal static SettingsRow[] All => [Discord, Connection, StatusShows, ShowLyric, Cover, Progress, SongButton, GetButton, Paused, Lead, CardLayout, Card];
    }

    public static class Performance
    {
        private const string P = "Performance";
        public static readonly SettingsRow FrameRate = new("Performance.FrameRate", P, "Power", "Frame rate", K.Menu);
        public static readonly SettingsRow OnBattery = new("Performance.OnBattery", P, "Power", "On battery", K.Menu);
        public static readonly SettingsRow Lighter = new("Performance.Lighter", P, "Power", "Lighter wallpaper", K.Menu, "Line patterns at no more than 30 fps, to save power.");
        public static readonly SettingsRow PauseCovered = new("Performance.PauseCovered", P, "Power", "Pause fully covered wallpapers", K.Toggle, Dyn, More: true);
        public static readonly SettingsRow Diagnostics = new("Performance.Diagnostics", P, "Troubleshooting", "Copy diagnostics", K.Action, Dyn, Button: "Copy diagnostics");
        public static readonly SettingsRow SimplerDrawing = new("Performance.SimplerDrawing", P, "Troubleshooting", "Simpler drawing (if it flickers)", K.Toggle,
            "Draws the wallpaper a simpler way; takes effect when Lunalyr next starts. “Your wallpaper” and YouTube music videos need it off and show the album colours instead.",
            More: true);

        internal static SettingsRow[] All => [FrameRate, OnBattery, Lighter, PauseCovered, Diagnostics, SimplerDrawing];
    }

    /// <summary>Every row, page by page in sidebar order.</summary>
    public static IReadOnlyList<SettingsRow> All { get; } =
        [.. Wallpaper.All(), .. Text.All, .. Animation.All, .. Covers.All, .. Timing.All, .. Readings.All, .. General.All, .. Share.All, .. Performance.All];
}
