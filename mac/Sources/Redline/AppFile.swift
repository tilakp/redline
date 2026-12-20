import AppKit

/// The file: New from Clipboard (⇧⌘N), Rename or Move, Past Versions, Compare with Another Version, Paste Edits (⌥⇧⌘V),
/// and a file that another app moved or deleted.
extension AppController {
    // MARK: new drafts

    /// Makes a file in the drafts folder ("2026-12-19 name.md") and opens it. An empty file with that name is used again.
    @discardableResult
    func openNew(_ name: String, _ text: String) -> Bool {
        guard let dir = draftsFolder(ask: true) else { return false }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let base = "\(f.string(from: Date())) \(name)"
        var u = dir.appendingPathComponent(base + ".md"), i = 2
        while let t = try? String(contentsOf: u, encoding: .utf8), !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            u = dir.appendingPathComponent("\(base) \(i).md")
            i += 1
        }
        do { try Self.write(text, to: u) } catch { say("Cannot make the file: \(error.localizedDescription)", loud: true); return false }
        if u != url { Store.forget(u) }  // the chat and the review state of an old file with this name
        open(u)
        return url == u
    }

    /// A new draft with the text that someone sent you. Rich text (Mail, Word, a web page) becomes Markdown.
    @objc func newFromClipboard(_ sender: Any?) {
        let text = clipboardText().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return say("The clipboard has no text.") }
        let first = text.components(separatedBy: "\n")[0].replacing(#"[^\p{L}\p{N}\s-]"#, with: " ")
        let words = first.split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: "-").lowercased()
        if openNew(words.isEmpty ? "pasted" : words, text + "\n") { say("New draft from the clipboard") }
    }

    /// The text on the clipboard, with "\n" for each new line.
    func clipboardText() -> String {
        (Markdown.fromPaste(board.string(forType: .html)) ?? board.string(forType: .string) ?? "").replacing(#"\r\n?"#, with: "\n")
    }

    // MARK: rename or move: the comments (in the file), the chat and the past versions (git follows the file) stay

    @objc func renameOrMove(_ sender: Any?) {
        guard let from = url else { return }
        guard mode == .write, !busy else { return say(mode == .write ? "Claude is still working. Press ⌘. to stop." : "Finish the review first.") }
        let p = NSSavePanel()
        p.directoryURL = from.deletingLastPathComponent()
        p.nameFieldStringValue = from.lastPathComponent
        p.prompt = "Move"
        if p.runModal() == .OK, let to = p.url, to != from { move(to: to) }
    }

    func move(to: URL) {
        guard let from = url else { return }
        save()
        let sel = editor.selectedRange(), y = scroll.contentView.bounds.origin.y
        do {
            if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.trashItem(at: to, resultingItemURL: nil) }  // the panel asked
            try FileManager.default.moveItem(at: from, to: to)
        } catch { return say("Move failed: \(error.localizedDescription)", loud: true) }
        Store.move(from, to)
        open(to)
        editor.setSelectedRange(NSRange(location: min(sel.location, editor.store.length), length: 0))
        smooth.go(to: y, animated: false)
    }

    // MARK: past versions (git) and other versions: their differences become tracked changes

    @objc func pastVersions(_ sender: Any?) {
        guard let url else { return }
        guard mode == .write else { return say("Finish the review first.") }
        let args = ["-c", "core.quotepath=off", "log", "--follow", "--name-only", "--format=%x01%h%x09%ad%x09%s", "--date=format:%Y-%m-%d %H:%M",
                    "-n", "200", "--", url.lastPathComponent]
        Run.process(["/usr/bin/git"] + args, in: url.deletingLastPathComponent()) { [weak self] r in
            guard let self else { return }
            guard case .success(let log) = r else { return self.say("No past versions: this folder is not a git repo.") }
            // each version: hash, date, message, and the name of the file at that time
            let rows = log.components(separatedBy: "\u{1}").dropFirst().compactMap { l -> Picker.Row? in
                let head = l.components(separatedBy: "\n")[0].components(separatedBy: "\t")
                guard head.count >= 3, let name = l.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").last else { return nil }
                let version = "\(head[0]):\(name)"
                return Picker.Row(title: head[2...].joined(separator: "\t"), info: head[1]) { [weak self] in self?.compare(withVersion: version) }
            }
            if rows.isEmpty { return self.say("No past versions of this file yet.") }
            let p = Picker(title: "Past versions", note: "Pick a version to see how it differs from today's text, as tracked changes. "
                           + "Accept all to restore it; Reject all to keep today's text.", rows: rows)
            self.picker = p
            p.open(in: self.window)
        }
    }

    func compare(withVersion version: String) {
        guard let url, mode == .write else { return }
        guard Tracking.changes(in: editor.store).isEmpty else { return say("Accept or reject the tracked changes first.") }
        Run.process(["/usr/bin/git", "show", version], in: url.deletingLastPathComponent()) { [weak self] r in
            guard let self else { return }
            guard case .success(let old) = r else { return self.say("Cannot read that version.", loud: true) }
            self.applyCompare(Format.splitLog(old).body)
            if !Tracking.changes(in: self.editor.store).isEmpty { self.say("Accept all to restore that version. Reject all to keep today's text.") }
        }
    }

    @objc func compareVersions(_ sender: Any?) {
        guard url != nil else { return }
        guard mode == .write else { return say("Finish the review first.") }
        guard Tracking.changes(in: editor.store).isEmpty else { return say("Accept or reject the tracked changes first, then compare.") }
        let d = Dialog(title: "Compare with another version",
                       note: "Paste the other version, or open its file. Its differences show as tracked changes in your document.")
        let box = WordsBox("", placeholder: "Paste the other version here", height: 220)
        box.text.markdownPaste = true
        d.add(box.scroll)
        let openFile = Toggle(title: "Open file…") { [weak box] _ in
            let p = NSOpenPanel()
            p.allowedContentTypes = [.plainText]
            if p.runModal() == .OK, let u = p.url, let t = try? String(contentsOf: u, encoding: .utf8) { box?.text.string = t }
        }
        openFile.button.bezelStyle = .rounded  // a button like Cancel
        d.keep(openFile)
        d.buttons(main: "Compare") { [weak self] in
            let t = box.text.string
            if !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { self?.applyCompare(t) }
        }
        (d.stack.arrangedSubviews.last as? NSStackView)?.insertArrangedSubview(openFile.button, at: 0)
        dialog = d
        d.open(in: window)
        window.attachedSheet?.makeFirstResponder(box.text)
    }

    /// All of the text against another version of it.
    func applyCompare(_ other: String) {
        let mine = Format.serialize(editor.store, log: [])
        var other = other.replacing(#"\r\n?"#, with: "\n")
        if mine.hasSuffix("\n") && !other.hasSuffix("\n") { other += "\n" }
        let result = Diff.compareMarkup(mine, other)
        if result == mine { return say("No differences.") }
        editor.replace(NSRange(location: 0, length: editor.store.length), markup: result, caret: 0)
        say("Differences shown as tracked changes. Reject all to undo.")
    }

    /// Paste the version of a paragraph that someone sent you over it: only the differences become tracked changes.
    @objc func pasteEdits(_ sender: Any?) {
        guard mode == .write else { return say("Finish the review first.") }
        let sel = editor.selectedRange()
        guard sel.length > 0 else { return say("Select the text that the edited version replaces, then paste edits.") }
        guard !Tracking.changes(in: editor.store).contains(where: { NSIntersectionRange($0, sel).length > 0 }) else {
            return say("Accept or reject the tracked changes in the selection first.")
        }
        let other = clipboardText()
        guard !other.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return say("The clipboard has no text.") }
        applyRevision(sel, other)
    }

    /// Another version of a part of the text. The part is found in the marked-up text with two marks at its ends, so that
    /// a comment around it or in it stays as it is (as in the web editor).
    func applyRevision(_ r: NSRange, _ other: String) {
        let a = "\u{E000}", b = "\u{E001}", copy = NSMutableAttributedString(attributedString: editor.store)
        func mark(_ s: String, like i: Int) -> NSAttributedString {  // in the highlight of a comment, if the letter next to it is
            NSAttributedString(string: s, attributes: copy.attribute(.thread, at: i, effectiveRange: nil).map { [.thread: $0] } ?? [:])
        }
        copy.insert(mark(b, like: NSMaxRange(r) - 1), at: NSMaxRange(r))
        copy.insert(mark(a, like: r.location), at: r.location)
        let raw = Format.serialize(copy, log: []) as NSString
        let i = raw.range(of: a).location, j = raw.range(of: b).location
        guard i != NSNotFound, j != NSNotFound, i < j else { return }
        let mine = raw.substring(with: NSRange(location: i + 1, length: j - i - 1))
        let other = mine.hasSuffix("\n") ? other : other.replacing(#"\n+$"#, with: "")
        let result = Diff.compareMarkup(mine, other)
        if result == mine { return say("No differences.") }
        editor.replace(NSRange(location: 0, length: editor.store.length), markup: raw.substring(to: i) + result + raw.substring(from: j + 1), caret: r.location)
        say("Edits shown as tracked changes.")
    }

    // MARK: the file was moved or deleted: saving stops, your text stays here, and Save as… puts it in a new file

    func setMissing(_ on: Bool) {
        guard on != missing else { return }
        missing = on
        if on {
            missingBanner.show("This file was moved or deleted. Your text is kept here.")
            say("File not found", loud: true)
        } else {
            missingBanner.hide()
        }
    }

    @objc func saveAs(_ sender: Any?) {
        guard let from = url else { return }
        let p = NSSavePanel()
        p.directoryURL = from.deletingLastPathComponent()
        p.nameFieldStringValue = from.lastPathComponent
        if p.runModal() == .OK, let to = p.url { save(as: to) }
    }

    func save(as to: URL) {
        guard let from = url else { return }
        let text = Format.serialize(editor.store, log: log), sel = editor.selectedRange()
        do { try Self.write(text, to: to) } catch { return say("Cannot save: \(error.localizedDescription)", loud: true) }
        Store.move(from, to)  // the chat goes with the text
        Store.setBaseline(text, to)
        lastText = text  // nothing more for the old place
        savedText = text
        open(to)
        editor.setSelectedRange(NSRange(location: min(sel.location, editor.store.length), length: 0))
    }
}
