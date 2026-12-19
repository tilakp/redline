import AppKit
import Testing
@testable import Redline

/// An editor in a window off the screen, driven with key events as macOS sends them.
@MainActor
final class Harness {
    let window: NSWindow
    let editor: EditorView
    static let board = NSPasteboard(name: NSPasteboard.Name("io.github.tilakp.redline.native.tests"))  // never the user's clipboard

    init(_ raw: String, tracking: Bool = true) {
        _ = NSApplication.shared
        editor = EditorView(width: 600)
        editor.base = Look.base(font: .monospacedSystemFont(ofSize: 18, weight: .regular))
        window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 700, height: 500),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = editor
        editor.load(Format.parse(raw).text)
        editor.tracking = tracking
        window.makeFirstResponder(editor)
    }

    var text: String { Format.serialize(editor.store, log: []) }
    var caret: Int { editor.selectedRange().location }

    /// Selects the text (the n-th time it is in the editor, deleted text included).
    func select(_ s: String, _ n: Int = 1) {
        let ns = editor.string as NSString
        var r = NSRange(location: 0, length: 0)
        var from = 0
        for _ in 0..<n {
            r = ns.range(of: s, range: NSRange(location: from, length: ns.length - from))
            from = NSMaxRange(r)
        }
        precondition(r.location != NSNotFound, "no \(s)")
        editor.setSelectedRange(r)
    }
    func caret(after s: String) { select(s); editor.setSelectedRange(NSRange(location: NSMaxRange(editor.selectedRange()), length: 0)) }
    func caret(at i: Int) { editor.setSelectedRange(NSRange(location: i, length: 0)) }

    func key(_ chars: String, _ code: UInt16, _ mods: NSEvent.ModifierFlags = []) {
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                                 windowNumber: window.windowNumber, context: nil, characters: chars,
                                 charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        window.sendEvent(e)
        RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002))  // ends the undo group of the event
    }
    func type(_ s: String) { for ch in s { key(String(ch), 0) } }
    func backspace(_ n: Int = 1) { for _ in 0..<n { key("\u{7f}", 51) } }
    func forwardDelete(_ n: Int = 1) { for _ in 0..<n { key(fn(NSDeleteFunctionKey), 117, [.function]) } }
    func left() { key(fn(NSLeftArrowFunctionKey), 123, [.function, .numericPad]) }
    func right() { key(fn(NSRightArrowFunctionKey), 124, [.function, .numericPad]) }
    private func fn(_ c: Int) -> String { String(Character(UnicodeScalar(c)!)) }

    /// Ends the event: the next change is a new undo step, as after a menu command.
    func settle() { RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002)) }
    func undo() { editor.undoManager?.undo(); settle() }
    func paste(_ s: String) {
        Harness.board.clearContents()
        Harness.board.setString(s, forType: .string)
        _ = editor.readSelection(from: Harness.board)
    }
    func copy() -> String? {
        Harness.board.clearContents()
        _ = editor.writeSelection(to: Harness.board, types: [.string])
        return Harness.board.string(forType: .string)
    }
}

@MainActor @Suite(.serialized) struct EditorTests {
    @Test func keyEventsReachTheEditor() {
        let h = Harness("", tracking: false)
        h.type("Hi")
        #expect(h.text == "Hi")
    }

    @Test func typeOverAWord() {  // A1
        let h = Harness("We ship in spring.")
        h.select("spring")
        h.type("April")
        #expect(h.text == "We ship in {--spring--}{++April++}.")
    }

    /// Bug 1 in the web editor: the caret was lost and the editor showed an error.
    @Test func typeOverYourOwnNewText() {  // A2, A4
        let h = Harness("We ship in spring.")
        h.select("spring")
        h.type("April")
        h.select("April")
        h.type("May")
        #expect(h.text == "We ship in {--spring--}{++May++}.")
        h.type(" 4")
        #expect(h.text == "We ship in {--spring--}{++May 4++}.")
    }

    /// Bug 1, the most common case: type a letter and delete it.
    @Test func typeALetterAndDeleteIt() {  // P1
        let h = Harness("We ship.")
        h.caret(after: "ship")
        h.type("x")
        h.backspace()
        #expect(h.text == "We ship.")
        h.type("y")
        #expect(h.text == "We ship{++y++}.")
    }

    @Test func deleteAllOfYourNewTextAndGoOn() {  // D1
        let h = Harness("We ship in spring.")
        h.select("spring")
        h.type("April")
        h.backspace(5)
        #expect(h.text == "We ship in {--spring--}.")
        h.type("May")
        #expect(h.text == "We ship in {--spring--}{++May++}.")
    }

    /// The editor knows the original: delete a word and type it again, and there is no change.
    @Test func deleteAndRetypeTheSameWord() {  // B
        let h = Harness("Prices are low.")
        h.caret(after: "low")
        h.backspace(3)
        #expect(h.text == "Prices are {--low--}.")
        h.type("low")
        #expect(h.text == "Prices are low.")
        #expect(h.caret == 14)
    }

    @Test func sharedWordsAreNotPartOfTheChange() {
        let h = Harness("We ship in spring.")
        h.select("in spring")
        h.type("in April")
        #expect(h.text == "We ship in {--spring--}{++April++}.")
    }

    @Test func aLongerWordOverAShorterOne() {
        let h = Harness("We ship in spring.")
        h.select("in spring")
        h.type("into summer")
        #expect(h.text == "We ship {--in spring--}{++into summer++}.")
    }

    @Test func backspaceStepsOverDeletedText() {
        let h = Harness("We ship in {--spring--}.")
        h.caret(after: "spring")
        h.backspace()
        #expect(h.text == "We ship in{-- spring--}.")
        let off = Harness("a{--bc--}d", tracking: false)
        off.caret(at: 3)
        off.backspace()
        #expect(off.text == "{--bc--}d")
    }

    @Test func forwardDelete() {
        let h = Harness("abc")
        h.caret(at: 0)
        h.forwardDelete(2)
        #expect(h.text == "{--ab--}c")
        #expect(h.caret == 2)
    }

    @Test func theCaretNeverStopsInsideDeletedText() {
        let h = Harness("a{--bcd--}e")
        h.caret(at: 1)
        h.right()
        #expect(h.caret == 4)
        h.left()
        #expect(h.caret == 1)
        h.caret(at: 2)  // a click near the start
        #expect(h.caret == 1)
        h.caret(at: 3)  // a click near the end
        #expect(h.caret == 4)
    }

    @Test func undoTakesBackTheWholeReplacement() {
        let h = Harness("We ship in spring.")
        h.select("spring")
        h.type("April")
        h.undo()
        #expect(h.text == "We ship in spring.")
    }

    @Test func undoAfterRetypingGoesBackToTheStart() {
        let h = Harness("Prices are low.")
        h.caret(after: "low")
        h.backspace(3)
        h.type("low")
        var n = 0
        while h.editor.undoManager?.canUndo == true && n < 20 { h.undo(); n += 1 }
        #expect(h.text == "Prices are low.")
    }

    @Test func trackingOffSplitsNewText() {
        let h = Harness("a{++bc++}d", tracking: false)
        h.caret(at: 2)
        h.type("x")
        #expect(h.text == "a{++b++}x{++c++}d")
    }

    @Test func pasteOverASelection() {
        let h = Harness("We ship in spring.")
        h.select("spring")
        h.paste("May")
        #expect(h.text == "We ship in {--spring--}{++May++}.")
        h.caret(at: 0)
        h.paste("Now ")
        #expect(h.text == "{++Now ++}We ship in {--spring--}{++May++}.")
    }

    @Test func copyGivesTheTextAsItReads() {
        let h = Harness("We ship {--in spring--}{++in May++}{>>c<<} now.")
        h.editor.selectAll(nil)
        #expect(h.copy() == "We ship in May now.")
    }

    @Test func typingOverHighlightedTextKeepsTheComment() {
        let h = Harness("We ship {==in spring==}{>>Which month?<<}.")
        h.select("spring")
        h.type("May")
        #expect(h.text == "We ship {==in {--spring--}{++May++}==}{>>Which month?<<}.")
    }

    @Test func typingAtTheEndOfAHighlightDoesNotMakeItLonger() {
        let h = Harness("{==ab==}{>>c<<} z", tracking: false)
        h.caret(at: 2)
        h.type("x")
        #expect(h.text == "{==ab==}{>>c<<}x z")
        h.caret(at: 0)
        h.type("y")
        #expect(h.text == "y{==ab==}{>>c<<}x z")
        h.caret(at: 2)  // inside the highlight: it gets longer
        h.type("z")
        #expect(h.text == "y{==azb==}{>>c<<}x z")
    }

    @Test func inputMethodOverASelection() {
        let h = Harness("We fire.")
        h.select("fire")
        h.editor.setMarkedText("ひ", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        h.editor.insertText("火", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(h.text == "We {--fire--}{++火++}.")
    }

    @Test func acceptAndRejectAtTheCaret() {
        let h = Harness("We ship {--in--}{++by++} spring. {++Soon.++}")
        h.caret(after: "b")
        #expect(h.editor.decide(h.editor.changeRanges(), accept: true))
        h.settle()
        #expect(h.text == "We ship by spring. {++Soon.++}")
        h.caret(after: "Soon")
        h.editor.decide(h.editor.changeRanges(), accept: false)
        h.settle()
        #expect(h.text == "We ship by spring. ")
        h.undo()
        #expect(h.text == "We ship by spring. {++Soon.++}")
    }

    @Test func nextChangeOrComment() {  // ⌥⌘↓ and ⌥⌘↑: after the last one, the first
        let h = Harness("a {++b++} c {--d--}{++e++} f")
        let places = Tracking.changes(in: h.editor.store).map(\.location)
        #expect(places == [2, 6])
        #expect(AppController.next(places, from: 0, forward: true) == 0)
        #expect(AppController.next(places, from: 2, forward: true) == 1)
        #expect(AppController.next(places, from: 6, forward: true) == 0)
        #expect(AppController.next(places, from: 7, forward: false) == 1)
        #expect(AppController.next(places, from: 6, forward: false) == 0)
        #expect(AppController.next(places, from: 2, forward: false) == 1)
    }

    @Test func selectNewAndOldTextAndType() {  // F
        let h = Harness("We ship {++soon ++}in spring.")
        h.select("soon in")
        h.type("by")
        #expect(h.text == "We ship {--in--}{++by++} spring.")
    }

    @Test func wordDeleteKeepsTheWord() {
        let h = Harness("We ship in spring.")
        h.caret(after: "spring")
        h.key("\u{7f}", 51, [.option])
        #expect(h.text == "We ship in {--spring--}.")
        h.key("\u{7f}", 51, [.option])
        #expect(h.text == "We ship {--in spring--}.")
    }

    @Test func typeBeforeDeletedText() {
        let h = Harness("We ship {--in--} spring.")
        h.caret(after: "ship ")
        h.type("by ")
        #expect(h.text == "We ship {++by ++}{--in--} spring.")
    }

    @Test func aSelectionWithDeletedTextInIt() {
        let h = Harness("a {--b--} c")
        h.select("a b c")
        h.type("x")
        #expect(h.text == "{--a b c--}{++x++}")
    }

    /// Spelling corrections and other changes from macOS come with a range.
    @Test func aCorrectionOfOriginalText() {
        let h = Harness("I saw teh cat.")
        h.select("teh")
        let r = h.editor.selectedRange()
        h.caret(at: 0)
        h.editor.insertText("the", replacementRange: r)
        #expect(h.text == "I saw {--teh--}{++the++} cat.")
    }

    @Test func redoAfterUndo() {
        let h = Harness("We ship in spring.")
        h.select("spring")
        h.type("April")
        h.undo()
        #expect(h.text == "We ship in spring.")
        h.editor.undoManager?.redo()
        h.settle()
        #expect(h.text == "We ship in {--spring--}{++April++}.")
    }

    /// Several edits in one undo group (as when keys come faster than the run loop): undo and redo keep the marks.
    @Test func undoAndRedoOfOneBigGroup() {
        let h = Harness("We ship in spring. Prices are low.")
        let u = h.editor.undoManager!
        u.groupsByEvent = false
        u.beginUndoGrouping()
        h.select("spring")
        for ch in "April" { h.editor.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        h.caret(after: "low")
        h.editor.deleteBackward(nil)
        h.editor.deleteBackward(nil)
        for ch in "ud" { h.editor.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        u.endUndoGrouping()
        let done = h.text
        #expect(done == "We ship in {--spring--}{++April++}. Prices are l{++ud++}{--ow--}.")
        u.undo()
        #expect(h.text == "We ship in spring. Prices are low.")
        u.redo()
        #expect(h.text == done)
        u.groupsByEvent = true
    }

    @Test func backspaceStepsOverAComment() {
        let h = Harness("ab{>>note<<}c")
        h.caret(at: 3)
        h.backspace()
        #expect(h.text == "a{--b--}{>>note<<}c")
    }

    @Test func returnKeyWithTracking() {  // G
        let h = Harness("We ship.")
        h.caret(after: "ship.")
        h.key("\r", 36)
        h.type("Soon")
        #expect(h.text == "We ship.{++\nSoon++}")
    }
}
