import AppKit

/// The file: New from Clipboard (⇧⌘N), Rename or Move, Past Versions, Compare with Another Version, Paste Edits (⌥⇧⌘V),
/// and a file that another app moved or deleted.
extension AppController {
    // MARK: new drafts

    /// Makes a file in the drafts folder ("2026-12-19 name.md") and opens it.
    @discardableResult
    func openNew(_ name: String, _ text: String) -> Bool {
        guard save() == .ready, let dir = draftsFolder(ask: true) else { return false }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let base = "\(f.string(from: Date())) \(name)"
        var u = dir.appendingPathComponent(base + ".md"), i = 2
        while true {
            do {
                if u == url || Store.hasRecovery(u) {
                    u = dir.appendingPathComponent("\(base) \(i).md")
                    i += 1
                    continue
                }
                try Data(text.utf8).write(to: u, options: .withoutOverwriting)
                break
            } catch CocoaError.fileWriteFileExists {
                u = dir.appendingPathComponent("\(base) \(i).md")
                i += 1
            } catch {
                say("Cannot make the file: \(error.localizedDescription)", loud: true)
                return false
            }
        }
        Store.forget(u)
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
        guard save() == .ready else { return }
        let sel = editor.selectedRange(), y = scroll.contentView.bounds.origin.y
        do {
            if FileManager.default.fileExists(atPath: to.path) {
                _ = try FileManager.default.replaceItemAt(to, withItemAt: from)
            } else {
                try FileManager.default.moveItem(at: from, to: to)
            }
        } catch { return say("Move failed: \(error.localizedDescription)", loud: true) }
        if pinned.contains(from.path) {
            defaults.set(Array(pinned.subtracting([from.path]).union([to.path])), forKey: "pinnedDrafts")
        }
        do { try Store.transfer(from, to, move: true); open(to) }
        catch {
            open(to)
            say("Moved the file. Its history remains at the original path.", loud: true)
        }
        editor.setSelectedRange(NSRange(location: min(sel.location, editor.store.length), length: 0))
        smooth.go(to: y, animated: false)
    }

    // MARK: past versions (git) and other versions: their differences become tracked changes

    @objc func pastVersions(_ sender: Any?) {
        guard let url else { return }
        guard mode == .write else { return say("Finish the review first.") }
        let active = session
        let args = ["-c", "core.quotepath=off", "log", "--follow", "--name-only", "--format=%x01%h%x09%ad%x09%s", "--date=format:%Y-%m-%d %H:%M",
                    "-n", "200", "--", url.lastPathComponent]
        Run.process(["/usr/bin/git"] + args, in: url.deletingLastPathComponent()) { [weak self] r in
            guard let self, self.session === active else { return }
            guard case .success(let log) = r else { return self.say("No past versions: this folder is not a git repo.") }
            // each version: hash, date, message, and the name of the file at that time
            let rows = log.components(separatedBy: "\u{1}").dropFirst().compactMap { l -> Picker.Row? in
                let head = l.components(separatedBy: "\n")[0].components(separatedBy: "\t")
                guard head.count >= 3, let name = l.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").last else { return nil }
                let version = "\(head[0]):\(name)"
                return Picker.Row(title: head[2...].joined(separator: "\t"), info: head[1]) { [weak self] in if self?.session === active { self?.compare(withVersion: version) } }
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
        let active = session, revision = session.revision
        Run.process(["/usr/bin/git", "show", version], in: url.deletingLastPathComponent()) { [weak self] r in
            guard let self else { return }
            guard self.session === active, active.revision == revision, self.mode == .write, !self.busy else {
                return self.say("The draft changed. Select a version again.")
            }
            guard case .success(let old) = r else { return self.say("Cannot read that version.", loud: true) }
            self.applyCompare(Format.splitLog(old).body)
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
        guard mode == .write, !busy, editor.isEditable, Tracking.changes(in: editor.store).isEmpty else { return say("Finish the current edits before comparing.") }
        let active = session, stamp = session.revision
        DispatchQueue.global(qos: .userInitiated).async { [weak self, other] in
            let result = Diff.compareMarkup(mine, other)
            DispatchQueue.main.async {
                guard let self, self.session === active, self.mode == .write, active.revision == stamp,
                      self.editor.isEditable, !self.busy else { return }
                if result == mine { return self.say("No differences.") }
                self.editor.replace(NSRange(location: 0, length: self.editor.store.length), markup: result, caret: 0)
                self.say("Differences shown as tracked changes. Reject all to undo.")
            }
        }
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

    func applyRevision(_ r: NSRange, _ other: String) {
        applyRevision(r, other, done: "Edits shown as tracked changes.", none: "No differences.")
    }

    // MARK: the file was moved or deleted: saving stops, your text stays here, and Save as… puts it in a new file

    func setMissing(_ on: Bool) {
        guard on != session.missing else { return }
        session.missing = on
        updateFileStatus()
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
        guard let from = url, mode == .write, !busy else { return }
        let text = Format.serialize(editor.store, log: log), sel = editor.selectedRange()
        do { try Store.write(text, to: to) } catch { return say("Cannot save: \(error.localizedDescription)", loud: true) }
        do { try Store.transfer(from, to, move: false) }
        catch { return say("Saved a copy. Cannot copy the history: \(error.localizedDescription)", loud: true) }
        guard Store.setBaseline(text, to) else { return say("Saved a copy. Cannot save its review baseline.", loud: true) }
        session.lastText = text  // nothing more for the old place
        session.savedText = text
        if to == from {
            session.lastDate = Self.date(to)
            setMissing(false)
            setBaseline(text)
            window.isDocumentEdited = false
            updateFileStatus()
        } else { open(to) }
        editor.setSelectedRange(NSRange(location: min(sel.location, editor.store.length), length: 0))
    }
}
