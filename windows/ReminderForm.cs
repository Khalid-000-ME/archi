using System.Drawing.Drawing2D;

namespace Archi;

/// The reminder: archi's own mark at the right edge, with the newest task
/// beside it.
///
/// Off screen by default. On the beat it appears, blinks three times, says the
/// task, then waits until you are actually at the machine before fading.
internal sealed class ReminderForm : Form
{
    public const int Tile = 52;
    public const int Box = 74;          // room around the tile for its shadow
    public const int PanelWidth = 330;  // room to the left for the task text

    private const double Cycle = 0.85;  // one bloom
    private const int Bursts = 3;
    private const double VisibleFor = 5.0;   // seconds of your presence before fading
    private const double PresentWithin = 3;  // idle below this means you are here
    private const double AwayAfter = 30;     // away longer than this earns a fresh bloom

    /// The sizes the mark snaps through. It does not interpolate: it jumps from
    /// size to size, and the jumping is what catches your eye.
    private static readonly double[] Steps =
    {
        1.00, 1.00, 0.94, 0.87, 0.80, 0.74, 0.69, 0.66,
        0.64, 0.64, 0.76, 0.88, 0.96, 1.00, 1.00,
    };

    private readonly System.Windows.Forms.Timer _frames = new() { Interval = (int)(Cycle * 1000 / Steps.Length) };
    private readonly System.Windows.Forms.Timer _presence = new() { Interval = 500 };

    private int _frame;
    private int _burstsLeft;
    private string? _task;
    private DateTime _earliestFade = DateTime.MinValue;
    private double _presentFor;
    private bool _wasAway;

    public event Action? Clicked;

    public ReminderForm()
    {
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        TopMost = true;
        StartPosition = FormStartPosition.Manual;
        Size = new Size(PanelWidth, Box);
        BackColor = Color.Magenta;
        TransparencyKey = Color.Magenta;   // everything unpainted is click-through
        DoubleBuffered = true;
        Visible = false;

        _frames.Tick += (_, _) =>
        {
            _frame++;
            if (_frame >= Steps.Length * _burstsLeft) { _frames.Stop(); _frame = 0; }
            Invalidate();
        };

        _presence.Tick += (_, _) => CheckPresence();
        Click += (_, _) => Clicked?.Invoke();
    }

    /// Appear, blink, say which task this is about, then wait for you.
    public void Flash(string? task)
    {
        _task = task;
        Reposition();
        if (!Visible) Show();
        Bloom();
        _presentFor = 0;
        _wasAway = false;
        _presence.Start();
    }

    /// You came back: blink again, and start the wait from scratch, so you
    /// never catch it halfway through fading.
    public void BloomAgain()
    {
        if (!Visible) return;
        Bloom();
        _wasAway = false;
    }

    private void Bloom()
    {
        _frame = 0;
        _burstsLeft = Bursts;
        _earliestFade = DateTime.UtcNow.AddSeconds(Cycle * Bursts);
        _presentFor = 0;
        _frames.Start();
        Invalidate();
    }

    /// Counts only the seconds you are actually present. While you are away the
    /// reminder simply waits, so it is never spent on an empty chair.
    private void CheckPresence()
    {
        if (!Visible) { _presence.Stop(); return; }

        var idle = Native.IdleSeconds();
        if (idle > AwayAfter) { _wasAway = true; _presentFor = 0; return; }
        if (_wasAway) { _wasAway = false; BloomAgain(); return; }
        if (idle > PresentWithin) return;

        _presentFor += _presence.Interval / 1000.0;
        if (_presentFor >= VisibleFor && DateTime.UtcNow >= _earliestFade) Dismiss();
    }

    public void Dismiss()
    {
        _presence.Stop();
        _frames.Stop();
        if (Visible) Hide();
    }

    public void Reposition()
    {
        var area = Screen.FromPoint(Cursor.Position).WorkingArea;
        var padding = (Box - Tile) / 2;
        Location = new Point(area.Right - PanelWidth + padding - 16,
                             area.Top + (area.Height - Box) / 2);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(TransparencyKey);

        var scale = Steps[_frame % Steps.Length];
        var side = (float)(Tile * scale);
        var centre = new PointF(PanelWidth - Box + Box / 2f, Box / 2f);
        var box = new RectangleF(centre.X - side / 2, centre.Y - side / 2, side, side);

        DrawMark(g, box);

        if (!string.IsNullOrEmpty(_task))
        {
            DrawTask(g, new Rectangle(PanelWidth - Box + (Box - Tile) / 2, (Box - Tile) / 2, Tile, Tile));
        }
    }

    /// archi's mark: the "A" on its black tile, same geometry as
    /// assets/archi-logo.svg on a 512 grid.
    private static void DrawMark(Graphics g, RectangleF box)
    {
        var unit = box.Width / 512f;
        PointF P(float x, float y) => new(box.X + x * unit, box.Y + y * unit);

        var radius = 112 * unit;
        using (var tile = new GraphicsPath())
        {
            tile.AddArc(box.X, box.Y, radius, radius, 180, 90);
            tile.AddArc(box.Right - radius, box.Y, radius, radius, 270, 90);
            tile.AddArc(box.Right - radius, box.Bottom - radius, radius, radius, 0, 90);
            tile.AddArc(box.X, box.Bottom - radius, radius, radius, 90, 90);
            tile.CloseFigure();
            using var black = new SolidBrush(Color.FromArgb(0x0A, 0x0A, 0x0B));
            g.FillPath(black, tile);
        }

        using var ink = new Pen(Color.FromArgb(0xF5, 0xF3, 0xEF), 40 * unit)
        {
            StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round,
        };
        g.DrawLines(ink, new[] { P(128, 396), P(256, 116), P(384, 396) });

        // The crossbar is a shallow bow hanging from its ends.
        using var bow = new Pen(Theme.Bow, 34 * unit)
        {
            StartCap = LineCap.Round, EndCap = LineCap.Round,
        };
        var a = P(178, 310);
        var c = P(256, 356);
        var b = P(334, 310);
        // A quadratic bow written as the cubic GDI+ wants.
        g.DrawBezier(bow, a,
            new PointF(a.X + 2f / 3f * (c.X - a.X), a.Y + 2f / 3f * (c.Y - a.Y)),
            new PointF(b.X + 2f / 3f * (c.X - b.X), b.Y + 2f / 3f * (c.Y - b.Y)),
            b);
    }

    /// A white pill carrying the task the reminder is about.
    private void DrawTask(Graphics g, Rectangle tileRect)
    {
        using var font = new Font("Segoe UI", 9f, FontStyle.Regular);
        var room = PanelWidth - Box - 12;
        var text = _task!;
        var measured = g.MeasureString(text, font, room);
        var w = Math.Min(measured.Width + 26, room);
        var h = measured.Height + 16;
        var rect = new RectangleF(tileRect.X - 6 - w, (Box - h) / 2, w, h);

        using var pill = new SolidBrush(Color.White);
        using var path = new GraphicsPath();
        var r = h;
        path.AddArc(rect.X, rect.Y, r, r, 90, 180);
        path.AddArc(rect.Right - r, rect.Y, r, r, 270, 180);
        path.CloseFigure();
        g.FillPath(pill, path);

        using var ink = new SolidBrush(Color.FromArgb(0x19, 0x18, 0x14));
        using var format = new StringFormat
        {
            Trimming = StringTrimming.EllipsisCharacter,
            FormatFlags = StringFormatFlags.NoWrap,
            LineAlignment = StringAlignment.Center,
        };
        g.DrawString(text, font, ink,
            new RectangleF(rect.X + 13, rect.Y, rect.Width - 26, rect.Height), format);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) { _frames.Dispose(); _presence.Dispose(); }
        base.Dispose(disposing);
    }
}
