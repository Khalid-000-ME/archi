import AppKit

/// The reminder: the Claude mark on the right edge of the screen, and, on the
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
    /// One bloom sequence: three blinks.
    static let blinkFor: TimeInterval = 0.85 * 3
    /// Below this many seconds since your last keypress or mouse move, you
    /// count as present.
    static let presentWithin: TimeInterval = 3
    /// Away for longer than this, and coming back earns a fresh bloom.
    static let awayAfter: TimeInterval = 30

    /// The mark's box is larger than the disc on purpose: the disc has a drop
    /// shadow, and a shadow that reaches the window's edge gets clipped there,
    /// which shows up as a faint square around the mark.
    static let size: CGFloat = 74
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

/// The Claude mark animated the way it is on the web while Claude is thinking:
/// the rays retract into a solid dot and bloom back out. There is no rotation.
///
/// The timing is taken frame by frame from the real animation and is
/// deliberately asymmetric — a slow collapse, a fast bloom, then a hold at full
/// size. That asymmetry is what gives it the stuttering, breathing quality; an
/// even in-and-out reads as a dull pulse.
private final class MarkView: NSView {

    var onClick: () -> Void = {}

    private let plate = CALayer()
    private let core = CALayer()
    private let shape = CAShapeLayer()

    private static let cycle: CFTimeInterval = 0.85
    /// How many times it blooms each time the reminder speaks up.
    private static let bursts = 3
    /// How small the mark gets. At this scale its own centre is gone and only
    /// the core dot is left, which is exactly what the real animation shows.
    private static let minScale = 0.16

    init(side: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: side, height: side))
        wantsLayer = true
        layer?.masksToBounds = false

        let disc = Nudge.disc
        let markSide = disc * 0.66
        let centre = CGPoint(x: side / 2, y: side / 2)

        // A white disc behind the mark, so it reads clearly over any window or
        // wallpaper it happens to be sitting on. It sits inside the window with
        // room to spare, so its shadow is never clipped into a square.
        plate.frame = CGRect(x: centre.x - disc / 2, y: centre.y - disc / 2, width: disc, height: disc)
        plate.backgroundColor = NSColor.white.cgColor
        plate.cornerRadius = disc / 2
        plate.masksToBounds = false
        plate.shadowColor = NSColor.black.cgColor
        plate.shadowOpacity = 0.18
        plate.shadowRadius = 6
        plate.shadowOffset = CGSize(width: 0, height: -1)
        layer?.addSublayer(plate)

        // The dot the rays retract into.
        let coreRadius = markSide * 0.12
        core.bounds = CGRect(x: 0, y: 0, width: coreRadius * 2, height: coreRadius * 2)
        core.cornerRadius = coreRadius
        core.backgroundColor = ClaudeMark.color.cgColor
        core.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        core.position = centre
        layer?.addSublayer(core)

        shape.path = ClaudeMark.path(side: markSide)
        shape.fillColor = ClaudeMark.color.cgColor
        shape.bounds = CGRect(x: 0, y: 0, width: markSide, height: markSide)
        shape.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        shape.position = centre
        shape.shouldRasterize = true
        shape.rasterizationScale = 3
        layer?.addSublayer(shape)
    }

    required init?(coder: NSCoder) { nil }

    func start() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        shape.add(Self.bloom(from: 1.0, to: Self.minScale), forKey: "bloom")
        // The dot shrinks too, but far less, so it never disappears.
        core.add(Self.bloom(from: 1.0, to: 0.72), forKey: "bloom")
    }

    func stop() {
        shape.removeAllAnimations()
        core.removeAllAnimations()
    }

    /// The beat: bloom a few times, then settle back to being still.
    func emphasize() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        shape.add(Self.bloom(from: 1.0, to: Self.minScale), forKey: "bloom")
        // The dot shrinks too, but far less, so it never disappears.
        core.add(Self.bloom(from: 1.0, to: 0.72), forKey: "bloom")
    }

    /// The steps the mark snaps through: hold open, collapse, a beat as a dot,
    /// then a fast bloom back out. Sampled from the real animation, which does
    /// not interpolate — it jumps from size to size on a slow clock, and that
    /// is what gives it the stutter.
    private static let scaleSteps: [Double] = [
        1.00, 1.00,                                // hold open
        0.86, 0.70, 0.55, 0.42, 0.30, 0.22,        // draw in
        0.16, 0.16,                                // the beat as a dot
        0.40, 0.68, 0.90,                          // bloom back out, fewer steps so it snaps
        1.00, 1.00,                                // hold open
    ]

    /// full -> dot, in hard steps with no interpolation between them.
    private static func bloom(from full: Double, to small: Double) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: "transform.scale")
        // Remap the step curve into this layer's own range, so the dot can
        // shrink less than the mark does.
        a.values = scaleSteps.map { step -> Double in
            let t = (step - 0.16) / (1.0 - 0.16)
            return small + (full - small) * t
        }
        a.calculationMode = .discrete   // snap between steps, never glide
        a.duration = cycle
        a.repeatCount = Float(bursts)
        // Removed when it finishes, so the mark returns to sitting still.
        a.isRemovedOnCompletion = true
        return a
    }

    override func mouseDown(with event: NSEvent) { onClick() }
}
