using System.Text.Json;

namespace Archi;

internal sealed record TaskItem(Guid Id, string Text, DateTime CreatedAt);

/// Owns the queue and its only persisted copy: one JSON file under %APPDATA%.
/// No network, no registry, no shell.
internal sealed class Store
{
    private const int MaxTasks = 300;
    private const int MaxLength = 200;

    private readonly string _file;
    private List<TaskItem> _tasks = new();

    public IReadOnlyList<TaskItem> Tasks => _tasks;
    public event Action? Changed;

    public Store()
    {
        var dir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "archi");
        Directory.CreateDirectory(dir);
        _file = Path.Combine(dir, "queue.json");
        Load();
    }

    /// Newest task goes on top of the queue.
    public void Add(string raw)
    {
        var text = raw.Trim();
        if (text.Length == 0) return;
        if (text.Length > MaxLength) text = text[..MaxLength];

        _tasks.Insert(0, new TaskItem(Guid.NewGuid(), text, DateTime.UtcNow));
        if (_tasks.Count > MaxTasks) _tasks.RemoveRange(MaxTasks, _tasks.Count - MaxTasks);
        Save();
    }

    public void Finish(Guid id)
    {
        _tasks.RemoveAll(t => t.Id == id);
        Save();
    }

    /// Finishes the task you most recently dropped into.
    public bool FinishTop()
    {
        if (_tasks.Count == 0) return false;
        _tasks.RemoveAt(0);
        Save();
        return true;
    }

    public string? NewestText => _tasks.Count > 0 ? _tasks[0].Text : null;

    private void Load()
    {
        try
        {
            if (!File.Exists(_file)) return;
            // The only place untrusted bytes enter the app. Anything malformed
            // leaves the queue empty rather than doing something clever.
            var parsed = JsonSerializer.Deserialize<List<TaskItem>>(File.ReadAllText(_file));
            if (parsed is null) return;
            _tasks = parsed
                .Where(t => t.Text is not null)
                .Select(t => t with { Text = t.Text.Length > MaxLength ? t.Text[..MaxLength] : t.Text })
                .Take(MaxTasks)
                .ToList();
        }
        catch { _tasks = new List<TaskItem>(); }
    }

    private void Save()
    {
        try { File.WriteAllText(_file, JsonSerializer.Serialize(_tasks)); }
        catch { /* a queue that cannot be written is still usable this session */ }
        Changed?.Invoke();
    }
}

/// The one setting archi has, kept beside the queue.
internal static class Prefs
{
    private static readonly string File_ = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "archi", "reminder.txt");

    public static bool ReminderEnabled
    {
        get { try { return !File.Exists(File_) || File.ReadAllText(File_).Trim() != "off"; } catch { return true; } }
        set { try { File.WriteAllText(File_, value ? "on" : "off"); } catch { } }
    }
}
