// The frame clock and a lyric layer paced by the song clock (karaoke mode, the Mac's Test Build 178): a surface may idle
// between the stage's moves, and wakes when the song reaches the next one. Windows' own (the Mac's notes ask only that
// the frame pace rests when nothing moves).

using Lunalyr.Render.Pacing;

namespace Lunalyr.Render.Tests;

public sealed class SongPacedClockTests
{
    [Fact]
    public void ThePacedLayerMovesOnceThePlayingSongReachesItsNextMove()
    {
        Assert.False(FrameClockPolicy.SongMoves(15.85, 12, playing: true));
        Assert.True(FrameClockPolicy.SongMoves(15.85, 15.85, playing: true));
        Assert.True(FrameClockPolicy.SongMoves(15.85, 20, playing: true));
        // Paused, or with no clock, the frame stays as it is.
        Assert.False(FrameClockPolicy.SongMoves(15.85, 20, playing: false));
        Assert.False(FrameClockPolicy.SongMoves(15.85, double.NaN, playing: true));
        Assert.False(FrameClockPolicy.SongMoves(double.PositiveInfinity, 1e9, playing: true));
    }

    [Fact]
    public void AnIdleSurfaceWaitsOnlyUntilTheNextMove()
    {
        Assert.Equal(3.85, FrameClockPolicy.UntilSongMoves(15.85, 12, playing: true), 9);
        Assert.Equal(0, FrameClockPolicy.UntilSongMoves(15.85, 16, playing: true));
        Assert.Equal(double.PositiveInfinity, FrameClockPolicy.UntilSongMoves(15.85, 12, playing: false));
        Assert.Equal(double.PositiveInfinity, FrameClockPolicy.UntilSongMoves(double.PositiveInfinity, 12, playing: true));
        Assert.Equal(double.PositiveInfinity, FrameClockPolicy.UntilSongMoves(15.85, double.NaN, playing: true));
    }
}
