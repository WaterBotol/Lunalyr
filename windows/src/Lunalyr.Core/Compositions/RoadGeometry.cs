// Road's projection, rush and crest, ported from the Mac's StageLayouts/RoadLayout.swift (RoadGeometry; d075554,
// cad61a9; Lunalyr's own code, no line from the Verso import by git blame -w -M -C, ported as it is).

namespace Lunalyr.Core.Compositions;

/// <summary>
/// Road's timing: how long a word's rush and a line's crest take. The projection and the motion follow with the layout.
/// </summary>
public static class RoadGeometry
{
    /// <summary>How long a rush takes at an ordinary pace (s); a fast line divides it by its speed (up to 3).</summary>
    public const double Rush = 0.46;

    /// <summary>The crest's length (s).</summary>
    public const double CrestTime = 0.55;

    /// <summary>Inside a run, how long after the next line's first word sets off the line before goes over the crest (s).</summary>
    public const double CrestDelay = 0.12;
}
