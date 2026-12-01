import AppKit

/// The palette from the web prototype, as dynamic colors so AppKit resolves
/// light and dark automatically wherever they are drawn.
enum Theme {

    static let panel      = dyn(0xfbfaf8, 0x201f24)
    static let line       = dyn(0xd8d4cc, 0x32313a)
    static let ink        = dyn(0x191814, 0xeceaf0)
    static let mute       = dyn(0x7d776c, 0x908ca0)
    static let accent     = dyn(0xb4462a, 0xff7d5c)
    static let accentSoft = dyn(0xf0e2dc, 0x33241f)
    static let ok         = dyn(0x5f7a4f, 0x8fb37a)

    static let width: CGFloat = 320
    static let maxQueueHeight: CGFloat = 340
    static let corner: CGFloat = 10

    static func body(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }

    static func mono(_ size: CGFloat) -> NSFont {
        .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    private static func dyn(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return rgb(isDark ? dark : light)
        }
    }

    private static func rgb(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255,
                green: CGFloat((v >> 8) & 0xff) / 255,
                blue: CGFloat(v & 0xff) / 255,
                alpha: 1)
    }
}

/// How long a task has been sitting in the queue — the signal that you went
/// deep and never came back up.
func ageLabel(_ date: Date, now: Date = Date()) -> String {
    let minutes = Int(now.timeIntervalSince(date) / 60)
    if minutes < 1 { return "now" }
    if minutes < 60 { return "\(minutes)m" }
    let hours = minutes / 60
    return hours < 24 ? "\(hours)h" : "\(hours / 24)d"
}
