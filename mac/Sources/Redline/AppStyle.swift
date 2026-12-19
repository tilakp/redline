import AppKit

/// Style check and syntax highlight: marks on the text while you write. They run on this Mac and do not change the file.
extension AppController {
    /// The marks show only while you write, not in a review or a writing style (as in the web editor).
    func updateMarks() {
        let write = mode == .write
        if write && defaults.bool(forKey: "style") {
            let off = defaults.stringArray(forKey: "styleOff") ?? [], own = defaults.string(forKey: "styleWords") ?? ""
            let setup = off.joined(separator: "\n") + "\u{0}" + own
            if styleChecker == nil || setup != styleSetup {
                styleChecker = StyleCheck.Checker(words: StyleCheck.words(off: Set(off), own: own), off: Set(off))
                styleSetup = setup
            }
            editor.styleCheck = styleChecker
        } else {
            editor.styleCheck = nil
        }
        editor.syntax = write && defaults.bool(forKey: "syntax") ? syntaxTags : nil
        showStyleCount()
    }

    func showStyleCount() {
        let on = defaults.bool(forKey: "style"), n = editor.styleHits.count
        let title = on && editor.styleCheck != nil ? "Style check (\(n))" : "Style check"
        if styleButton.title != title { styleButton.title = title }  // after each key press: no new layout of the bar
        styleButton.contentTintColor = on ? Look.accent : Look.dim
        styleEdit.isHidden = !on
        if let bar = bottomBar, bar.customSpacing(after: styleButton) != (on ? 4 : bar.spacing) {
            bar.setCustomSpacing(on ? 4 : bar.spacing, after: styleButton)  // ✎ sits close to its button
        }
        if editor.styleCheck == nil { hideTip() }
    }

    @objc func toggleStyle(_ sender: Any?) {
        defaults.set(!defaults.bool(forKey: "style"), forKey: "style")
        updateMarks()
    }

    @objc func toggleSyntax(_ sender: Any?) {
        defaults.set(!defaults.bool(forKey: "syntax"), forKey: "syntax")
        updateMarks()
    }

    // MARK: the reason of a mark

    /// The mouse is over a mark: its reason, or a simpler word, shows above it. A change has its own box.
    func hoverStyle(_ i: Int?) {
        guard let i, mode == .write, editor.styleCheck != nil, i < editor.store.length,
              editor.store.attribute(.change, at: i, effectiveRange: nil) == nil,
              let hit = editor.styleHits.first(where: { NSLocationInRange(i, $0.range) }) else { return hideTip() }
        styleTip.show(hit.tip)
        place(styleTip, over: hit.range)
    }

    func hideTip() { styleTip.isHidden = true }

    // MARK: your words

    /// Turn groups on or off, and add your own words (or stop a built-in word with -word). Save turns the check on.
    @objc func editStyleWords(_ sender: Any?) {
        let d = Dialog(title: "Style check words", note: "One word or phrase per line. Write -word to stop checking a built-in word.")
        let off = Set(defaults.stringArray(forKey: "styleOff") ?? [])
        let boxes = StyleCheck.groups.map { g -> NSButton in
            let b = NSButton(checkboxWithTitle: g, target: nil, action: nil)
            b.state = off.contains(g) ? .off : .on
            return b
        }
        let rows = stride(from: 0, to: boxes.count, by: 2).map { i in [boxes[i], i + 1 < boxes.count ? boxes[i + 1] : NSGridCell.emptyContentView] }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 6
        grid.columnSpacing = 24
        d.add(grid, full: false)
        let words = WordsBox(defaults.string(forKey: "styleWords") ?? "", placeholder: "reach out\n-very")
        d.add(words.scroll)
        let list = NSTextField(wrappingLabelWithString: StyleCheck.builtin.map { "\($0.0): \($0.1)" }.joined(separator: "\n\n") + "\n\n"
            + "\(StyleCheck.passive): a form of \"be\" and a past participle, such as \"was decided\" or \"is being built\".\n\n"
            + "\(StyleCheck.long): more than \(StyleCheck.longMax) words.\n\nAI phrases also finds em dashes, and \"not just X, but Y\".")
        list.font = .systemFont(ofSize: 11)
        list.textColor = .secondaryLabelColor
        list.isSelectable = true
        let listScroll = NSScrollView()
        listScroll.documentView = FlippedView()
        listScroll.documentView!.addSubview(list)
        list.translatesAutoresizingMaskIntoConstraints = false
        listScroll.documentView!.translatesAutoresizingMaskIntoConstraints = false
        listScroll.hasVerticalScroller = true
        listScroll.drawsBackground = false
        listScroll.isHidden = true
        let doc = listScroll.documentView!
        NSLayoutConstraint.activate([
            list.leadingAnchor.constraint(equalTo: doc.leadingAnchor), list.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            list.topAnchor.constraint(equalTo: doc.topAnchor), list.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            doc.widthAnchor.constraint(equalTo: listScroll.contentView.widthAnchor),
            listScroll.heightAnchor.constraint(equalToConstant: 180),
        ])
        let more = Toggle(title: "Show built-in words (English)") { [weak d] b in
            listScroll.isHidden.toggle()
            b.title = listScroll.isHidden ? "Show built-in words (English)" : "Hide built-in words"
            d?.fit()
        }
        d.add(more.button, full: false)
        d.add(listScroll)
        d.keep(more)
        let save = d.buttons(main: "Save") { [weak self] in
            guard let self else { return }
            self.defaults.set(words.text.string, forKey: "styleWords")
            self.defaults.set(zip(StyleCheck.groups, boxes).filter { $0.1.state == .off }.map(\.0), forKey: "styleOff")
            self.defaults.set(true, forKey: "style")
            self.updateMarks()
        }
        save.keyEquivalentModifierMask = .command  // Return makes a new line in the list: ⌘Return saves
        save.toolTip = "⌘Return"
        dialog = d
        d.open(in: window)
        d.panel.makeFirstResponder(words.text)
    }
}

/// The reason of a mark, above the words while the mouse is on them. The mouse goes through it.
final class Tip: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        label.font = .systemFont(ofSize: 12)
        label.textColor = Look.text
        label.preferredMaxLayoutWidth = 264
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 5), label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 264),
        ])
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    var text: String { label.stringValue }

    func show(_ text: String) {
        label.stringValue = text
        layoutSubtreeIfNeeded()
        setFrameSize(fittingSize)
    }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateLayer() {
        layer?.backgroundColor = Look.note.cgColor
        layer?.borderColor = Look.line.cgColor
    }
}

/// The list of your words: Return makes a new line. It shows an example while it is empty.
final class WordsBox {
    let scroll = NSScrollView()
    let text: PlaceholderText

    init(_ value: String, placeholder: String, height: CGFloat = 110) {
        text = PlaceholderText(frame: NSRect(x: 0, y: 0, width: 400, height: height))
        text.placeholder = placeholder
        text.isRichText = false
        text.allowsUndo = true
        text.font = .systemFont(ofSize: 13)
        text.textContainerInset = NSSize(width: 4, height: 4)
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.string = value
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.heightAnchor.constraint(equalToConstant: height).isActive = true
    }
}

final class PlaceholderText: NSTextView {
    var placeholder = ""
    /// A paste of rich text (Mail, Word, Google Docs) comes in as Markdown.
    var markdownPaste = false

    override func paste(_ sender: Any?) {
        guard markdownPaste, let md = Markdown.fromPaste(NSPasteboard.general.string(forType: .html)) else { return super.paste(sender) }
        insertText(md, replacementRange: selectedRange())
    }
    override func draw(_ dirty: NSRect) {
        super.draw(dirty)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        let x = textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0)
        (placeholder as NSString).draw(in: NSRect(x: x, y: textContainerInset.height, width: bounds.width - 2 * x, height: bounds.height - textContainerInset.height),
                                       withAttributes: [.font: font ?? .systemFont(ofSize: 13), .foregroundColor: NSColor.placeholderTextColor])
    }
    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }
}

/// A button that calls a closure (in a dialog, which keeps it while it is open).
final class Toggle: NSObject {
    let button: NSButton
    private let act: (NSButton) -> Void

    init(title: String, _ act: @escaping (NSButton) -> Void) {
        button = NSButton(title: title, target: nil, action: nil)
        button.bezelStyle = .inline
        self.act = act
        super.init()
        button.target = self
        button.action = #selector(clicked)
    }

    @objc private func clicked() { act(button) }
}
