import Foundation
import Testing
@testable import Redline

/// The helpers of the AI suggestions give the same results as the web editor (the values come from its functions in Node).
@Suite struct AITests {
    @Test func modelReplacementsRequireAnExactUniqueMatch() {
        let edits = [["old": "Monday", "new": "Tuesday"]]
        #expect(AI.checkedEdits("Meet Monday", edits) == "Meet Tuesday")
        #expect(AI.checkedEdits("Monday or Monday", edits) == nil)
        #expect(AI.checkedEdits("Meet Friday", edits) == nil)
        #expect(AI.checkedEdits("Monday", edits + edits) == nil)
        #expect(AI.checkedEdits("Text", [["old": "Text"]]) == nil)
    }

    @Test func claudesEditsGoOnTheText() {
        #expect(AI.applyEdits("We will meet at teh office on monday.", [["old": "teh", "new": "the"], ["old": "monday", "new": "Monday"]])
                == "We will meet at the office on Monday.")
        // two edits of the same words: the text stays as it is
        #expect(AI.applyEdits("a b a b", [["old": "a", "new": "X"], ["old": "a", "new": "Y"], ["old": "b a", "new": "Z"]]) == "X b a b")
        #expect(AI.applyEdits("one two", [["old": "", "new": "x"], ["new": "y"], ["old": "two"], ["old": "missing", "new": "q"]]) == "one ")
    }

    @Test func longTextsGoInPiecesOfWholeParagraphs() {
        #expect(AI.chunks("aaa\n\nbbb\n\n\nccc", max: 5) == ["aaa\n\n", "bbb\n\n\n", "ccc"])
        #expect(AI.chunks("aaa\n\nbbb", max: 100) == ["aaa\n\nbbb"])
        #expect(AI.chunks("\n\nfirst\n\n", max: 3) == ["\n\nfirst\n\n"])
    }

    @Test func aReplyLosesItsFence() {
        #expect(AI.cleanReply("```markdown\nThe text.\nMore.\n```\n") == "The text.\nMore.")
        #expect(AI.cleanReply("Revised text:\nThe text.") == "The text.")
        #expect(AI.cleanReply("Text: not a line") == "Text: not a line")
    }

    @Test func factsThatANewTextLost() {
        let a = AI.factDiff("Meet Anna at 9 hours on 3 May. Send $1,200 to bob@example.com or see https://a.example/x.",
                            "Meet at nine on the third of May. Send it.")
        #expect(a.gone == ["bob@example.com", "https://a.example/x.", "$1,200", "Anna"] && a.added.isEmpty)
        let b = AI.factDiff("# Big Plan\n1. We need Two things, said Maria.", "# Big plan\n2. Maria said we need 2 things and Paul agrees.")
        #expect(b.gone.isEmpty && b.added == ["Paul"])
        let c = AI.factDiff("It costs 50% more in Paris’s shops; Bob’s team knows.", "It costs half more in Paris; Bob knows. I think so.")
        #expect(c.gone == ["50% more"] && c.added.isEmpty)
    }

    @Test func everyTaskHasItsWords() {
        #expect(AI.kinds.map(\.id) == ["proofread", "tighten", "brief", "bluf", "plain", "ste"])
        #expect(AI.kinds.filter { $0.kind.name != nil }.count == 4)
        #expect(AI.edits.contains("JSON array of edits"))
    }
}
