using System.Drawing;

namespace Archi;

/// The same palette as the macOS build.
internal static class Theme
{
    public static readonly Color Panel = Color.FromArgb(0x20, 0x1F, 0x24);
    public static readonly Color Line = Color.FromArgb(0x32, 0x31, 0x3A);
    public static readonly Color Ink = Color.FromArgb(0xEC, 0xEA, 0xF0);
    public static readonly Color Mute = Color.FromArgb(0x90, 0x8C, 0xA0);
    public static readonly Color Accent = Color.FromArgb(0xFF, 0x7D, 0x5C);
    /// The bow in archi's mark.
    public static readonly Color Bow = Color.FromArgb(0xD9, 0x77, 0x57);

    public const int Width = 320;

    /// How long a task has been open: the signal that you went deep and never
    /// came back up.
    public static string Age(DateTime created)
    {
        var minutes = (int)(DateTime.UtcNow - created).TotalMinutes;
        if (minutes < 1) return "now";
        if (minutes < 60) return $"{minutes}m";
        var hours = minutes / 60;
        return hours < 24 ? $"{hours}h" : $"{hours / 24}d";
    }
}
