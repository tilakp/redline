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

    /// Swap adjacent sections of equal rank, keeping nested headings and annotations with the text.
    @objc func moveSection(_ sender: NSMenuItem) {
        guard mode == .write, editor.isEditable, Tracking.changes(in: editor.store).isEmpty else {
            return say("Finish the tracked edits before moving sections.")
        }
        let caret = editor.selectedRange().location
        var headings: [(start: Int, level: Int)] = []
        let source = editor.string as NSString
        var start = 0, code = false
        while start < source.length {
            let line = source.lineRange(for: NSRange(location: start, length: 0))
            let text = source.substring(with: line)
            if text.trimmingCharacters(in: .whitespaces).hasPrefix("\u{0060}\u{0060}\u{0060}") { code.toggle() }
            if !code, let m = Self.heading.firstMatch(in: text, range: NSRange(location: 0, length: line.length)) {
                headings.append((start, m.range(at: 1).length))
            }
            start = NSMaxRange(line)
        }
        guard let current = headings.last(where: { $0.start <= caret }) else { return say("Put the caret in a section.") }
        let siblings = headings.filter { $0.level <= current.level }
        guard let i = siblings.firstIndex(where: { $0.start == current.start }),
              siblings.indices.contains(i + sender.tag), siblings[i + sender.tag].level == current.level else {
            return say("There is no adjacent section at this level.")
        }
        let j = min(i, i + sender.tag)
        let a = siblings[j].start, b = siblings[j + 1].start
        let end = j + 2 < siblings.count ? siblings[j + 2].start : source.length
        let second = editor.store.attributedSubstring(from: NSRange(location: b, length: end - b))
        let swapped = NSMutableAttributedString(attributedString: second)
        if !second.string.hasSuffix("\n") { swapped.append(NSAttributedString(string: "\n", attributes: editor.base)) }
        let firstStart = a + swapped.length
        swapped.append(editor.store.attributedSubstring(from: NSRange(location: a, length: b - a)))
        editor.replace(NSRange(location: a, length: end - a), with: swapped, caret: sender.tag < 0 ? a : firstStart)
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

    var pinned: Set<String> { Set(defaults.stringArray(forKey: "pinnedDrafts") ?? []) }

    @objc func pinDraft(_ sender: Any?) {
        guard let path = url?.resolvingSymlinksInPath().path else { return }
        var pins = pinned
        if !pins.insert(path).inserted { pins.remove(path) }
        defaults.set(Array(pins), forKey: "pinnedDrafts")
    }

    @objc func groupDrafts(_ sender: Any?) {
        defaults.set(!defaults.bool(forKey: "groupDrafts"), forKey: "groupDrafts")
    }

    /// Show filenames first. Read and clean the text in the background, newest drafts first.
    @objc func openDraft(_ sender: Any?) {
        guard let dir = draftsFolder(ask: true)?.resolvingSymlinksInPath() else { return }
        let current = url?.resolvingSymlinksInPath().path, pins = pinned, grouped = defaults.bool(forKey: "groupDrafts")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
            let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
            var entries: [(url: URL, date: Date, folder: String, pinned: Bool)] = []
            var skipped = 0
            while let u = files?.nextObject() as? URL {
                guard ["md", "txt", "markdown"].contains(u.pathExtension.lowercased()), u.resolvingSymlinksInPath().path != current else { continue }
                guard let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true, (v.fileSize ?? 0) < 1_000_000 else {
                    skipped += 1
                    continue
                }
                let folder = String(u.deletingLastPathComponent().path.dropFirst(dir.path.count))
                entries.append((u, v.contentModificationDate ?? .distantPast, folder, pins.contains(u.path)))
            }
            entries.sort {
                if $0.pinned != $1.pinned { return $0.pinned }
                if grouped && $0.folder != $1.folder { return $0.folder < $1.folder }
                return $0.date > $1.date
            }
            skipped += max(0, entries.count - 2000)
            let drafts = Array(entries.prefix(2000))
            let note = drafts.isEmpty ? "There are no other readable drafts." : skipped > 0 ? "Skipped \(skipped) files due to size or list limits." : ""
            DispatchQueue.main.async {
                guard let self, self.window.attachedSheet == nil else { return }
                let rows = drafts.map { f in
                    let file = f.url.lastPathComponent
                    let folder = grouped && !f.folder.isEmpty ? f.folder + "/" : ""
                    let about = "\(Self.when(f.date)) · \(folder)\(file)"
                    return Picker.Row(title: file, info: about, text: f.folder + "/" + file) { [weak self] in
                        self?.openDraftFile(f.url.path, find: self?.picker?.searchWord ?? "")
                    }
                }
                let p = Picker(title: "Open a draft", note: note, rows: rows, search: "Search in all drafts")
                self.picker = p
                p.open(in: self.window)
                DispatchQueue.global(qos: .userInitiated).async { [weak p] in
                    var results = rows
                    for (i, f) in drafts.enumerated() {
                        guard p != nil else { return }
                        if let raw = try? String(contentsOf: f.url, encoding: .utf8) {
                            let body = Format.plain(Format.splitLog(raw).body).trimmingCharacters(in: .whitespacesAndNewlines) as NSString
                            let first = body.hasPrefix("#") ? (body as String).prefix { $0 != "\n" } : (body as String).prefix(400)
                            let title = Ask.short(Self.spoken(String(first)), 70)
                            results[i].title = (f.pinned ? "★ " : "") + (title.isEmpty ? "Empty draft" : title)
                            results[i].text += " " + (body as String)
                            let info = rows[i].info
                            results[i].show = { Self.snippet(body, $0) ?? info }
                        } else { results[i].info += " · Cannot read file" }
                        if i == 19 || i == drafts.count - 1 {
                            DispatchQueue.main.async { [results] in if p?.panel.isVisible == true { p?.updateRows(results) } }
                        }
                    }
                }
            }
        }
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
