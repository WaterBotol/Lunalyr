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
/// Creates Book layers ("book"): a close-up of a book page, each line set in the prose and highlighted as it is sung. Not
/// a stage layout (it sets its own page). Until its own layer lands, a stand-in draws the lyrics as the plain flow does
/// (Editorial's way, in one face), so the id is never blank.
/// </summary>
/// <param name="breaker">Parts unspaced lines into words (the system's word breaker; a simple one when null).</param>
/// <param name="logger">Where a layer reports a frame it could not draw.</param>
public sealed class BookFactory(IWordBreaker? breaker = null, Logger? logger = null) : IRenderLayerFactory
{
    public const string FactoryId = "book";
    public string Id => FactoryId;
    public IRenderLayer Create() => new BookStandInLayer(breaker ?? SimpleWordBreaker.Instance, logger);
}

/// <summary>Book's stand-in until its own layer lands: the plain flow, with Book's id and traits.</summary>
internal sealed class BookStandInLayer(IWordBreaker breaker, Logger? logger)
    : LyricCompositionLayer(Core.Compositions.CompositionKind.Book, breaker, logger);
