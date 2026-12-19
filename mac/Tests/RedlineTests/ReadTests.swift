import Foundation
import Testing
@testable import Redline

/// Read aloud, the word count and the draft search. The expected values come from the functions of the web editor
/// (spoken, measure, the search snippet, and Intl.Segmenter for the sentences).
struct ReadTests {
    let text = "# Plan for May\n\nWe ship in spring. Is it **late**? Yes! See [the plan](http://x.y/z) and https://example.com now.\n\n"
        + "- one item\n- two _items_ here\n\nDr. Smith said 3.5 is fine... Really?\n"
    let questions = "Why? \"Is this a question?\" he asked. (Maybe?) What about this?) And this?no"

    func ends(_ s: [(range: NSRange, text: String)]) -> [[Int]] { s.map { [$0.range.location, NSMaxRange($0.range)] } }

    @Test func spokenWordsHaveNoMarkdown() {
        #expect(AppController.spoken(text) == "Plan for May\n\nWe ship in spring. Is it late? Yes! See the plan and link now.\n\none item\ntwo items here\n\n"
            + "Dr. Smith said 3.5 is fine... Really?\n")
        #expect(AppController.spoken("snake_case_name stays. _italic_ goes. ~~gone~~ `code` > quote line")
            == "snake_case_name stays. italic goes. gone code > quote line")
    }

    @Test func wordsAndQuestions() {
        let a = AppController.measure(text), b = AppController.measure(questions), c = AppController.measure("")
        #expect(a.n == 32 && a.q == 2)
        #expect(b.n == 13 && b.q == 4)
        #expect(c.n == 0 && c.q == 0)
    }

    @Test func sentencesAsTheWebEditorReadsThem() {
        let all = AppController.sentences(text as NSString, NSRange(location: 0, length: (text as NSString).length))
        #expect(ends(all) == [[0, 14], [16, 34], [35, 50], [51, 55], [56, 113], [115, 125], [126, 144], [146, 149], [150, 175], [176, 183]])
        #expect(all[1].text == "We ship in spring. " && all[2].text == "Is it late? ")
        let q = AppController.sentences(questions as NSString, NSRange(location: 0, length: (questions as NSString).length))
        #expect(ends(q) == [[0, 4], [5, 26], [27, 36], [37, 45], [46, 63], [64, 73], [73, 75]])
        // a selection: only its sentences
        #expect(ends(AppController.sentences(text as NSString, NSRange(location: 16, length: 34))) == [[16, 34], [35, 50]])
    }

    @Test func aSentenceNeverEndsInsideALink() {
        let t = "Ask [Dr. Lee](mailto:lee@example.com) first. The video is at https://youtu.be/watch?v=abc now." as NSString
        #expect(AppController.sentences(t, NSRange(location: 0, length: t.length)).map(\.text) == ["Ask Dr. Lee first. ", "The video is at link now."])
    }

    @Test func searchSnippets() {
        let body = "Notes about the budget and the hiring plan for next year. We will hire two people in the spring and three more later in the year." as NSString
        #expect(AppController.snippet(body, "hiring") == "…about the budget and the hiring plan for next year. We will hire two people in the spring and t")
        #expect(AppController.snippet(body, "notes") == "Notes about the budget and the hiring plan for next year. We will hire")
        #expect(AppController.snippet(body, "year") == "…and the hiring plan for next year. We will hire two people in the spring and three more later in th")
        #expect(AppController.snippet(body, "missing") == nil)
    }
}
