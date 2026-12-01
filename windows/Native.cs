using System.Runtime.InteropServices;

namespace Archi;

/// The few Win32 calls archi needs. Note what is *not* here: no keyboard hook
/// (SetWindowsHookEx), no raw input, no process or registry writing. The hotkey
/// uses RegisterHotKey, which tells the app only that one combination was
/// pressed, and presence uses GetLastInputInfo, which is a single idle
/// timestamp rather than a view of what you typed.
internal static class Native
{
    [DllImport("user32.dll")]
    public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll")]
    public static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    [DllImport("user32.dll")]
    private static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);

    [StructLayout(LayoutKind.Sequential)]
    private struct LASTINPUTINFO
    {
        public uint cbSize;
        public uint dwTime;
    }

    public const uint MOD_ALT = 0x0001;
    public const uint MOD_SHIFT = 0x0004;
    public const uint MOD_NOREPEAT = 0x4000;
    public const uint VK_SPACE = 0x20;
    public const int WM_HOTKEY = 0x0312;

    public const int HotkeyToggle = 1;
    public const int HotkeyFinish = 2;

    /// Seconds since the last keypress or mouse move anywhere on the machine.
    public static double IdleSeconds()
    {
        var info = new LASTINPUTINFO { cbSize = (uint)Marshal.SizeOf<LASTINPUTINFO>() };
        if (!GetLastInputInfo(ref info)) return 0;
        return (Environment.TickCount64 - info.dwTime) / 1000.0;
    }
}
