import AppKit
import Testing
@testable import Redline

/// The text in focus, as a string, for a caret at the first "|" of `marked` (the "|" is not part of the text).
private func focus(_ marked: String, _ mode: FocusMode = .sentence) -> String? {
    let caret = Format.parse(String(marked[..<marked.firstIndex(of: "|")!])).text.length  // the marks are not part of the text
    let doc = Format.parse(marked.replacingOccurrences(of: "|", with: "")).text
    guard let r = Focus.range(in: doc, caret: caret, mode: mode) else { return nil }
    return Format.serialize(doc.attributedSubstring(from: r), log: [])
}

@Suite struct FocusTests {
    @Test func off() { #expect(focus("One. |Two.", .off) == nil) }

    @Test func paragraph() {
        #expect(focus("First line.\nSecond |line. More.\nThird.", .paragraph) == "Second line. More.")
    }

    @Test func sentenceWithItsSpace() {
        #expect(focus("One. Two |two. Three.") == "Two two. ")
        #expect(focus("|One. Two.") == "One. ")
        #expect(focus("One. Two.|") == "Two.")
    }

    @Test func abbreviationsDoNotEndASentence() {
        #expect(focus("Ask Dr. Smith |now. Then go.") == "Ask Dr. Smith now. ")
        #expect(focus("Bring tools, e.g. a |saw. Done.") == "Bring tools, e.g. a saw. ")
    }

    @Test func deletedTextIsNotPartOfTheSentences() {
        // the full stop in the deleted text does not end a sentence
        #expect(focus("We ship{--. Soon--} |now. Next.") == "We ship{--. Soon--} now. ")
    }

    @Test func onlyTheParagraphOfTheCaret() {
        #expect(focus("One.\nTwo |three\nFour.") == "Two three")
    }

    @Test func emptyLines() {
        #expect(focus("One.\n|\nTwo.") == "")
        #expect(focus("One.\n|") == "")
    }

    @Test func questionsAndQuotes() {
        #expect(focus("Is it done? It |is. Good.") == "It is. ")
        #expect(focus("He said “stop.” Then |left.") == "Then left.")
    }
}
