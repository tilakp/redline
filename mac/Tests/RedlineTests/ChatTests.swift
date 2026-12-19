import Foundation
import Testing
@testable import Redline

/// The chat with Claude gives the same results as the web editor (the values come from its functions in Node).
@Suite struct ChatTests {
    @Test func theLastListOfTheReplyCounts() {
        #expect(Ask.lastList("Done.\n[{\"new\":\"a\"}]\nWait, a fix:\n[{\"new\":\"b\",\"why\":\"c\"}]") == [["new": "b", "why": "c"]])
        #expect(Ask.lastList("No list here") == nil)
    }

    @Test func aChangeHasWordsAroundIt() {
        let e = Ask.inWords("one two three four five six ", ",", "", " seven eight nine ten eleven twelve")
        #expect(e == Chat.Edit(was: "three four five six , seven eight nine ten", now: "three four five six  seven eight nine ten"))
        #expect(Ask.inWords(nil, "Hi", "Hello", " there.") == Chat.Edit(was: "Hi there.", now: "Hello there."))
    }

    @Test func eachChangeGetsTheReasonOfItsEdit() {
        var chat = Chat()
        var segs = Diff.segments("The meeting is in spring. It is very long.", "The meeting is in April. It is long.")
        chat.learnWhy(&segs, [["new": "in April", "why": "More exact"], ["old": "very ", "why": "Filler"]])
        #expect(segs.filter(\.isChange).map(\.why) == ["More exact", "Filler"])
        #expect(chat.why == ["spring→April": "More exact", " very→": "Filler"])
        #expect(chat.why("spring", "April") == "More exact")
        #expect(chat.why("a", "b") == nil)  // not a change from Claude

        var other = Chat()
        var s2 = Diff.segments("a b c d", "a x c y")
        other.learnWhy(&s2, [["new": "y", "why": "second"], ["new": "x", "why": "first"], ["new": "nothing", "why": "none"]])
        #expect(other.why == ["b→x": "first", "d→y": "second"])
    }

    @Test func claudesCommentsAreFound() {
        let found = Ask.claudeComments("Hi {==there==}{>>Why?<<}{>>Claude: Because.<<} and {>>claude: a pin<<} {>>mine<<}")
        #expect(found.map { "\($0.0)|\($0.1)" } == ["there|Claude: Because.", "|claude: a pin"])
    }

    @Test func rejectAllIsNotARejectionOfEachChange() {
        var chat = Chat()
        let a = Chat.Edit(was: "in spring", now: "in April"), b = Chat.Edit(was: "x", now: "y")
        chat.msgs = [Chat.Message(who: "note", text: "", no: [a]), Chat.Message(who: "note", text: "", no: [b], all: true)]
        #expect(chat.rejected == [a])
    }

    @Test func theChatIsKeptForEachFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("redline-chat-\(UUID().uuidString)")
        let was = Store.dir
        Store.dir = dir  // never the app's own store
        defer { Store.dir = was; try? FileManager.default.removeItem(at: dir) }
        let file = URL(fileURLWithPath: "/tmp/some draft.md")
        var chat = Chat()
        chat.session = "s1"
        chat.msgs.append(Chat.Message(who: "you", text: "Make it short", sel: "the words"))
        chat.save(file)
        let back = Chat.load(file)
        #expect(back.session == "s1" && back.msgs.first?.sel == "the words")
        #expect(Chat.load(URL(fileURLWithPath: "/tmp/other.md")).msgs.isEmpty)
    }
}
