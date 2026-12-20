import AppKit

extension NSAttributedString.Key {
    /// A tracked change: "ins" for new text, "del" for deleted text.
    static let change = NSAttributedString.Key("redline.change")
    /// The comments on highlighted text. All characters of one highlight have the same CommentThread object.
    static let thread = NSAttributedString.Key("redline.thread")
    /// The comments at one point. The character is a ✱.
    static let pin = NSAttributedString.Key("redline.pin")
}

/// The comments of one highlight or one ✱, in order. Comments that start with "Claude:" are Claude's.
final class CommentThread: NSObject {
    var comments: [String]
    init(_ comments: [String]) { self.comments = comments }
}

/// The file format: Markdown with CriticMarkup marks, and the log of resolved comments at the end.
/// It is the format of the web editor (splitDoc, joinDoc, renderEditor and serialize in index.html):
/// a file must not change when one of the two editors opens it and saves it.
enum Format {
    static let pin = "\u{2731}"  // ✱

    private static func re(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: o)
    }
    /// The words of a highlight do not go across "==}": a highlight with no comment stays text.
    static let comments = re(#"\{==((?:(?!==\})[\s\S])*?)==\}((?:\{>>[\s\S]*?<<\})+)|((?:\{>>[\s\S]*?<<\})+)"#)
    static let oneComment = re(#"\{>>([\s\S]*?)<<\}"#)
    static let changes = re(#"\{\+\+([\s\S]*?)\+\+\}|\{--([\s\S]*?)--\}"#)
    /// The last log block (a text can show one as an example), with "\n" or "\r\n" line ends.
    static let log = re(#"(?:\n*<!-- resolved-comments\n|(?:\r\n)*<!-- resolved-comments\r\n)((?:(?!<!-- resolved-comments\r?\n)[\s\S])*?)-->\s*$"#)

    /// The text before the log, and the log lines: one JSON object each, as they are in the file.
    static func splitLog(_ raw: String) -> (body: String, log: [String]) {
        let ns = raw as NSString
        guard let m = log.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)) else { return (raw, []) }
        let lines = ns.substring(with: m.range(at: 1)).components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return (ns.substring(to: m.range.location) + "\n", lines)
    }

    static func joinLog(_ body: String, _ log: [String]) -> String {
        if log.isEmpty { return body }
        // the newlines at the end become one ("\r" stays, as in the web editor)
        var units = Array(body.utf16)
        while units.last == 10 { units.removeLast() }
        return String(utf16CodeUnits: units, count: units.count) + "\n\n<!-- resolved-comments\n" + log.joined(separator: "\n") + "\n-->\n"
    }

    /// The text with its marks as attributes: .change, .thread and .pin. The editor adds the font and the colors.
    static func parse(_ raw: String) -> (text: NSMutableAttributedString, log: [String]) {
        let (body, log) = splitLog(raw)
        let ns = body as NSString
        let out = NSMutableAttributedString()
        var i = 0
        for m in comments.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > i { appendTracked(ns.substring(with: NSRange(location: i, length: m.range.location - i)), [:], to: out) }
            if m.range(at: 1).location != NSNotFound {
                let thread = CommentThread(commentList(ns.substring(with: m.range(at: 2))))
                let quote = ns.substring(with: m.range(at: 1))
                // a highlight of no text keeps its comments at that point (the web editor loses them)
                if quote.isEmpty { out.append(pinText(thread)) } else { appendTracked(quote, [.thread: thread], to: out) }
            } else {
                out.append(pinText(CommentThread(commentList(ns.substring(with: m.range(at: 3))))))
            }
            i = NSMaxRange(m.range)
        }
        if i < ns.length { appendTracked(ns.substring(from: i), [:], to: out) }
        return (out, log)
    }

    static func pinText(_ thread: CommentThread) -> NSAttributedString { NSAttributedString(string: pin, attributes: [.pin: thread]) }

    /// Raw text as it reads: no comments, and tracked changes accepted (plain() in the web editor).
    static func plain(_ raw: String) -> String {
        let ns = NSMutableString(string: raw)
        comments.replaceMatches(in: ns, range: NSRange(location: 0, length: ns.length), withTemplate: "$1")
        changes.replaceMatches(in: ns, range: NSRange(location: 0, length: ns.length), withTemplate: "$1")
        return ns as String
    }

    /// The comment threads of a raw text: the commented words as they read ("" for a comment at a point), and the comments.
    static func threads(_ text: String) -> [(quote: String, comments: [String])] {
        let ns = text as NSString
        return comments.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            let quote = m.range(at: 1).location != NSNotFound ? plain(ns.substring(with: m.range(at: 1))) : ""
            let list = m.range(at: 2).location != NSNotFound ? m.range(at: 2) : m.range(at: 3)
            return (quote, commentList(ns.substring(with: list)))
        }
    }

    /// The log without the lines of comments that are open in the text (body): you rejected the change that resolved one,
    /// so that its thread does not show two times. A line is of an open comment when the words and the first comment are the same.
    static func withoutOpen(_ log: [String], body: String) -> [String] {
        let trim = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let open = threads(body).compactMap { t in t.comments.first.map { (trim(t.quote), trim($0)) } }
        guard !open.isEmpty else { return log }
        return log.filter { line in
            let e = parseLogLine(line), quote = trim(e.quote), first = e.thread.first.map(trim)
            return !open.contains { $0.0 == quote && $0.1 == first }
        }
    }

    static func commentList(_ s: String) -> [String] {
        let ns = s as NSString
        return oneComment.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
    }

    private static func appendTracked(_ s: String, _ extra: [NSAttributedString.Key: Any], to out: NSMutableAttributedString) {
        let ns = s as NSString
        var i = 0
        func add(_ t: String, _ change: String?) {
            var a = extra
            if let change { a[.change] = change }
            out.append(NSAttributedString(string: t, attributes: a))
        }
        for m in changes.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > i { add(ns.substring(with: NSRange(location: i, length: m.range.location - i)), nil) }
            if m.range(at: 1).location != NSNotFound { add(ns.substring(with: m.range(at: 1)), "ins") }
            else { add(ns.substring(with: m.range(at: 2)), "del") }
            i = NSMaxRange(m.range)
        }
        if i < ns.length { add(ns.substring(from: i), nil) }
    }

    /// The file text: the marks written back as CriticMarkup, then the log.
    static func serialize(_ s: NSAttributedString, log: [String]) -> String {
        var out = ""
        var group: (thread: CommentThread?, range: NSRange)?  // text in one highlight, or text in none
        func flush() {
            guard let g = group else { return }
            let inner = tracked(s, g.range)
            if let t = g.thread { out += "{==" + inner + "==}" + commentText(t.comments) } else { out += inner }
            group = nil
        }
        s.enumerateAttributes(in: NSRange(location: 0, length: s.length)) { a, r, _ in
            if let p = a[.pin] as? CommentThread {
                flush()
                for _ in 0..<r.length { out += commentText(p.comments) }
                return
            }
            let t = a[.thread] as? CommentThread
            if let g = group, g.thread === t, NSMaxRange(g.range) == r.location { group?.range.length += r.length }
            else { flush(); group = (t, r) }
        }
        flush()
        return joinLog(out, log)
    }

    /// A comment cannot hold its own end mark: "<<}" in its words is written as "<< }".
    static func commentText(_ cs: [String]) -> String { cs.map { "{>>" + $0.replacingOccurrences(of: "<<}", with: "<< }") + "<<}" }.joined() }

    // MARK: the log of resolved comments

    struct Resolved {
        var quote = "", thread: [String] = [], by = "?", date = ""
    }

    /// One line of the log: a JSON object, as JSON.stringify makes it in the web editor (same key order, same escapes).
    static func logLine(_ e: Resolved) -> String {
        "{\"quote\":\(json(e.quote)),\"thread\":[\(e.thread.map(json).joined(separator: ","))],\"by\":\(json(e.by)),\"date\":\(json(e.date))}"
            .replacingOccurrences(of: "-->", with: "--\\u003e")  // the line must not end the HTML comment
    }

    static func parseLogLine(_ line: String) -> Resolved {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else {
            return Resolved(quote: "", thread: [line], by: "?", date: "")
        }
        return Resolved(quote: o["quote"] as? String ?? "", thread: o["thread"] as? [String] ?? [],
                        by: o["by"] as? String ?? "?", date: o["date"] as? String ?? "")
    }

    /// A JSON string, as JSON.stringify writes it: only quotes, backslashes and control characters are escaped.
    static func json(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case _ where u.value < 0x20: out += String(format: "\\u%04x", u.value)
            default: out.unicodeScalars.append(u)
            }
        }
        return out + "\""
    }

    /// The date of today, as the web editor writes it: YYYY-MM-DD in local time.
    static func today() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private static func tracked(_ s: NSAttributedString, _ range: NSRange) -> String {
        var out = ""
        let ns = s.string as NSString
        s.enumerateAttribute(.change, in: range) { v, r, _ in
            let t = ns.substring(with: r)
            switch v as? String {
            case "ins": out += "{++" + t + "++}"
            case "del": out += "{--" + t + "--}"
            default: out += t
            }
        }
        return out
    }

    /// The text as it reads when all changes are accepted, with no comments.
    static func finalText(_ s: NSAttributedString) -> String { text(s, without: "del") }
    /// The text as it was before the tracked changes, with no comments.
    static func originalText(_ s: NSAttributedString) -> String { text(s, without: "ins") }

    private static func text(_ s: NSAttributedString, without kind: String) -> String {
        var out = ""
        let ns = s.string as NSString
        s.enumerateAttributes(in: NSRange(location: 0, length: s.length)) { a, r, _ in
            if a[.pin] == nil, a[.change] as? String != kind { out += ns.substring(with: r) }
        }
        return out
    }
}
