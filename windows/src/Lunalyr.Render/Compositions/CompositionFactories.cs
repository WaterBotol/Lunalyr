using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Render.Scene;

namespace Lunalyr.Render.Compositions;

/// <summary>Creates Editorial layers ("editorial"): two typefaces in one line, set like a spread.</summary>
/// <param name="breaker">Parts unspaced lines into words (the system's word breaker; a simple one when null).</param>
/// <param name="logger">Where a layer reports a frame it could not draw.</param>
public sealed class EditorialFactory(IWordBreaker? breaker = null, Logger? logger = null) : IRenderLayerFactory
{
    public const string FactoryId = "editorial";
    public string Id => FactoryId;
    public IRenderLayer Create() => new EditorialLayer(breaker ?? SimpleWordBreaker.Instance, logger);
}

/// <summary>Creates Spoken layers ("spoken"): each sung word takes focus; recent words settle around it.</summary>
/// <param name="breaker">Parts unspaced lines into the words they roll as (the system's word breaker; a simple one when null).</param>
/// <param name="logger">Where a layer reports a frame it could not draw.</param>
public sealed class SpokenFactory(IWordBreaker? breaker = null, Logger? logger = null) : IRenderLayerFactory
{
    public const string FactoryId = "spoken";
    public string Id => FactoryId;
    public IRenderLayer Create() => new SpokenLayer(breaker ?? SimpleWordBreaker.Instance, logger);
}

/// <summary>
/// Creates Book layers ("book"): the song set as prose on a page of a book, the camera on the line being sung, each line
/// highlighted as it is sung (<see cref="BookLayer"/>). Not a stage layout: it sets its own page.
/// </summary>
/// <param name="breaker">Parts unspaced lines into words (the system's word breaker; a simple one when null).</param>
/// <param name="logger">Where a layer reports a frame it could not draw.</param>
/// <param name="paperPath">The paper's scan; Assets/Book/BookPaper.jpg next to Lunalyr.exe when null.</param>
/// <param name="fontFolder">The bundled book faces; Assets/Book/Fonts next to Lunalyr.exe when null.</param>
public sealed class BookFactory(IWordBreaker? breaker = null, Logger? logger = null, string? paperPath = null, string? fontFolder = null)
    : IRenderLayerFactory
{
    public const string FactoryId = "book";
    public string Id => FactoryId;
    public IRenderLayer Create() => new BookLayer(breaker ?? SimpleWordBreaker.Instance, logger, paperPath, fontFolder);
}
