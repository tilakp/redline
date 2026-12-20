import AppKit

/// Moving in the text and between drafts: Go to a heading (⌘J), Open a draft (⇧⌘O),
/// and the next or previous change or comment (⌥⌘↓, ⌥⌘↑).
extension AppController {
    // MARK: headings (iA Writer, Ulysses)

    private static let heading = try! NSRegularExpression(pattern: #"^(#{1,6})\s+(.*\S)"#)

    @objc func goToHeading(_ sender: Any?) {
        guard mode == .write, url != nil else { return }
        var rows: [Picker.Row] = [], at = 0, code = false
        for line in (Visible(editor.store).text as String).components(separatedBy: "\n") {
            let start = at, ns = line as NSString
            at += ns.length + 1
            if line.range(of: #"^\s*```"#, options: .regularExpression) != nil { code.toggle() }
            guard !code, let m = Self.heading.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let name = ns.substring(with: m.range(at: 2))
            rows.append(Picker.Row(title: String(repeating: "\u{2003}", count: m.range(at: 1).length - 1) + name, text: name) { [weak self] in
                guard let self else { return }
                self.goTo(Visible(self.editor.store).start(start))
            })
        }
        if rows.isEmpty { return say("No headings. Start a line with # to make one.") }
        let p = Picker(title: "Go to a heading", note: "", rows: rows, search: "Search")
        picker = p
        p.open(in: window)
    }

    /// The caret goes to a place, and its line to a quarter of the window from the top (in Focus: to the middle).
    func goTo(_ i: Int) {
        editor.setSelectedRange(NSRange(location: min(max(i, 0), editor.store.length), length: 0))
        window.makeFirstResponder(editor)
        if editor.focusMode != .off { return editor.centerCaret() }
        guard let r = editor.caretLineRect() else { return }
        smooth.go(to: (r.minY - scroll.contentView.bounds.height / 4).rounded())
    }

    // MARK: drafts

    struct Draft {
        let path: String
        let date: Date
        let text: String
    }

    /// All drafts, the last one first. The search looks in the names and in the text, and the info line shows where the word is.
    @objc func openDraft(_ sender: Any?) {
        guard let dir = draftsFolder(ask: true) else { return }
        let current = url?.resolvingSymlinksInPath().path
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let files = Self.drafts(in: dir).filter { $0.path != current }.sorted { $0.date > $1.date }
            DispatchQueue.main.async { self?.showDrafts(files) }
        }
    }

    /// The text files in the folder and its folders (not hidden ones), at most 2,000, each smaller than 1 MB.
    static func drafts(in dir: URL) -> [Draft] {
        var out: [Draft] = []
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let files = FileManager.default.enumerator(at: dir.resolvingSymlinksInPath(), includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        while let u = files?.nextObject() as? URL, out.count < 2000 {
            guard ["md", "markdown", "txt"].contains(u.pathExtension.lowercased()), let v = try? u.resourceValues(forKeys: Set(keys)),
                  (v.fileSize ?? 0) < 1_000_000, let text = try? String(contentsOf: u, encoding: .utf8) else { continue }
            out.append(Draft(path: u.resolvingSymlinksInPath().path, date: v.contentModificationDate ?? .distantPast, text: text))
        }
        return out
    }

    private func showDrafts(_ files: [Draft]) {
        let rows = files.map { f -> Picker.Row in
            let body = Format.plain(Format.splitLog(f.text).body).trimmingCharacters(in: .whitespacesAndNewlines) as NSString
            let about = "\(Self.when(f.date)) · \((f.path as NSString).lastPathComponent)"
            let first = body.hasPrefix("#") ? (body as String).components(separatedBy: "\n")[0] : body.substring(to: min(400, body.length))
            let title = Ask.short(Self.spoken(first), 70)
            return Picker.Row(title: title.isEmpty ? "Empty draft" : title, info: about, text: (f.path as NSString).lastPathComponent + " " + (body as String),
                              show: { word in Self.snippet(body, word) ?? about }) { [weak self] in
                self?.openDraftFile(f.path, find: self?.picker?.searchWord ?? "")
            }
        }
        let p = Picker(title: "Open a draft", note: files.isEmpty ? "There are no other drafts in your drafts folder." : "", rows: rows,
                       search: "Search in all drafts")
        picker = p
        p.open(in: window)
    }

    /// The words around the first place of a word in a text, as in the web editor.
    static func snippet(_ body: NSString, _ word: String) -> String? {
        let i = body.range(of: word, options: .caseInsensitive).location
        guard !word.isEmpty, i != NSNotFound else { return nil }
        var part = body.substring(with: NSRange(location: max(i - 30, 0), length: min(i + 70, body.length) - max(i - 30, 0)))
        if i > 30 { part = "…" + part.replacing(#"^\S*\s+"#, with: "") }
        return Ask.short(part, 100)
    }

    /// Opens the draft, and selects the word that you searched for.
    private func openDraftFile(_ path: String, find word: String) {
        let u = URL(fileURLWithPath: path)
        open(u)
        guard url == u, mode == .write, !word.isEmpty else { return }  // (while Claude works, the file opens later)
        let v = Visible(editor.store), r = v.text.range(of: word, options: .caseInsensitive)
        guard r.location != NSNotFound else { return }
        let s = v.range(r.location, NSMaxRange(r))
        editor.setSelectedRange(s)
        editor.scrollRangeToVisible(s)
    }

    /// Today: the time. This year: day and month. Before: also the year.
    static func when(_ d: Date) -> String {
        let f = DateFormatter(), cal = Calendar.current
        f.setLocalizedDateFormatFromTemplate(cal.isDateInToday(d) ? "jmm" : cal.isDate(d, equalTo: Date(), toGranularity: .year) ? "dMMM" : "dMMMyyyy")
        return f.string(from: d)
    }

    /// The words of Markdown without its marks: for a title, and for Read aloud.
    static func spoken(_ s: String) -> String {
        s.replacing(#"!?\[([^\]]*)\]\([^)\s]+\)"#, with: "$1").replacing(#"https?://\S+"#, with: "link")
            .replacing(#"^[ \t]*(?:[-*+>]|#{1,6})[ \t]+|\*\*|__|[*`~]|(?<![\p{L}\p{N}])_|_(?![\p{L}\p{N}])"#, with: "", options: [.anchorsMatchLines])
    }

    // MARK: the next change or comment (Word, Google Docs)

    /// The tracked changes, and the comments while they show, in the order of the text.
    func navItems() -> [(range: NSRange, thread: CommentThread?)] {
        var items: [(range: NSRange, thread: CommentThread?)] = Tracking.changes(in: editor.store).map { ($0, nil) }
        if editor.showComments { items += editor.anchors().map { ($0.range, $0.thread) } }
        return items.sorted { $0.range.location < $1.range.location }
    }

    /// The index of the next (or the previous) place after a place, in places that are in order. After the last one, the first.
    static func next(_ places: [Int], from at: Int, forward: Bool) -> Int {
        forward ? places.firstIndex { $0 > at } ?? 0 : places.lastIndex { $0 < at } ?? places.count - 1
    }

    /// Selects the next (or previous) change, or puts the caret at the next comment and shows its thread. After the last one, the first.
    func goToItem(forward: Bool) {
        let items = navItems()
        guard !items.isEmpty else { return say(editor.showComments ? "No tracked changes or comments" : "No tracked changes") }
        let next = items[Self.next(items.map(\.range.location), from: editor.selectedRange().location, forward: forward)]
        guard let thread = next.thread else {
            editor.setSelectedRange(next.range)
            return editor.scrollRangeToVisible(next.range)
        }
        showThread(thread, at: next.range)
    }

    /// Puts the caret at a comment, and shows its thread in the side bar.
    func showThread(_ thread: CommentThread, at r: NSRange) {
        editor.setSelectedRange(NSRange(location: r.location, length: 0))
        editor.scrollRangeToVisible(r)
        if let item = threadItems[ObjectIdentifier(thread)] { sidebar.list.reveal(item) }
        flash(thread)
    }
}
