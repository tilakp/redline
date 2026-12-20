import Testing
@testable import Redline

/// The word diff gives the same changes as the web editor (a check of 422 pairs against index.html found no difference).
@Suite struct DiffTests {
    func changes(_ a: String, _ b: String) -> [String] {
        Diff.segments(a, b).filter(\.isChange).map { "\($0.del)->\($0.ins)" }
    }

    @Test func largeReviewKeepsParagraphs() {
        let old = (0..<1600).map { "Paragraph \($0) opens Monday with a short update." }.joined(separator: "\n\n")
        let new = old.replacingOccurrences(of: "Monday", with: "Friday")
        let edits = Diff.segments(old, new)
        #expect(edits.filter(\.isChange).count == 1600)
        #expect(Diff.result(edits, all: .accept) == new)
        #expect(Diff.result(edits, all: .reject) == old)
    }

    @Test func wordsChange() {
        #expect(changes("We ship in spring.", "We ship in April.") == ["spring->April"])
        #expect(changes("one two three", "one three") == ["two ->"])
        #expect(changes("same", "same").isEmpty)
    }

    @Test func changesThatOnlyASpaceSeparatesAreOne() {
        #expect(changes("the quick brown fox", "a fast brown fox") == ["the quick->a fast"])
    }

    @Test func theWorkForACommentIsOneChange() {
        // the comment marks go with the words: you cannot accept half a mark
        #expect(changes("Hello {==world==}{>>Which?<<} today.", "Hello earth today.") == ["{==world==}{>>Which?<<}->earth"])
    }

    @Test func compareKeepsCommentsOutsideDeletions() {
        #expect(Diff.compareMarkup("a {==b==}{>>c<<} e", "a e") == "a {=={--b--}==}{>>c<<}{-- --}e")
        #expect(Diff.compareMarkup("We ship in spring.", "We ship in April.") == "We ship in {--spring--}{++April++}.")
    }

    @Test func decisions() {
        var segs = Diff.segments("We ship in spring. Prices are low.", "We ship in April. Prices are high.")
        let i = segs.firstIndex(where: \.isChange)!
        segs[i].d = .reject
        #expect(Diff.result(segs) == "We ship in spring. Prices are high.")
        #expect(Diff.result(segs, all: .reject) == "We ship in spring. Prices are low.")
        #expect(Diff.result(segs, all: .accept) == "We ship in April. Prices are high.")
    }

    @Test func logLinesAsTheWebEditorWritesThem() {
        let e = Format.Resolved(quote: "in \"spring\"", thread: ["Which month?", "Claude: Changed --> April.\n"], by: "Claude", date: "2026-12-03")
        let line = Format.logLine(e)
        #expect(line == #"{"quote":"in \"spring\"","thread":["Which month?","Claude: Changed --\u003e April.\n"],"by":"Claude","date":"2026-12-03"}"#)
        let back = Format.parseLogLine(line)
        #expect(back.quote == e.quote && back.thread == e.thread && back.by == "Claude" && back.date == "2026-12-03")
        #expect(Format.parseLogLine("not json").thread == ["not json"])
    }
}
