import AppKit
import Testing
@testable import Redline

/// Paste and copy with other apps, and cut and paste in Redline (a private pasteboard, never the user's clipboard).
@MainActor @Suite(.serialized) struct PasteTests {
    func board(_ items: [NSPasteboard.PasteboardType: String]) -> NSPasteboard {
        let b = Harness.board
        b.clearContents()
        b.declareTypes(Array(items.keys), owner: nil)
        for (k, v) in items { b.setString(v, forType: k) }
        return b
    }

    @Test func richTextComesInAsMarkdown() {
        let h = Harness("Start. ", tracking: false)
        h.caret(at: h.editor.store.length)
        _ = h.editor.readSelection(from: board([.html: "<p><b>Bold</b> and <a href=\"https://a.b\">link</a></p><ul><li>one</li><li>two</li></ul>",
                                                .string: "Bold and link\none\ntwo"]))
        #expect(h.text == "Start. **Bold** and [link](https://a.b)\n\n- one\n- two")
    }

    @Test func plainHTMLIsPlainText() {
        let h = Harness("", tracking: false)
        _ = h.editor.readSelection(from: board([.html: "<span>just words</span>", .string: "just words"]))
        #expect(h.text == "just words")
    }

    @Test func copyGivesCleanHTML() {
        let h = Harness("We **ship** {++soon++}{--late--}.", tracking: false)
        h.select("We")
        h.editor.setSelectedRange(NSRange(location: 0, length: h.editor.store.length))
        let b = Harness.board
        b.clearContents()
        _ = h.editor.writeSelection(to: b, types: [.string])
        #expect(b.string(forType: .string) == "We **ship** soon.")
        #expect(b.string(forType: .html) == "We <strong>ship</strong> soon.")
        h.select("We")
        _ = h.editor.writeSelection(to: b, types: [.string])
        #expect(b.string(forType: .html) == nil)  // words with no formatting take the style of the other text
    }

    @Test func cutAndPasteKeepsTheComment() {
        let h = Harness("One {==two==}{>>Which?<<} three. Four.", tracking: false)
        h.select("two")
        h.editor.cutting = true
        _ = h.editor.writeSelection(to: Harness.board, types: [.string])
        h.editor.cutting = false
        h.editor.deleteBackward(nil)
        h.caret(after: "Four.")
        _ = h.editor.readSelection(from: Harness.board)
        #expect(h.text == "One  three. Four.{==two==}{>>Which?<<}")
    }

    @Test func aCopyPastesAsPlainTextWithItsMarkdown() {
        let h = Harness("A {==**b**==}{>>c<<} d.", tracking: false)
        h.select("**b**")
        _ = h.editor.writeSelection(to: Harness.board, types: [.string])
        h.caret(after: "d.")
        _ = h.editor.readSelection(from: Harness.board)
        #expect(h.text == "A {==**b**==}{>>c<<} d.**b**")
    }
}
