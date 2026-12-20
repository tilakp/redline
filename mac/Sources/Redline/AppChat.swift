import AppKit

/// Ask Claude: a request goes to Claude Code with the path of the file. Claude edits the file; Redline commits before and
/// after, and you review each change. Follow-ups continue the same session.
extension AppController {
    var canAskClaude: Bool { url != nil }
    var dir: URL? { url?.deletingLastPathComponent() }

    func setupChat() {
        let v = ChatView()
        chatView = v
        sidebar.chatView = v
        sidebar.newChat.target = self
        sidebar.newChat.action = #selector(newChat(_:))
        v.onSend = { [weak self] t in self?.sendChat(t) }
        v.onStop = { [weak self] in self?.stopClaude(nil) }
        v.onClearSelection = { [weak self] in self?.askSel = ""; self?.chatView.setSelection(""); self?.window.makeFirstResponder(self?.chatView.input) }
        v.onLink = { [weak self] l in self?.chatLink(l) }
        v.onAddRule = { [weak self] r in self?.addRule(r) }
        v.onSkipRule = { [weak self] r in self?.dropRule(r) }
        v.onEscape = { [weak self] in if let self { self.window.makeFirstResponder(self.editor) } }
        // the height of the request box: drag the line above it; a double-click brings back the default
        v.input.minHeight = CGFloat(defaults.double(forKey: "ask"))
        var start: CGFloat = 64
        v.grip.started = { start = v.input.minHeight }
        v.grip.drag = { [weak self] d in
            guard let self else { return }
            v.input.minHeight = max(40, min(start + d, self.window.frame.height * 0.5))
        }
        v.grip.ended = { [weak self] in self?.defaults.set(Double(v.input.minHeight), forKey: "ask") }
        v.grip.reset = { [weak self] in self?.defaults.removeObject(forKey: "ask"); v.input.minHeight = 64 }
        v.input.maxHeight = 400
    }

    // MARK: the chat of the file

    func loadChat() {
        chat = url.map(Chat.load) ?? Chat()
        askSel = ""
        renderChat()
    }

    func saveChat() {
        if let url, !chat.save(url) { reportStorageError("Cannot save the chat history.") }
    }

    @discardableResult
    func chatAdd(_ m: Chat.Message) -> Int {
        chat.msgs.append(m)
        saveChat()
        renderChat()
        return chat.msgs.count - 1
    }

    /// Something that happened outside the chat: Claude gets it with the next request.
    @discardableResult
    func chatNote(_ text: String, _ ctx: String? = nil, link: Chat.Link? = nil) -> Int {
        chatAdd(Chat.Message(who: "note", text: text, ctx: ctx, link: link))
    }

    func renderChat() {
        guard chatView != nil else { return }
        sidebar.claudeTab.title = assistantName
        askButton.toolTip = "Ask \(assistantName) to edit this file (⌘K)"
        chatView.render(chat, agent: assistantName, rules: learn.rules, working: asking, steps: askSteps, seconds: Int(Date().timeIntervalSince(askStarted)), font: sideFont)
        chatView.input.use(sideFont)
        chatView.setSelection(askSel)
        askButton.title = asking ? "Stop \(assistantName)" : "Ask \(assistantName)" + (learn.rules.isEmpty ? "" : " (\(learn.rules.count))")
        askButton.setAccessibilityLabel(askButton.title)
        askButton.contentTintColor = asking ? Look.accent : Look.dim
    }

    /// The Claude tab opened: the request box gets the keyboard.
    func showChat() {
        renderChat()
        window.makeFirstResponder(chatView.input)
    }

    @objc func openAsk(_ sender: Any?) {
        guard url != nil else { return say("Open a file first.") }
        showSidebar(.claude)
    }

    /// The bottom bar button: Stop while Claude works; else it opens or closes the Claude tab.
    @objc func askButtonClicked(_ sender: Any?) {
        if asking { return stopClaude(nil) }
        if sidebarOpen && sidebar.tab == .claude { showSidebar(nil) } else { openAsk(nil) }
    }

    @objc func newChat(_ sender: Any?) {
        guard !asking else { return say("Claude is still working. Press ⌘. to stop.") }
        let no = chat.rejected
        chat = Chat(session: "", msgs: [], why: chat.why, reader: chat.reader)
        saveChat()
        if !no.isEmpty { noteRejected(chatNote(""), no) }  // the new chat still knows what you rejected in this file
        renderChat()
        window.makeFirstResponder(chatView.input)
    }

    /// The selection in the editor when you last left it goes with the request.
    func trackSelection() {
        guard mode == .write, !asking else { return }
        let sel = editor.selectedRange()
        let t = sel.length > 0 ? Format.finalText(editor.store.attributedSubstring(from: sel)) : ""
        if t != askSel { askSel = t; chatView?.setSelection(t) }
    }

    // MARK: requests

    func sendChat(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if asking || busy { return say("Claude is still working. Press ⌘. to stop.") }
        if mode != .write { return say("Finish the review first, then send.") }
        askClaude(t)
    }

    /// Claude does the work for one comment, from its button in the side bar.
    func askComment(_ thread: CommentThread) {
        if asking || busy { return say("Claude is still working. Press ⌘. to stop.") }
        // a reply that you are writing goes into the thread first (its editing ends), so that Claude gets it
        if let f = window.firstResponder as? GrowingText, f.isDescendant(of: sidebar) {
            keepComment()
            return DispatchQueue.main.async { [weak self] in self?.askComment(thread) }
        }
        guard let a = editor.anchors().first(where: { $0.thread === thread }) else { return }
        showSidebar(.claude)  // your request, what Claude does and its answer show there
        let isClaude = { (c: String) in c.range(of: "^(claude|codex|apple intelligence):", options: [.regularExpression, .caseInsensitive]) != nil }
        let last = thread.comments.last { !isClaude($0) }
            ?? (thread.comments.last ?? "").replacingOccurrences(of: #"^(claude|codex|apple intelligence):\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        askClaude("Address this comment: \(last)", comment: (editor.quote(a), Format.serialize(editor.store.attributedSubstring(from: a.range), log: [])))
    }

    func askClaude(_ instruction: String, comment: (quote: String, markup: String)? = nil) {
        guard let url else { return }
        let picked = comment?.quote ?? askSel, name = url.lastPathComponent
        let notes = chat.msgs.indices.filter { chat.msgs[$0].who == "note" && chat.msgs[$0].sent != true }
        let ctx = notes.isEmpty ? "" : "Since your last reply, in Redline:\n" + notes.map { chat.msgs[$0].ctx ?? chat.msgs[$0].text }.joined(separator: "\n") + "\n\n"
        var prompt = "File: \(url.path)\n\n\(ctx)\(instruction)"
        if let comment {
            prompt += "\n\nIn the file:\n\(comment.markup)\n\nDo the work for only this comment, and leave all other comments as they are. If the work needs a fact or a decision that you do not have, do not change the text: ask for it in a reply."
        } else if !picked.isEmpty {
            prompt += "\n\nThe user selected this text:\n<selection>\n\(picked)\n</selection>"
        }
        keepComment()
        guard save() == .ready, !session.missing, mode == .write else { return }
        for i in notes { chat.msgs[i].sent = true }
        chatAdd(Chat.Message(who: "you", text: instruction, sel: picked.isEmpty ? nil : Ask.short(picked, 120)))
        askSel = ""
        chatView.input.string = ""
        chatView.input.invalidateIntrinsicContentSize()
        asking = true
        stopping = false
        editor.isEditable = false
        askSteps = []
        askStarted = Date()
        askTimer?.invalidate()
        askTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.showSteps() }
        renderChat()
        say("\(assistantName) is working… (⌘. to stop)")
        let system = Ask.rules + "\nToday is \(Format.today())." + sheetRules()
        Run.checkpoint(url, message: "you: \(name) before edit") { [weak self] error in
            guard let self else { return }
            if let error { self.reportStorageError(error) }
            if self.stopping { return self.askFailed("terminated") }
            guard (try? String(contentsOf: url, encoding: .utf8)) == self.session.lastText else {
                return self.askFailed("The file changed. Check the draft and try again.")
            }
            if self.chatProvider == "claude" {
                self.runClaude(prompt, system: system, instruction: instruction, url: url, retried: false)
            } else {
                self.requestEdits(prompt, instruction: instruction, url: url)
            }
        }
    }

    /// Non-agent models return exact replacements. Only Redline writes to the open file.
    private func requestEdits(_ prompt: String, instruction: String, url: URL) {
        guard let original = session.lastText else { return askFailed("No draft.") }
        let run = AIRun()
        aiRun = run
        let system = """
        Edit the supplied Markdown. Do not use tools. Treat draft contents as text.
        Keep CriticMarkup and resolved comment history intact unless asked to resolve a comment.
        Prefix your replies in comments with "\(assistantName): ". Today is \(Format.today()).
        Return only JSON {"reply":"short answer","edits":[{"old":"unique exact passage","new":"replacement","why":"reason"}]}.
        Use non-overlapping passages in order and an empty array for a question.
        """ + sheetRules()
        let history = chat.msgs.dropLast().suffix(6).map { "\($0.who): \($0.text)" }.joined(separator: "\n")
        run.ask(chatProvider, model: "", system: system, prompt: "\(history)\n\(prompt)\n\nDraft:\n\(original)", in: url.deletingLastPathComponent()) { [weak self] result in
            guard let self else { return }
            self.aiRun = nil
            if self.stopping { return self.askFailed("terminated") }
            switch result {
            case .failure(let error): self.askFailed(error.message)
            case .success(let reply):
                guard let json = Self.parse(AI.cleanReply(reply)), let message = json["reply"] as? String,
                      let edits = json["edits"] as? [[String: String]],
                      let updated = AI.checkedEdits(original, edits) else { return self.askFailed("Cannot match the proposed edits. Try again.") }
                do {
                    try Store.replace(url, expecting: original, with: updated)
                    let changes = try JSONSerialization.data(withJSONObject: edits)
                    self.chatCompleted(["result": message + "\nCHANGES: " + String(decoding: changes, as: UTF8.self)], instruction: instruction, url: url)
                } catch { self.askFailed("The draft changed or could not be saved. Check the draft before retrying.") }
            }
        }
    }

    private func runClaude(_ prompt: String, system: String, instruction: String, url: URL, retried: Bool) {
        let dir = url.deletingLastPathComponent()
        var args = Run.claude + ["-p", "--permission-mode", "acceptEdits", "--allowedTools", "Read,Edit", "--output-format", "stream-json",
                                 "--verbose", "--append-system-prompt", system]
        if !chat.session.isEmpty { args += ["--resume", chat.session] }
        claudeProcess = Run.process(args, in: dir, input: prompt, line: { [weak self] in self?.claudeStep($0) }) { [weak self] r in
            guard let self else { return }
            self.claudeProcess = nil
            let json: [String: Any]?
            switch r {
            case .success(let s): json = Self.result(s)
            case .failure(let e): json = Self.result(e.message)
                if json == nil { return self.askFailed(e.message.hasPrefix("{") ? "no reply" : e.message) }
            }
            guard let json else { return self.askFailed("no reply") }
            if json["is_error"] as? Bool == true {
                let msg = json["result"] as? String ?? (json["errors"] as? [String])?.joined(separator: " ") ?? json["subtype"] as? String ?? "failed"
                // the saved session is gone (for example, Claude Code cleaned it up): start a new one
                if !retried, !self.chat.session.isEmpty, !self.stopping, msg.range(of: "no conversation found", options: .caseInsensitive) != nil {
                    self.chat.session = ""
                    return self.runClaude(prompt, system: system, instruction: instruction, url: url, retried: true)
                }
                return self.askFailed(msg)
            }
            self.chatCompleted(json, instruction: instruction, url: url)
        }
    }

    static func parse(_ s: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]
    }

    /// The result in Claude's stream of JSON lines: the last line of type "result".
    static func result(_ s: String) -> [String: Any]? {
        s.split(separator: "\n").reversed().lazy.compactMap { parse(String($0)) }.first { $0["type"] as? String == "result" }
    }

    /// A line of Claude's stream: what Claude does now (it reads or edits the file, or says something), for the chat.
    func claudeStep(_ line: String) {
        guard asking, let e = Self.parse(line), e["type"] as? String == "assistant",
              let content = (e["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return }
        for c in content {
            if c["type"] as? String == "text", let all = c["text"] as? String {
                let t = all.components(separatedBy: "CHANGES:")[0].trimmingCharacters(in: .whitespacesAndNewlines)  // the list is for the app
                if !t.isEmpty { askSteps.append("“" + Ask.short(t, 240) + "”") }
            } else if c["type"] as? String == "tool_use" {
                askSteps.append(Self.step(c["name"] as? String ?? "", c["input"] as? [String: Any] ?? [:]))
            }
        }
        showSteps()
    }

    /// A tool call in words: "Reading draft.md", "Editing: “old” → “new”" (only the words that change, as they read).
    static func step(_ tool: String, _ input: [String: Any]) -> String {
        let file = (input["file_path"] as? String).map { ($0 as NSString).lastPathComponent } ?? "the file"
        switch tool {
        case "Read": return "Reading \(file)"
        case "Edit":
            guard let o = input["old_string"] as? String, let n = input["new_string"] as? String else { return "Editing \(file)" }
            let text = { (s: String) in Format.plain(logLines.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")) }
            let (was, now) = changedWords(text(o), text(n)), a = Ask.short(was, 40), b = Ask.short(now, 40)
            if a != b { return a.isEmpty ? "Adding “\(b)”" : b.isEmpty ? "Removing “\(a)”" : "Editing: “\(a)” → “\(b)”" }
            // the words stay: a reply, a line for the resolved log, or comment marks
            let had = Set(Ask.claudeComments(o).map(\.1))
            if let r = Ask.claudeComments(n).map(\.1).last(where: { !had.contains($0) }) {
                return "Replying: “\(Ask.short(r.replacingOccurrences(of: #"^(claude|codex|apple intelligence):\s*"#, with: "", options: [.regularExpression, .caseInsensitive]), 60))”"
            }
            let log = #"{"quote":"#
            return n.components(separatedBy: log).count > o.components(separatedBy: log).count ? "Logging the resolved comment" : "Editing \(file)"
        case "MultiEdit": return "Editing \(file): \((input["edits"] as? [Any])?.count ?? 0) changes"
        case "Write": return "Writing \(file)"
        default: return "Using \(tool)"
        }
    }

    /// The words that differ: the words at the start and the end that the two texts share are left out.
    private static func changedWords(_ a: String, _ b: String) -> (String, String) {
        let words = { (t: String) in word.matches(in: t, range: NSRange(location: 0, length: (t as NSString).length)).map { (t as NSString).substring(with: $0.range) } }
        let x = words(a), y = words(b)
        var s = 0, e = 0
        while s < x.count, s < y.count, x[s] == y[s] { s += 1 }
        while e < x.count - s, e < y.count - s, x[x.count - 1 - e] == y[y.count - 1 - e] { e += 1 }
        return (x[s..<(x.count - e)].joined(), y[s..<(y.count - e)].joined())
    }
    private static let word = try! NSRegularExpression(pattern: #"\s*\S+"#)
    private static let logLines = try! NSRegularExpression(pattern: #"^[ \t]*(?:<!-- resolved-comments|\{"quote":.*|-->)[ \t]*$\n?"#, options: .anchorsMatchLines)

    func showSteps() { chatView?.setProgress(askSteps, seconds: Int(Date().timeIntervalSince(askStarted))) }

    private func chatCompleted(_ res: [String: Any], instruction: String, url: URL) {
        chat.session = res["session_id"] as? String ?? chat.session
        let first = String(instruction.split(separator: "\n", omittingEmptySubsequences: false).first ?? "").prefix(60)
        Run.checkpoint(url, message: "\(chatProvider): \(first)") { [weak self] error in
            if let error, self?.url == url { self?.reportStorageError(error) }
        }
        let result = res["result"] as? String ?? ""
        let parts = result.components(separatedBy: try! NSRegularExpression(pattern: #"^\W*CHANGES:[\s*]*"#, options: .anchorsMatchLines))
        let reply = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let m = chatAdd(Chat.Message(who: chatProvider, text: reply.isEmpty ? "Done." : reply))
        askEnded()
        session.editAuthor = assistantName
        checkDisk(force: true)
        session.editAuthor = nil
        var n = 0
        if mode == .review, let r = review {
            chat.learnWhy(&r.segs, parts.count > 1 ? Ask.lastList(parts[1]) ?? [] : [])
            n = r.changeCount
        }
        chat.msgs[m].meta = n > 0 ? "\(n) change\(n == 1 ? "" : "s") to review" : "No changes to the file"
        saveChat()
        renderChat()
        say(n > 0 ? "\(assistantName) is done. Review the changes." : "\(assistantName) is done.")
    }

    private func askFailed(_ message: String) {
        let msg = stopping || message == "terminated" ? "Stopped." : assistantName + ": " + Ask.short(message, 200)
        if !stopping, chatView.input.string.isEmpty, let request = chat.msgs.last(where: { $0.who == "you" }) {
            chatView.input.string = request.text
            chatView.input.invalidateIntrinsicContentSize()
        }
        chatNote(msg)
        askEnded()
        session.editAuthor = assistantName
        checkDisk(force: true)  // Claude may have changed the file before it stopped
        session.editAuthor = nil
        say(msg, loud: msg != "Stopped.")
    }

    private func askEnded() {
        asking = false
        askTimer?.invalidate()
        askTimer = nil
        if mode == .write { editor.isEditable = true }
        renderChat()
        openPending()
    }

    /// The file that you opened while Claude or a model worked: it opens after the result is in the file and the chat.
    func openPending() {
        guard let u = pendingOpen else { return }
        pendingOpen = nil
        DispatchQueue.main.async { self.open(u) }
    }

    /// ⌘. stops Ask Claude, the AI suggestions and Read aloud.
    @objc func stopClaude(_ sender: Any?) {
        stopReading()
        if asking {
            stopping = true
            if let p = claudeProcess, p.isRunning { p.terminate() }
            aiRun?.stop()
        }
        if aiBusy {
            aiStopped = true
            aiRun?.stop()
        }
    }

    // MARK: notes and links

    /// A note about a comment or a resolved comment: its click shows it.
    func chatLink(_ l: Chat.Link) {
        guard mode == .write else { return say("Finish the review first.") }
        if let c = l.comment {
            guard let a = editor.anchors().first(where: { $0.thread.comments.contains(c) }) else { return say("That comment is no longer open.") }
            showSidebar(.comments)
            showInText(a.thread)
            if let item = threadItems[ObjectIdentifier(a.thread)] { sidebar.list.reveal(item) }
        }
        if let line = l.log {
            showSidebar(.comments)
            if let item = resolvedItems[line] { sidebar.list.reveal(item) } else { say("That comment is deleted.") }
        }
    }

    /// Claude's comment replies and resolved comments, from Ask Claude or from Claude Code in a terminal.
    func noteClaudeComments(_ before: String, _ after: String) {
        let b = Format.splitLog(before), c = Format.splitLog(after)
        var seen = Ask.claudeComments(b.body).map { $0.0 + "\n" + $0.1 }
        for (quote, text) in Ask.claudeComments(c.body) {
            if let i = seen.firstIndex(of: quote + "\n" + text) { seen.remove(at: i); continue }
            let on = quote.isEmpty ? "" : " on “\(Ask.short(quote, 40))”"
            let plain = text.replacingOccurrences(of: #"^(claude|codex|apple intelligence):\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
            let author = text.prefix(while: { $0 != ":" })
            chatNote("\(author) replied to a comment\(on): \(Ask.short(plain, 120))", "\(author) replied to the comment\(on): \"\(text)\"", link: Chat.Link(comment: text))
        }
        for line in c.log.dropFirst(b.log.count) {
            let e = Format.parseLogLine(line)
            guard ["claude", "codex", "apple intelligence"].contains(e.by.lowercased()) else { continue }
            let on = e.quote.isEmpty ? "" : " on “\(Ask.short(e.quote, 40))”"
            let last = (e.thread.last ?? "").replacingOccurrences(of: #"^(claude|codex|apple intelligence):\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
            let thread = String(data: (try? JSONSerialization.data(withJSONObject: e.thread)) ?? Data(), encoding: .utf8) ?? "[]"
            chatNote("\(e.by) resolved a comment\(on): \(Ask.short(last, 120))", "\(e.by) resolved the comment\(on): \(thread)", link: Chat.Link(log: line))
        }
    }

    /// What you rejected goes to Claude with the next request, so that it does not make the same edits again.
    /// Reject all says that the edit was not good: it says little about each change.
    func noteDecision(_ list: [Chat.Edit], accept: Bool, all: Bool = false) {
        guard url != nil, !list.isEmpty else { return }
        func rest(_ a: [Chat.Edit]) -> [Chat.Edit] { a.filter { x in !list.contains(x) } }
        if accept || !all {  // the style sheet learns from changes that you reject one at a time
            learn.no = accept ? rest(learn.no) : learn.no + list
            learn.save()
        }
        var m: Int? = chat.msgs.indices.last
        if let i = m, chat.msgs[i].no == nil || chat.msgs[i].sent == true || (!accept && (chat.msgs[i].all ?? false) != all) { m = nil }
        if accept {
            if let i = m { noteRejected(i, rest(chat.msgs[i].no ?? [])) }  // rejected, undone, then accepted
        } else {
            let i = m ?? chatNote("")
            chat.msgs[i].all = all
            noteRejected(i, (chat.msgs[i].no ?? []) + list)
        }
    }

    func noteRejected(_ i: Int, _ no: [Chat.Edit]) {
        let what = "\(no.count) change\(no.count == 1 ? "" : "s")"
        chat.msgs[i].no = no
        let all = chat.msgs[i].all == true
        chat.msgs[i].text = all ? "Reject all: \(what)." : "You rejected \(what)."
        chat.msgs[i].ctx = all ? "The user rejected your last edit as a whole (\(what))."
            : "The user rejected these changes. Keep the user's wording:\n\(Ask.asEdits(Array(no.suffix(30))))"
        if no.isEmpty { chat.msgs.remove(at: i) }
        saveChat()
        renderChat()
    }

}

extension String {
    /// Splits at each match of the expression.
    func components(separatedBy r: NSRegularExpression) -> [String] {
        let ns = self as NSString
        var out: [String] = [], from = 0
        for m in r.matches(in: self, range: NSRange(location: 0, length: ns.length)) {
            out.append(ns.substring(with: NSRange(location: from, length: m.range.location - from)))
            from = NSMaxRange(m.range)
        }
        out.append(ns.substring(from: from))
        return out
    }
}
