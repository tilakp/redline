import AppKit

/// The text as you see it: no deleted text and no ✱ (the text map of the web editor). Each character knows its place in the storage.
struct Visible {
    let text: NSString
    let map: [Int]
    let length: Int  // of the storage

    init(_ s: NSAttributedString) {
        let t = NSMutableString(), ns = s.string as NSString
        var m: [Int] = []
        m.reserveCapacity(s.length)
        s.enumerateAttributes(in: NSRange(location: 0, length: s.length)) { a, r, _ in
            guard a[.pin] == nil, a[.change] as? String != "del" else { return }
            t.append(ns.substring(with: r))
            m += r.location..<NSMaxRange(r)
        }
        text = t
        map = m
        length = s.length
    }

    /// The place in the storage before visible character p, or after the last one.
    func start(_ p: Int) -> Int { p < map.count ? map[p] : length }
    /// The place in the storage after visible character p - 1 (a caret goes to the end of the text before it).
    func end(_ p: Int) -> Int { p > 0 ? map[p - 1] + 1 : start(0) }
    func range(_ a: Int, _ b: Int) -> NSRange { a < b ? NSRange(location: map[a], length: map[b - 1] + 1 - map[a]) : NSRange(location: end(a), length: 0) }

    /// The number of visible characters before a place in the storage.
    func index(_ i: Int) -> Int {
        var lo = 0, hi = map.count
        while lo < hi { let mid = (lo + hi) / 2; if map[mid] < i { lo = mid + 1 } else { hi = mid } }
        return lo
    }

    /// The lines that the visible range a..<b touches: (start, text).
    func lines(_ a: Int, _ b: Int) -> [(Int, String)] {
        var out: [(Int, String)] = []
        var at = a > 0 ? text.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: a)).location : NSNotFound
        at = at == NSNotFound ? 0 : at + 1
        repeat {
            let e = text.range(of: "\n", range: NSRange(location: at, length: text.length - at)).location
            out.append((at, text.substring(with: NSRange(location: at, length: (e == NSNotFound ? text.length : e) - at))))
            at = e == NSNotFound ? Int.max : e + 1
        } while at < b
        return out
    }

    func lineEnd(_ s: Int) -> Int {
        let e = text.range(of: "\n", range: NSRange(location: s, length: text.length - s)).location
        return e == NSNotFound ? text.length : e
    }
}

/// Typing helpers, as in the web editor: Return continues a list, Tab moves list items, ⌘B and ⌘I put marks around words,
/// a URL pasted on words makes a link, and ⌘-click opens a link.
extension EditorView {
    static let item = try! NSRegularExpression(pattern: #"^([ \t]*)([-*+]|\d+[.)])([ \t]+)(\[[ xX]\][ \t]+)?|^(?:>[ \t]?)+"#)
    private static let lineStart = try! NSRegularExpression(pattern: #"^\s*(?:(?:[-*+]|\d+[.)]|#{1,6}|>)\s+(?:\[[ xX]\]\s+)?)*"#)
    static let link = try! NSRegularExpression(pattern: #"\[[^\]\n]+\]\(([^)\s]+)\)|https?://[^\s<>)\]]+"#)

    /// The links of a text: Markdown links and web addresses. A sentence never ends inside one, but the sentence finder of
    /// macOS ends one at the "?" of a web address, at a "!" in a link's words, or after "Dr." just after the "[".
    static func links(in s: NSString) -> [NSRange] { link.matches(in: s as String, range: NSRange(location: 0, length: s.length)).map(\.range) }
    static func insideLink(_ i: Int, _ links: [NSRange]) -> Bool { links.contains { $0.location < i && i < NSMaxRange($0) } }

    /// Edits of the visible text as one step for undo: (start, end, new text, mark), the last edit first.
    /// New text with mark 1 goes after the text before it, and into its highlight; with mark -1 before the text after it, and into its highlight.
    func edit(_ list: [(Int, Int, String, Int)], in v: Visible) {
        breakUndoCoalescing()
        undoManager?.beginUndoGrouping()
        for (a, b, text, mark) in list {
            let r = a == b ? NSRange(location: mark > 0 ? v.end(a) : v.start(a), length: 0) : v.range(a, b)
            if text.isEmpty {
                guard r.length > 0 else { continue }
                setSelectedRange(r)
                deleteBackward(nil)  // as the delete key: with Track changes on, the original text stays as deleted text
                continue
            }
            setSelectedRange(r)
            insertText(text, replacementRange: r)
            let edge = mark > 0 ? r.location - 1 : mark < 0 ? r.location + (text as NSString).length : -1
            if edge >= 0, edge < store.length, let t = store.attribute(.thread, at: edge, effectiveRange: nil) as? CommentThread {
                store.addAttribute(.thread, value: t, range: NSRange(location: r.location, length: (text as NSString).length))
            }
        }
        undoManager?.endUndoGrouping()
        breakUndoCoalescing()
    }

    // MARK: Return and Tab

    /// Return in a list starts the next item, and the items after it get the next numbers. Return in an empty item ends the list.
    /// With ⇧, ⌥, ⌘ or ⌃, Return is a plain new line.
    override func insertNewline(_ sender: Any?) {
        let plain = NSApp.currentEvent.map { $0.type == .keyDown && !$0.modifierFlags.intersection([.shift, .option, .command, .control]).isEmpty } ?? false
        if plain || !newListLine() { super.insertNewline(sender) }
    }

    /// Not a line separator (U+2028) in a Markdown file: a new line.
    override func insertLineBreak(_ sender: Any?) { super.insertNewline(sender) }

    private func newListLine() -> Bool {
        let sel = selectedRange()
        guard isEditable, !hasMarkedText(), sel.length == 0 else { return false }
        let v = Visible(store), t = v.text, a = v.index(sel.location)
        guard let (s, line) = v.lines(a, a).first else { return false }
        let ln = line as NSString
        guard let m = Self.item.firstMatch(in: line, range: NSRange(location: 0, length: ln.length)), a >= s + m.range.length else { return false }
        if ln.length == m.range.length {
            edit([(s, s + ln.length, "", 0)], in: v)
            return true
        }
        func g(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ln.substring(with: m.range(at: i)) }
        let item: String
        var next: [(Int, Int, String, Int)] = []
        if let mark = g(2) {
            let n = Int(mark.dropLast())
            if let n, !tracking {
                // the items after it, if they are in order, get the next numbers
                var at = s + ln.length + 1, k = n + 1
                let end = mark.suffix(1), indent = g(1) ?? ""
                while at <= t.length {
                    let le = v.lineEnd(at), l = t.substring(with: NSRange(location: at, length: le - at))
                    let y = Self.item.firstMatch(in: l, range: NSRange(location: 0, length: (l as NSString).length))
                    let yIndent = y.flatMap { $0.range(at: 1).location == NSNotFound ? nil : (l as NSString).substring(with: $0.range(at: 1)) }
                    let yMark = y.flatMap { $0.range(at: 2).location == NSNotFound ? nil : (l as NSString).substring(with: $0.range(at: 2)) }
                    if yMark == "\(k)\(end)", yIndent == indent {
                        let p = at + (yIndent! as NSString).length
                        next.insert((p, p + "\(k)".count, "\(k + 1)", 0), at: 0)
                        k += 1
                    } else if l.range(of: #"^\s+\S"#, options: .regularExpression) == nil || (yIndent.map { ($0 as NSString).length <= (indent as NSString).length } ?? false) {
                        break
                    }
                    at = le + 1
                }
            }
            item = (g(1) ?? "") + (n.map { "\($0 + 1)" + mark.suffix(1) } ?? mark) + (g(3) ?? "") + (g(4) == nil ? "" : "[ ] ")
        } else {
            item = ln.substring(with: m.range)
        }
        if next.isEmpty {
            insertText("\n" + item, replacementRange: NSRange(location: NSNotFound, length: 0))
        } else {
            edit(next + [(a, a, "\n" + item, 0)], in: v)
            let to = a + (item as NSString).length + 1
            setSelectedRange(NSRange(location: Visible(store).end(to), length: 0))
        }
        return true
    }

    /// Tab and ⇧Tab move the list items of the selection one level in or out. Tab elsewhere is a tab.
    override func insertTab(_ sender: Any?) { if !indent(out: false) { super.insertTab(sender) } }
    override func insertBacktab(_ sender: Any?) { _ = indent(out: true) }

    private func indent(out: Bool) -> Bool {
        guard isEditable, !hasMarkedText() else { return false }
        let sel = selectedRange(), v = Visible(store)
        let a = v.index(sel.location), b = v.index(NSMaxRange(sel))
        let items = v.lines(a, b).filter { _, l in
            Self.item.firstMatch(in: l, range: NSRange(location: 0, length: (l as NSString).length)) != nil && !l.hasPrefix(">")
        }
        if items.isEmpty { return out }
        let list: [(Int, Int, String, Int)] = items.map { s, l in
            out ? (s, s + ((l.range(of: #"^(?:\t| {0,4})"#, options: .regularExpression)).map { (String(l[$0]) as NSString).length } ?? 0), "", 0)
                : (s, s, "    ", 0)
        }.filter { $0.2 != "" || $0.0 < $0.1 }.reversed()
        guard !list.isEmpty else { return true }
        func to(_ p: Int) -> Int { p + list.reduce(0) { n, e in n + (e.0 <= p ? (e.2 as NSString).length - min(e.1, p) + e.0 : 0) } }
        let na = to(a), nb = to(b)
        edit(list, in: v)
        let w = Visible(store)
        setSelectedRange(na == nb ? NSRange(location: w.end(na), length: 0) : w.range(na, nb))
        return true
    }

    // MARK: bold and italic

    @objc func toggleBold(_ sender: Any?) { toggleMark("**") }
    @objc func toggleItalic(_ sender: Any?) { toggleMark("_") }

    /// ** or _ around the selection, or around the word at the caret. The same key removes it. Each line has its own marks.
    func toggleMark(_ m: String) {
        guard isEditable, !hasMarkedText() else { return }
        let sel = selectedRange(), v = Visible(store), t = v.text
        let a0 = v.index(sel.location), b0 = v.index(NSMaxRange(sel))
        var a = a0, b = b0
        let n = (m as NSString).length, caret = a == b
        let lines = v.lines(a, b)
        func start(_ s: Int, _ l: String) -> Int {
            s + (Self.lineStart.firstMatch(in: l, range: NSRange(location: 0, length: (l as NSString).length))?.range.length ?? 0)
        }
        let first = start(lines[0].0, lines[0].1)
        if caret && a < first {  // not before the mark of a heading or a list item
            setSelectedRange(NSRange(location: v.end(first), length: 0))
            return toggleMark(m)
        }
        func isWord(_ i: Int) -> Bool {
            guard i >= 0, i < t.length, let u = Unicode.Scalar(t.character(at: i)) else { return false }
            return CharacterSet.letters.contains(u) || CharacterSet.decimalDigits.contains(u) || "'’-".unicodeScalars.contains(u)
                || u.properties.numericType != nil
        }
        func isSpace(_ i: Int) -> Bool { Unicode.Scalar(t.character(at: i)).map { CharacterSet.whitespacesAndNewlines.contains($0) } ?? false }
        if caret {
            while isWord(a - 1) { a -= 1 }
            while isWord(b) { b += 1 }
        }
        func marks(_ s: String, atEnd: Bool) -> Int {
            (s.range(of: atEnd ? "[*_]*$" : "^[*_]*", options: .regularExpression).map { (String(s[$0]) as NSString).length }) ?? 0
        }
        var parts: [(Int, Int, (Int, Int)?)] = []
        for (s, l) in lines {
            var i = max(a, start(s, l)), j = min(b, s + (l as NSString).length)
            while i < j && isSpace(i) { i += 1 }
            while j > i && isSpace(j - 1) { j -= 1 }
            guard j > i else { continue }
            let words = t.substring(with: NSRange(location: i, length: j - i))
            let p = i + marks(words, atEnd: false), q = max(p, j - marks(words, atEnd: true))
            let lText = t.substring(with: NSRange(location: max(p - 6, 0), length: p - max(p - 6, 0)))
            let rText = t.substring(with: NSRange(location: q, length: min(q + 6, t.length) - q))
            let L = String(lText.suffix(from: lText.index(lText.endIndex, offsetBy: -marks(lText, atEnd: true))))
            let R = String(rText.prefix(marks(rText, atEnd: false)))
            let c = ["**", "__"].map { String($0.prefix(n)) }.first { c in
                [L, R].allSatisfy { $0.contains(c) && (n == 2 || Diff.count($0, c) % 2 == 1) }
            }
            if let c {
                let li = (L as NSString).range(of: c, options: .backwards).location, ri = (R as NSString).range(of: c).location
                parts.append((p, q, (p - (L as NSString).length + li, q + ri)))
            } else {
                parts.append((i, j, nil))
            }
        }
        parts = parts.filter { $0.1 > $0.0 }
        if parts.isEmpty {  // no words: two marks, and the caret between them
            insertText(m + m, replacementRange: NSRange(location: NSNotFound, length: 0))
            setSelectedRange(NSRange(location: selectedRange().location - n, length: 0))
            return
        }
        let off = parts.allSatisfy { $0.2 != nil }
        var list: [(Int, Int, String, Int)] = []
        var from: Int?, to = 0, d = 0
        for (i, j, on) in parts {
            var old: [Int] = []  // bold words in the words that become bold
            if !off, on == nil, n == 2 {
                var r = NSRange(location: i, length: j - i)
                while true {
                    let f = t.range(of: "**", range: r)
                    if f.location == NSNotFound { break }
                    old.append(f.location)
                    r = NSRange(location: NSMaxRange(f), length: j - NSMaxRange(f))
                }
            }
            if off, let on { list += [(on.0, on.0 + n, "", 0), (on.1, on.1 + n, "", 0)] }
            else if on == nil { list += [(i, i, m, -1)] + old.map { ($0, $0 + n, "", 0) } + [(j, j, m, 1)] }
            d += off ? -n : on != nil ? 0 : n
            if from == nil { from = i + d }
            d -= old.count * n
            to = j + d
            d += off ? -n : on != nil ? 0 : n
        }
        edit(list.reversed(), in: v)
        let w = Visible(store)
        if caret { setSelectedRange(NSRange(location: w.end(a0 + (off ? -n : n)), length: 0)) }
        else { setSelectedRange(w.range(from ?? 0, to)) }
    }

    // MARK: links

    /// A URL pasted on selected words makes a link of them: [words](url).
    func pasteLink(_ pb: NSPasteboard) -> Bool {
        guard isEditable, let url = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              url.range(of: #"^(https?://|mailto:)\S+$"#, options: .regularExpression) != nil else { return false }
        let sel = selectedRange(), v = Visible(store)
        let a = v.index(sel.location), b = v.index(NSMaxRange(sel))
        let words = v.text.substring(with: NSRange(location: a, length: b - a))
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !words.contains("\n"), !words.hasPrefix("http") else { return false }
        let i = a + (words as NSString).range(of: #"\S"#, options: .regularExpression).location, j = i + (trimmed as NSString).length
        let safe = url.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
        edit([(j, j, "](\(safe))", 1), (i, i, "[", -1)], in: v)
        setSelectedRange(NSRange(location: Visible(store).end(j + (safe as NSString).length + 4), length: 0))
        return true
    }

    /// The link at a character: a Markdown link or a web address.
    func link(at i: Int) -> URL? {
        let v = Visible(store), at = v.index(i)
        let line = v.lines(at, at)[0]
        let l = line.1 as NSString
        for m in Self.link.matches(in: line.1, range: NSRange(location: 0, length: l.length)) {
            let s = line.0 + m.range.location
            guard s <= at, at <= s + m.range.length else { continue }
            let u = m.range(at: 1).location != NSNotFound ? l.substring(with: m.range(at: 1)) : l.substring(with: m.range)
            guard u.range(of: "^(https?|mailto):", options: .regularExpression) != nil else { return nil }
            return URL(string: u)
        }
        return nil
    }
}
