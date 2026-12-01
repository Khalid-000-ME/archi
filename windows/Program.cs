using Microsoft.Win32;

namespace Archi;

/// archi for Windows.
///
/// Deliberate non-features, because each one is an attack surface: no network
/// code of any kind, no installer or service, no registry writes, no elevation,
/// no keyboard hook, no process spawning, and nothing in the queue is ever
/// executed or interpreted.
internal static class Program
{
    [STAThread]
    private static void Main()
    {
        ApplicationConfiguration.Initialize();
        Application.Run(new Archi());
    }
}

/// A hidden window that owns the hotkeys, the tray icon, the queue panel and
/// the reminder.
internal sealed class Archi : Form
{
    private readonly Store _store = new();
    private readonly QueueForm _queue;
    private readonly ReminderForm _reminder = new();
    private readonly NotifyIcon _tray = new();
    private readonly System.Windows.Forms.Timer _beat = new();
    private readonly System.Windows.Forms.Timer _returnWatcher = new() { Interval = 5000 };

    private ToolStripMenuItem? _remindItem;
    private double _lastIdle;

    // TESTING knob: seconds between reminders. 5 * 60 for real use.
    private const int ReminderSeconds = 5 * 60;
    private const double AwayAfter = 90;

    public Archi()
    {
        // The owner window itself is never seen.
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        Opacity = 0;
        Size = new Size(1, 1);
        StartPosition = FormStartPosition.Manual;
        Location = new Point(-10000, -10000);

        _queue = new QueueForm(_store);
        _queue.HideRequested += HidePanel;
        _reminder.Clicked += ShowPanel;
        _store.Changed += SyncReminder;

        BuildTray();

        _beat.Interval = ReminderSeconds * 1000;
        _beat.Tick += (_, _) => FireReminder();
        _beat.Start();

        // Coming back to the machine should remind you, whatever took you away.
        SystemEvents.SessionSwitch += (_, e) =>
        {
            if (e.Reason is SessionSwitchReason.SessionUnlock or SessionSwitchReason.SessionLogon) CameBack();
        };
        SystemEvents.PowerModeChanged += (_, e) =>
        {
            if (e.Mode == PowerModes.Resume) CameBack();
        };
        _lastIdle = Native.IdleSeconds();
        _returnWatcher.Tick += (_, _) =>
        {
            var idle = Native.IdleSeconds();
            if (_lastIdle > AwayAfter && idle < 3) CameBack();
            _lastIdle = idle;
        };
        _returnWatcher.Start();

        Load += (_, _) =>
        {
            RegisterHotkeys();
            ShowPanel();   // open once so the shortcut is discoverable
        };
    }

    private void RegisterHotkeys()
    {
        var toggle = Native.RegisterHotKey(Handle, Native.HotkeyToggle,
            Native.MOD_ALT | Native.MOD_NOREPEAT, Native.VK_SPACE);
        var finish = Native.RegisterHotKey(Handle, Native.HotkeyFinish,
            Native.MOD_ALT | Native.MOD_SHIFT | Native.MOD_NOREPEAT, Native.VK_SPACE);

        if (toggle && finish) return;
        // Registration only fails if another app already owns the combination.
        _tray.ContextMenuStrip!.Items.Insert(0,
            new ToolStripMenuItem("A shortcut is taken by another app") { Enabled = false });
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == Native.WM_HOTKEY)
        {
            switch ((int)m.WParam)
            {
                case Native.HotkeyToggle: Toggle(); break;
                case Native.HotkeyFinish: FinishTop(); break;
            }
        }
        base.WndProc(ref m);
    }

    private void BuildTray()
    {
        var menu = new ContextMenuStrip();

        menu.Items.Add(new ToolStripMenuItem("Show / Hide\tAlt+Space", null, (_, _) => Toggle()));
        menu.Items.Add(new ToolStripMenuItem("Finish newest task\tAlt+Shift+Space", null, (_, _) => FinishTop()));
        menu.Items.Add(new ToolStripSeparator());

        _remindItem = new ToolStripMenuItem("Remind me while tasks are open", null, (_, _) =>
        {
            Prefs.ReminderEnabled = !Prefs.ReminderEnabled;
            _remindItem!.Checked = Prefs.ReminderEnabled;
            SyncReminder();
        })
        { Checked = Prefs.ReminderEnabled };
        menu.Items.Add(_remindItem);
        menu.Items.Add(new ToolStripMenuItem("Show reminder now", null, (_, _) =>
        {
            HidePanel();
            FireReminder();
        }));

        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(new ToolStripMenuItem("Quit archi", null, (_, _) => Application.Exit()));

        _tray.Icon = TrayIcon();
        _tray.Text = "archi";
        _tray.Visible = true;
        _tray.ContextMenuStrip = menu;
        _tray.DoubleClick += (_, _) => Toggle();
    }

    private static Icon TrayIcon()
    {
        try
        {
            var path = Path.Combine(AppContext.BaseDirectory, "archi.ico");
            if (File.Exists(path)) return new Icon(path);
        }
        catch { }
        return SystemIcons.Application;
    }

    private void Toggle()
    {
        if (_queue.Visible) HidePanel(); else ShowPanel();
    }

    private void ShowPanel()
    {
        _queue.ShowPanel();
        _reminder.Dismiss();
    }

    private void HidePanel()
    {
        _queue.Hide();
    }

    private void FinishTop()
    {
        if (!_store.FinishTop()) return;
        SyncReminder();
    }

    /// The beat: if work is still open and the queue is away, surface the
    /// reminder. Otherwise stay off screen.
    private void FireReminder()
    {
        if (!Prefs.ReminderEnabled || _queue.Visible) return;
        var newest = _store.NewestText;
        if (newest is null) return;
        _reminder.Flash(newest);
    }

    private void CameBack()
    {
        if (!Prefs.ReminderEnabled || _queue.Visible || _store.NewestText is null) return;
        if (_reminder.Visible) _reminder.AnnounceAgain(); else FireReminder();
    }

    /// Takes the reminder away the moment it stops being true.
    private void SyncReminder()
    {
        if (!Prefs.ReminderEnabled || _queue.Visible || _store.NewestText is null) _reminder.Dismiss();
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            Native.UnregisterHotKey(Handle, Native.HotkeyToggle);
            Native.UnregisterHotKey(Handle, Native.HotkeyFinish);
            _tray.Visible = false;
            _tray.Dispose();
            _beat.Dispose();
            _returnWatcher.Dispose();
        }
        base.Dispose(disposing);
    }
}
