import AppKit

/// A view with its origin at the top left, for lists that grow down.
class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// The side bar: comments and the chat with Claude, in tabs. Your words and Claude's words have the font of the text;
/// the words of the app have the small system font of the bars.
final class Sidebar: NSView {
    enum Tab { case comments, claude }
    private(set) var tab = Tab.comments
    weak var app: AppController?

    let commentsTab = Sidebar.tabButton("Comments"), claudeTab = Sidebar.tabButton("Claude")
    let newChat = Sidebar.smallButton("New chat")
    private let tabBar = NSStackView()
    let list = ItemList()
    var chatView: NSView? { didSet { oldValue?.removeFromSuperview(); placeChat() } }
    let grip = Grip(vertical: true)

    override init(frame: NSRect) {
        super.init(frame: frame)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        for v in [commentsTab, claudeTab, spacer, newChat] { tabBar.addArrangedSubview(v) }
        tabBar.spacing = 2
        tabBar.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        commentsTab.target = self; commentsTab.action = #selector(showComments)
        claudeTab.target = self; claudeTab.action = #selector(showClaude)
        for v in [tabBar, list, grip] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            tabBar.topAnchor.constraint(equalTo: topAnchor, constant: 30),  // below the title bar
            tabBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: 30),
            list.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            list.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 1),
            list.trailingAnchor.constraint(equalTo: trailingAnchor),
            list.bottomAnchor.constraint(equalTo: bottomAnchor),
            grip.leadingAnchor.constraint(equalTo: leadingAnchor, constant: -4),
            grip.widthAnchor.constraint(equalToConstant: 9),
            grip.topAnchor.constraint(equalTo: topAnchor),
            grip.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        show(.comments)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func placeChat() {
        guard let c = chatView else { return }
        c.translatesAutoresizingMaskIntoConstraints = false
        addSubview(c, positioned: .below, relativeTo: grip)
        NSLayoutConstraint.activate([
            c.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            c.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 1),
            c.trailingAnchor.constraint(equalTo: trailingAnchor),
            c.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        show(tab)
    }

    func show(_ t: Tab) {
        tab = t
        list.isHidden = t != .comments
        chatView?.isHidden = t != .claude
        newChat.isHidden = t != .claude
        for (b, on) in [(commentsTab, t == .comments), (claudeTab, t == .claude)] {
            b.contentTintColor = on ? Look.text : Look.dim
            (b as? TabButton)?.on = on
        }
    }

    @objc private func showComments() { app?.showSidebar(.comments) }
    @objc private func showClaude() { app?.showSidebar(.claude) }

    override func draw(_ dirty: NSRect) {
        Look.background.setFill()
        bounds.fill()
        Look.line.setFill()
        NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
        NSRect(x: 0, y: bounds.height - 60, width: bounds.width, height: 1).fill()  // under the tabs (the view is not flipped)
    }

    static func tabButton(_ title: String) -> NSButton {
        let b = TabButton(title: title, target: nil, action: nil)
        b.isBordered = false
        b.font = .systemFont(ofSize: 13)
        b.contentTintColor = Look.dim
        return b
    }

    static func smallButton(_ title: String, _ target: AnyObject? = nil, _ action: Selector? = nil, tip: String? = nil) -> NSButton {
        let b = NSButton(title: title, target: target, action: action)
        b.isBordered = false
        b.font = .systemFont(ofSize: 12)
        b.contentTintColor = Look.dim
        b.toolTip = tip
        return b
    }
}

/// A tab: a line in the accent color under the tab that is open.
final class TabButton: NSButton {
    var on = false { didSet { needsDisplay = true } }
    override func draw(_ dirty: NSRect) {
        super.draw(dirty)
        if on {
            Look.accent.setFill()
            NSRect(x: 0, y: isFlipped ? bounds.height - 2 : 0, width: bounds.width, height: 2).fill()
        }
    }
}

/// An edge that you drag to change a size. A double-click brings back the default size.
final class Grip: NSView {
    let vertical: Bool
    var drag: (CGFloat) -> Void = { _ in }     // the distance from where the drag started (left or up is positive)
    var started: () -> Void = {}
    var ended: () -> Void = {}
    var reset: () -> Void = {}
    private var start: NSPoint?
    private var hot = false { didSet { needsDisplay = true } }

    init(vertical: Bool) {
        self.vertical = vertical
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() { addCursorRect(bounds, cursor: vertical ? .resizeLeftRight : .resizeUpDown) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hot = true }
    override func mouseExited(with event: NSEvent) { if start == nil { hot = false } }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { reset(); return }
        start = event.locationInWindow
        started()
    }
    override func mouseDragged(with event: NSEvent) {
        guard let s = start else { return }
        let p = event.locationInWindow
        drag(vertical ? s.x - p.x : p.y - s.y)
    }
    override func mouseUp(with event: NSEvent) {
        if start != nil { ended() }
        start = nil
        hot = false
    }

    override func draw(_ dirty: NSRect) {
        guard hot || start != nil else { return }
        Look.accent.setFill()
        (vertical ? NSRect(x: bounds.midX - 0.5, y: 0, width: 1, height: bounds.height)
                  : NSRect(x: 0, y: bounds.midY - 0.5, width: bounds.width, height: 1)).fill()
    }
}

/// A list of views, top to bottom, that scrolls.
final class ItemList: NSScrollView {
    let stack = NSStackView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        documentView = doc
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        NSLayoutConstraint.activate([
            doc.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            doc.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            doc.topAnchor.constraint(equalTo: contentView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            stack.topAnchor.constraint(equalTo: doc.topAnchor),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -40),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ views: [NSView]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for v in views {
            stack.addArrangedSubview(v)
            v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    /// Scrolls so that the view is visible, with a soft movement.
    func reveal(_ v: NSView) {
        layoutSubtreeIfNeeded()
        let r = v.convert(v.bounds, to: documentView)
        let visible = contentView.bounds
        guard r.minY < visible.minY || r.maxY > visible.maxY else { return }
        let y = r.minY < visible.minY ? r.minY - 8 : min(r.minY - 8, r.maxY - visible.height + 8)
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.2
            contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: max(0, y)))
        }
        reflectScrolledClipView(contentView)
    }
}

/// One thread in the side bar: a left line in the accent color when it is active, a line under it.
final class ItemView: FlippedView {
    var active = false { didSet { needsDisplay = true } }
    var hover: (Bool) -> Void = { _ in }
    var click: (() -> Void)?                    // a click on the item, where no button or box takes it
    let stack = NSStackView()

    init(padding: CGFloat = 14) {
        super.init(frame: .zero)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: padding),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func add(_ v: NSView, full: Bool = true) {
        stack.addArrangedSubview(v)
        if full { v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }
    override func mouseDown(with event: NSEvent) { if let click { click() } else { super.mouseDown(with: event) } }

    override func draw(_ dirty: NSRect) {
        Look.line.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        if active {
            Look.accent.setFill()
            NSRect(x: 0, y: 0, width: 2, height: bounds.height).fill()
        }
    }
}

/// A short line of text: a quote of the commented words, a label, a note.
final class Label: NSTextField {
    var click: (() -> Void)?
    var back: NSColor? { didSet { needsDisplay = true } }

    convenience init(_ text: String, font: NSFont = .systemFont(ofSize: 12), color: NSColor = Look.dim, lines: Int = 0) {
        self.init(wrappingLabelWithString: text)
        self.font = font
        textColor = color
        maximumNumberOfLines = lines
        lineBreakMode = lines == 1 ? .byTruncatingTail : .byWordWrapping
        cell?.truncatesLastVisibleLine = true
        setContentCompressionResistancePriority(.init(100), for: .horizontal)
    }

    override func mouseDown(with event: NSEvent) {
        if let click { return click() }
        // in a card of the side bar, a click on these words is a click on the card too; the words stay selectable
        (sequence(first: self as NSView, next: \.superview).lazy.compactMap { $0 as? ItemView }.first)?.click?()
        super.mouseDown(with: event)
    }
    override func resetCursorRects() { if click != nil { addCursorRect(bounds, cursor: .pointingHand) } }

    override func draw(_ dirty: NSRect) {
        if let back {
            back.setFill()
            let w = min(bounds.width, (attributedStringValue.size().width + 8).rounded(.up))
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: w, height: bounds.height), xRadius: 2, yRadius: 2).fill()
        }
        super.draw(dirty)
    }
}

/// A text that you can edit in place, as high as its text: a comment, a reply, the request to Claude.
/// Return ends the editing (⇧Return makes a new line), as in the web editor.
final class GrowingText: NSTextView {
    var placeholder = ""
    var claude = false                          // a comment line of Claude's: it keeps its "Claude: " start
    weak var thread: CommentThread?             // the thread of a comment line
    var done: (String) -> Void = { _ in }       // the editing ended
    var submit: ((String) -> Void)?             // Return, for a box that sends (the chat)
    var cancel: (() -> Void)?                   // Escape
    var clicked: (() -> Void)?                  // a click that starts the editing
    var refuse: () -> Bool = { false }          // true: the editing cannot start now
    var boxed = false                           // always a box, as the request box of the chat
    var minHeight: CGFloat = 0 { didSet { invalidateIntrinsicContentSize() } }
    var maxHeight: CGFloat = 10_000 { didSet { invalidateIntrinsicContentSize() } }
    private var editing = false { didSet { needsDisplay = true } }

    convenience init(_ text: String, font: NSFont) {
        let storage = NSTextStorage(), layout = NSLayoutManager(), container = NSTextContainer(size: NSSize(width: 200, height: 1e7))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        self.init(frame: NSRect(x: 0, y: 0, width: 200, height: 20), textContainer: container)
        isRichText = false
        allowsUndo = true
        drawsBackground = false
        isVerticallyResizable = false
        textContainerInset = NSSize(width: 8, height: 3)
        self.font = font
        textColor = Look.text
        insertionPointColor = Look.accent
        if #available(macOS 15.0, *) { writingToolsBehavior = .none }  // its button covers the start of a small box
        let p = NSMutableParagraphStyle()
        p.lineHeightMultiple = 1.15
        defaultParagraphStyle = p
        typingAttributes = [.font: font, .foregroundColor: Look.text, .paragraphStyle: p]
        string = text
        isContinuousSpellCheckingEnabled = true
        isAutomaticDashSubstitutionEnabled = false
        setContentHuggingPriority(.defaultHigh, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
    }

    override func mouseDown(with event: NSEvent) {
        if window?.firstResponder !== self { clicked?() }
        super.mouseDown(with: event)
    }

    /// A new font for all of the text, also for the words that you type next.
    func use(_ f: NSFont) {
        guard f != font else { return }
        font = f
        typingAttributes[.font] = f
        needsDisplay = true
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        guard let lm = layoutManager, let tc = textContainer else { return super.intrinsicContentSize }
        lm.ensureLayout(for: tc)
        let h = lm.usedRect(for: tc).height + textContainerInset.height * 2
        return NSSize(width: NSView.noIntrinsicMetric, height: min(max(h.rounded(.up), minHeight), maxHeight))
    }

    override func didChangeText() {
        super.didChangeText()
        invalidateIntrinsicContentSize()
    }

    override func setFrameSize(_ size: NSSize) {
        let changed = size.width != frame.width
        super.setFrameSize(size)
        if changed { invalidateIntrinsicContentSize() }
    }

    override func becomeFirstResponder() -> Bool {
        if refuse() { return false }
        let ok = super.becomeFirstResponder()
        if ok { editing = true }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok, editing { editing = false; done(string) }
        return ok
    }

    override func doCommand(by selector: Selector) {
        let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
        switch selector {
        case #selector(insertNewline(_:)) where shift, #selector(insertNewlineIgnoringFieldEditor(_:)):
            insertText("\n", replacementRange: selectedRange())
        case #selector(insertNewline(_:)):
            if let submit { submit(string) } else { window?.makeFirstResponder(nil) }
        case #selector(cancelOperation(_:)):
            if let cancel { cancel() } else { window?.makeFirstResponder(nil) }
        case #selector(insertTab(_:)):
            window?.selectNextKeyView(nil)
        default: super.doCommand(by: selector)
        }
    }

    override func draw(_ dirty: NSRect) {
        if editing || boxed {
            let r = bounds.insetBy(dx: 0.5, dy: 0.5)
            Look.note.setFill()
            let path = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
            path.fill()
            (editing ? Look.accent : Look.line).setStroke()
            path.stroke()
        }
        super.draw(dirty)
        if string.isEmpty, !placeholder.isEmpty {
            let inset = textContainerInset  // the placeholder wraps when the box is narrow
            (placeholder as NSString).draw(in: NSRect(x: inset.width, y: inset.height, width: bounds.width - 2 * inset.width, height: bounds.height - inset.height),
                                           withAttributes: [.font: font ?? .systemFont(ofSize: 13), .foregroundColor: Look.dim])
        }
    }
}
