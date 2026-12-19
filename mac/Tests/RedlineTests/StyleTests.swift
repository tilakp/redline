import Foundation
import Testing
@testable import Redline

/// The style check gives the marks of the web editor (the values come from its functions in Node), block by block.
@Suite struct StyleTests {
    @Test func aLongSentenceGoesOnAfterALink() {
        // "Dr. " in the words of a link does not end the sentence: it has 30 words, from "Please"
        var code = false
        let line = "Please ask [Dr. Lee](mailto:lee@example.com) about the plan for the new office, the budget for the team, the dates of the move and the list of tools for all of us. Thanks."
        let long = StyleCheck.longSentences(line, code: &code)
        #expect(long.count == 1 && long.first?.0.location == 0 && long.first?.1 == 30)
    }

    private func marks(_ text: String, own: String = "", off: Set<String> = []) -> [String] {
        let ns = text as NSString
        return StyleCheck.hits(text, StyleCheck.words(off: off, own: own), off: off)
            .sorted { ($0.range.location, $0.range.length) < ($1.range.location, $1.range.length) }
            .map { "\(ns.substring(with: $0.range))=\($0.tip)" }
    }

    @Test func wordsPhrasesPassiveAndLongSentences() {
        let long = "This sentence is very long because it has many words in it and it goes on and on without any stop for more than twenty five words in all."
        #expect(marks("We will basically make a decision. The report was written by Anna.\n\n" + long + "\n")
                == ["basically=Fillers", "make a decision=Simpler: decide", "was written=Passive voice", long + "=Long sentence: 29 words", "very=Fillers"])
    }

    @Test func aiPhrasesAndEmDashes() {
        #expect(marks("We met — then left. It's not just a plan, but a promise. This is not about money, it's about trust.")
                == ["met — then=Em dash", "It's not just a plan, but=AI phrases", "not about money, it's about=AI phrases"])
        #expect(marks("It's not just a plan, but a promise.", off: ["AI phrases"]).isEmpty)
    }

    @Test func yourWordsAndWordsThatYouStop() {
        #expect(marks("Please reach out to me. We basically utilized it.", own: "reach out\n-basically") == ["reach out=Your word", "utilized=Simpler: use"])
        #expect(StyleCheck.forms("make a decision").contains("made a decision") && StyleCheck.forms("utilize").contains("utilizing"))
        #expect(StyleCheck.forms("really") == ["really"] && StyleCheck.forms("carry").contains("carried"))
    }

    @Test func codeBlocksHaveNoLongSentences() {
        let words = "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty a b c d e f g"
        #expect(marks("```\n\(words)\n\nstill code\n```\n\n\(words)") == ["\(words)=Long sentence: 27 words"])
    }

    /// After edits, the kept blocks give the same marks as a new check of the whole text.
    @Test func keptBlocksGiveTheSameMarks() {
        let c = StyleCheck.Checker(words: StyleCheck.words(off: [], own: ""), off: [])
        var text = "We basically agree.\n\nThe plan was made by Bob.\n\nIt is very good."
        let edits: [(String, String)] = [("agree.", "agree, really."), ("\n\nThe plan", " The plan"), ("It is", "```\nIt is"), ("was made", "is")]
        _ = c.hits(text)
        for (a, b) in edits {
            text = text.replacingOccurrences(of: a, with: b)
            let fresh = StyleCheck.Checker(words: c.words, off: []).hits(text)
            #expect(c.hits(text) == fresh, "after \(b)")
        }
    }

    /// Until new tags come, the old ones move with the text; tags in the changed words go.
    @Test func syntaxTagsMoveWithTheText() {
        let s = Syntax()
        s.use([.init(range: NSRange(location: 0, length: 2), kind: 0), .init(range: NSRange(location: 3, length: 4), kind: 1),
               .init(range: NSRange(location: 8, length: 6), kind: 1)], for: "We will decide.")
        #expect(s.tags(for: "We will now decide.").map(\.range.location) == [0, 3, 12])
        s.stop()
        s.use(s.tags, for: "We will now decide.")
        #expect(s.tags(for: "We decide.").map(\.range) == [NSRange(location: 0, length: 2), NSRange(location: 3, length: 6)])
        s.stop()
    }

    @Test func partsOfSpeech() {
        let kinds = Dictionary(uniqueKeysWithValues: Syntax.tag("We make a decision.").map { (("We make a decision." as NSString).substring(with: $0.range), $0.kind) })
        #expect(kinds["make"] == 1 && kinds["decision"] == 0)
    }
}
