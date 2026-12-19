import AppKit

/// Track changes as functions on attributed text. The editor applies the results as one step that undo can take back.
///
/// The text keeps the original and the new text side by side: original text has no .change attribute,
/// new text has "ins", and original text that was deleted has "del". So the original is always known:
/// it is the text without the "ins" characters.
enum Tracking {
    static func kind(_ s: NSAttributedString, _ i: Int) -> String? {
        i >= 0 && i < s.length ? s.attribute(.change, at: i, effectiveRange: nil) as? String : nil
    }

    /// The tracked deletion of a range: original text stays and becomes deleted text, new text goes away,
    /// and deleted text and ✱ stay as they are.
    static func deleted(_ s: NSAttributedString, _ range: NSRange) -> NSAttributedString {
        let out = NSMutableAttributedString()
        s.enumerateAttributes(in: range) { a, r, _ in
            switch a[.change] as? String {
            case "ins": break
            case "del": out.append(s.attributedSubstring(from: r))
            default:
                let part = NSMutableAttributedString(attributedString: s.attributedSubstring(from: r))
                if a[.pin] == nil { part.addAttribute(.change, value: "del", range: NSRange(location: 0, length: part.length)) }
                out.append(part)
            }
        }
        return out
    }

    /// True when all characters of the range are new text: they can change with no record.
    static func allNew(_ s: NSAttributedString, _ range: NSRange) -> Bool {
        var all = true
        s.enumerateAttribute(.change, in: range) { v, _, stop in
            if v as? String != "ins" { all = false; stop.pointee = true }
        }
        return all
    }

    /// The deleted run that holds position i inside it (not at its edges), if there is one.
    static func deletedRun(around i: Int, in s: NSAttributedString) -> NSRange? {
        guard kind(s, i - 1) == "del", kind(s, i) == "del" else { return nil }
        return run(at: i, in: s)
    }

    /// The run of one kind of change at character i.
    static func run(at i: Int, in s: NSAttributedString) -> NSRange {
        var r = NSRange()
        _ = s.attribute(.change, at: i, longestEffectiveRange: &r, in: NSRange(location: 0, length: s.length))
        return r
    }

    /// One change: the tracked characters next to each other that hold or touch position i.
    static func change(at i: Int, in s: NSAttributedString) -> NSRange? {
        var a = i, b = i
        while kind(s, a - 1) != nil { a -= 1 }
        while kind(s, b) != nil { b += 1 }
        return a < b ? NSRange(location: a, length: b - a) : nil
    }

    /// All changes, in order. Deleted text right next to new text is one change.
    static func changes(in s: NSAttributedString) -> [NSRange] {
        var out: [NSRange] = []
        s.enumerateAttribute(.change, in: NSRange(location: 0, length: s.length)) { v, r, _ in
            guard v != nil else { return }
            if let last = out.last, NSMaxRange(last) == r.location { out[out.count - 1] = NSUnionRange(last, r) } else { out.append(r) }
        }
        return out
    }

    /// The text of a range after you accept (or reject) every change in it.
    static func decided(_ s: NSAttributedString, _ range: NSRange, accept: Bool) -> NSAttributedString {
        let out = NSMutableAttributedString()
        s.enumerateAttributes(in: range) { a, r, _ in
            guard let k = a[.change] as? String else { out.append(s.attributedSubstring(from: r)); return }
            guard (k == "ins") == accept else { return }
            let part = NSMutableAttributedString(attributedString: s.attributedSubstring(from: r))
            part.removeAttribute(.change, range: NSRange(location: 0, length: part.length))
            out.append(part)
        }
        return out
    }

    private static let token = try! NSRegularExpression(pattern: #"\s+|[\p{L}\p{N}_'’]+|\S"#)

    /// Words, spaces and signs, as UTF-16 lengths and texts.
    static func tokens(_ s: String) -> [String] {
        let ns = s as NSString
        return token.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    /// A change made smaller: deleted text next to new text.
    /// The same text on the two sides is no change, so `{--low--}{++low++}` becomes `low`.
    /// Whole words at the start or at the end that the two sides share are not part of the change,
    /// so `{--in spring--}{++in April++}` becomes `in {--spring--}{++April++}`.
    /// A word that ends at the caret can still grow, so it stays in the change for now.
    /// `s` is the change (one deleted run and one new run, in either order); `caret` is a position in it.
    /// The result is nil when nothing changes.
    static func normalized(_ s: NSAttributedString, caret: Int?) -> (text: NSAttributedString, caret: Int?)? {
        var runs: [(kind: String, range: NSRange)] = []
        s.enumerateAttribute(.change, in: NSRange(location: 0, length: s.length)) { v, r, _ in
            runs.append((v as? String ?? "", r))
        }
        guard runs.count == 2, Set(runs.map(\.kind)) == ["ins", "del"] else { return nil }
        let delRun = runs.first { $0.kind == "del" }!.range, newRun = runs.first { $0.kind == "ins" }!.range
        let ns = s.string as NSString
        let old = ns.substring(with: delRun), new = ns.substring(with: newRun)
        var head = 0, tail = 0  // UTF-16 lengths of the shared text at the start and at the end
        if old == new {
            head = (old as NSString).length
        } else {
            let a = tokens(old), b = tokens(new)
            let open = caret == NSMaxRange(newRun)  // the last word of the new text can grow
            var p = 0
            while p < a.count, p < b.count, a[p] == b[p], !(open && p == b.count - 1) { head += (a[p] as NSString).length; p += 1 }
            var q = 0
            while !open, q < a.count - p, q < b.count - p, a[a.count - 1 - q] == b[b.count - 1 - q] {
                tail += (a[a.count - 1 - q] as NSString).length; q += 1
            }
        }
        guard head + tail > 0 else { return nil }

        // the shared text keeps the attributes of the original (a highlight, for example)
        func part(_ r: NSRange, _ kind: String?) -> NSAttributedString {
            let p = NSMutableAttributedString(attributedString: s.attributedSubstring(from: r))
            if let kind { p.addAttribute(.change, value: kind, range: NSRange(location: 0, length: p.length)) }
            else { p.removeAttribute(.change, range: NSRange(location: 0, length: p.length)) }
            return p
        }
        let out = NSMutableAttributedString()
        out.append(part(NSRange(location: delRun.location, length: head), nil))
        let delMid = NSRange(location: delRun.location + head, length: delRun.length - head - tail)
        let newMid = NSRange(location: newRun.location + head, length: newRun.length - head - tail)
        for r in (delRun.location < newRun.location ? [delMid, newMid] : [newMid, delMid]) where r.length > 0 {
            out.append(part(r, r == delMid ? "del" : "ins"))
        }
        out.append(part(NSRange(location: NSMaxRange(delRun) - tail, length: tail), nil))
        return (out, caret.map { mapCaret($0, from: s, to: out) })
    }

    /// The same place in the text as it reads (deleted text does not count), in a new version of a change.
    /// A caret that was just before deleted text stays before it; any other caret goes after it.
    static func mapCaret(_ caret: Int, from old: NSAttributedString, to new: NSAttributedString) -> Int {
        var f = 0
        if caret > 0 {
            old.enumerateAttribute(.change, in: NSRange(location: 0, length: caret)) { v, r, _ in
                if v as? String != "del" { f += r.length }
            }
        }
        let early = kind(old, caret) == "del"
        var k = 0, pos = 0
        while pos < new.length {
            if kind(new, pos) == "del" {
                if k == f && early { break }
            } else {
                if k == f { break }
                k += 1
            }
            pos += 1
        }
        return pos
    }
}
