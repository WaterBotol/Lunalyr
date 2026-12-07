// Book's camera (the Mac's BookLayout.swift: BookCamera, its framing, stops, roam, hand and spring, and BookLean): Lunalyr's
// own code (git blame -w -M -C finds no line from the Verso import), ported as it is. Where the camera looks on the page
// at any moment: on each line as it is sung, swinging across the wall to the next just before it starts, drifting over
// the prose in a break, and held by hand the whole time. A pure function of the page and the time.

using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions.Book;

/// <summary>Where the camera looks on the page, in ems, and how close it is.</summary>
/// <param name="Zoom">1 is the layout's type size; lower is further away.</param>
/// <param name="Roll">A slight turn of the frame, in degrees.</param>
/// <param name="Focus">The line in focus: the page's height (in ems) the lens is focused at. It follows the camera's
/// moves a moment late, as a focus pull does.</param>
public readonly record struct BookCamera(PointD Centre, double Zoom, double Roll = 0, double Focus = 0)
{
    /// <summary>How the page is framed.</summary>
    public enum Framing
    {
        /// <summary>A close-up of the line being sung.</summary>
        CloseUp,
        /// <summary>The whole verse, the column across the screen.</summary>
        Paragraph,
    }

    /// <summary>The verse as a paragraph on a small stage (sizes in points).</summary>
    public static Framing Automatic(SizeD stage) => stage.Width < 1000 || stage.Height < 560 ? Framing.Paragraph : Framing.CloseUp;

    /// <summary>Where the sung line sits on the stage, as a share of its height.</summary>
    public const double FocusHeight = 0.46;
    /// <summary>How long before a line the camera sets off for it, and how long it takes to settle there: a quick start, a
    /// slight overshoot that lands about as the line begins, and a settle (<see cref="Travel"/>).</summary>
    public const double Move = 1.6;
    public const double Lead = 0.9;
    /// <summary>How far the camera swings past a line, in ems, however far it came; then it settles back onto it without
    /// swinging again (<see cref="Settle"/>, per second).</summary>
    public const double Overshoot = 6.0;
    public const double Settle = 5.0;
    /// <summary>The spring the camera moves on: its damping, its stiffness (rad/s).</summary>
    public const double Damping = 0.42;
    public const double Omega = 7.0;
    /// <summary>When the spring is furthest past the line, in seconds of the move.</summary>
    public static double Peak => Math.PI / (Omega * Math.Sqrt(1 - Damping * Damping));
    /// <summary>The focus pull onto the next line: when, before the line, and how long.</summary>
    public const double PullLead = 0.35;
    public const double Pull = 0.5;

    /// <summary>The type size on screen, in points (or pixels) an em, for a stage in the same unit.</summary>
    public static double TypeSize(SizeD stage, Framing framing, double scale = 1, double column = 33) => framing switch
    {
        Framing.CloseUp => Math.Min(stage.Width / 25, stage.Height / 14.2) * scale,
        _ => stage.Width * 0.84 / column * Math.Min(scale, 1.2),
    };

    /// <summary>The camera that frames <paramref name="place"/>. <paramref name="view"/> is the stage in ems at zoom 1.</summary>
    public static BookCamera Target(BookPage.Place place, BookPage page, SizeD view, Framing framing)
    {
        var frame = place.Frame;
        switch (framing)
        {
            case Framing.CloseUp:
            {
                // Onto the line; in a single column, a little drawn to its middle.
                var x = page.Wall is not null ? frame.MidX : frame.MidX * 0.72 + page.Metrics.Column / 2 * 0.28;
                // A long line is drawn smaller to fit, with room for the swing and the hand either side; one that wraps,
                // its lines too.
                var zoom = Math.Max(0.3, Math.Min(1, Math.Min(view.Width * 0.76 / frame.Width, view.Height * 0.42 / frame.Height)));
                return Clamped(new BookCamera(new PointD(x, frame.MidY), zoom, 0, frame.MidY), page, view);
            }
            default:
            {
                // The paragraph the line is in, its middle on the focus height.
                var (top, bottom) = ParagraphBounds(place, page);
                var mid = (top + bottom) / 2;
                var y = Math.Max(mid, frame.MidY - view.Height * 0.3);
                return Clamped(new BookCamera(new PointD(page.Metrics.Column / 2, y), 1, 0, frame.MidY), page, view);
            }
        }
    }

    /// <summary>The baselines' extent of the paragraph <paramref name="place"/> is in.</summary>
    public static (double Top, double Bottom) ParagraphBounds(BookPage.Place place, BookPage page)
    {
        if (place.Lines.Count == 0) return (0, 0);
        var top = place.Lines[0];
        var bottom = place.Lines[^1];
        // A paragraph's last line is short of the measure; a new one starts indented.
        bool Ends(int number)
        {
            if (number + 1 >= page.Lines.Count || page.Lines[number].Parts.Count == 0) return true;
            return page.Lines[number].Parts[^1].MaxX < page.Metrics.Column - 0.05;
        }
        while (top > 0 && !Ends(top - 1)) top--;
        while (bottom < page.Lines.Count - 1 && !Ends(bottom)) bottom++;
        return (page.Lines[top].Baseline - BookPage.InkTop, page.Lines[bottom].Baseline + BookPage.InkBottom);
    }

    /// <summary>Keeps the view on the paper.</summary>
    public static BookCamera Clamped(BookCamera camera, BookPage page, SizeD view)
    {
        // The wall has no edges.
        if (page.Wall is not null) return camera;
        var halfWidth = view.Width / 2 / camera.Zoom;
        var above = view.Height * FocusHeight / camera.Zoom;
        var below = view.Height * (1 - FocusHeight) / camera.Zoom;
        var left = -page.Metrics.Margin + halfWidth;
        var right = page.Metrics.Column + page.Metrics.Margin - halfWidth;
        var x = left <= right ? Math.Min(Math.Max(camera.Centre.X, left), right) : page.Metrics.Column / 2;
        var top = above;
        var bottom = page.Height - below;
        var y = top <= bottom ? Math.Min(Math.Max(camera.Centre.Y, top), bottom) : page.Height / 2;
        return camera with { Centre = new PointD(x, y) };
    }

    /// <summary>
    /// The camera at <paramref name="time"/>: on each line as it is sung, setting off for the next just before it starts,
    /// and held by hand the whole time. <paramref name="view"/> is the stage in ems at zoom 1. <paramref name="roams"/>
    /// false (Reduce Motion) holds the camera through a break on the line it left.
    /// </summary>
    public static BookCamera At(double time, BookPage page, SizeD view, Framing framing = Framing.CloseUp,
                                bool drift = true, double shake = 1, bool roams = true, IReadOnlyList<Stop>? stops = null)
    {
        var places = page.Places;
        if (places.Count == 0) return Clamped(new BookCamera(new PointD(page.Metrics.Column / 2, 0), 1), page, view);
        stops ??= Stops(page, view, framing);
        var camera = stops.Count > 0 ? stops[0].Camera : Target(places[0], page, view, framing);
        var focus = camera.Focus;
        var dip = 0.0;
        // Drifting on from wherever it is, the focus going along with it.
        void Drift(Roam roam, double since)
        {
            var t = time - since;
            var offset = roam.Offset(t);
            camera = camera with
            {
                Centre = new PointD(camera.Centre.X + offset.X, camera.Centre.Y + offset.Y),
                Zoom = camera.Zoom * (1 - Roam.PullBack * Smootherstep(t / 3)),
            };
            focus += (camera.Centre.Y - focus) * Smootherstep(t / 1.2);
        }
        if (roams && stops.Count > 0 && stops[0].Way is { } opening) Drift(opening, stops[0].Set);
        for (var i = 1; i < stops.Count; i++)
        {
            var stop = stops[i];
            if (!(time > stop.Set)) break;
            if (stop.Way is { } way)
            {
                // No line to find: no spring, no swing, no punch.
                dip = 0;
                if (roams) Drift(way, stop.Set);
                continue;
            }
            var x = (time - stop.Set) / stop.Span;
            // Across the wall on a spring: it draws back on the way, the more the further it goes, swings past and
            // settles back, the zoom punching in and out with it.
            var dx = stop.Camera.Centre.X - camera.Centre.X;
            var dy = stop.Camera.Centre.Y - camera.Centre.Y;
            var distance = Math.Sqrt(dx * dx + dy * dy);
            var p = Arrival(x, distance);
            dip = x < 1 ? Math.Min(0.34, 0.0028 * distance) * 4 * p * (1 - p) : 0;
            camera = Mix(camera, stop.Camera, p);
            focus += (stop.Camera.Focus - focus) * Smootherstep((time - stop.Focus + PullLead) / Pull);
        }
        camera = camera with { Focus = focus, Zoom = camera.Zoom * (1 - dip) };
        if (!drift) return camera;
        var hand = HandAt(time, shake);
        return camera with
        {
            Centre = new PointD(camera.Centre.X + hand.X, camera.Centre.Y + hand.Y),
            Zoom = camera.Zoom * hand.Zoom,
            Roll = camera.Roll + hand.Roll,
            // The lens hunts a little around the line.
            Focus = camera.Focus + 0.05 * Wander(time * 0.21, 10),
        };
    }

    /// <summary>
    /// Where the camera goes, in order: the first line (or a rest before it), each line as it comes, and a rest in each
    /// break.
    /// </summary>
    /// <param name="Set">When it sets off.</param>
    /// <param name="Focus">When the focus pulls there.</param>
    /// <param name="Span">How long the move takes (<see cref="Move"/>, or less for a line hard on the last's heels).</param>
    /// <param name="Way">A break's drift over the prose, in place of a move (the Mac's <c>roam</c>).</param>
    public readonly record struct Stop(double Set, double Focus, BookCamera Camera, double Span = Move, Roam? Way = null);

    /// <summary>Lines closer than this (start to start, in seconds) leave no time for the whole move and a moment on the
    /// line: the move is quickened to half the time between them, and lands as the line starts.</summary>
    public const double Quick = BookWall.Follow;
    public const double Quickest = 0.45;
    public const double Landing = 0.12;
    /// <summary>How close (ems) a line must be for the quickened move.</summary>
    public const double Near = 16.0;

    public static List<Stop> Stops(BookPage page, SizeD view, Framing framing)
    {
        BookPage.Place? previous = null;
        BookCamera? stopCamera = null;
        var stops = new List<Stop>(page.Places.Count + page.Rests.Count);
        foreach (var place in page.Places)
        {
            var camera = Target(place, page, view, framing) with { Focus = place.Frame.MidY };
            var stop = new Stop(place.Start - Lead, place.Start, camera);
            // Only onto a line set close by (the wall's following lines): never a quick dash across the wall.
            if (previous is not null && place.Start - previous.Start < Quick && stopCamera is { } from
                && Math.Sqrt(Square(camera.Centre.X - from.Centre.X) + Square(camera.Centre.Y - from.Centre.Y)) < Near)
            {
                // Not off the line before until it is sung, where there is time.
                var span = Math.Max(Quickest, Math.Min(Math.Min(Move, (place.Start - previous.Start) * 0.5), place.Start + Landing - previous.End));
                stop = stop with { Span = span, Set = place.Start + Landing - span };
            }
            previous = place;
            stopCamera = camera;
            stops.Add(stop);
        }
        if (framing != Framing.CloseUp) return stops;
        foreach (var rest in page.Rests)
            stops.Add(new Stop(rest.Set, rest.Set + 0.6, new BookCamera(rest.Centre, 1, 0, rest.Centre.Y), Move, rest.Roam));
        // By when each sets off, keeping the order among equals (Swift's sort is stable).
        return stops.Select((stop, index) => (stop, index)).OrderBy(pair => pair.stop.Set).ThenBy(pair => pair.index)
                    .Select(pair => pair.stop).ToList();
    }

    private static double Square(double x) => x * x;

    /// <summary>
    /// The camera's way through a break in the singing: nothing to find, so it eases off the line it left and drifts on
    /// over the prose at a reading pace, up or down the wall (<paramref name="Down"/>), leaning across
    /// (<paramref name="Tilt"/>, ems across an em down, for its first stretch) with a slow sway, and drawing back a little.
    /// Never stops, never lands.
    /// </summary>
    /// <param name="Channel">Seeds the sway.</param>
    public readonly record struct Roam(bool Down, double Tilt, int Channel)
    {
        /// <summary>Ems a second once under way, and how long it takes to get there.</summary>
        public const double Pace = 4.0;
        public const double Ease = 1.2;
        /// <summary>The sway across, in ems; the lean's furthest reach across.</summary>
        public const double Sway = 5.0;
        public const double Lean = 24.0;
        public const double PullBack = 0.05;

        /// <summary>Where it has drifted to, <paramref name="t"/> seconds in, from where it set off.</summary>
        public PointD Offset(double t)
        {
            if (!(t > 0)) return default;
            var along = Pace * (t - Ease * (1 - Math.Exp(-t / Ease)));
            var across = Tilt * Lean * Math.Tanh(along / Lean)
                + Sway * (Wander(t * 0.06, 20 + Channel) - Wander(0, 20 + Channel)) * Smootherstep(t / 3);
            return new PointD(across, Down ? along : -along);
        }
    }

    /// <summary>The hand holding the camera: a slow wander and a sway you see within a line, in ems and as a zoom and a
    /// roll. Applied to the whole picture at once, so the type moves as one and never swims.</summary>
    public readonly record struct Hand(double X = 0, double Y = 0, double Zoom = 1, double Roll = 0);

    public static Hand HandAt(double time, double shake = 1) => new(
        shake * (0.8 * Wander(time * 0.11, 1) + 0.4 * Wander(time * 0.7, 2) + 0.07 * Wander(time * 1.9, 3)),
        shake * (0.5 * Wander(time * 0.09, 4) + 0.26 * Wander(time * 0.75, 5) + 0.05 * Wander(time * 2.1, 6)),
        1 + shake * 0.02 * Wander(time * 0.06, 7),
        shake * (0.5 * Wander(time * 0.07, 8) + 0.1 * Wander(time * 0.9, 9)));

    /// <summary>Smooth noise in -1...1: seeded values at whole numbers, joined by Catmull-Rom curves (no corners, never
    /// periodic).</summary>
    public static double Wander(double t, int channel)
    {
        var floor = Math.Floor(t);
        var i = (long)floor;
        var f = t - floor;
        double Value(long k)
        {
            var random = new BookRandom(unchecked(k * 92821 + channel * 6_871_263L));
            return random.Unit() * 2 - 1;
        }
        double p0 = Value(i - 1), p1 = Value(i), p2 = Value(i + 1), p3 = Value(i + 2);
        var f2 = f * f;
        var f3 = f2 * f;
        var v = 0.5 * (2 * p1 + (p2 - p0) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f2 + (3 * p1 - p0 - 3 * p2 + p3) * f3);
        return Math.Min(1, Math.Max(-1, v));
    }

    /// <summary>
    /// The camera's way to the next line, 0 to exactly 1 over 0...1: a springy, lightly damped spring (a quick start, a
    /// swing past the line and a bounce back as the line begins, then a settle), brought exactly home by the end.
    /// <see cref="Arrival"/> sizes the swings in ems.
    /// </summary>
    public static double Travel(double x)
    {
        if (!(x > 0)) return 0;
        if (!(x < 1)) return 1;
        return Spring(x * Move) + (1 - Spring(Move)) * Easing.Smoothstep(x);
    }

    private static double Spring(double t)
    {
        var root = Math.Sqrt(1 - Damping * Damping);
        var damped = Omega * root;
        return 1 - Math.Exp(-Damping * Omega * t) * (Math.Cos(damped * t) + Damping / root * Math.Sin(damped * t));
    }

    /// <summary>
    /// How far along a move of <paramref name="distance"/> ems the camera is at <paramref name="x"/> (0...1 of the move):
    /// <see cref="Travel"/> up to its swing past the line, made a set size in ems (<see cref="Overshoot"/>) however far it
    /// came, then a settle back with no second swing.
    /// </summary>
    public static double Arrival(double x, double distance)
    {
        var p = Travel(x);
        if (!(x > 0 && x < 1 && distance > 0)) return p;
        var t = x * Move;
        // Up to the furthest swing, the spring, eased onto the overshoot.
        if (t < Peak)
        {
            var past = (p - 1) * distance;
            return past > 0 ? 1 + Overshoot * Math.Tanh(past / Overshoot) / distance : p;
        }
        var top = (Travel(Peak / Move) - 1) * distance;
        if (!(top > 0)) return p;
        // After it, straight back onto the line, critically damped, landing exactly at the end of the move.
        var swing = Overshoot * Math.Tanh(top / Overshoot);
        static double Back(double s) => (1 + Settle * s) * Math.Exp(-Settle * s);
        var rest = Move - Peak;
        return 1 + swing * (Back(t - Peak) - Back(rest) * Smootherstep((t - Peak) / rest)) / distance;
    }

    public static BookCamera Mix(BookCamera a, BookCamera b, double p) => new(
        new PointD(a.Centre.X + (b.Centre.X - a.Centre.X) * p, a.Centre.Y + (b.Centre.Y - a.Centre.Y) * p),
        a.Zoom + (b.Zoom - a.Zoom) * p, a.Roll + (b.Roll - a.Roll) * p, a.Focus + (b.Focus - a.Focus) * p);

    /// <summary>0 at or before 0, 1 at or after 1, with no step in speed at either end.</summary>
    public static double Smootherstep(double x)
    {
        var t = double.IsNaN(x) ? 0 : Math.Min(Math.Max(x, 0), 1);
        return t * t * t * (t * (6 * t - 15) + 10);
    }
}

/// <summary>
/// The page leaning back from the camera, as a book on a table does: each line of type smaller and closer to the next
/// the further up the page it is. Drawn line by line (no 3D transform), so it is the same in the app and in a still.
/// </summary>
/// <param name="Tilt">Degrees.</param>
/// <param name="Distance">The camera's distance from the page, in the stage's units.</param>
public readonly record struct BookLean(double FocusY, double CentreX, double Tilt, double Distance)
{
    /// <summary>How much smaller (or larger) something at screen height <paramref name="y"/> is drawn.</summary>
    public double Scale(double y)
    {
        var lean = Math.Sin(Tilt * Math.PI / 180);
        return 1 / Math.Max(0.2, 1 + (FocusY - y) * lean / Math.Max(Distance, 1));
    }

    /// <summary>Where something drawn at <paramref name="y"/> lands, measured from <paramref name="y"/>.</summary>
    public double Shift(double y) => FocusY + (y - FocusY) * Math.Cos(Tilt * Math.PI / 180) * Scale(y) - y;
}
