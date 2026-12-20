import AppKit
import CryptoKit

extension Diff.Seg {
    var status: String { d == .accept ? "Accepted" : d == .reject ? "Rejected" : "Undecided" }
}

extension Store {
    static func clearReview(_ url: URL) {
        try? FileManager.default.removeItem(at: file("reviews", url, "json"))
    }

    static func saveJSON<T: Encodable>(_ value: T, at file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: file, options: .atomic)
    }
}

extension ReviewController {
    private struct Decisions: Codable {
        let base: Data
        let revision: Data
        let choices: [Int: String]
    }

    private func fingerprint(_ text: String) -> Data { Data(SHA256.hash(data: Data(text.utf8))) }

    func saveDecisions(_ url: URL, base: String) throws {
        var choices: [Int: String] = [:]
        for i in changeIndexes { choices[i] = segs[i].d?.rawValue }
        if choices.isEmpty { return Store.clearReview(url) }
        let state = Decisions(base: fingerprint(base), revision: fingerprint(current), choices: choices)
        try Store.saveJSON(state, at: Store.file("reviews", url, "json"))
    }

    func resumeDecisions(_ url: URL, base: String) {
        guard let data = try? Data(contentsOf: Store.file("reviews", url, "json")),
              let state = try? JSONDecoder().decode(Decisions.self, from: data),
              state.base == fingerprint(base), state.revision == fingerprint(current) else { return }
        for i in changeIndexes { segs[i].d = state.choices[i].flatMap(Diff.Decision.init) }
    }
}

extension AppController {
    func announce(_ text: String) {
        NSAccessibility.post(element: window!, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    @objc func nextUndecided(_ sender: Any?) {
        guard let r = review else { return }
        let pending = r.changeIndexes.filter { r.segs[$0].d == nil }
        guard let i = pending.first(where: { $0 > (navIndex ?? -1) }) ?? pending.first else { return say("All changes have a decision.") }
        focusChange(i)
    }

    @objc func acceptParagraph(_ sender: Any?) {
        guard let r = review, let index = navIndex, let range = r.range(of: index) else { return say("Select a change first.") }
        let paragraph = (editor.string as NSString).paragraphRange(for: NSRange(location: range.location, length: 0))
        let changes = r.changeIndexes.filter { i in
            guard r.segs[i].d == nil, let part = r.range(of: i) else { return false }
            return NSLocationInRange(part.location, paragraph) && NSMaxRange(part) <= NSMaxRange(paragraph)
        }
        for i in changes { r.decide(i, .accept, in: editor.store, base: editor.base) }
        session.revision += 1
        editor.paint()
        updateReviewBar()
        renderComments()
        nextUndecided(nil)
    }

    @objc func reviewList(_ sender: Any?) {
        guard let r = review else { return }
        var heading = ""
        var rows: [Picker.Row] = []
        for (i, seg) in r.segs.enumerated() {
            if let same = seg.eq {
                for line in same.split(separator: "\n") where line.hasPrefix("#") { heading = String(line) }
                continue
            }
            let kind = (seg.del + seg.ins).contains("{>>") ? "Comment" : "Text"
            let title = Ask.short(seg.del, 35) + " → " + Ask.short(seg.ins, 35)
            let info = [seg.status, kind, heading].filter { !$0.isEmpty }.joined(separator: " · ")
            rows.append(Picker.Row(title: title, info: info, text: info + " " + seg.del + " " + seg.ins) { [weak self] in
                guard self?.review === r else { return }
                self?.focusChange(i)
            })
        }
        let p = Picker(title: "Review changes", note: "Filter by heading, text, comment or decision.", rows: rows, search: "Undecided")
        picker = p
        p.open(in: window)
    }
}
