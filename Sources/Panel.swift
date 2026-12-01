import AppKit

/// Borderless floating panel, docked to the middle of the right edge.
///
/// `.nonactivatingPanel` means showing it does not activate Archi or
/// deactivate whatever you were working in, so your editor keeps its state.
final class Panel: NSPanel {

    private var queue: QueueView?

    init(store: Store) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        // Follow you across spaces and sit over full-screen apps.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .utilityWindow
        // Keep the queue out of screen shares and screenshots.
        sharingType = .none

        let view = QueueView(store: store)
        view.onEscape = { [weak self] in self?.orderOut(nil) }
        queue = view
        contentView = view
        delegate = self
    }

    // A borderless panel takes key focus only if it says it can.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc hides.
    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }

    // MARK: - Placement

    /// Right edge, vertically centred, inside the visible frame so it clears
    /// the menu bar and Dock. Recomputed on every show, which is what makes it
    /// land correctly after you switch displays.
    func reposition() {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let size = frame.size
        let origin = NSPoint(
            x: area.maxX - size.width - 16,
            y: area.midY - size.height / 2
        )
        setFrameOrigin(origin)
    }

    func show() {
        reposition()
        orderFrontRegardless()
        makeKey()
        queue?.focusInput()
    }

    /// The panel only ever hides because you asked it to: the shortcut, Esc, or
    /// the menu bar item. Nothing closes it on its own.
    func toggle() {
        if isVisible {
            orderOut(nil)
        } else {
            show()
        }
    }
}

extension Panel: NSWindowDelegate {
    /// The panel grows and shrinks with the queue; keep it centred as it does.
    func windowDidResize(_ notification: Notification) {
        reposition()
    }
}
