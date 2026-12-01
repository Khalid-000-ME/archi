import AppKit

// MARK: - Small building blocks

/// A 1px rule in the palette's line color.
final class Separator: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }
    override func draw(_ dirtyRect: NSRect) {
        Theme.line.setFill()
        bounds.fill()
    }
}

/// The rounded panel ground. Drawn rather than layer-backed so the dynamic
/// colors re-resolve on their own when the system theme flips.
final class PanelBackground: NSView {
    override var allowsVibrancy: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: Theme.corner, yRadius: Theme.corner)
        Theme.panel.setFill()
        path.fill()
        Theme.line.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

/// The ✕ that finishes a task. Tints on hover so it reads as clickable.
final class FinishButton: NSButton {

    private var hovering = false

    init(action: @escaping () -> Void) {
        self.handler = action
        super.init(frame: .zero)
        isBordered = false
        bezelStyle = .inline
        title = ""
        image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Finish task")
        symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .bold)
        imagePosition = .imageOnly
        contentTintColor = Theme.mute
        target = self
        self.action = #selector(fire)
        toolTip = "Done"
        wantsLayer = true
        layer?.cornerRadius = 4
    }

    required init?(coder: NSCoder) { nil }

    private let handler: () -> Void
    @objc private func fire() { handler() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }

    private func setHover(_ on: Bool) {
        hovering = on
        contentTintColor = on ? Theme.ok : Theme.mute
        layer?.backgroundColor = on ? Theme.accentSoft.cgColor : nil
    }
}

/// A stack that lays out from the top down. Without this, AppKit's bottom-left
/// origin puts the rows at the bottom of the scroll view and clips them.
final class FlippedStack: NSStackView {
    override var isFlipped: Bool { true }
}

// MARK: - One row

final class RowView: NSView {

    init(task: Task, isTop: Bool, now: Date, finish: @escaping () -> Void) {
        super.init(frame: .zero)

        // The top of the queue is the most recent dive.
        let bar = NSView()
        bar.wantsLayer = true
        bar.layer?.cornerRadius = 1
        bar.layer?.backgroundColor = isTop ? Theme.accent.cgColor : nil

        let text = NSTextField(wrappingLabelWithString: task.text)
        text.font = Theme.body(13, isTop ? .semibold : .regular)
        text.textColor = Theme.ink
        text.isSelectable = true
        text.drawsBackground = false
        text.lineBreakMode = .byWordWrapping

        let age = NSTextField(labelWithString: ageLabel(task.createdAt, now: now))
        age.font = Theme.mono(10)
        age.textColor = Theme.mute

        let button = FinishButton(action: finish)
        button.setAccessibilityLabel("Finish: \(task.text)")

        for v in [bar, text, age, button] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }

        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            bar.widthAnchor.constraint(equalToConstant: 2),
            bar.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),

            text.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 9),
            text.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            text.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),

            age.leadingAnchor.constraint(equalTo: text.trailingAnchor, constant: 9),
            age.topAnchor.constraint(equalTo: topAnchor, constant: 11),

            button.leadingAnchor.constraint(equalTo: age.trailingAnchor, constant: 6),
            button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            button.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            button.widthAnchor.constraint(equalToConstant: 16),
            button.heightAnchor.constraint(equalToConstant: 16),
        ])

        age.setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { nil }
}

// MARK: - The panel's content

final class QueueView: NSView, NSTextFieldDelegate {

    private let store: Store
    private let countLabel = NSTextField(labelWithString: "")
    private let field = NSTextField()
    private let rows = FlippedStack()
    private let scroll = NSScrollView()
    private let emptyState = NSView()
    private var ticker: Timer?

    /// Hide request from the Esc key, handed back to the panel.
    var onEscape: () -> Void = {}

    init(store: Store) {
        self.store = store
        super.init(frame: .zero)
        build()
        store.onChange = { [weak self] in self?.reload() }
        reload()
        // One timer, one tick a minute, purely to keep the age labels honest.
        ticker = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.reload()
        }
    }

    required init?(coder: NSCoder) { nil }

    deinit { ticker?.invalidate() }

    func focusInput() {
        window?.makeFirstResponder(field)
    }

    // MARK: Construction

    private func build() {
        let background = PanelBackground()
        let title = NSTextField(labelWithAttributedString: NSAttributedString(
            string: "ARCHI",
            attributes: [
                .font: Theme.body(10, .semibold),
                .foregroundColor: Theme.mute,
                .kern: 1.1,
            ]
        ))

        countLabel.font = Theme.mono(10)
        countLabel.textColor = Theme.mute

        // A hide button in the header, so the panel can always be put away
        // even if a keyboard shortcut is unavailable.
        let hide = FinishButton { [weak self] in self?.onEscape() }
        hide.image = NSImage(systemSymbolName: "minus", accessibilityDescription: "Hide archi")
        hide.toolTip = "Hide"
        hide.setAccessibilityLabel("Hide archi")
        hide.widthAnchor.constraint(equalToConstant: 16).isActive = true
        hide.heightAnchor.constraint(equalToConstant: 16).isActive = true

        let header = NSStackView(views: [title, NSView(), countLabel, hide])
        header.orientation = .horizontal
        header.spacing = 8
        header.edgeInsets = NSEdgeInsets(top: 8, left: 11, bottom: 8, right: 10)

        field.placeholderString = "What are you about to drop into?"
        field.font = Theme.body(13)
        field.textColor = Theme.ink
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        field.target = self
        field.action = #selector(commit)
        field.maximumNumberOfLines = 1

        let enter = NSTextField(labelWithString: "\u{21B5}")
        enter.font = Theme.mono(10)
        enter.textColor = Theme.mute

        let inputRow = NSStackView(views: [field, enter])
        inputRow.orientation = .horizontal
        inputRow.spacing = 6
        inputRow.edgeInsets = NSEdgeInsets(top: 10, left: 11, bottom: 10, right: 11)

        rows.orientation = .vertical
        rows.spacing = 0
        rows.alignment = .leading
        rows.distribution = .fill

        scroll.documentView = rows
        rows.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .allowed

        let column = NSStackView(views: [header, Separator(), inputRow, Separator(), scroll])
        column.orientation = .vertical
        column.spacing = 0
        column.alignment = .leading
        column.distribution = .fill

        for v in [background, column] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Theme.width),
            background.topAnchor.constraint(equalTo: topAnchor),
            background.bottomAnchor.constraint(equalTo: bottomAnchor),
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.widthAnchor.constraint(equalTo: widthAnchor),
            inputRow.widthAnchor.constraint(equalTo: widthAnchor),
            scroll.widthAnchor.constraint(equalTo: widthAnchor),
            rows.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            rows.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            rows.widthAnchor.constraint(equalTo: scroll.widthAnchor),
        ])

        wantsLayer = true
        layer?.cornerRadius = Theme.corner
        layer?.masksToBounds = true
    }

    private func makeEmptyState() -> NSView {
        let head = NSTextField(labelWithString: "Queue is clear")
        head.font = Theme.body(13, .semibold)
        head.textColor = Theme.ink
        head.alignment = .center

        let sub = NSTextField(wrappingLabelWithString: "Nothing pending. Add one before you go deep.")
        sub.font = Theme.body(11)
        sub.textColor = Theme.mute
        sub.alignment = .center

        let stack = NSStackView(views: [head, sub])
        stack.orientation = .vertical
        stack.spacing = 3
        stack.alignment = .centerX
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 14, bottom: 20, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    // MARK: Rendering

    private func reload() {
        rows.views.forEach { $0.removeFromSuperview() }
        countLabel.stringValue = store.tasks.isEmpty ? "" : "\(store.tasks.count)"

        if store.tasks.isEmpty {
            let empty = makeEmptyState()
            rows.addArrangedSubview(empty)
            empty.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
        } else {
            let now = Date()
            for (index, task) in store.tasks.enumerated() {
                if index > 0 {
                    let rule = Separator()
                    rows.addArrangedSubview(rule)
                    rule.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
                    rule.heightAnchor.constraint(equalToConstant: 1).isActive = true
                }
                let id = task.id
                let row = RowView(task: task, isTop: index == 0, now: now) { [weak self] in
                    self?.store.finish(id)
                }
                rows.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
            }
        }

        resize()
    }

    /// The panel is only ever as tall as the queue needs, capped so a long
    /// queue scrolls instead of covering the screen.
    private func resize() {
        rows.layoutSubtreeIfNeeded()
        let content = rows.fittingSize.height
        let height = min(max(content, 1), Theme.maxQueueHeight)

        if let existing = scrollHeight {
            existing.constant = height
        } else {
            let c = scroll.heightAnchor.constraint(equalToConstant: height)
            c.priority = .required
            c.isActive = true
            scrollHeight = c
        }

        layoutSubtreeIfNeeded()
        window?.setContentSize(fittingSize)
        // Newest task is on top, so always show the top of the queue.
        rows.scroll(.zero)
    }

    private var scrollHeight: NSLayoutConstraint?

    @objc private func commit() {
        store.add(field.stringValue)
        field.stringValue = ""
    }

    // Esc hides the panel even while the text field has focus.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            onEscape()
            return true
        }
        return false
    }
}
