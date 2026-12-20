import AppKit
import CryptoKit

extension NSAttributedString.Key {
    /// In a review: the index of the change (in the segments) and its side, "del" for the old words and "ins" for the new words.
    static let reviewSeg = NSAttributedString.Key("redline.reviewSeg")
    static let reviewSide = NSAttributedString.Key("redline.reviewSide")
    /// In a review: highlighted words, and a ✱ with the text of its comment.
    static let reviewHL = NSAttributedString.Key("redline.reviewHL")
    static let reviewPin = NSAttributedString.Key("redline.reviewPin")
    static let reviewDecided = NSAttributedString.Key("redline.reviewDecided")
    static let outside = NSAttributedString.Key("redline.outside")      // the text around a writing style: dim
}

enum Review {
    /// The words of a review as they read: the old words of a change that is not rejected, deleted text and ✱ are not part of it.
    static func readText(_ s: NSAttributedString) -> String {
        let ns = s.string as NSString
        var out = ""
        s.enumerateAttributes(in: NSRange(location: 0, length: s.length)) { a, r, _ in
            if a[.reviewPin] != nil || a[.change] as? String == "del" { return }
            if a[.reviewSide] as? String == "del", a[.reviewDecided] == nil { return }
            out += ns.substring(with: r)
        }
        return out
    }
}

/// A thread of a review, as you see it in the side bar: each comment, and if it is new.
struct ReviewThread {
    var quote: String
    var comments: [(String, Bool)]
}

/// What the app keeps for each file: the text that you last saw (the baseline). When the file on disk is not the baseline,
/// another app changed it (Claude, for example), and you review the changes.
enum Store {
    static var dir: URL = {
        if let p = ProcessInfo.processInfo.environment["REDLINE_STORE"] { return URL(fileURLWithPath: p) }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Redline")
    }()

    static func file(_ kind: String, _ url: URL, _ ext: String) -> URL {
        let key = SHA256.hash(data: Data(url.standardizedFileURL.path.utf8)).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(kind).appendingPathComponent(key + "." + ext)
    }

    static func baseline(_ url: URL) -> String? { try? String(contentsOf: file("baselines", url, "md"), encoding: .utf8) }

    @discardableResult
    static func setBaseline(_ text: String, _ url: URL) -> Bool {
        let f = file("baselines", url, "md")
        do {
            try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: f, options: .atomic)
            return true
        } catch { return false }
    }

    private static let kinds = [("baselines", "md"), ("chats", "json"), ("backups", "md"), ("reviews", "json"), ("history", "json")]

    static func hasRecovery(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: file("history", url, "json").path) ||
        FileManager.default.fileExists(atPath: file("backups", url, "md").path)
    }

    /// Copy metadata before removing anything from the original path.
    static func transfer(_ from: URL, _ to: URL, move: Bool) throws {
        let fm = FileManager.default
        guard from.standardizedFileURL != to.standardizedFileURL else { return }
        var history = try Checkpoint.list(to)
        if let (text, date) = backup(to) {
            history.append(Checkpoint(title: "Recovery before replacement", date: date, text: text))
        }
        if !history.isEmpty {
            history = try Checkpoint.list(from) + history
            try saveJSON(history, at: file("history", to, "json"))
        }
        for (kind, ext) in kinds {
            if kind == "history" && !history.isEmpty { continue }
            let a = file(kind, from, ext), b = file(kind, to, ext)
            if fm.fileExists(atPath: a.path) {
                try Data(contentsOf: a).write(to: b, options: .atomic)
            } else if fm.fileExists(atPath: b.path) {
                try fm.removeItem(at: b)
            }
        }
        if move { forget(from) }
    }

    /// A new file with the name of an old one: what the app kept for the old one goes.
    static func forget(_ url: URL) {
        for (kind, ext) in kinds { try? FileManager.default.removeItem(at: file(kind, url, ext)) }
    }
}

/// The review of changes that another app made: the old and the new words of each change. You accept or reject each one.
final class ReviewController {
    var author: String?
    var segs: [Diff.Seg]
    let current: String         // the file text that this review shows
    let log: [String]           // the log of the new text; a line goes only when its comment is in the text again
    private let baseLog: [String]
    /// Where each change starts in the text of the review, and how long it is there now.
    private var starts: [Int: Int] = [:]
    private var lengths: [Int: Int] = [:]
    /// The marks that are open where each change starts (a change can be in a highlight, for example).
    private var states: [Int: MarkState] = [:]

    struct MarkState { var hl = false, ins = false, del = false, words = false }

    init(baseline: String, current: String) {
        let b = Format.splitLog(baseline), c = Format.splitLog(current)
        segs = Diff.segments(b.body, c.body)
        log = c.log
        baseLog = b.log
        self.current = current
    }

    /// The file changed again during the review: a change that is still there (the same old and new words) keeps your decision.
    func keepDecisions(of old: ReviewController) {
        var decided: [Int: Diff.Seg] = [:]
        var offset = 0
        for seg in old.segs {
            if seg.d != nil { decided[offset] = seg }
            offset += (seg.eq ?? seg.del).utf16.count
        }
        offset = 0
        for i in segs.indices {
            let seg = segs[i]
            if seg.isChange, let previous = decided[offset], previous.del == seg.del, previous.ins == seg.ins {
                segs[i].d = previous.d
            }
            offset += (seg.eq ?? seg.del).utf16.count
        }
    }

    var changeCount: Int { segs.filter(\.isChange).count }
    var undecided: Int { segs.filter { $0.isChange && $0.d == nil }.count }

    /// The text of the file with the decisions. Undecided changes keep the new words, as in the web editor.
    func result(all: Diff.Decision? = nil) -> String {
        let body = Diff.result(segs, all: all)
        return Format.joinLog(body, Format.withoutOpen(log, body: body))
    }

    /// The log with the decisions: you rejected the change that resolved a comment, so the comment is open again, not resolved.
    func keptLog(all: Diff.Decision? = nil) -> [String] { Format.withoutOpen(log, body: Diff.result(segs, all: all)) }

    /// The words above the review: "Claude made 3 changes · resolved 1 comment · 2 undecided".
    var summary: String {
        let n = changeCount, left = undecided, resolved = keptLog().filter { !baseLog.contains($0) }.count
        var s = (author.map { "\($0) made " } ?? "External edits · ") + "\(n) change\(n == 1 ? "" : "s")"
        if resolved > 0 { s += " · resolved \(resolved) comment\(resolved == 1 ? "" : "s")" }
        if left < n { s += " · \(left) undecided" }
        return s
    }

    // MARK: the text of the review

    /// All the text, as you read it in the review: the marks are attributes, as in the editor.
    func render() -> NSMutableAttributedString {
        let out = NSMutableAttributedString()
        var st = MarkState()
        for (i, s) in segs.enumerated() {
            if let eq = s.eq { emit(eq, &st, inChange: false, to: out); continue }
            starts[i] = out.length
            states[i] = st
            let part = renderChange(i, st)
            out.append(part.text)
            lengths[i] = part.text.length
            st = part.after
        }
        return out
    }

    private func renderChange(_ i: Int, _ st: MarkState) -> (text: NSMutableAttributedString, after: MarkState) {
        let s = segs[i], out = NSMutableAttributedString()
        var a = st
        // a decided change shows only the words that stay, with a thin line under them
        let decided: [NSAttributedString.Key: Any] = s.d == nil ? [:] : [.reviewDecided: true]
        if s.d != .accept {
            let del = NSMutableAttributedString()
            emit(s.del, &a, inChange: true, to: del)
            del.addAttributes([.reviewSeg: i, .reviewSide: "del"].merging(decided) { a, _ in a }, range: NSRange(location: 0, length: del.length))
            out.append(del)
        }
        var b = st
        let ins = NSMutableAttributedString()
        emit(s.ins, &b, inChange: true, to: ins)
        if s.d != .reject {
            ins.addAttributes([.reviewSeg: i, .reviewSide: "ins"].merging(decided) { a, _ in a }, range: NSRange(location: 0, length: ins.length))
            out.append(ins)
        }
        return (out, b)
    }

    private static let markup = try! NSRegularExpression(pattern: #"\{>>[\s\S]*?<<\}|\{==|==\}|\{\+\+|\+\+\}|\{--|--\}"#)

    /// Text with CriticMarkup to attributes. The comments of highlighted words are in the side bar; a ✱ shows a comment
    /// at a point, or a comment in a change.
    private func emit(_ text: String, _ st: inout MarkState, inChange: Bool, to out: NSMutableAttributedString) {
        let ns = text as NSString
        var i = 0
        func words(_ r: NSRange) {
            guard r.length > 0 else { return }
            st.words = false
            var a: [NSAttributedString.Key: Any] = [:]
            if st.hl { a[.reviewHL] = true }
            if st.ins { a[.change] = "ins" } else if st.del { a[.change] = "del" }
            out.append(NSAttributedString(string: ns.substring(with: r), attributes: a))
        }
        for m in Self.markup.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            words(NSRange(location: i, length: m.range.location - i))
            i = NSMaxRange(m.range)
            let p = ns.substring(with: m.range)
            switch p {
            case "{==": st.hl = true; st.words = false
            case "==}": st.hl = false; st.words = true
            case "{++": st.ins = true; st.words = false
            case "++}": st.ins = false; st.words = false
            case "{--": st.del = true; st.words = false
            case "--}": st.del = false; st.words = false
            default:
                if !st.words || inChange {
                    out.append(NSAttributedString(string: Format.pin, attributes: [.reviewPin: String(p.dropFirst(3).dropLast(3))]))
                }
            }
        }
        words(NSRange(location: i, length: ns.length - i))
    }

    /// A decision changes the text of one change: the words that go away are not shown.
    /// A second click on the same decision makes the change undecided again.
    func decide(_ i: Int, _ d: Diff.Decision?, in store: NSTextStorage, base: [NSAttributedString.Key: Any]) {
        guard segs.indices.contains(i), segs[i].isChange, let start = starts[i], let len = lengths[i], let st = states[i] else { return }
        segs[i].d = d
        let part = renderChange(i, st).text
        part.addAttributes(base, range: NSRange(location: 0, length: part.length))
        store.replaceCharacters(in: NSRange(location: start, length: len), with: part)
        let delta = part.length - len
        lengths[i] = part.length
        for (k, v) in starts where k > i { starts[k] = v + delta }
    }

    /// The range of a change in the text of the review.
    func range(of i: Int) -> NSRange? {
        guard let s = starts[i], let l = lengths[i] else { return nil }
        return NSRange(location: s, length: l)
    }

    /// The change at a character of the review text.
    func change(at index: Int, in store: NSTextStorage) -> Int? {
        guard index >= 0, index < store.length else { return nil }
        return store.attribute(.reviewSeg, at: index, effectiveRange: nil) as? Int
    }

    /// The changes in the order of the text.
    var changeIndexes: [Int] { segs.indices.filter { segs[$0].isChange } }

    // MARK: comments

    /// The comments of the text that Done keeps. A comment that is not in your text is new.
    func threads() -> [ReviewThread] {
        var was = Format.threads(segs.map { $0.eq ?? $0.del }.joined()).flatMap(\.comments)
        return Format.threads(Diff.result(segs)).map { q, cs in
            ReviewThread(quote: q, comments: cs.map { c in
                if let i = was.firstIndex(of: c) { was.remove(at: i); return (c, false) }
                return (c, true)
            })
        }
    }
}

/// The small box over a change: why Claude made it, and Accept and Reject.
final class ChangePopup: NSView {
    private let why = NSTextField(wrappingLabelWithString: "")
    let accept = NSButton(title: "✓ Accept", target: nil, action: nil)
    let reject = NSButton(title: "✕ Reject", target: nil, action: nil)
    var onAccept: () -> Void = {}
    var onReject: () -> Void = {}
    var inside: (Bool) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        why.preferredMaxLayoutWidth = 264
        why.isSelectable = false
        for b in [accept, reject] {
            b.isBordered = false
            b.font = .systemFont(ofSize: 12)
            b.target = self
        }
        accept.action = #selector(acceptClicked)
        reject.action = #selector(rejectClicked)
        let buttons = NSStackView(views: [accept, reject])
        buttons.spacing = 4
        let stack = NSStackView(views: [why, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 5, left: 8, bottom: 5, right: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            why.widthAnchor.constraint(lessThanOrEqualToConstant: 264),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    @objc private func acceptClicked() { onAccept() }
    @objc private func rejectClicked() { onReject() }

    /// The reason (none: no line for it), and which decision is made already (it shows in the accent color).
    var reason: String { why.isHidden ? "" : why.stringValue }

    func set(why text: String?, font: NSFont, decision: Diff.Decision?) {
        why.stringValue = text ?? ""
        why.font = font
        why.textColor = Look.text
        why.isHidden = (text ?? "").isEmpty
        accept.contentTintColor = decision == .accept ? Look.accent : Look.dim
        reject.contentTintColor = decision == .reject ? Look.accent : Look.dim
        layoutSubtreeIfNeeded()
        setFrameSize(fittingSize)
    }

    override func updateLayer() {
        layer?.backgroundColor = Look.note.cgColor
        layer?.borderColor = Look.line.cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { inside(true) }
    override func mouseExited(with event: NSEvent) { inside(false) }
}
