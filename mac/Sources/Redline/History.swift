import AppKit

struct Checkpoint: Codable {
    let title: String
    let date: Date
    let text: String

    static func list(_ url: URL) throws -> [Checkpoint] {
        let file = Store.file("history", url, "json")
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try JSONDecoder().decode([Checkpoint].self, from: Data(contentsOf: file))
    }

    func save(_ url: URL) throws {
        var items = try Self.list(url)
        items.insert(self, at: 0)
        try Store.saveJSON(items, at: Store.file("history", url, "json"))
    }
}

extension AppController {
    @objc func compareBackup(_ sender: Any?) {
        guard !busy, let url, let (mine, _) = Store.backup(url), let disk = session.lastText else { return }
        let active = session, stamp = session.revision
        let d = Dialog(title: "Compare recovery copy", note: "The saved file is above. Your version is below. A comparison opens as a separate draft with tracked edits.")
        for text in [disk, mine] {
            let box = WordsBox(Format.splitLog(text).body, placeholder: "", height: 165)
            box.text.isEditable = false
            d.add(box.scroll)
        }
        d.buttons(main: "Compare in new draft") { [weak self] in
            guard let self, self.session === active, active.revision == stamp else { return }
            let current = Format.splitLog(disk)
            let changes = Diff.compareMarkup(current.body, Format.splitLog(mine).body)
            _ = self.openNew("comparison", Format.joinLog(changes, current.log))
        }
        dialog = d
        d.open(in: window)
    }

    @objc func saveCheckpoint(_ sender: Any?) {
        guard let url, mode == .write else { return }
        let d = Dialog(title: "Save checkpoint", note: "This copy stays on this Mac. No Git repository is required.")
        let title = NSTextField()
        title.placeholderString = "Checkpoint name"
        d.add(title)
        let text = Format.serialize(editor.store, log: log)
        d.buttons(main: "Save") { [weak self] in
            let name = title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                try Checkpoint(title: name.isEmpty ? "Checkpoint" : name, date: Date(), text: text).save(url)
                self?.say("Checkpoint saved.")
            } catch { self?.say(error.localizedDescription, loud: true) }
        }
        dialog = d
        d.open(in: window)
    }

    @objc func browseHistory(_ sender: Any?) {
        guard let url else { return }
        var items: [Checkpoint]
        do { items = try Checkpoint.list(url) } catch { return say(error.localizedDescription, loud: true) }
        if let (text, date) = Store.backup(url) { items.insert(Checkpoint(title: "Unsaved version", date: date, text: text), at: 0) }
        guard !items.isEmpty else { return say("This draft has no checkpoints or recovery copies.") }
        let rows = items.map { item in
            Picker.Row(title: item.title, info: item.date.formatted() + " · " + Ask.short(item.text), text: item.text) { [weak self] in
                guard let self, self.url == url else { return }
                self.showCheckpoint(item)
            }
        }
        let p = Picker(title: "Checkpoints and recovery", note: "Preview a version before you restore it.", rows: rows, search: "Search versions")
        picker = p
        p.open(in: window)
    }

    private func showCheckpoint(_ item: Checkpoint) {
        let d = Dialog(title: item.title, note: item.date.formatted())
        let preview = WordsBox(item.text, placeholder: "", height: 280)
        preview.text.isEditable = false
        d.add(preview.scroll)
        let active = session, stamp = session.revision
        if mode == .write && Tracking.changes(in: editor.store).isEmpty {
            let compare = Toggle(title: "Compare as tracked changes") { [weak self, weak d] _ in
                d?.close()
                guard let self, self.session === active, active.revision == stamp, self.mode == .write else { return }
                self.applyCompare(Format.splitLog(item.text).body)
            }
            d.add(compare.button)
            d.keep(compare)
        }
        d.buttons(main: "Restore as copy") { [weak self] in _ = self?.openNew("restored", item.text) }
        dialog = d
        d.open(in: window)
    }
}
