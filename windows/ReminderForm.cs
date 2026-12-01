using System.Drawing.Drawing2D;

namespace Archi;

/// The reminder: the Claude mark on a white disc at the right edge, with the
/// newest task beside it.
///
/// Off screen by default. On the beat it appears, blinks three times, says the
/// task, then waits until you are actually at the machine before fading.
internal sealed class ReminderForm : Form
{
    public const int Disc = 52;
    public const int Box = 74;          // room around the disc for its shadow
    public const int PanelWidth = 330;  // room to the left for the task text

    private const double Cycle = 0.85;  // one bloom
    private const int Bursts = 3;
    private const double VisibleFor = 5.0;   // seconds of your presence before fading
    private const double PresentWithin = 3;  // idle below this means you are here
    private const double AwayAfter = 30;     // away longer than this earns a fresh bloom

    /// The sizes the mark snaps through. The real animation does not
    /// interpolate: it jumps from size to size, and that is the stutter.
    private static readonly double[] Steps =
    {
        1.00, 1.00, 0.86, 0.70, 0.55, 0.42, 0.30, 0.22,
        0.16, 0.16, 0.40, 0.68, 0.90, 1.00, 1.00,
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
        var padding = (Box - Disc) / 2;
        Location = new Point(area.Right - PanelWidth + padding - 16,
                             area.Top + (area.Height - Box) / 2);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(TransparencyKey);

        var scale = Steps[_frame % Steps.Length];
        var discRect = new Rectangle(PanelWidth - Box + (Box - Disc) / 2, (Box - Disc) / 2, Disc, Disc);

        using (var white = new SolidBrush(Color.White)) g.FillEllipse(white, discRect);

        var centre = new PointF(discRect.X + Disc / 2f, discRect.Y + Disc / 2f);
        using var ink = new SolidBrush(Theme.Claude);

        // The dot the rays retract into: it shrinks far less than the mark.
        var markSide = Disc * 0.66f;
        var coreScale = 0.72 + 0.28 * ((scale - 0.16) / 0.84);
        var coreR = (float)(markSide * 0.12 * coreScale);
        g.FillEllipse(ink, centre.X - coreR, centre.Y - coreR, coreR * 2, coreR * 2);

        // The mark itself, scaled about its centre.
        var size = (float)(markSide * scale);
        using var path = new GraphicsPath(FillMode.Winding);
        foreach (var sub in ClaudeMark.Subpaths)
        {
            var pts = new PointF[sub.Length / 2];
            for (var i = 0; i < pts.Length; i++)
            {
                pts[i] = new PointF(
                    centre.X + (sub[i * 2] / ClaudeMark.Grid - 0.5f) * size,
                    centre.Y + (sub[i * 2 + 1] / ClaudeMark.Grid - 0.5f) * size);
            }
            if (pts.Length > 2) path.AddPolygon(pts);
        }
        g.FillPath(ink, path);

        if (string.IsNullOrEmpty(_task)) return;
        DrawTask(g, discRect);
    }

    /// A white pill carrying the task the reminder is about.
    private void DrawTask(Graphics g, Rectangle discRect)
    {
        using var font = new Font("Segoe UI", 9f, FontStyle.Regular);
        var room = PanelWidth - Box - 12;
        var text = _task!;
        var measured = g.MeasureString(text, font, room);
        var w = Math.Min(measured.Width + 26, room);
        var h = measured.Height + 16;
        var rect = new RectangleF(discRect.X - 6 - w, (Box - h) / 2, w, h);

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
