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
    var onAddRule: (String) -> Void = { _ in }
    var onSkipRule: (String) -> Void = { _ in }
    private var shown = 0  // messages on the list: with a new one, the list goes to its end
    private var progress: (label: Label, lines: NSStackView)?  // while Claude works: the time, and what it does
    private var shownSteps = 0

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
    private var agent = "Claude"
    func render(_ chat: Chat, agent: String, rules: [String], working: Bool, steps: [String], seconds: Int, font: NSFont) {
        self.agent = agent
        hint.stringValue = "\(agent) · whole draft · Return sends"
        input.placeholder = "Ask \(agent) to edit this file…"
        var views: [NSView] = chat.msgs.map { message($0, font) }
        if !rules.isEmpty { views.append(pad(ruleBox(rules, font))) }
        progress = nil
        if working {
            let stop = Sidebar.smallButton("Stop", self, #selector(stop), tip: "Stop \(agent) (⌘.)")
            let label = Label(self.working(seconds), lines: 1)
            let row = NSStackView(views: [label, stop])
            row.spacing = 6
            let lines = NSStackView()
            lines.orientation = .vertical
            lines.alignment = .leading
            lines.spacing = 2
            let box = NSStackView(views: [row, lines])
            box.orientation = .vertical
            box.alignment = .leading
            box.spacing = 4
            lines.widthAnchor.constraint(equalTo: box.widthAnchor).isActive = true
            progress = (label, lines)
            fill(lines, steps)
            views.append(pad(box))
        }
        if views.isEmpty {
            views.append(pad(Label("Ask \(agent) to edit this file. Selected text goes with your request. You review each edit.")))
        }
        let more = views.count != shown
        shown = views.count
        list.set(views)
        if more { scrollToEnd() }
    }

    @objc private func stop() { onStop() }

    /// While Claude works: the seconds, and its steps so far (the last 8), each on one line.
    func setProgress(_ steps: [String], seconds: Int) {
        guard let (label, lines) = progress else { return }
        label.stringValue = self.working(seconds)
        guard steps.count != shownSteps else { return }
        let doc = list.documentView?.frame.height ?? 0, seen = list.contentView.bounds
        let atEnd = seen.maxY >= doc - 40  // you did not scroll up to read
        fill(lines, steps)
        if atEnd { scrollToEnd() }
    }

    private func fill(_ lines: NSStackView, _ steps: [String]) {
        lines.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for s in steps.suffix(8) {
            let l = Label(s, lines: s.hasPrefix("“") ? 3 : 1)  // Claude's words may take three lines; a tool call one
            lines.addArrangedSubview(l)
            l.widthAnchor.constraint(lessThanOrEqualTo: lines.widthAnchor).isActive = true
        }
        shownSteps = steps.count
    }

    private func working(_ seconds: Int) -> String { seconds < 1 ? "\(agent) is working…" : "\(agent) is working… \(seconds) s" }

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

    /// Rules that Claude suggests for all drafts, from the changes that you rejected: you add or skip each one.
    private func ruleBox(_ rules: [String], _ font: NSFont) -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.addArrangedSubview(Label("New rule\(rules.count == 1 ? "" : "s") for all drafts?", lines: 1))
        for rule in rules {
            let l = Label(rule, font: font, color: Look.text)
            stack.addArrangedSubview(l)
            l.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            let add = RuleButton("Add", rule) { [weak self] in self?.onAddRule($0) }, skip = RuleButton("Skip", rule) { [weak self] in self?.onSkipRule($0) }
            add.contentTintColor = Look.accent
            let row = NSStackView(views: [add, skip])
            row.spacing = 10
            stack.addArrangedSubview(row)
            stack.setCustomSpacing(10, after: row)
        }
        return Bubble(stack, back: nil)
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
            let l = Label("")
            l.attributedStringValue = Look.markdown(m.text, font: font)
            add(Bubble(l))
        case "claude", "codex", "apple":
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

/// A button for one rule: Add or Skip.
final class RuleButton: NSButton {
    private var act: () -> Void = {}
    convenience init(_ title: String, _ rule: String, _ act: @escaping (String) -> Void) {
        self.init(title: title, target: nil, action: nil)
        isBordered = false
        font = .systemFont(ofSize: 12)
        contentTintColor = Look.dim
        self.act = { act(rule) }
        target = self
        action = #selector(clicked)
    }
    @objc private func clicked() { act() }
}

/// Your request in the chat, or the rules for all drafts: in a box with round corners.
final class Bubble: FlippedView {
    private let back: NSColor?
    init(_ l: NSView, back: NSColor? = Look.note) {
        self.back = back
        super.init(frame: .zero)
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
        if let back { back.setFill(); p.fill() }
        Look.line.setStroke()
        p.stroke()
    }
}
