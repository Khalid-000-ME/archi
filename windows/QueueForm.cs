using System.Drawing.Drawing2D;

namespace Archi;

/// The queue itself: a small always-on-top panel on the right edge of the
/// screen. It never hides on its own.
internal sealed class QueueForm : Form
{
    private readonly Store _store;
    private readonly TextBox _input = new();
    private readonly FlowLayoutPanel _rows = new();
    private readonly Label _count = new();
    private System.Windows.Forms.Timer? _ticker;

    public event Action? HideRequested;

    public QueueForm(Store store)
    {
        _store = store;

        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        TopMost = true;
        StartPosition = FormStartPosition.Manual;
        BackColor = Theme.Panel;
        Width = Theme.Width;
        KeyPreview = true;

        BuildHeader();
        BuildInput();
        BuildQueue();

        _store.Changed += Reload;
        Reload();

        _ticker = new System.Windows.Forms.Timer { Interval = 60_000 };
        _ticker.Tick += (_, _) => Reload();
        _ticker.Start();

        KeyDown += (_, e) =>
        {
            if (e.KeyCode == Keys.Escape) { HideRequested?.Invoke(); e.Handled = true; }
        };
    }

    private void BuildHeader()
    {
        var header = new Panel { Dock = DockStyle.Top, Height = 30, BackColor = Theme.Panel };

        var title = new Label
        {
            Text = "ARCHI", ForeColor = Theme.Mute, AutoSize = true,
            Font = new Font("Segoe UI", 7.5f, FontStyle.Bold), Location = new Point(11, 9),
        };

        _count.ForeColor = Theme.Mute;
        _count.AutoSize = true;
        _count.Font = new Font("Consolas", 7.5f);
        _count.Location = new Point(Theme.Width - 52, 9);

        var hide = new Label
        {
            Text = "—", ForeColor = Theme.Mute, AutoSize = true,
            Font = new Font("Segoe UI", 9f), Location = new Point(Theme.Width - 24, 7),
            Cursor = Cursors.Hand,
        };
        hide.Click += (_, _) => HideRequested?.Invoke();

        header.Controls.AddRange(new Control[] { title, _count, hide });
        Controls.Add(header);
    }

    private void BuildInput()
    {
        var wrap = new Panel { Dock = DockStyle.Top, Height = 38, BackColor = Theme.Panel, Padding = new Padding(11, 9, 11, 9) };

        _input.BorderStyle = BorderStyle.None;
        _input.BackColor = Theme.Panel;
        _input.ForeColor = Theme.Ink;
        _input.Font = new Font("Segoe UI", 10f);
        _input.Dock = DockStyle.Fill;
        _input.MaxLength = 200;
        _input.PlaceholderText = "What are you about to drop into?";
        _input.KeyDown += (_, e) =>
        {
            if (e.KeyCode != Keys.Enter) return;
            _store.Add(_input.Text);
            _input.Clear();
            e.SuppressKeyPress = true;
        };

        wrap.Controls.Add(_input);
        Controls.Add(wrap);
    }

    private void BuildQueue()
    {
        _rows.Dock = DockStyle.Top;
        _rows.FlowDirection = FlowDirection.TopDown;
        _rows.WrapContents = false;
        _rows.AutoScroll = true;
        _rows.BackColor = Theme.Panel;
        _rows.Width = Theme.Width;
        Controls.Add(_rows);
    }

    private void Reload()
    {
        if (InvokeRequired) { BeginInvoke(Reload); return; }

        _rows.SuspendLayout();
        _rows.Controls.Clear();
        _count.Text = _store.Tasks.Count == 0 ? "" : _store.Tasks.Count.ToString();

        if (_store.Tasks.Count == 0)
        {
            _rows.Controls.Add(new Label
            {
                Text = "Queue is clear\nNothing pending. Add one before you go deep.",
                ForeColor = Theme.Mute, Font = new Font("Segoe UI", 8.5f),
                TextAlign = ContentAlignment.MiddleCenter,
                Width = Theme.Width - 20, Height = 48, Margin = new Padding(10, 10, 10, 10),
            });
        }
        else
        {
            for (var i = 0; i < _store.Tasks.Count; i++) _rows.Controls.Add(Row(_store.Tasks[i], i == 0));
        }

        _rows.ResumeLayout();
        _rows.Height = Math.Min(_rows.PreferredSize.Height + 2, 340);
        Height = 30 + 38 + _rows.Height;
        Reposition();
    }

    private Control Row(TaskItem task, bool isTop)
    {
        var row = new Panel { Width = Theme.Width - 2, BackColor = Theme.Panel, Margin = new Padding(0) };

        var text = new Label
        {
            Text = task.Text, ForeColor = Theme.Ink, MaximumSize = new Size(Theme.Width - 95, 0),
            AutoSize = true, Location = new Point(18, 9),
            Font = new Font("Segoe UI", 9.5f, isTop ? FontStyle.Bold : FontStyle.Regular),
        };

        var age = new Label
        {
            Text = Theme.Age(task.CreatedAt), ForeColor = Theme.Mute, AutoSize = true,
            Font = new Font("Consolas", 7.5f), Location = new Point(Theme.Width - 68, 11),
        };

        var done = new Label
        {
            Text = "✕", ForeColor = Theme.Mute, AutoSize = true, Cursor = Cursors.Hand,
            Font = new Font("Segoe UI", 8f), Location = new Point(Theme.Width - 26, 10),
        };
        done.Click += (_, _) => _store.Finish(task.Id);

        row.Controls.AddRange(new Control[] { text, age, done });
        row.Height = Math.Max(text.PreferredHeight + 18, 34);

        row.Paint += (_, e) =>
        {
            using var rule = new Pen(Theme.Line);
            e.Graphics.DrawLine(rule, 0, row.Height - 1, row.Width, row.Height - 1);
            if (!isTop) return;
            // The top of the queue is the most recent dive.
            using var bar = new SolidBrush(Theme.Accent);
            e.Graphics.FillRectangle(bar, 9, 10, 2, row.Height - 20);
        };
        return row;
    }

    /// Right edge, vertically centred, inside the working area so it clears the
    /// taskbar.
    public void Reposition()
    {
        var area = Screen.FromPoint(Cursor.Position).WorkingArea;
        Location = new Point(area.Right - Width - 16, area.Top + (area.Height - Height) / 2);
    }

    public void ShowPanel()
    {
        Reposition();
        Show();
        // Take focus for typing without stealing the whole app's activation.
        _input.Focus();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        using var border = new Pen(Theme.Line);
        e.Graphics.DrawRectangle(border, 0, 0, Width - 1, Height - 1);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) { _ticker?.Dispose(); _store.Changed -= Reload; }
        base.Dispose(disposing);
    }
}
