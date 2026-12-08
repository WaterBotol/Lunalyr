// Text messages' picture cards drawn offscreen (TextThreadPainter, MessageCardScene) and their bundled photographs read
// with WIC: the Mac's MessageCardTests that need them, and Windows' own checks of the cards' drawing.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Render.Compositions.Stage;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;
using Vortice.Direct2D1;
using Vortice.DirectWrite;

namespace Lunalyr.Render.Compositions.Tests;

[Collection(GpuCollection.Name)]
public sealed class MessageCardRenderTests
{
    /// <summary>A photograph in the repo (src\Lunalyr.App\Assets\MessageCards), as the app ships it.</summary>
    private static string Photograph(string name)
    {
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
            if (File.Exists(Path.Combine(dir.FullName, "Lunalyr.slnx")))
                return Path.Combine(dir.FullName, "src", "Lunalyr.App", "Assets", "MessageCards", name + ".jpg");
        throw new DirectoryNotFoundException("The repo's root (Lunalyr.slnx) wasn't found above the test's folder.");
    }

    /// <summary>The photographs read from the repo, at once on the calling thread.</summary>
    private static MessageCardPictures Pictures() => new(name => MessageCardPhotos.Read(Photograph(name)), run: work => work());

    // Ported from MessageCardTests.swift: testTheBundledPhotographsAreThere
    [Fact]
    public void TheBundledPhotographsAreThere()
    {
        var pictures = Pictures();
        MessageCardKind[] kinds = [MessageCardKind.Moon, MessageCardKind.Snow, MessageCardKind.Fire, MessageCardKind.Birthday];
        pictures.Prepare(kinds.Select(kind => new MessageCard(kind)));
        foreach (var kind in kinds) Assert.True(pictures.Ready(new MessageCard(kind)), kind.Name);
        foreach (var kind in new[] { MessageCardKind.Rain, MessageCardKind.Call, MessageCardKind.Weekday(0), MessageCardKind.Heart,
                                     MessageCardKind.Money, MessageCardKind.Clock(0, alarm: false) })
            Assert.Null(MessageCardPictures.Picture(kind));
        // Kept small enough to draw: no side past MessageCardPhotos.MaxSide.
        var moon = pictures.Image("CardMoon")!;
        Assert.True(Math.Max(moon.Width, moon.Height) <= MessageCardPhotos.MaxSide);
    }

    /// <summary>Draws a thread through the painter with its cards, on black.</summary>
    private sealed class CardProbe(IReadOnlyList<ThreadMessage> messages, IReadOnlyDictionary<int, MessageCard> cards,
                                   MessageCardPictures pictures, double footInset) : IRenderLayer
    {
        private TextThreadPainter? _painter;
        public bool IsAnimating => false;
        public void CreateResources(ID2D1DeviceContext dc, IDWriteFactory dwrite, Vector2 size, float scale) { }
        public void Resize(Vector2 size, float scale) { }
        public void ReleaseResources()
        {
            _painter?.Dispose();
            _painter = null;
        }
        public void Dispose() => ReleaseResources();
        public void Render(in FrameContext context)
        {
            _painter ??= new TextThreadPainter(context.Dc, context.DWrite);
            _painter.Draw(messages, context.SongSeconds, new ThreadFrame
            {
                Stage = new Vortice.RawRectF(0, 0, context.Size.X, context.Size.Y), Em = 30,
                Lead = ThreadBubbleStyle.Grey, Reply = ThreadBubbleStyle.Violet(), Cards = cards, Pictures = pictures,
                FootInset = footInset,
            });
        }
    }

    /// <summary>A line drawn with <paramref name="kind"/>'s card (or none) on a <paramref name="height"/>-pixel stage, BGRA
    /// pixels.</summary>
    private static byte[] Drawn(MessageCardKind? kind, int height, double footInset = 0)
    {
        var words = new List<LyricWord> { new("the", 1, 1.3), new("moon", 1.3, 1.6), new("tonight", 1.6, 2) };
        var messages = TextThread.Messages(0, words, new bool[words.Count], wordTimed: true, liftsBacking: true);
        var pictures = Pictures();
        var cards = new Dictionary<int, MessageCard>();
        if (kind is { } shown)
        {
            cards[messages[0].Id] = new MessageCard(shown);
            pictures.Prepare([new MessageCard(shown)]);
        }
        using var surface = new Offscreen(900, height);
        using var probe = new CardProbe(messages, cards, pictures, footInset);
        surface.Render(probe, new SceneSnapshot(), 6, 106, 1, new Vector4(0, 0, 0, 1));
        return surface.Pixels();
    }

    // Windows' own (the Mac's TextThreadView: "A small floating panel has no room for pictures"): a card is drawn on a stage
    // at least MessageCard.StageEms tall, kept clear of a kept title card, and is a plain bubble on a smaller one.
    [Fact]
    public void ACardNeedsRoomOnTheStage()
    {
        Assert.NotEqual(Drawn(null, 600), Drawn(MessageCardKind.Moon, 600));
        Assert.NotEqual(Drawn(null, 600), Drawn(MessageCardKind.Rain, 600));
        Assert.Equal(Drawn(null, 30 * 11), Drawn(MessageCardKind.Moon, 30 * 11));
        Assert.Equal(Drawn(null, 600, footInset: 600 - 30 * 11), Drawn(MessageCardKind.Moon, 600, footInset: 600 - 30 * 11));
    }
}
