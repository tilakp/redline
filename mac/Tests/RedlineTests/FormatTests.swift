import AppKit
import Testing
@testable import Redline

/// The marks of a parsed text as a short string, to compare in tests: [ins:x], [del:x], [hl:x|c1|c2], [pin|c1].
func marks(_ s: NSAttributedString) -> String {
    var out = ""
    let ns = s.string as NSString
    var i = 0
    while i < s.length {
        if let p = s.attribute(.pin, at: i, effectiveRange: nil) as? CommentThread { out += "[pin|" + p.comments.joined(separator: "|") + "]"; i += 1; continue }
        var r = NSRange()
        let a = s.attributes(at: i, longestEffectiveRange: &r, in: NSRange(location: 0, length: s.length))
        let t = ns.substring(with: r)
        var piece = t
        if let c = a[.change] as? String { piece = "[\(c):\(t)]" }
        if let th = a[.thread] as? CommentThread { piece = "[hl:\(piece)|" + th.comments.joined(separator: "|") + "]" }
        out += piece
        i = NSMaxRange(r)
    }
    return out
}

@Suite struct FormatTests {
    @Test func markupRoundTripsWithUnicode() {
        let values = ["👩🏽‍💻", "e\u{301}", "明天", "\u{E000} \u{E001}", "مرحبا"]
        var seed: UInt64 = 42
        for _ in 0..<100 {
            var text = ""
            for _ in 0..<10 {
                seed = seed &* 6364136223846793005 &+ 1
                let value = values[Int(seed % 5)]
                text += [value, "{==\(value)==}{>>Codex: Check.<<}", "{++\(value)++}", "{--\(value)--}"][Int(seed >> 62)] + " "
            }
            text += "End.\n"
            let doc = Format.parse(text)
            #expect(Format.serialize(doc.text, log: doc.log) == text)
        }
    }

    @Test func plainText() {
        let d = Format.parse("Hello, world.\n")
        #expect(marks(d.text) == "Hello, world.\n")
        #expect(d.log.isEmpty)
    }

    @Test func anExampleOfTheLogInTheTextStaysText() {
        let line = #"{"quote":"real","thread":["a","Claude: Done."],"by":"Claude","date":"2026-12-19"}"#
        let body = "# How the log works\n\nThe app writes this:\n\n```\n<!-- resolved-comments\n{\"quote\":\"x\"}\n-->\n```\n\nMore text after the example.\n"
        let raw = body + "\n<!-- resolved-comments\n" + line + "\n-->\n"
        let d = Format.parse(raw)
        #expect(d.text.string == body)
        #expect(d.log == [line])
        #expect(Format.serialize(d.text, log: d.log) == raw)
    }

    @Test func aHighlightWithNoCommentStaysText() {
        let raw = "Keep {==this==} plain. Then {==that==}{>>Why?<<} here.\n"
        let d = Format.parse(raw)
        #expect(marks(d.text) == "Keep {==this==} plain. Then [hl:that|Why?] here.\n")
        #expect(Format.serialize(d.text, log: d.log) == raw)
    }

    @Test func aLogWithWindowsLineEndsIsFound() {
        let line = #"{"quote":"x","thread":["a"],"by":"you","date":"2026-12-19"}"#
        let d = Format.parse("# T\r\n\r\nThe {==plan==}{>>Final?<<} is good.\r\n\r\n<!-- resolved-comments\r\n" + line + "\r\n-->\r\n")
        #expect(d.log == [line])
        #expect(marks(d.text) == "# T\r\n\r\nThe [hl:plan|Final?] is good.\n")
    }

    @Test func aCommentCanHoldItsEndMark() {
        let t = NSMutableAttributedString(string: "We ship in spring.\n")
        t.addAttribute(.thread, value: CommentThread(["Use <<} here"]), range: NSRange(location: 11, length: 6))
        let raw = Format.serialize(t, log: [])
        #expect(raw == "We ship in {==spring==}{>>Use << } here<<}.\n")
        #expect(marks(Format.parse(raw).text) == "We ship in [hl:spring|Use << } here].\n")
    }

    @Test func highlightWithAThread() {
        let d = Format.parse("We ship {==in spring==}{>>Which month?<<}{>>Claude: April.<<} now.")
        #expect(marks(d.text) == "We ship [hl:in spring|Which month?|Claude: April.] now.")
    }

    @Test func pinAndChanges() {
        let d = Format.parse("A{>>note<<} b {--old--}{++new++} c")
        #expect(marks(d.text) == "A[pin|note] b [del:old][ins:new] c")
    }

    @Test func changesInsideAHighlight() {
        let d = Format.parse("{==a {--b--}{++c++} d==}{>>why<<}")
        #expect(marks(d.text) == "[hl:a |why][hl:[del:b]|why][hl:[ins:c]|why][hl: d|why]")
    }

    /// As in the web editor, a comment inside a highlight is plain text there.
    @Test func commentInsideAHighlightStaysText() {
        let d = Format.parse("{==a{>>x<<}b==}{>>y<<}")
        #expect(marks(d.text) == "[hl:a{>>x<<}b|y]")
    }

    @Test func aHighlightOfNoTextKeepsItsComment() {
        let d = Format.parse("a{====}{>>keep me<<}b")
        #expect(marks(d.text) == "a[pin|keep me]b")
        #expect(Format.serialize(d.text, log: d.log) == "a{>>keep me<<}b")
    }

    @Test func unfinishedMarksStayText() {
        let raw = "a {++b c {--d {==e==} f"
        #expect(marks(Format.parse(raw).text) == raw)
    }

    @Test func roundTrips() {
        let samples = [
            "",
            "\n\n",
            "# Title\n\nWe ship {==in spring==}{>>Which month?<<}{>>Claude: April.<<}.\n",
            "A{>>one<<}{>>two<<} b {--old--}{++new++} c\n",
            "{==a {--b--}{++c++} d==}{>>why<<}\n",
            "Windows lines\r\nstay\r\n",
            "Text\n\n<!-- resolved-comments\n{\"quote\":\"in spring\",\"thread\":[\"Which month?\",\"Claude: Changed --\\u003e April.\"],\"by\":\"Claude\",\"date\":\"2026-12-03\"}\n{\"quote\":\"x\",\"thread\":[\"y\"],\"by\":\"you\",\"date\":\"2026-12-04\"}\n-->\n",
            "emoji 👋🏽 and {++é++} {--ñ--}",
        ]
        for raw in samples {
            let d = Format.parse(raw)
            #expect(Format.serialize(d.text, log: d.log) == raw, "\(raw.debugDescription)")
        }
    }

    @Test func logIsSplitAndJoinedAsInTheWebEditor() {
        let d = Format.parse("Body\n\n\n<!-- resolved-comments\n{\"a\":1}\n\n{\"b\":2}\n-->\n")
        #expect(d.text.string == "Body\n")
        #expect(d.log == ["{\"a\":1}", "{\"b\":2}"])
        #expect(Format.serialize(d.text, log: d.log) == "Body\n\n<!-- resolved-comments\n{\"a\":1}\n{\"b\":2}\n-->\n")
        #expect(Format.joinLog("Body\n\n\n", []) == "Body\n\n\n")
        #expect(Format.joinLog("Body", ["{}"]) == "Body\n\n<!-- resolved-comments\n{}\n-->\n")
    }

    @Test func finalAndOriginalText() {
        let d = Format.parse("We ship {--in spring--}{++in April++}{>>c<<} {==now==}{>>d<<}.")
        #expect(Format.finalText(d.text) == "We ship in April now.")
        #expect(Format.originalText(d.text) == "We ship in spring now.")
    }

    @Test func splitHighlightKeepsItsCommentOnEachPart() {
        let d = Format.parse("{==ab==}{>>c<<}")
        let t = d.text
        t.insert(NSAttributedString(string: "x"), at: 1)  // text with no highlight in the middle
        #expect(Format.serialize(t, log: []) == "{==a==}{>>c<<}x{==b==}{>>c<<}")
    }
}

@Suite struct TrackingTests {
    func doc(_ raw: String) -> NSMutableAttributedString { Format.parse(raw).text }
    func cm(_ s: NSAttributedString) -> String { Format.serialize(s, log: []) }

    @Test func deletionKeepsOriginalAndRemovesNewText() {
        let s = doc("a{++b++}{--c--}d{>>n<<}e")
        #expect(cm(Tracking.deleted(s, NSRange(location: 0, length: s.length))) == "{--acd--}{>>n<<}{--e--}")
    }

    @Test func sameTextIsNoChange() {
        for raw in ["{--low--}{++low++}", "{++low++}{--low--}"] {
            let s = doc(raw)
            let n = Tracking.normalized(s, caret: s.length)
            #expect(n.map { cm($0.text) } == "low", "\(raw)")
            #expect(n?.caret == 3)
        }
    }

    @Test func sharedWordsLeaveTheChange() {
        let s = doc("{--in spring--}{++in April++}")
        #expect(Tracking.normalized(s, caret: nil).map { cm($0.text) } == "in {--spring--}{++April++}")
        let t = doc("{--the spring sale--}{++the April sale++}")
        #expect(Tracking.normalized(t, caret: nil).map { cm($0.text) } == "the {--spring--}{++April++} sale")
    }

    /// While you type "into" over "in spring", "in" is not a shared word yet.
    @Test func theWordAtTheCaretCanStillGrow() {
        let s = doc("{--in spring--}{++in++}")
        #expect(Tracking.normalized(s, caret: s.length) == nil)
        let t = doc("{--in spring--}{++in ++}")
        #expect(Tracking.normalized(t, caret: t.length).map { cm($0.text) } == "in{-- spring--}{++ ++}")
        let u = doc("{--in spring--}{++into summer++}")
        #expect(Tracking.normalized(u, caret: nil) == nil)
    }

    @Test func caretStaysAtTheSamePlaceInTheText() {
        let s = doc("{--in spring--}{++in April++}")
        let n = Tracking.normalized(s, caret: s.length)  // "April" is at the caret: only "in " is shared
        #expect(n.map { cm($0.text) } == "in {--spring--}{++April++}")
        #expect(n?.caret == n?.text.length)
        // a caret before deleted text stays before it
        let t = doc("{++x ++}{--x y--}")
        let m = Tracking.normalized(t, caret: 2)
        #expect(m.map { cm($0.text) } == "x{++ ++}{-- y--}")
        #expect(m?.caret == 2)
    }

    @Test func sharedTextKeepsItsHighlight() {
        let s = doc("{=={--low--}==}{>>c<<}{++low++}")
        #expect(Tracking.normalized(s, caret: nil).map { cm($0.text) } == "{==low==}{>>c<<}")
    }

    @Test func onlyOneDeletedAndOneNewRun() {
        #expect(Tracking.normalized(doc("{--a--}{++b++}{--c--}"), caret: nil) == nil)
        #expect(Tracking.normalized(doc("{--a--}"), caret: nil) == nil)
    }

    @Test func acceptAndReject() {
        let s = doc("We ship {--in spring--}{++in April++}. {++Soon.++}")
        let all = NSRange(location: 0, length: s.length)
        #expect(cm(Tracking.decided(s, all, accept: true)) == "We ship in April. Soon.")
        #expect(cm(Tracking.decided(s, all, accept: false)) == "We ship in spring. ")
    }

    @Test func changesAreGroups() {
        let s = doc("a {--b--}{++c++} d {++e++}")
        let ns = s.string as NSString
        #expect(Tracking.changes(in: s).map { ns.substring(with: $0) } == ["bc", "e"])
        #expect(Tracking.change(at: 2, in: s) == NSRange(location: 2, length: 2))
        #expect(Tracking.change(at: 4, in: s) == NSRange(location: 2, length: 2))
        #expect(Tracking.change(at: 1, in: s) == nil)
    }

    @Test func deletedRunAroundAPosition() {
        let s = doc("a{--bcd--}e")
        #expect(Tracking.deletedRun(around: 1, in: s) == nil)  // the start edge
        #expect(Tracking.deletedRun(around: 2, in: s) == NSRange(location: 1, length: 3))
        #expect(Tracking.deletedRun(around: 4, in: s) == nil)  // the end edge
    }

    @Test func aCommentThatIsOpenIsNotInTheLog() {
        let claude = #"{"quote":"fourth season skyrocketed","thread":["@claude avoid weasel words","Claude: Changed it to 'rose'."],"by":"Claude","date":"2026-12-19"}"#
        let other = #"{"quote":"in spring","thread":["Which month?"],"by":"you","date":"2026-12-18"}"#
        let open = "The {==fourth season skyrocketed==}{>>@claude avoid weasel words<<} in views."
        #expect(Format.withoutOpen([other, claude], body: open) == [other])
        #expect(Format.withoutOpen([other, claude], body: "The fourth season rose in views.") == [other, claude])
        // another comment on the same words is another thread
        #expect(Format.withoutOpen([claude], body: "The {==fourth season skyrocketed==}{>>Too strong?<<} in views.") == [claude])
        // a comment at a point
        let pin = #"{"quote":"","thread":["Add a date?","Claude: Added it."],"by":"Claude","date":"2026-12-19"}"#
        #expect(Format.withoutOpen([pin], body: "We meet.{>>Add a date?<<}{>>Claude: Which date?<<}") == [])
    }

    /// You reject the change that resolved a comment: the comment is open again, and the log has no line for it.
    @Test func aDecisionStaysWhenTheFileChangesAgain() {
        let base = "The plan is good. We meet on Friday.\n"
        let first = ReviewController(baseline: base, current: "The plan is great. We meet on Monday.\n")
        let i = first.segs.firstIndex { $0.ins == "great" }!
        first.segs[i].d = .reject
        let again = ReviewController(baseline: base, current: "The plan is great. We meet on Monday.\nP.S. More.\n")
        again.keepDecisions(of: first)
        #expect(again.segs.filter { $0.d == .reject }.map(\.ins) == ["great"])
        #expect(again.segs.filter { $0.isChange && $0.d == nil }.count == again.changeCount - 1)
        #expect(again.result() == "The plan is good. We meet on Monday.\nP.S. More.\n")
    }

    @Test func rejectionStaysAtTheSameBaselinePosition() {
        let base = "North opens Monday. South opens Monday. End.\n"
        let edited = base.replacingOccurrences(of: "Monday", with: "Friday")
        let first = ReviewController(baseline: base, current: edited)
        first.segs[first.segs.lastIndex { $0.ins == "Friday" }!].d = .reject
        let again = ReviewController(baseline: base, current: "Start. " + edited)
        again.keepDecisions(of: first)
        #expect(again.result() == "Start. North opens Friday. South opens Monday. End.\n")
    }

    @Test func aRejectedResolutionLeavesNoLogLine() {
        let base = "The {==fourth season skyrocketed==}{>>@claude avoid weasel words<<} in views.\n"
        let line = #"{"quote":"fourth season skyrocketed","thread":["@claude avoid weasel words","Claude: Changed it to 'rose'."],"by":"Claude","date":"2026-12-19"}"#
        let r = ReviewController(baseline: base, current: "The fourth season rose in views.\n\n<!-- resolved-comments\n\(line)\n-->\n")
        #expect(r.summary == "External edits · 1 change · resolved 1 comment")
        #expect(r.result(all: .accept).contains(line))
        #expect(r.result(all: .reject) == base)
        for i in r.changeIndexes { r.segs[i].d = .reject }
        #expect(r.keptLog().isEmpty)
        #expect(r.summary == "External edits · 1 change · 0 undecided")
        #expect(r.threads().map(\.quote) == ["fourth season skyrocketed"])
    }
}
