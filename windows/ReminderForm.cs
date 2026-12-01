using System.Drawing.Drawing2D;

namespace Archi;

/// The reminder: archi's own mark at the right edge, with the newest task
/// beside it.
///
/// Off screen by default. On the beat it appears, glows three times, says the
/// task, then waits until you are actually at the machine before fading.
internal sealed class ReminderForm : Form
{
    public const int Tile = 52;
    /// Much larger than the tile: a window cannot draw outside its own frame,
    /// so the glow needs this transparent margin to spread into.
    public const int Box = 124;
    public const int PanelWidth = 330;  // room to the left for the task text

    private const double Cycle = 1.1;   // one swell out and back
    private const int Bursts = 3;
    private const double VisibleFor = 5.0;   // seconds of your presence before fading
    private const double PresentWithin = 3;  // idle below this means you are here
    private const double AwayAfter = 30;     // away longer than this earns a fresh bloom

    /// How bright the halo is through one swell: out, and back again.
    private static readonly double[] Steps =
    {
        0.00, 0.18, 0.42, 0.68, 0.88, 0.97, 1.00, 0.97,
        0.88, 0.68, 0.42, 0.18, 0.06, 0.00, 0.00,
    };

    private const float RestSpread = 5f;
    private const float GlowSpread = 20f;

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
        Visible = false;

        _frames.Tick += (_, _) =>
        {
            _frame++;
            if (_frame >= Steps.Length * _burstsLeft) { _frames.Stop(); _frame = 0; }
            Render();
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
        Render();
        Glow();
        _presentFor = 0;
        _wasAway = false;
        _presence.Start();
    }

    /// You came back: glow again, and start the wait from scratch, so you never
    /// catch it halfway through fading.
    public void GlowAgain()
    {
        if (!Visible) return;
        Glow();
        _wasAway = false;
    }

    private void Glow()
    {
        _frame = 0;
        _burstsLeft = Bursts;
        _earliestFade = DateTime.UtcNow.AddSeconds(Cycle * Bursts);
        _presentFor = 0;
        _frames.Start();
        Render();
    }

    /// Counts only the seconds you are actually present. While you are away the
    /// reminder simply waits, so it is never spent on an empty chair.
    private void CheckPresence()
    {
        if (!Visible) { _presence.Stop(); return; }

        var idle = Native.IdleSeconds();
        if (idle > AwayAfter) { _wasAway = true; _presentFor = 0; return; }
        if (_wasAway) { _wasAway = false; GlowAgain(); return; }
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
        Render();
    }

    /// A layered window with true per-pixel alpha, so the glow fades into the
    /// desktop instead of against a background colour. Fully transparent
    /// pixels also pass clicks through on their own.
    protected override CreateParams CreateParams
    {
        get
        {
            var cp = base.CreateParams;
            cp.ExStyle |= Native.WS_EX_LAYERED | Native.WS_EX_TOOLWINDOW | Native.WS_EX_NOACTIVATE;
            return cp;
        }
    }

    private void Render()
    {
        if (!Visible) return;

        using var bitmap = new Bitmap(PanelWidth, Box, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bitmap))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Color.Transparent);

            var glow = _frames.Enabled ? Steps[_frame % Steps.Length] : 0;
            var box = new RectangleF(PanelWidth - Box + (Box - Tile) / 2f, (Box - Tile) / 2f, Tile, Tile);

            if (glow > 0.01) DrawGlow(g, box, glow);
            DrawMark(g, box);

            if (!string.IsNullOrEmpty(_task))
            {
                DrawTask(g, Rectangle.Round(box));
            }
        }

        PushToScreen(bitmap);
    }

    private void PushToScreen(Bitmap bitmap)
    {
        var screenDc = Native.GetDC(IntPtr.Zero);
        var memDc = Native.CreateCompatibleDC(screenDc);
        var hBitmap = IntPtr.Zero;
        var oldBitmap = IntPtr.Zero;
        try
        {
            hBitmap = bitmap.GetHbitmap(Color.FromArgb(0));
            oldBitmap = Native.SelectObject(memDc, hBitmap);

            var size = new Native.SIZE { Cx = bitmap.Width, Cy = bitmap.Height };
            var source = new Native.POINT { X = 0, Y = 0 };
            var blend = new Native.BLENDFUNCTION
            {
                BlendOp = Native.AC_SRC_OVER,
                BlendFlags = 0,
                SourceConstantAlpha = 255,
                AlphaFormat = Native.AC_SRC_ALPHA,
            };

            Native.UpdateLayeredWindow(Handle, screenDc, IntPtr.Zero, ref size,
                                       memDc, ref source, 0, ref blend, Native.ULW_ALPHA);
        }
        finally
        {
            Native.ReleaseDC(IntPtr.Zero, screenDc);
            if (hBitmap != IntPtr.Zero)
            {
                Native.SelectObject(memDc, oldBitmap);
                Native.DeleteObject(hBitmap);
            }
            Native.DeleteDC(memDc);
        }
    }

    /// GDI+ has no blur, so the halo is drawn as a stack of rounded rectangles
    /// spreading outward, each fainter than the last.
    private static void DrawGlow(Graphics g, RectangleF box, double strength)
    {
        var spread = RestSpread + (GlowSpread - RestSpread) * (float)strength;
        const int rings = 14;

        for (var i = rings; i >= 1; i--)
        {
            var t = i / (float)rings;
            var grow = spread * t;
            // Fades off with the square of the distance, the way light does.
            var alpha = (int)(70 * strength * (1 - t) * (1 - t));
            if (alpha <= 0) continue;

            var rect = RectangleF.Inflate(box, grow, grow);
            using var brush = new SolidBrush(Color.FromArgb(alpha, Theme.Bow));
            using var path = Rounded(rect, rect.Width * (112f / 512f));
            g.FillPath(brush, path);
        }
    }

    private static GraphicsPath Rounded(RectangleF box, float radius)
    {
        var path = new GraphicsPath();
        var d = radius * 2;
        path.AddArc(box.X, box.Y, d, d, 180, 90);
        path.AddArc(box.Right - d, box.Y, d, d, 270, 90);
        path.AddArc(box.Right - d, box.Bottom - d, d, d, 0, 90);
        path.AddArc(box.X, box.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }

    /// archi's mark: the "A" on its black tile, same geometry as
    /// assets/archi-logo.svg on a 512 grid.
    private static void DrawMark(Graphics g, RectangleF box)
    {
        var unit = box.Width / 512f;
        PointF P(float x, float y) => new(box.X + x * unit, box.Y + y * unit);

        using (var tile = Rounded(box, 112 * unit))
        {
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
