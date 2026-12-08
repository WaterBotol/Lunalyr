// Text messages' picture cards' photographs on disk (the Mac's MessageCardPictures.photo, from the app's bundle): the four
// JPEGs in Assets\MessageCards next to Lunalyr.exe, read with WIC off the render thread and kept for the run.

using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Platform.Imaging;

namespace Lunalyr.Render.Compositions.Stage;

/// <summary>The bundled photographs, and the run's one store of them.</summary>
public static class MessageCardPhotos
{
    /// <summary>Where they sit next to Lunalyr.exe.</summary>
    public static string Folder { get; } = Path.Combine(AppContext.BaseDirectory, "Assets", "MessageCards");

    /// <summary>The longest side kept: more than a card draws them at on a 4K screen.</summary>
    public const int MaxSide = 1280;

    /// <summary>The run's store (the Mac's <c>MessageCardPictures.shared</c>).</summary>
    public static MessageCardPictures Shared { get; } = new(name => Read(Path.Combine(Folder, name + ".jpg")));

    /// <summary>A photograph as premultiplied BGRA, scaled down to <see cref="MaxSide"/>; null when it can't be read.</summary>
    public static CoverArt? Read(string path)
    {
        if (!File.Exists(path)) return null;
        return ArtworkDecoder.DecodeCover(File.ReadAllBytes(path), MaxSide);
    }
}
