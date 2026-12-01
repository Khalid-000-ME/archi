import AppKit

/// The reminder: archi's own mark on the right edge of the screen, and, on the
/// beat, the task it is reminding you about.
///
/// It is off screen by default. Every `interval`, if work is still open and the
/// queue is tucked away, it appears, blooms, and says the newest task.
///
/// It then waits for *you*, not for a clock: the countdown to fade only runs
/// while you are actually at the machine. Step away and it stays put, so a
/// reminder is never spent on an empty chair. Come back, or wake the screen,
/// and it blooms again before starting that countdown.
final class Nudge: NSPanel {

    /// How often the reminder speaks up.
    static let interval: TimeInterval = 5 * 60
    /// How long the task text stays on screen each time.
    static let speakFor: TimeInterval = 4.5
    /// How long it stays once you are back at the machine.
    static let visibleFor: TimeInterval = 5.0
    /// One glow sequence: three swells.
    static let blinkFor: TimeInterval = 0.55 * 2 * 3
    /// Below this many seconds since your last keypress or mouse move, you
    /// count as present.
    static let presentWithin: TimeInterval = 3
    /// Away for longer than this, and coming back earns a fresh bloom.
    static let awayAfter: TimeInterval = 30

    /// The mark's box is much larger than the mark on purpose. A window cannot
    /// draw outside its own frame, so the glow needs that transparent margin to
    /// spread into; too little and the light is sliced off square at the edge.
    static let size: CGFloat = 124
    static let disc: CGFloat = 52
    /// Room to the left of the mark for the task text.
    static let width: CGFloat = 330

    private let content: NudgeContent
    private var presenceTimer: Timer?
    private var presentFor: TimeInterval = 0
    private var earliestFade = Date.distantPast
    private var currentTask: String?
    private var wasAway = false

    init(onClick: @escaping () -> Void) {
        content = NudgeContent(onClick: onClick)
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: Nudge.width, height: Nudge.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Unlike the queue, the mark shows nothing private until it speaks, and
        // what it says is one line you chose to be reminded of.
        sharingType = .readOnly
        contentView = content

    }

    /// You came back while the reminder was already up: blink again, and start
    /// the wait from scratch, so you never catch it halfway through fading.
    func bloomAgain() {
        guard isVisible else { return }
        bloom()
        wasAway = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// The whole reminder: appear on the right edge, bloom, say which task this
    /// is about, then wait until you are there to see it before fading.
    func flash(task: String?) {
        currentTask = task
        show()
        bloom()
        watchForYou()
    }

    /// Three blinks and the task text, and no fading until they are done.
    private func bloom() {
        content.emphasize(task: currentTask)
        earliestFade = Date().addingTimeInterval(Nudge.blinkFor)
        presentFor = 0
    }

    /// Counts only the seconds you are actually present. While you are away the
    /// reminder simply waits.
    private func watchForYou() {
        presenceTimer?.invalidate()
        wasAway = false
        let step: TimeInterval = 0.5
        presenceTimer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
            guard let self, self.isVisible else { return }
            let idle = Nudge.secondsSinceYouTouchedAnything()

            if idle > Nudge.awayAfter {
                // Away. Hold the reminder and forget any credit built up.
                wasAway = true
                presentFor = 0
                return
            }
            if wasAway {
                // Back at the machine: bloom again so you see it happen.
                wasAway = false
                bloom()
                return
            }
            guard idle <= Nudge.presentWithin else { return }

            presentFor += step
            if presentFor >= Nudge.visibleFor, Date() >= earliestFade {
                dismiss()
            }
        }
    }

    /// Seconds since the last keypress, click or mouse move anywhere on the
    /// machine. This is a single number from the window server about idle time,
    /// not a view of what you typed: it needs no permission and tells archi
    /// nothing except whether someone is there.
    static func secondsSinceYouTouchedAnything() -> TimeInterval {
        guard let any = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }

    /// Right edge, vertically centred, on whichever screen you are working on.
    private func show() {
        guard !isVisible else { reposition(); return }
        reposition()
        alphaValue = 0
        orderFrontRegardless()
        content.start()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.4
            animator().alphaValue = 1
        }
    }

    func dismiss() {
        presenceTimer?.invalidate()
        presenceTimer = nil
        guard isVisible else { return }
        content.hideText(animated: false)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            self?.content.stop()
            self?.orderOut(nil)
        }
    }

    private func reposition() {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { return }
        let area = screen.visibleFrame
        // The window carries transparent padding around the disc, so measure
        // the margin from the disc's edge rather than the window's.
        let padding = (Nudge.size - Nudge.disc) / 2
        setFrameOrigin(NSPoint(x: area.maxX - Nudge.width + padding - 16,
                               y: area.midY - Nudge.size / 2))
    }
}

// MARK: - Mark plus speech bubble

/// Holds the mark at the right edge and the task text to its left. Everything
/// outside those two is transparent *and* click-through, so a window that
/// happens to be underneath still gets your clicks.
private final class NudgeContent: NSView {

    private let mark: MarkView
    private let bubble = BubbleView()
    private let onClick: () -> Void
    private var hideWork: DispatchWorkItem?

    init(onClick: @escaping () -> Void) {
        self.onClick = onClick
        self.mark = MarkView(side: Nudge.size)
        super.init(frame: NSRect(x: 0, y: 0, width: Nudge.width, height: Nudge.size))
        wantsLayer = true

        mark.frame = NSRect(x: Nudge.width - Nudge.size, y: 0, width: Nudge.size, height: Nudge.size)
        mark.onClick = onClick
        addSubview(mark)

        bubble.isHidden = true
        bubble.onClick = onClick
        addSubview(bubble)
    }

    required init?(coder: NSCoder) { nil }

    func start() { mark.start() }
    func stop() { mark.stop() }

    func emphasize(task: String?) {
        mark.emphasize()
        guard let task, !task.isEmpty else { return }
        say(task)
    }

    private func say(_ text: String) {
        hideWork?.cancel()

        let maxWidth = Nudge.width - Nudge.size - 6
        bubble.setText(text, maxWidth: maxWidth)
        // Right-aligned, just left of the disc, vertically centred on it.
        let padding = (Nudge.size - Nudge.disc) / 2
        bubble.frame.origin = NSPoint(
            x: Nudge.width - Nudge.size + padding - 6 - bubble.frame.width,
            y: (Nudge.size - bubble.frame.height) / 2
        )

        bubble.isHidden = false
        bubble.alphaValue = 0
        let resting = bubble.frame.origin
        bubble.frame.origin.x += 10   // drift in from behind the mark
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            bubble.animator().alphaValue = 1
            bubble.animator().setFrameOrigin(resting)
        }

        let work = DispatchWorkItem { [weak self] in self?.hideText(animated: true) }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Nudge.speakFor, execute: work)
    }

    func hideText(animated: Bool) {
        hideWork?.cancel()
        guard !bubble.isHidden else { return }
        guard animated else { bubble.isHidden = true; return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            bubble.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            self?.bubble.isHidden = true
        }
    }

    /// Only the mark and the visible bubble are clickable; the rest of this
    /// window lets clicks fall through to whatever is behind it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if !bubble.isHidden, bubble.frame.contains(point) { return bubble }
        if mark.frame.contains(point) { return mark }
        return nil
    }
}

// MARK: - The task text

/// A white pill carrying one line: the task the reminder is about.
private final class BubbleView: NSView {

    var onClick: () -> Void = {}

    private let label = NSTextField(labelWithString: "")
    private static let inset = NSSize(width: 13, height: 8)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.18
        layer?.shadowRadius = 6
        layer?.shadowOffset = CGSize(width: 0, height: -1)
        layer?.masksToBounds = false

        label.font = .systemFont(ofSize: 12.5, weight: .medium)
        // Fixed dark ink: the pill is always white, in either system theme.
        label.textColor = NSColor(srgbRed: 0x19 / 255, green: 0x18 / 255, blue: 0x14 / 255, alpha: 1)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    func setText(_ text: String, maxWidth: CGFloat) {
        label.stringValue = text
        let room = maxWidth - BubbleView.inset.width * 2
        var size = label.sizeThatFits(NSSize(width: room, height: .greatestFiniteMagnitude))
        size.width = min(size.width, room)
        label.frame = NSRect(x: BubbleView.inset.width, y: BubbleView.inset.height,
                             width: size.width, height: size.height)
        frame.size = NSSize(width: size.width + BubbleView.inset.width * 2,
                            height: size.height + BubbleView.inset.height * 2)
        layer?.cornerRadius = frame.height / 2
    }

    override func mouseDown(with event: NSEvent) { onClick() }
}

// MARK: - The mark

/// archi's mark, which glows when the reminder speaks up.
///
/// At rest it simply sits there: a marker that something is open, not something
/// moving in the corner of your eye. On the beat a warm halo swells out from
/// behind the tile three times and fades away again.
private final class MarkView: NSView {

    var onClick: () -> Void = {}

    private let halo = CALayer()
    private let tile = CALayer()

    /// One swell out and back.
    private static let pulse: CFTimeInterval = 0.55
    private static let swells = 3
    private static let restRadius: CGFloat = 7
    private static let glowRadius: CGFloat = 22

    init(side: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: side, height: side))
        wantsLayer = true
        layer?.masksToBounds = false

        let mark = Nudge.disc
        let centre = CGPoint(x: side / 2, y: side / 2)
        let corner = mark * (112.0 / 512.0)   // the logo's own corner radius

        // The glow is a shadow cast by a shape the tile then covers exactly, so
        // all you ever see of this layer is the light around the edges.
        halo.backgroundColor = ArchiMark.tile.cgColor
        halo.cornerRadius = corner
        halo.bounds = CGRect(x: 0, y: 0, width: mark, height: mark)
        halo.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        halo.position = centre
        halo.shadowColor = ArchiMark.bow.cgColor
        halo.shadowOffset = .zero
        halo.shadowRadius = Self.restRadius
        halo.shadowOpacity = 0          // dark and quiet until the beat
        halo.masksToBounds = false
        layer?.addSublayer(halo)

        tile.contents = ArchiMark.image(side: mark)
        tile.bounds = halo.bounds
        tile.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        tile.position = centre
        tile.masksToBounds = false
        layer?.addSublayer(tile)
    }

    required init?(coder: NSCoder) { nil }

    func start() { stop() }

    func stop() {
        halo.removeAllAnimations()
        tile.removeAllAnimations()
    }

    /// The beat: glow three times, then go quiet again.
    func emphasize() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        halo.add(Self.swell(keyPath: "shadowOpacity", from: 0, to: 0.95), forKey: "glow")
        halo.add(Self.swell(keyPath: "shadowRadius", from: Self.restRadius, to: Self.glowRadius), forKey: "spread")
    }

    /// Out and back, three times, easing at both ends so the light breathes
    /// rather than flicks.
    private static func swell(keyPath: String, from: CGFloat, to: CGFloat) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: keyPath)
        a.fromValue = from
        a.toValue = to
        a.duration = pulse
        a.autoreverses = true
        a.repeatCount = Float(swells)
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        a.isRemovedOnCompletion = true
        return a
    }

    override func mouseDown(with event: NSEvent) { onClick() }
}
