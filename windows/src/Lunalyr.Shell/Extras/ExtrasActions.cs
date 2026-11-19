// The actions Lunalyr's extras run on request, from the Mac's GlobalHotkeys.Action (GlobalHotkeys.swift, Lunalyr's own
// lines; blame-checked against a99fd65: none). Windows has no global keyboard shortcuts (the owner's call, 14 Nov 2026):
// these are run by lunalyr:// links and the tests.

namespace Lunalyr.Shell.Extras;

/// <summary>Something the extras can do on request (the Mac's <c>GlobalHotkeys.Action</c>).</summary>
public enum HotkeyAction
{
    ToggleLyrics = 1,
    SyncEarlier,
    SyncLater,
    CycleLayout,
    CopyCard,
    PauseWallpaper,
    TapSyncLyrics,
    ToggleMusicVideo,
    NextVisualizer,
}
