import AppKit
import Testing
@testable import Redline

/// Lists, Tab, ⌘B and ⌘I, and links, as in the web editor.
@MainActor @Suite(.serialized) struct TypingTests {
    @Test func returnContinuesAList() {
        let h = Harness("- one", tracking: false)
        h.caret(after: "one")
        h.key("\r", 36)
        h.type("two")
        #expect(h.text == "- one\n- two")
    }

    @Test func returnRenumbersTheItemsAfter() {
        let h = Harness("1. one\n2. two\n3. three", tracking: false)
        h.caret(after: "one")
        h.key("\r", 36)
        h.type("new")
        #expect(h.text == "1. one\n2. new\n3. two\n4. three")
        h.undo()
        #expect(h.text.hasPrefix("1. one\n2. "))
    }

    @Test func returnInAnEmptyItemEndsTheList() {
        let h = Harness("- one\n- ", tracking: false)
        h.caret(at: h.editor.store.length)
        h.key("\r", 36)
        #expect(h.text == "- one\n")
    }

    @Test func tabMovesListItems() {
        let h = Harness("- one\n- two", tracking: false)
        h.caret(after: "two")
        h.key("\t", 48)
        #expect(h.text == "- one\n    - two")
        h.key("\u{19}", 48, [.shift])
        #expect(h.text == "- one\n- two")
    }

    @Test func boldAndItalicOnAWordAndOff() {
        let h = Harness("We ship in spring.", tracking: false)
        h.caret(after: "spr")
        h.editor.toggleBold(nil)
        #expect(h.text == "We ship in **spring**.")
        h.editor.toggleBold(nil)
        #expect(h.text == "We ship in spring.")
        h.select("ship in")
        h.editor.toggleItalic(nil)
        #expect(h.text == "We _ship in_ spring.")
    }

    @Test func boldWithTrackChanges() {
        let h = Harness("We ship.")
        h.select("ship")
        h.editor.toggleBold(nil)
        #expect(h.text == "We {++**++}ship{++**++}.")
    }

    @Test func aURLOnWordsMakesALink() {
        let h = Harness("See the plan here.", tracking: false)
        h.select("the plan")
        h.paste("https://example.com/a(b)")
        #expect(h.text == "See [the plan](https://example.com/a%28b%29) here.")
        #expect(h.editor.link(at: 6)?.absoluteString == "https://example.com/a%28b%29")
    }
}
