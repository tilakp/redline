import Foundation
import Testing
@testable import Redline

/// The chat with Claude gives the same results as the web editor (the values come from its functions in Node).
@Suite struct ChatTests {
    @Test func theResultIsTheLastResultLineOfTheStream() {
        let stream = """
        {"type":"system","subtype":"init","session_id":"s1"}
        {"type":"assistant","message":{"content":[{"type":"text","text":"Reading."}]}}
        {"type":"result","is_error":false,"session_id":"s1","result":"Done."}

        """
        #expect(AppController.result(stream)?["result"] as? String == "Done.")
        #expect(AppController.result(#"{"type":"result","result":"One line"}"#)?["result"] as? String == "One line")
        #expect(AppController.result("Error: usage limit") == nil)
    }

    @Test func eachToolCallInWords() {
        #expect(AppController.step("Read", ["file_path": "/a/b/q3 update.md"]) == "Reading q3 update.md")
        // only the words that change, as they read: no comment markup
        #expect(AppController.step("Edit", ["old_string": "Spending in Q3 is {==growing fast==}{>>Claude, give a number here.<<} and we",
                                            "new_string": "Spending in Q3 is 12% higher than in Q2 and we"]) == "Editing: “growing fast” → “12% higher than in Q2”")
        #expect(AppController.step("Edit", ["old_string": "is fast, and we", "new_string": "is fast and we"]) == "Editing: “fast,” → “fast”")
        #expect(AppController.step("Edit", ["old_string": "It is really big.", "new_string": "It is big."]) == "Removing “really”")
        #expect(AppController.step("Edit", ["old_string": "It is big.", "new_string": "It is very big."]) == "Adding “very”")
        #expect(AppController.step("Edit", ["old_string": "in {==spring==}{>>Which month?<<} we",
                                            "new_string": "in {==spring==}{>>Which month?<<}{>>Claude: April or May?<<} we"]) == "Replying: “April or May?”")
        #expect(AppController.step("Edit", ["old_string": "in {==spring==}{>>Which month?<<} we", "new_string": "in spring we"]) == "Editing the file")
        // the change of words and the line for the log in one edit: the words count
        #expect(AppController.step("Edit", ["old_string": "meets {==in spring==}{>>Claude, change this to in April.<<} to plan.\n",
                                            "new_string": "meets in April to plan.\n\n<!-- resolved-comments\n{\"quote\":\"in spring\"}\n-->\n"])
                == "Editing: “spring” → “April”")
        #expect(AppController.step("Edit", ["old_string": "Sam\n", "new_string": "Sam\n\n<!-- resolved-comments\n{\"quote\":\"x\",\"by\":\"Claude\"}\n-->\n"])
                == "Logging the resolved comment")
        #expect(AppController.step("MultiEdit", ["file_path": "/a/b.md", "edits": [1, 2]]) == "Editing b.md: 2 changes")
        #expect(AppController.step("Bash", [:]) == "Using Bash")
    }

    @Test func linesComeWhileTheProgramRuns() async {
        let lines = await withCheckedContinuation { (done: CheckedContinuation<([String], String), Never>) in
            var got: [String] = []
            Run.process(["/bin/sh", "-c", "echo one; sleep 0.2; echo two; printf end"], in: URL(fileURLWithPath: "/tmp"),
                        line: { got.append($0) }) { r in done.resume(returning: (got, (try? r.get()) ?? "")) }
        }
        #expect(lines.0 == ["one", "two"])  // only full lines; all of the output goes to done
        #expect(lines.1 == "one\ntwo\nend")
    }

    @Test func aProgramThatStopsBeforeItReadsItsInputGivesAnError() async {
        // more input than a pipe holds, for a program that does not read it: the app must not stop (SIGPIPE)
        let r = await withCheckedContinuation { (done: CheckedContinuation<Result<String, RunError>, Never>) in
            Run.process(["/bin/sh", "-c", "exit 3"], in: URL(fileURLWithPath: "/tmp"), input: String(repeating: "x", count: 1_000_000)) {
                done.resume(returning: $0)
            }
        }
        guard case .failure(let e) = r else { Issue.record("no error"); return }
        #expect(e.message == "exit 3")
    }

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
