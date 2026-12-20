import Foundation

/// The word diff of the web editor (tokenize, myers, diffSegments and compareMarkup in index.html), so that a review
/// shows the same changes. A change is a group of words; CriticMarkup marks are tokens of their own.
enum Diff {
    enum Decision: String { case accept = "a", reject = "r" }

    /// A part of the diff: text that is the same in both versions (eq), or a change (del and ins).
    struct Seg: Equatable {
        var eq: String?
        var del = ""
        var ins = ""
        var d: Decision?
        var why: String?
        var isChange: Bool { eq == nil }
        static func same(_ t: String) -> Seg { Seg(eq: t) }
    }

    private static let tok = try! NSRegularExpression(pattern: #"\{>>[\s\S]*?<<\}|\{==|==\}|\{\+\+|\+\+\}|\{--|--\}|\s+|[\p{L}\p{N}_'’]+|\S"#)

    static func tokens(_ s: String) -> [String] {
        let ns = s as NSString
        return tok.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    enum Op { case same, add, remove }

    /// The shortest list of steps from a to b (Myers). A very large difference is one removal and one addition.
    static func myers(_ a: [String], _ b: [String]) -> [(Op, String)] {
        let n = a.count, m = b.count
        if n == 0 { return b.map { (.add, $0) } }
        if m == 0 { return a.map { (.remove, $0) } }
        var ids: [String: Int] = [:]
        let x0 = a.map { t in ids[t] ?? { ids[t] = ids.count; return ids.count - 1 }() }
        let y0 = b.map { t in ids[t] ?? { ids[t] = ids.count; return ids.count - 1 }() }
        let maxD = min(n + m, 3000)
        let off = maxD + 1
        var v = [Int](repeating: 0, count: 2 * maxD + 3)
        var trace: [(lo: Int, vals: [Int])] = []
        var done = false
        outer: for d in 0...maxD {
            let lo = -(d + 1), hi = d + 1
            trace.append((lo, Array(v[(lo + off)...(hi + off)])))
            var k = -d
            while k <= d {
                var x = (k == -d || (k != d && v[off + k - 1] < v[off + k + 1])) ? v[off + k + 1] : v[off + k - 1] + 1
                var y = x - k
                while x < n, y < m, x0[x] == y0[y] { x += 1; y += 1 }
                v[off + k] = x
                if x >= n, y >= m { done = true; break outer }
                k += 2
            }
        }
        guard done else { return a.map { (.remove, $0) } + b.map { (.add, $0) } }
        var out: [(Op, String)] = []
        var x = n, y = m
        for d in stride(from: trace.count - 1, through: 0, by: -1) {
            let (lo, vals) = trace[d]
            func V(_ k: Int) -> Int { vals[k - lo] }
            let k = x - y
            let pk = (k == -d || (k != d && V(k - 1) < V(k + 1))) ? k + 1 : k - 1
            let px = V(pk), py = px - pk
            while x > px, y > py { out.append((.same, a[x - 1])); x -= 1; y -= 1 }
            if d > 0 { out.append(x == px ? (.add, b[y - 1]) : (.remove, a[x - 1])) }
            x = px
            y = py
        }
        return out.reversed()
    }

    /// Bound the trace for long revisions. Keep each line break with its paragraph.
    /// Token boundaries keep comment bodies intact. The final pass still joins split markup.
    private static func paragraphOps(_ a: [String], _ b: [String]) -> [(Op, String)] {
        guard max(a.count, b.count) > 3000 else { return myers(a, b) }
        func ranges(_ tokens: [String]) -> [Range<Int>] {
            var start = 0, result: [Range<Int>] = []
            for i in tokens.indices where tokens[i].first?.isWhitespace == true && tokens[i].contains("\n") {
                result.append(start..<(i + 1))
                start = i + 1
            }
            if start < tokens.count { result.append(start..<tokens.count) }
            return result
        }
        let x = ranges(a), y = ranges(b)
        guard x.count > 1, y.count > 1 else { return myers(a, b) }
        var ops: [(Op, String)] = []
        func compare(_ left: Range<Int>, _ right: Range<Int>) {
            let old = a[left], new = b[right]
            if old.elementsEqual(new) { ops += old.map { (.same, $0) } }
            else { ops += myers(Array(old), Array(new)) }
        }
        if x.count == y.count {
            for (l, r) in zip(x, y) { compare(l, r) }
        } else {
            // Unchanged, unique paragraphs anchor insertions and removals.
            var positions: [String: Int] = [:]
            for (i, r) in y.enumerated() {
                let key = b[r].joined()
                positions[key] = positions[key] == nil ? i : -1
            }
            var l = 0, r = 0
            for line in x {
                guard let i = positions[a[line].joined()], i >= 0, y[i].lowerBound >= r else { continue }
                compare(l..<line.lowerBound, r..<y[i].lowerBound)
                compare(line, y[i])
                l = line.upperBound
                r = y[i].upperBound
            }
            compare(l..<a.count, r..<b.count)
        }
        return ops
    }

    /// The changes from the old text to the new text, as groups of words.
    static func segments(_ old: String, _ new: String) -> [Seg] {
        let a = tokens(old), b = tokens(new)
        var s = 0, e = 0
        while s < a.count, s < b.count, a[s] == b[s] { s += 1 }
        while e < a.count - s, e < b.count - s, a[a.count - 1 - e] == b[b.count - 1 - e] { e += 1 }
        let ops = a[..<s].map { (Op.same, $0) } + paragraphOps(Array(a[s..<(a.count - e)]), Array(b[s..<(b.count - e)])) + a[(a.count - e)...].map { (Op.same, $0) }
        var out: [Seg] = []
        for (op, t) in ops {
            if op == .same {
                if let last = out.last, last.eq != nil { out[out.count - 1].eq! += t } else { out.append(.same(t)) }
                continue
            }
            if out.last == nil || out.last!.eq != nil { out.append(Seg()) }
            if op == .remove { out[out.count - 1].del += t } else { out[out.count - 1].ins += t }
        }
        // two changes that only a space separates are one change: "the quick" -> "a fast"
        var i = 1
        while i < out.count - 1 {
            let (p, q, r) = (out[i - 1], out[i], out[i + 1])
            if let gap = q.eq, p.eq == nil, r.eq == nil, !gap.isEmpty, gap.allSatisfy({ $0 == " " || $0 == "\t" }) {
                out[i - 1].del += gap + r.del
                out[i - 1].ins += gap + r.ins
                out.removeSubrange(i...(i + 1))
                i -= 1
            }
            i += 1
        }
        // a change with one half of a mark, such as {== without ==}, joins the change with the other half:
        // the work for one comment is one change, and you cannot accept half a mark
        func net(_ t: String, _ k: String) -> Int { count(t, "{" + k) - count(t, k + "}") }
        func whole(_ s: Seg) -> Bool { ["==", "++", "--"].allSatisfy { net(s.del, $0) == net(s.ins, $0) } }
        i = 0
        while i < out.count {
            if out[i].eq == nil {
                var s = out[i], j = i
                while !whole(s), j + 2 < out.count {
                    s = Seg(del: s.del + out[j + 1].eq! + out[j + 2].del, ins: s.ins + out[j + 1].eq! + out[j + 2].ins)
                    j += 2
                }
                if j > i, whole(s) { out.replaceSubrange(i...j, with: [s]) }
            }
            i += 1
        }
        return out
    }

    /// Non-overlapping occurrences, as String.split in JavaScript counts them.
    static func count(_ s: String, _ part: String) -> Int {
        var n = 0, r = s.startIndex..<s.endIndex
        while let f = s.range(of: part, range: r) { n += 1; r = f.upperBound..<s.endIndex }
        return n
    }

    /// Another version's differences as tracked changes in my text. Comments stay, outside the deletions.
    static func compareMarkup(_ mine: String, _ theirs: String) -> String {
        func isMark(_ t: String) -> Bool { t.hasPrefix("{>>") || t == "{==" || t == "==}" }
        var out = ""
        for s in segments(mine, theirs) {
            if let eq = s.eq { out += eq; continue }
            var del = ""
            for t in tokens(s.del) {
                if isMark(t) { if !del.isEmpty { out += "{--\(del)--}" }; del = ""; out += t } else { del += t }
            }
            if !del.isEmpty { out += "{--\(del)--}" }
            if !s.ins.isEmpty { out += "{++\(s.ins)++}" }
        }
        return out
    }

    /// The text of a review with the decisions: rejected changes keep the old words.
    static func result(_ segs: [Seg], all: Decision? = nil) -> String {
        segs.map { $0.eq ?? ((all ?? $0.d) == .reject ? $0.del : $0.ins) }.joined()
    }
}
