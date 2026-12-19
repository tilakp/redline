import AppKit

/// A comment in the text: highlighted words with their thread, or a ✱ at a point.
struct Anchor {
    let range: NSRange
    let thread: CommentThread
    let pin: Bool
}

extension EditorView {
    /// All comments, in the order of the text. Each highlight is one comment, also when tracked changes are in it.
    func anchors() -> [Anchor] {
        var out: [Anchor] = []
        store.enumerateAttributes(in: NSRange(location: 0, length: store.length)) { a, r, _ in
            if let p = a[.pin] as? CommentThread {
                for i in 0..<r.length { out.append(Anchor(range: NSRange(location: r.location + i, length: 1), thread: p, pin: true)) }
            } else if let t = a[.thread] as? CommentThread {
                if let last = out.last, !last.pin, last.thread === t, NSMaxRange(last.range) == r.location {
                    out[out.count - 1] = Anchor(range: NSUnionRange(last.range, r), thread: t, pin: false)
                } else {
                    out.append(Anchor(range: r, thread: t, pin: false))
                }
            }
        }
        return out
    }

    func anchor(at i: Int) -> Anchor? { anchors().first { NSLocationInRange(i, $0.range) } }

    /// The words of a highlight as they read (no deleted text).
    func quote(_ a: Anchor) -> String { a.pin ? "" : Format.finalText(store.attributedSubstring(from: a.range)) }

    /// A ✱ with the base look, a little smaller.
    func pinString(_ t: CommentThread) -> NSAttributedString {
        var a = base
        if let f = base[.font] as? NSFont { a[.font] = NSFont(descriptor: f.fontDescriptor, size: f.pointSize * 0.8) ?? f }
        a[.pin] = t
        return NSAttributedString(string: Format.pin, attributes: a)
    }

    /// A new comment on the words of the range (without the spaces at its ends), or at the point if it is empty.
    func addComment(_ text: String, at range: NSRange) {
        var r = range
        let ns = store.string as NSString
        while r.length > 0, CharacterSet.whitespacesAndNewlines.contains(Unicode.Scalar(ns.character(at: NSMaxRange(r) - 1)) ?? " ") { r.length -= 1 }
        while r.length > 0, CharacterSet.whitespacesAndNewlines.contains(Unicode.Scalar(ns.character(at: r.location)) ?? " ") { r.location += 1; r.length -= 1 }
        let thread = CommentThread([text])
        if r.length == 0 {
            replace(NSRange(location: r.location, length: 0), with: pinString(thread), caret: r.location + 1)
        } else {
            let t = NSMutableAttributedString(attributedString: store.attributedSubstring(from: r))
            t.addAttribute(.thread, value: thread, range: NSRange(location: 0, length: t.length))
            replace(r, with: t, caret: NSMaxRange(r))
        }
    }

    /// A comment on the words, in the comment that is there already, or at the end if the words are not in the text.
    func addNote(_ quote: String, _ text: String) {
        let ns = store.string as NSString
        let r = quote.isEmpty ? NSRange(location: NSNotFound, length: 0) : ns.range(of: quote)
        if r.location == NSNotFound {
            addComment(text, at: NSRange(location: store.length, length: 0))
        } else if let a = anchors().first(where: { NSIntersectionRange($0.range, r).length > 0 }) {
            setComments(a.thread, a.thread.comments + [text])
        } else {
            addComment(text, at: r)
        }
    }

    /// The comment goes: its words stay as plain text, a ✱ goes away.
    func removeAnchor(_ a: Anchor) {
        if a.pin {
            replace(a.range, with: NSAttributedString(), caret: a.range.location)
        } else {
            let t = NSMutableAttributedString(attributedString: store.attributedSubstring(from: a.range))
            t.removeAttribute(.thread, range: NSRange(location: 0, length: t.length))
            replace(a.range, with: t, caret: selectedRange().location)
        }
    }

    /// New comments in a thread, as a step that undo can take back.
    func setComments(_ t: CommentThread, _ comments: [String]) {
        let old = t.comments
        guard old != comments else { return }
        undoManager?.registerUndo(withTarget: t) { [weak self] t in self?.setComments(t, old) }
        t.comments = comments
        commentsChanged()
    }

    /// The rectangle of a range, in the coordinates of this view.
    func rect(of range: NSRange) -> NSRect? {
        guard let lm = layoutManager, let tc = textContainer else { return nil }
        let g = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var r = lm.boundingRect(forGlyphRange: g, in: tc)
        r.origin.x += textContainerOrigin.x
        r.origin.y += textContainerOrigin.y
        return r
    }

    /// The character under a point of this view, if the point is on it.
    func characterIndex(at p: NSPoint) -> Int? {
        guard let lm = layoutManager, let tc = textContainer, store.length > 0 else { return nil }
        let q = NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y)
        var fraction: CGFloat = 0
        let g = lm.glyphIndex(for: q, in: tc, fractionOfDistanceThroughGlyph: &fraction)
        guard lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc).insetBy(dx: -1, dy: -2).contains(q) else { return nil }
        return lm.characterIndexForGlyph(at: g)
    }
}

/// The box for a new comment, under the words: Enter adds it, Escape cancels. You can drag its corner to change its size.
final class CommentBox: FlippedView {
    let text: GrowingText
    private let hint = Label("Enter to add · Esc to cancel")
    private let corner = Grip(vertical: false)
    var resized: (NSSize) -> Void = { _ in }
    private var widthC: NSLayoutConstraint!

    init(font: NSFont, size: NSSize?) {
        text = GrowingText("", font: font)
        super.init(frame: .zero)
        text.placeholder = "Comment"
        text.textContainerInset = NSSize(width: 0, height: 2)
        text.minHeight = max(70, size?.height ?? 70)
        text.maxHeight = 400
        wantsLayer = true
        for v in [text, hint, corner] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        widthC = text.widthAnchor.constraint(equalToConstant: max(200, size?.width ?? 320))
        NSLayoutConstraint.activate([
            text.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            widthC,
            hint.topAnchor.constraint(equalTo: text.bottomAnchor, constant: 6),
            hint.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            hint.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            corner.trailingAnchor.constraint(equalTo: trailingAnchor),
            corner.bottomAnchor.constraint(equalTo: bottomAnchor),
            corner.widthAnchor.constraint(equalToConstant: 14),
            corner.heightAnchor.constraint(equalToConstant: 14),
        ])
        var start = NSSize.zero
        corner.started = { [weak self] in guard let self else { return }; start = NSSize(width: self.widthC.constant, height: self.text.minHeight) }
        corner.drag = { [weak self] _ in
            guard let self, let e = NSApp.currentEvent else { return }
            let p = self.convert(e.locationInWindow, from: nil)
            self.widthC.constant = max(200, min(700, p.x - 20))
            self.text.minHeight = max(70, min(400, p.y - 40))
        }
        corner.ended = { [weak self] in
            guard let self else { return }
            if self.widthC.constant != start.width || self.text.minHeight != start.height {
                self.resized(NSSize(width: self.widthC.constant, height: self.text.minHeight))
            }
        }
        corner.reset = { [weak self] in
            self?.widthC.constant = 320
            self?.text.minHeight = 70
            self?.resized(.zero)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirty: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        Look.note.setFill()
        path.fill()
        Look.accent.setStroke()
        path.stroke()
    }
}

/// A small floating button over a selection.
final class FloatButton: NSButton {
    convenience init(_ title: String, target: AnyObject, action: Selector) {
        self.init(title: title, target: target, action: action)
        isBordered = false
        font = .systemFont(ofSize: 13)
        contentTintColor = Look.text
        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.borderWidth = 1
        shadow = NSShadow()
        layer?.shadowOpacity = 0.12
        layer?.shadowRadius = 4
        layer?.shadowOffset = NSSize(width: 0, height: -2)
    }
    override func updateLayer() {
        layer?.backgroundColor = Look.note.cgColor
        layer?.borderColor = Look.line.cgColor
    }
    override var intrinsicContentSize: NSSize {
        let s = super.intrinsicContentSize
        return NSSize(width: s.width + 16, height: max(s.height + 6, 26))
    }
}
