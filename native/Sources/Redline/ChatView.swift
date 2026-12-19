import AppKit

/// The Claude tab: the chat of the open file, the selection that goes with the next request, and the request box.
/// Your words and Claude's words have the font of the text; the words of the app have the small system font.
final class ChatView: NSView {
    let list = ItemList()
    let grip = Grip(vertical: false)
    let input = GrowingText("", font: .systemFont(ofSize: 14))
    private let selLabel = Label("", lines: 1)
    private let selClear = Sidebar.smallButton("✕", tip: "Do not send the selection")
    private let selBar = NSStackView()
    private let hint = Label("⏎ sends · ⇧⏎ new line · Claude remembers this chat", lines: 1)

    var onSend: (String) -> Void = { _ in }
    var onStop: () -> Void = {}
    var onClearSelection: () -> Void = {}
    var onLink: (Chat.Link) -> Void = { _ in }
    var onEscape: () -> Void = {}
    private var shown = 0  // messages on the list: with a new one, the list goes to its end

    override init(frame: NSRect) {
        super.init(frame: frame)
        input.boxed = true
        input.placeholder = "Ask Claude to edit this file…"
        input.submit = { [weak self] t in self?.onSend(t) }
        input.cancel = { [weak self] in self?.onEscape() }
        input.done = { _ in }
        selClear.target = self
        selClear.action = #selector(clearSelection)
        selBar.addArrangedSubview(selLabel)
        selBar.addArrangedSubview(selClear)
        selBar.spacing = 4
        selBar.isHidden = true
        for v in [list, grip, selBar, input, hint] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            list.topAnchor.constraint(equalTo: topAnchor),
            list.leadingAnchor.constraint(equalTo: leadingAnchor),
            list.trailingAnchor.constraint(equalTo: trailingAnchor),
            grip.topAnchor.constraint(equalTo: list.bottomAnchor),
            grip.leadingAnchor.constraint(equalTo: leadingAnchor),
            grip.trailingAnchor.constraint(equalTo: trailingAnchor),
            grip.heightAnchor.constraint(equalToConstant: 17),
            selBar.topAnchor.constraint(equalTo: grip.bottomAnchor),
            selBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            selBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            input.topAnchor.constraint(equalTo: selBar.bottomAnchor, constant: 6),
            input.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            input.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            hint.topAnchor.constraint(equalTo: input.bottomAnchor, constant: 6),
            hint.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            hint.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -18),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func clearSelection() { onClearSelection() }

    /// The selection that goes with the next request ("" for none).
    func setSelection(_ text: String) {
        selBar.isHidden = text.isEmpty
        selLabel.stringValue = "With selection: “\(Ask.short(text, 80))”"
    }

    /// Draws the chat again. Without a new message, the list stays where you read.
    func render(_ chat: Chat, working: Bool, font: NSFont) {
        var views: [NSView] = chat.msgs.map { message($0, font) }
        if working {
            let stop = Sidebar.smallButton("Stop", self, #selector(stop), tip: "Stop Claude (⌘.)")
            let row = NSStackView(views: [Label("Claude is working…", lines: 1), stop])
            row.spacing = 6
            views.append(pad(row))
        }
        if views.isEmpty {
            views.append(pad(Label("Ask Claude to edit this file, then follow up: Claude remembers the chat. Selected text goes with your request. You review each edit.")))
        }
        let more = views.count != shown
        shown = views.count
        list.set(views)
        if more { scrollToEnd() }
    }

    @objc private func stop() { onStop() }

    func scrollToEnd() {
        list.layoutSubtreeIfNeeded()
        let doc = list.documentView?.frame.height ?? 0, h = list.contentView.bounds.height
        list.contentView.scroll(to: NSPoint(x: 0, y: max(0, doc - h)))
        list.reflectScrolledClipView(list.contentView)
    }

    private func pad(_ v: NSView, top: CGFloat = 8, bottom: CGFloat = 8) -> NSView {
        let box = FlippedView()
        v.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(v)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: box.topAnchor, constant: top),
            v.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -bottom),
            v.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 18),
            v.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -18),
        ])
        return box
    }

    private func message(_ m: Chat.Message, _ font: NSFont) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        func add(_ v: NSView) { stack.addArrangedSubview(v); v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        switch m.who {
        case "you":
            if let sel = m.sel, !sel.isEmpty {
                let q = Label(sel, font: font, color: Look.text, lines: 1)
                q.back = Look.highlight
                add(q)
            }
            add(Bubble(Look.markdown(m.text, font: font)))
        case "claude":
            let l = Label("", font: font, color: Look.text)
            l.attributedStringValue = Look.markdown(m.text, font: font)
            add(l)
            if let meta = m.meta { add(Label(meta, lines: 1)) }
        default:
            let l = Label(m.text)
            if let link = m.link {
                l.click = { [weak self] in self?.onLink(link) }
                l.toolTip = "Show"
            }
            add(l)
        }
        return pad(stack)
    }
}

/// Your request in the chat: in a box with round corners.
final class Bubble: FlippedView {
    init(_ text: NSAttributedString) {
        super.init(frame: .zero)
        let l = Label("")
        l.attributedStringValue = text
        l.translatesAutoresizingMaskIntoConstraints = false
        addSubview(l)
        NSLayoutConstraint.activate([
            l.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            l.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
            l.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            l.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirty: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        Look.note.setFill()
        p.fill()
        Look.line.setStroke()
        p.stroke()
    }
}
