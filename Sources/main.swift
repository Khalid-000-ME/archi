import AppKit
import Carbon.HIToolbox

// Archi — a tiny queue for the things you were about to lose.
//
// Deliberate non-features, because every one of them is an attack surface:
// no network code of any kind, no URL scheme, no XPC or helper tool, no shell
// or process spawning, no Apple Events, no Accessibility permission, no
// file pickers, and nothing in the queue is ever executed or interpreted.

final class AppDelegate: NSObject, NSApplicationDelegate {

    private let store = Store()
    private var panel: Panel?
    private var hotkey: Hotkey?
    private var finishHotkey: Hotkey?
    private var localKeys: Any?
    private var statusItem: NSStatusItem?
    private var reminderItem: NSMenuItem?
    private var returnWatcher: Timer?
    private var lastIdle: TimeInterval = 0
    private var nudge: Nudge?
    private var reminder: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let panel = Panel(store: store)
        self.panel = panel

        hotkey = Hotkey(id: 1, keyCode: Shortcut.keyCode, modifiers: Shortcut.modifiers) { [weak self] in
                self?.toggle()
        }

        // Finish the newest task without even opening the queue.
        finishHotkey = Hotkey(id: 2, keyCode: Shortcut.finishKeyCode, modifiers: Shortcut.finishModifiers) { [weak self] in
            self?.finishTop()
        }

        nudge = Nudge { [weak self] in
            self?.showPanel()
        }

        // The queue changing can turn the reminder on or off: finishing the
        // last task should take it away.
        store.onQueueChanged = { [weak self] in self?.syncNudge() }

        // The reminder only exists on the beat. Nothing sits on screen between
        // one and the next.
        reminder = Timer.scheduledTimer(withTimeInterval: Nudge.interval, repeats: true) { [weak self] _ in
            self?.fireReminder()
        }

        // A global hotkey is handled before it ever reaches a window, but if it
        // fails to register (another app owns the combination) the panel would
        // be unclosable from the keyboard. This local monitor sees key presses
        // that arrive while archi's own panel has focus, needs no permission of
        // any kind, and guarantees the shortcut always works there.
        localKeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == UInt16(kVK_Space) else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            // Lenient on stray modifiers (caps lock, fn) but strict about the
            // ones that would mean a different shortcut.
            guard flags.contains(.option),
                  !flags.contains(.command), !flags.contains(.control) else { return event }
            if flags.contains(.shift) { self.finishTop() } else { self.toggle() }
            return nil
        }

        logStatus()
        watchForYourReturn()
        buildStatusItem()
        showPanel() // open on launch so the shortcut is discoverable
    }

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(
            systemSymbolName: "arrow.up.to.line.compact",
            accessibilityDescription: "archi"
        )

        let menu = NSMenu()

        menu.addItem(withTitle: "Show / Hide  \(Shortcut.display)",
                     action: #selector(toggle), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Finish newest task  \(Shortcut.finishDisplay)",
                     action: #selector(finishTop), keyEquivalent: "").target = self

        if hotkey == nil || finishHotkey == nil {
            // Registration only fails if another app already owns the
            // combination; say so instead of looking broken.
            let warning = menu.addItem(withTitle: "A shortcut is taken by another app",
                                       action: nil, keyEquivalent: "")
            warning.isEnabled = false
        }

        menu.addItem(.separator())

        let remind = menu.addItem(withTitle: "Remind me while tasks are open",
                                  action: #selector(toggleReminder), keyEquivalent: "")
        remind.target = self
        remind.state = Prefs.reminderEnabled ? .on : .off
        reminderItem = remind

        menu.addItem(withTitle: "Show reminder now",
                     action: #selector(testReminder), keyEquivalent: "").target = self

        menu.addItem(.separator())

        menu.addItem(withTitle: "Quit archi",
                     action: #selector(quit), keyEquivalent: "q").target = self

        item.menu = menu
        statusItem = item
    }

    @objc private func toggle() {
        panel?.toggle()
        syncNudge()
    }

    /// Appends a line beside the queue file. Diagnostics only.
    static func log(_ line: String) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("archi", isDirectory: true)
        let url = base.appendingPathComponent("events.log")
        let text = "\(Date()) \(line)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            try? handle.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Closes the task on top of the queue. If the panel is hidden, the mark
    /// gives a swell so you get some acknowledgement that it landed.
    @objc private func finishTop() {
        guard store.finishTop() != nil else { return }
        syncNudge()

    }

    private func showPanel() {
        panel?.show()
        syncNudge()
    }

    /// The reminder is up exactly when there is something queued and the panel
    /// is away. It is never on a timer of its own, so it cannot vanish on you.
    /// Turns the reminder on or off. Off means the mark never appears at all;
    /// the queue itself is untouched.
    @objc private func toggleReminder() {
        Prefs.reminderEnabled.toggle()
        reminderItem?.state = Prefs.reminderEnabled ? .on : .off
        syncNudge()
    }

    /// Coming back to the machine should remind you, whatever took you away:
    /// the screen slept, the machine slept, you locked it, or you simply left
    /// it alone for a while.
    private func watchForYourReturn() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name: NSNotification.Name in [
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            workspace.addObserver(self, selector: #selector(cameBack(_:)), name: name, object: nil)
        }
        // Unlocking the screen is its own notification, and it is the one that
        // actually fires when you lock and come back without the display ever
        // sleeping.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(cameBack(_:)),
            name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil
        )

        // A backstop for simply walking away: if idle time collapses from a
        // long stretch back to nothing, you are back at the machine.
        lastIdle = Nudge.secondsSinceYouTouchedAnything()
        returnWatcher = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let idle = Nudge.secondsSinceYouTouchedAnything()
            if lastIdle > AppDelegate.awayAfter, idle < 3 { cameBack(nil) }
            lastIdle = idle
        }
    }

    /// Away for longer than this counts as having left.
    private static let awayAfter: TimeInterval = 90

    /// archi has no Dock icon, so opening it again from Finder or Launchpad
    /// would otherwise look like nothing happened.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPanel()
        return true
    }

    @objc private func cameBack(_ note: Notification?) {
        guard Prefs.reminderEnabled, panel?.isVisible == false, !store.tasks.isEmpty else { return }
        if nudge?.isVisible == true {
            nudge?.announceAgain()
        } else {
            // Nothing was on screen while you were gone: remind you now.
            fireReminder()
        }
    }

    /// The beat: if work is still open and the queue is away, surface the
    /// reminder for a few seconds. Otherwise stay off screen.
    private func fireReminder() {
        guard Prefs.reminderEnabled,
              panel?.isVisible == false,
              let newest = store.tasks.first else { return }
        nudge?.flash(task: newest.text)
    }

    /// Takes the reminder away the moment it stops being true — you opened the
    /// queue, finished the last task, or switched reminders off.
    private func syncNudge() {
        guard let panel, let nudge else { return }
        if !Prefs.reminderEnabled || panel.isVisible || store.tasks.isEmpty {
            nudge.dismiss()
        }
    }
    /// Hides the queue and fires the reminder, so you can see it without
    /// waiting for the next beat.
    @objc private func testReminder() {
        panel?.orderOut(nil)
        syncNudge()
        fireReminder()
    }

    /// Writes one line next to the queue file saying whether each global
    /// shortcut registered, so a dead shortcut is diagnosable.
    private func logStatus() {
        let text = """
        archi launched \(Date())
        \(Shortcut.display) global: \(hotkey == nil ? "FAILED - another app owns it" : "registered")
        \(Shortcut.finishDisplay) global: \(finishHotkey == nil ? "FAILED - another app owns it" : "registered")
        """
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("archi", isDirectory: true)
        try? text.write(to: base.appendingPathComponent("status.txt"), atomically: true, encoding: .utf8)
    }

    @objc private func quit() {
        if let localKeys { NSEvent.removeMonitor(localKeys) }
        NSApp.terminate(nil)
    }
}

/// The global shortcut: Option-Space.
///
/// Note that this takes Option-Space over system-wide, so it no longer types a
/// non-breaking space in other apps. To use Control-Option-Space instead, make
/// `modifiers` `UInt32(controlKey | optionKey)` and `display` "\u{2303}\u{2325}Space".
enum Shortcut {
    static let keyCode = UInt32(kVK_Space)
    static let modifiers = UInt32(optionKey)
    static let display = "\u{2325}Space"

    /// Option-Shift-Space finishes the newest task, from anywhere, without
    /// opening the queue first.
    static let finishKeyCode = UInt32(kVK_Space)
    static let finishModifiers = UInt32(optionKey | shiftKey)
    static let finishDisplay = "\u{2325}\u{21E7}Space"
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
// .accessory: no Dock icon, no menu bar of its own, never steals your focus.
app.setActivationPolicy(.accessory)
app.run()
