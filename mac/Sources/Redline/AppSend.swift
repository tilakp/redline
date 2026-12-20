import AppKit
import WebKit

/// The text goes out: Copy for Email (⇧⌘C), Export HTML (⌘E), Print or Save as PDF (⌘P), and the check before you send.
extension AppController {
    @objc func finalPreview(_ sender: Any?) {
        guard let url else { return }
        let clean = cleanText().trimmingCharacters(in: .whitespacesAndNewlines)
        let marked = mode == .review ? review?.result() ?? "" : Format.serialize(editor.store, log: [])
        let body = Format.splitLog(marked).body
        func count(_ re: NSRegularExpression, _ text: String) -> Int {
            re.numberOfMatches(in: text, range: NSRange(location: 0, length: text.utf16.count))
        }
        let issues = [("comments", count(Format.comments, body)), ("tracked edits", count(Format.changes, body)),
                      ("undecided edits", review?.undecided ?? 0), ("placeholders", count(Self.holes, clean))]
            .compactMap { $0.1 > 0 ? "\($0.1) \($0.0)" : nil }
        var note = issues.isEmpty ? "No open issues detected." : issues.joined(separator: " · ") + ". The preview includes proposed changes."
        if let base = session.baseline, mode != .write {
            let facts = AI.factDiff(Format.plain(Format.splitLog(base).body), clean)
            let changed = facts.gone + facts.added
            if !changed.isEmpty { note += "\nCheck names, numbers and links: " + changed.prefix(8).joined(separator: ", ") }
        }
        let d = Dialog(title: "Final preview", note: note, width: 560)
        let preview = WordsBox(clean, placeholder: "", height: 320)
        preview.text.isEditable = false
        d.add(preview.scroll)
        d.buttons(cancel: issues.isEmpty ? "Close" : "Review issues", main: issues.isEmpty ? "Copy" : "Copy anyway") { [weak self] in
            guard let self, self.url == url, self.cleanText().trimmingCharacters(in: .whitespacesAndNewlines) == clean else {
                self?.say("The draft changed. Open the preview again.")
                return
            }
            self.copyClean(clean, part: nil)
        }
        if !issues.isEmpty {
            d.onCancel = { [weak self] in
                if self?.mode == .review { self?.nextUndecided(nil) }
                else { self?.sendCheck(nil); self?.sendShow(nil) }
            }
        }
        dialog = d
        d.open(in: window)
    }

    // MARK: copy for email: clean rich text (bold, links, lists and tables) without comments and Markdown marks

    @objc func copyForEmail(_ sender: Any?) {
        guard url != nil else { return }
        let sel = editor.selectedRange(), part = mode == .write && sel.length > 0
        let text = (part ? Format.finalText(editor.store.attributedSubstring(from: sel)) : cleanText()).trimmingCharacters(in: .whitespacesAndNewlines)
        copyClean(text, part: part ? sel : nil)
    }

    private func copyClean(_ text: String, part: NSRange?) {
        board.clearContents()
        board.setString(Markdown.html(text), forType: .html)
        board.setString(text, forType: .string)
        say(part != nil ? "Selection copied as clean text" : "Copied as clean text, ready for an email")
        sendCheck(part)
    }

    /// Use the same decisions for preview, counts, copy, HTML and PDF.
    func cleanText() -> String {
        if let review, mode == .review { return Format.plain(Format.splitLog(review.result()).body) }
        return Format.finalText(editor.store)
    }

    // MARK: check before you send: open comments, undecided changes and empty places such as [date] or TBD in the text that went out

    static let holes = try! NSRegularExpression(pattern: #"(?<![\p{L}\p{N}\]])\[(?![xX ]\]|\^|sic\])[^\]\n]*\p{L}[^\]\n]*\](?![(\[:])"#
        + #"|(?<![\p{L}\p{N}])(?:TBD|TBC|TODO|TK|XX+)(?![\p{L}\p{N}])|(?<=\S[ \t]{0,40})_{3,}|(?<=\s)\?{3,}|[Ll]orem ipsum"#)

    /// part: the selection that you copied; nil: all of the text.
    func sendCheck(_ part: NSRange?) {
        sendPart = part
        sendNext = 0
        updateSendBar()
    }

    /// The comments (one for each thread), the tracked changes and the empty places in the part that went out.
    func sendList() -> (notes: [(NSRange, CommentThread)], edits: [NSRange], holes: [(NSRange, String)]) {
        guard mode == .write else { return ([], [], []) }
        let part = sendPart
        func inside(_ r: NSRange) -> Bool {
            guard let part else { return true }
            return NSIntersectionRange(part, r).length > 0 || r.length == 0 && NSLocationInRange(r.location, part)
        }
        var seen = Set<ObjectIdentifier>()
        let notes = editor.anchors().filter { inside($0.range) && seen.insert(ObjectIdentifier($0.thread)).inserted }.map { ($0.range, $0.thread) }
        let edits = Tracking.changes(in: editor.store).filter(inside)
        let v = Visible(editor.store)
        let holes = Self.holes.matches(in: v.text as String, range: NSRange(location: 0, length: v.text.length))
            .map { (v.range($0.range.location, NSMaxRange($0.range)), v.text.substring(with: $0.range)) }.filter { inside($0.0) }
        return (notes, edits, holes)
    }

    func updateSendBar() {
        let (notes, edits, holes) = sendList()
        func n(_ c: Int, _ what: String, _ more: String = "") -> [String] { c > 0 ? ["\(c) \(what)\(c == 1 ? "" : "s")\(more)"] : [] }
        var found = n(notes.count, "open comment") + n(edits.count, "tracked change", " (the copy has the new text)")
        for (_, t) in holes { let q = "“\(Ask.short(t, 24))”"; if !found.contains(q) { found.append(q) } }
        sendBar.isHidden = found.isEmpty
        sendText.stringValue = found.prefix(5).joined(separator: ", ") + (found.count > 5 ? "…" : "")
    }

    /// Show goes to each place in turn: a comment opens in the side bar, a change or an empty place is selected.
    @objc func sendShow(_ sender: Any?) {
        let l = sendList()
        let list: [(NSRange, CommentThread?)] = l.notes.map { ($0.0, $0.1) } + l.edits.map { ($0, nil) } + l.holes.map { ($0.0, nil) }
        guard !list.isEmpty else { return }
        let (r, thread) = list[sendNext % list.count]
        sendNext += 1
        window.makeFirstResponder(editor)
        if let thread {
            if !(sidebarOpen && sidebar.tab == .comments) { showSidebar(.comments) }
            showThread(thread, at: r)
        } else {
            editor.setSelectedRange(r)
            intoView(r)
        }
    }

    @objc func sendClose(_ sender: Any?) { sendBar.isHidden = true }

    /// The part that you copied moves with the text when you edit (the check runs again on each change).
    func shiftSendPart() {
        let s = editor.store
        guard let p = sendPart, s.editedMask.contains(.editedCharacters) else { return }
        let e = s.editedRange, d = s.changeInLength, oldEnd = NSMaxRange(e) - d
        if oldEnd <= p.location { sendPart = NSRange(location: p.location + d, length: p.length) }
        else if e.location < NSMaxRange(p) { sendPart = NSRange(location: min(p.location, e.location), length: max(0, NSMaxRange(p) + d - min(p.location, e.location))) }
    }

    // MARK: the clean page: Export HTML and Print, with no comments

    func page() -> (title: String, html: String) {
        let md = cleanText(), ns = md as NSString
        let m = try! NSRegularExpression(pattern: #"^#\s+(.+)$"#, options: .anchorsMatchLines).firstMatch(in: md, range: NSRange(location: 0, length: ns.length))
        let title = (m.map { ns.substring(with: $0.range(at: 1)) } ?? url?.deletingPathExtension().lastPathComponent ?? "Redline").trimmingCharacters(in: .whitespacesAndNewlines)
        let html =
            """
            <!DOCTYPE html>
            <html lang="en">
            <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>\(title.replacingOccurrences(of: "<", with: "&lt;"))</title>
            <style>
              body { max-width: 680px; margin: 10vh auto; padding: 0 1.5rem; font: 19px/1.65 Charter, "Iowan Old Style", Georgia, serif; color: #222; background: #fff; }
              h1, h2, h3, h4 { line-height: 1.25; margin: 2em 0 .6em; } h1 { font-size: 2em; margin-top: 0; }
              code, pre { font: .85em ui-monospace, Menlo, monospace; background: #f3f3f1; border-radius: 4px; }
              code { padding: .1em .3em; } pre { padding: 1em; overflow: auto; } pre code { padding: 0; background: none; font-size: 1em; }
              blockquote { margin: 1.2em 0; padding-left: 1em; border-left: 3px solid #ddd; color: #555; }
              img { max-width: 100%; } a { color: #1a6fb3; } hr { border: 0; border-top: 1px solid #ddd; margin: 2.5em 0; }
              @media (prefers-color-scheme: dark) { body { color: #ddd; background: #1b1b1b; } code, pre { background: #2a2a28; } blockquote { color: #aaa; border-color: #444; } a { color: #6cb6ff; } hr { border-color: #444; } }
              @media print { body { max-width: none; margin: 0; padding: 0; font-size: 11.5pt; } h1, h2, h3, h4 { break-after: avoid; } tr, blockquote, pre, li { break-inside: avoid; } a { color: inherit; } }
            </style>
            </head>
            <body>
            \(Markdown.html(md))
            </body>
            </html>

            """
        return (title, html)
    }

    @objc func exportHTML(_ sender: Any?) {
        guard let url else { return }
        let p = NSSavePanel()
        p.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + ".html"
        p.directoryURL = url.deletingLastPathComponent()
        p.allowedContentTypes = [.html]
        if p.runModal() == .OK, let to = p.url { export(to: to) }
    }

    func export(to u: URL) {
        do {
            try Data(page().html.utf8).write(to: u, options: .atomic)
            say("Exported " + u.lastPathComponent)
            sendCheck(nil)
        } catch { say("Export failed: \(error.localizedDescription)", loud: true) }
    }

    /// The print window of macOS can also save a PDF. pdf: a test saves the PDF there, with no window.
    @objc func printPage(_ sender: Any?) { printPage(pdf: nil) }

    func printPage(pdf: String?) {
        guard url != nil else { return }
        sendCheck(nil)
        let p = page()
        printer = PagePrinter(p.html, title: p.title, window: window, pdf: pdf) { [weak self] in self?.printer = nil }
    }
}

/// Prints the clean page (the same HTML as the export) with WebKit, which lays out HTML and CSS for print as a browser does.
final class PagePrinter: NSObject, WKNavigationDelegate {
    private let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 595, height: 842))
    private let title: String, pdf: String?, done: () -> Void
    private weak var window: NSWindow?

    init(_ html: String, title: String, window: NSWindow?, pdf: String?, done: @escaping () -> Void) {
        (self.title, self.window, self.pdf, self.done) = (title, window, pdf, done)
        super.init()
        web.navigationDelegate = self
        web.appearance = NSAppearance(named: .aqua)  // black on white, also in the dark theme
        web.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (64, 64, 72, 72)
        if let pdf {
            info.jobDisposition = .save
            info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = URL(fileURLWithPath: pdf)
        }
        let op = web.printOperation(with: info)
        op.view?.frame = web.bounds
        op.jobTitle = title
        op.showsPrintPanel = pdf == nil
        op.showsProgressPanel = pdf == nil
        guard let window else { return done() }
        op.runModal(for: window, delegate: self, didRun: #selector(finished(_:success:contextInfo:)), contextInfo: nil)
    }

    @objc func finished(_ op: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) { done() }
}
