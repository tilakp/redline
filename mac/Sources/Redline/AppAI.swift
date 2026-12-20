import AppKit

/// AI suggestions: a model returns a revised text, and Redline shows the differences as tracked changes.
/// A writing style shows the new text in place of the old text; you keep the new or the old text.
/// Reader Check adds Claude's comments. The style sheet learns from the changes that you reject.
extension AppController {
    var localOnly: Bool { defaults.bool(forKey: "localOnly") }
    var chatProvider: String { localOnly ? "apple" : defaults.string(forKey: "chatProvider") == "codex" ? "codex" : "claude" }
    var assistantName: String { AI.names[chatProvider] ?? "Claude" }
    var aiProvider: String { localOnly ? "apple" : defaults.string(forKey: "aiProvider") ?? "claude" }
    var claudeModel: String { defaults.string(forKey: "claudeModel") ?? "sonnet" }
    var ollamaModel: String? { defaults.string(forKey: "ollamaModel") }

    func modelName(_ provider: String, _ fallbackFrom: String?) -> String {
        let name = provider == "claude" ? "Claude " + (AI.claudeModels.first { $0.0 == claudeModel }?.1 ?? "") : AI.names[provider] ?? provider
        return name.trimmingCharacters(in: .whitespaces) + (fallbackFrom.map { " (Claude failed: \(Ask.short($0, 50)))" } ?? "")
    }

    @objc func proofread(_ sender: Any?) { aiSuggest("proofread") }
    @objc func tighten(_ sender: Any?) { aiSuggest("tighten") }

    // MARK: suggestions

    /// The selected text, or all text if nothing is selected. When Claude fails, a model on this Mac does the work.
    func aiSuggest(_ id: String, fallbackFrom: String? = nil, range given: NSRange? = nil) {
        guard let t = AI.kind(id) else { return }
        if (aiBusy && fallbackFrom == nil) || asking { return say("Still working. Press ⌘. to stop.") }
        if fallbackFrom == nil {
            keepComment()
            guard save() == .ready else { return }
        }
        if url == nil || mode != .write { endAi(); return say("Finish the review first.") }
        var r = given ?? editor.selectedRange()
        var text = Format.finalText(editor.store.attributedSubstring(from: r))
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {  // nothing selected: the whole text
            r = NSRange(location: 0, length: editor.store.length)
            text = Format.finalText(editor.store)
        }
        if Tracking.changes(in: editor.store).contains(where: { NSIntersectionRange($0, r).length > 0 }) {
            endAi()
            return say("Accept or reject the tracked changes first.")
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { endAi(); return say("There is no text to check.") }
        aiBusy = true
        aiStopped = false
        editor.isEditable = false
        let start: (String) -> Void = { [weak self] provider in self?.runSuggest(id, t, provider, r, text, fallbackFrom) }
        if fallbackFrom != nil {
            aiFallback(start)
        } else if aiProvider == "ollama" && ollamaModel == nil {
            AIRun.ollamaModels { [weak self] m in
                if let first = m?.first { self?.defaults.set(first, forKey: "ollamaModel") }
                start("ollama")
            }
        } else {
            start(aiProvider)
        }
    }

    /// When Claude fails: Ollama if it is running, otherwise Apple Intelligence.
    private func aiFallback(_ done: @escaping (String) -> Void) {
        guard !localOnly else { return done("apple") }
        AIRun.ollamaModels { [weak self] models in
            guard let self, let models, !models.isEmpty else { return done("apple") }
            if !models.contains(self.ollamaModel ?? "") { self.defaults.set(models[0], forKey: "ollamaModel") }
            done("ollama")
        }
    }

    private func runSuggest(_ id: String, _ t: AI.Kind, _ provider: String, _ r: NSRange, _ text: String, _ fallbackFrom: String?) {
        guard let url, let dir else { return endAi() }
        let name = AI.names[provider] ?? provider, structured = provider == "claude" || provider == "codex", asList = structured && t.name == nil
        let chunks = t.name != nil ? [text] : AI.chunks(text, max: provider == "apple" ? 1500 : 12000)  // a new style needs the whole text
        let sheet = sheetRules(), run = AIRun()
        aiRun = run
        var out = "", edits: [[String: String]] = []

        func failed(_ message: String) {
            let why = String(message.trimmingCharacters(in: .whitespacesAndNewlines).replacing(#"\s+"#, with: " ").prefix(100))
            if provider == "claude" { return aiSuggest(id, fallbackFrom: why, range: r) }  // try a model on this Mac
            endAi()
            say("\(name): \(why)", loud: true)
        }

        func finish() {
            endAi()
            if aiStopped { return say("Stopped.") }
            guard mode == .write, self.url == url, NSMaxRange(r) <= editor.store.length,
                  Format.finalText(editor.store.attributedSubstring(from: r)) == text else {
                return say("The text changed while \(name) was working. Try again.")  // for example, you opened another file
            }
            if let style = t.name { return showRewrite(r, old: text, new: out, style: style, provider: provider, fallbackFrom: fallbackFrom) }
            applyRevision(r, out, done: fallbackFrom.map { "Claude failed (\($0)). Suggestions from \(name) shown as tracked changes." }
                          ?? "Suggestions from \(name) shown as tracked changes.", none: "No changes suggested.")
            noteAiRun(id, provider, fallbackFrom, text, out, edits)
            editor.setSelectedRange(NSRange(location: r.location, length: 0))
        }

        func step(_ i: Int) {
            guard i < chunks.count else { return finish() }
            let c = chunks[i], body = c.trimmingCharacters(in: .whitespacesAndNewlines)
            if body.isEmpty { out += c; return step(i + 1) }
            say("\(t.label) · \(name) · \(r.length == editor.store.length ? "draft" : "selection")…\(chunks.count > 1 ? " (\(i + 1) of \(chunks.count))" : "") ⌘. stops")
            let no = structured ? chat.rejected.filter { c.contains($0.was) } : []
            let task = t.task + (no.isEmpty ? "" : "\nThe user rejected these changes before. Do not make them again:\n\(Ask.asEdits(no))")
            let system = (t.name != nil ? AI.rewrite : structured ? AI.edits : AI.system) + sheet
            run.ask(provider, model: structured ? claudeModel : ollamaModel ?? "", system: system, prompt: "\(task)\n\nText:\n\(body)", in: dir) { result in
                if self.aiStopped { return finish() }
                switch result {
                case .failure(let e): failed(e.message)
                case .success(let reply):
                    let lead = c.matches(#"^\s*"#).first ?? "", trail = c.matches(#"\s*$"#).first ?? ""
                    if asList {
                        guard let list = Ask.lastList(reply) else { return failed("the reply was not readable") }
                        edits += list
                        out += lead + AI.applyEdits(body, list) + trail
                    } else {
                        out += lead + AI.cleanReply(reply).trimmingCharacters(in: .whitespacesAndNewlines) + trail
                    }
                    step(i + 1)
                }
            }
        }
        step(0)
    }

    func endAi() {
        aiBusy = false
        aiRun = nil
        if mode == .write { editor.isEditable = true }
        openPending()
    }

    /// The other text in place of the range, as tracked changes (keep: as plain text). Comments stay where their words stay.
    func applyRevision(_ r: NSRange, _ other: String, done: String, none: String, keep: Bool = false) {
        let a = UUID().uuidString, b = UUID().uuidString  // markers for the ends of the range
        let copy = NSMutableAttributedString(attributedString: editor.store)
        func marker(_ s: String, like i: Int) -> NSAttributedString {
            var attrs = i >= 0 && i < copy.length ? copy.attributes(at: i, effectiveRange: nil) : [:]
            attrs[.pin] = nil
            attrs[.change] = nil
            return NSAttributedString(string: s, attributes: attrs)
        }
        copy.insert(marker(b, like: NSMaxRange(r) - 1), at: NSMaxRange(r))
        copy.insert(marker(a, like: r.location), at: r.location)
        let raw = Format.serialize(copy, log: []) as NSString
        let i = raw.range(of: a).location, j = raw.range(of: b).location
        guard i != NSNotFound, j != NSNotFound, i + a.utf16.count <= j else { return }
        let mine = raw.substring(with: NSRange(location: i + a.utf16.count, length: j - i - a.utf16.count))
        let other = mine.hasSuffix("\n") ? other : other.replacing(#"\n+$"#, with: "")
        var result = Diff.compareMarkup(mine, other)
        if keep {  // a comment on words that are gone stays, as a comment at that point
            result = result.replacing(#"\{\+\+([\s\S]*?)\+\+\}|\{--([\s\S]*?)--\}"#, with: "$1").replacing(#"\{====\}"#, with: "")
        }
        if result == mine { return say(none) }
        let full = raw.substring(to: i) + result + raw.substring(from: j + b.utf16.count)
        editor.replaceAll(with: Format.parse(full).text)
        editor.setSelectedRange(NSRange(location: min(r.location, editor.store.length), length: 0))
        say(done)
    }

    func noteAiRun(_ id: String, _ provider: String, _ fallbackFrom: String?, _ before: String, _ after: String, _ edits: [[String: String]]) {
        var segs = Diff.segments(before, after)
        chat.learnWhy(&segs, edits)
        let ch = segs.filter(\.isChange)
        let what = "\(id == "proofread" ? "Proofread" : "Tighten") with \(modelName(provider, fallbackFrom))"
        let n = ch.isEmpty ? "no changes" : "\(ch.count) change\(ch.count == 1 ? "" : "s") shown as tracked changes"
        let list = ch.prefix(30).map { "- \"\($0.del)\" → \"\($0.ins)\"" }.joined(separator: "\n")
        chatNote("\(what): \(n).", "\(what) suggested these changes (the user accepts or rejects each one):\n\(list.isEmpty ? "- none" : list)")
    }

    // MARK: decisions on tracked changes in write mode

    /// Accepts or rejects tracked changes. What you decide on Claude's changes goes to Claude and to the style sheet.
    func decideChanges(_ ranges: [NSRange], accept: Bool) -> Bool {
        let s = editor.store, ns = s.string as NSString
        var list: [Chat.Edit] = []
        for r in ranges {
            let part = s.attributedSubstring(from: r), del = Format.originalText(part), ins = Format.finalText(part)
            guard chat.why(del, ins) != nil else { continue }
            let before = Format.finalText(s.attributedSubstring(from: NSRange(location: max(0, r.location - 60), length: min(60, r.location))))
            let afterLen = min(60, ns.length - NSMaxRange(r))
            let after = Format.finalText(s.attributedSubstring(from: NSRange(location: NSMaxRange(r), length: afterLen)))
            list.append(Ask.inWords(before, del, ins, after))
        }
        guard editor.decide(ranges, accept: accept) else { return false }
        noteDecision(list, accept: accept, all: ranges.count > 1)
        if Tracking.changes(in: editor.store).isEmpty { learnRules() }
        return true
    }

    // MARK: writing styles

    @objc func writingStyles(_ sender: Any?) {
        guard url != nil else { return }
        if mode != .write { return say("Finish the review first.") }
        let part = Format.finalText(editor.store.attributedSubstring(from: editor.selectedRange())).trimmingCharacters(in: .whitespacesAndNewlines) != ""
        let rows = AI.kinds.compactMap { k -> Picker.Row? in
            guard let name = k.kind.name else { return nil }
            return Picker.Row(title: name, info: k.kind.about ?? "") { [weak self] in self?.aiSuggest(k.id) }
        }
        let p = Picker(title: "Writing styles", note: "\(AI.names[aiProvider] ?? "Claude") writes the \(part ? "selected" : "whole") text again in the style that you pick. Then you keep the new or the old text.", rows: rows)
        picker = p
        p.open(in: window)
    }

    func showRewrite(_ r: NSRange, old: String, new: String, style: String, provider: String, fallbackFrom: String?) {
        let note = "\(style) with \(modelName(provider, fallbackFrom))"
        hidePopup()
        rewrite = Rewrite(range: r, old: old, new: new, style: style, note: note, saved: NSAttributedString(attributedString: editor.store),
                          caret: editor.selectedRange().location)
        mode = .rewrite
        editor.isEditable = false
        showRewriteText(new)
        rewriteTitle.stringValue = "\(style)\(fallbackFrom != nil ? ", by \(AI.names[provider] ?? provider)" : ""): \(Self.words(new)) words, was \(Self.words(old))"
        let f = AI.factDiff(old, new), quote = { (l: [String]) in l.prefix(5).map { "“\($0)”" }.joined(separator: ", ") }
        rewriteFacts.stringValue = [f.gone.isEmpty ? nil : "Not in the new text: \(quote(f.gone)).",
                                    f.added.isEmpty ? nil : "Not in the old text: \(quote(f.added))."].compactMap { $0 }.joined(separator: " ")
        rewriteFacts.isHidden = rewriteFacts.stringValue.isEmpty
        rewriteShow.title = "Show old text"
        changeBar.isHidden = true
        rewriteBar.isHidden = false
        renderComments()
        say(fallbackFrom.map { "Claude failed (\($0))." } ?? "Keep the new or the old text.")
    }

    /// The text with the new (or the old) words in place of the range; the rest is dim.
    private func showRewriteText(_ words: String) {
        guard let rw = rewrite else { return }
        let y = scroll.contentView.bounds.origin.y
        let s = NSMutableAttributedString(attributedString: rw.saved.attributedSubstring(from: NSRange(location: 0, length: rw.range.location)))
        s.addAttribute(.outside, value: true, range: NSRange(location: 0, length: s.length))
        if words == rw.old {
            s.append(rw.saved.attributedSubstring(from: rw.range))
        } else {
            s.append(NSAttributedString(string: words))
        }
        let end = NSMutableAttributedString(attributedString: rw.saved.attributedSubstring(from: NSRange(location: NSMaxRange(rw.range), length: rw.saved.length - NSMaxRange(rw.range))))
        end.addAttribute(.outside, value: true, range: NSRange(location: 0, length: end.length))
        s.append(end)
        editor.display(s)
        editor.setSelectedRange(NSRange(location: rw.range.location, length: 0))
        keepScroll(y)
        // the new words in view
        if let lm = editor.layoutManager, let tc = editor.textContainer {
            let g = lm.glyphRange(forCharacterRange: NSRange(location: rw.range.location, length: 0), actualCharacterRange: nil)
            let top = lm.boundingRect(forGlyphRange: g, in: tc).minY + editor.textContainerOrigin.y, visible = scroll.contentView.bounds
            if top < visible.minY + 60 || top > visible.maxY - 120 { smooth.go(to: max(0, top - 120), animated: true) }
        }
    }

    @objc func toggleRewriteText(_ sender: Any?) {
        guard let rw = rewrite else { return }
        let old = rewriteShow.title == "Show old text"
        showRewriteText(old ? rw.old : rw.new)
        rewriteShow.title = old ? "Show new text" : "Show old text"
    }

    @objc func keepOldText(_ sender: Any?) { endRewrite(false) }
    @objc func keepNewText(_ sender: Any?) { endRewrite(true) }

    func endRewrite(_ keep: Bool) {
        guard let rw = rewrite else { return }
        let y = scroll.contentView.bounds.origin.y
        rewrite = nil
        mode = .write
        rewriteBar.isHidden = true
        editor.display(rw.saved)  // the text as it was: the undo steps fit it again
        editor.isEditable = true
        keepScroll(y)
        if keep {
            applyRevision(rw.range, rw.new, done: "⌘Z brings back the old text.", none: "The new text is the same as the old text.", keep: true)
        } else {
            editor.setSelectedRange(NSRange(location: min(rw.caret, editor.store.length), length: 0))
            say("You kept the old text.")
        }
        updateCounts()
        window.makeFirstResponder(editor)
        if !rw.note.isEmpty {
            chatNote("\(rw.note): you kept the \(keep ? "new" : "old") text.",
                     "The user asked for the text in the style \"\(rw.style)\" and kept the \(keep ? "new text. Read the file again before you edit it." : "old text.")")
        }
    }

    static func words(_ s: String) -> Int {
        var n = 0
        s.enumerateSubstrings(in: s.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in n += 1 }
        return n
    }

    // MARK: reader check

    @objc func readerCheck(_ sender: Any?) {
        guard url != nil else { return }
        if mode != .write { return say("Finish the review first.") }
        let d = Dialog(title: "Reader check", note: "\(assistantName) reads the entire draft as this person and adds a maximum of four comments to your text.")
        let who = NSTextField(string: chat.reader?.who ?? ""), goal = NSTextField(string: chat.reader?.goal ?? "")
        who.placeholderString = "My manager, who must approve the budget"
        goal.placeholderString = "Approval before Friday"
        for (label, field) in [("Who will read the text?", who), ("What do you want from this person?", goal)] {
            d.add(NSTextField(labelWithString: label))
            d.add(field)
        }
        d.buttons(main: "Ask \(assistantName)") { [weak self] in
            self?.runReaderCheck(who: who.stringValue.trimmingCharacters(in: .whitespaces), goal: goal.stringValue.trimmingCharacters(in: .whitespaces))
        }
        dialog = d
        d.open(in: window)
        d.panel.makeFirstResponder(who)
    }

    func runReaderCheck(who: String, goal: String) {
        if busy { return say("Claude is still working. Press ⌘. to stop.") }
        guard let dir, mode == .write else { return }
        keepComment()
        guard save() == .ready else { return }
        window.makeFirstResponder(editor)
        let text = Format.finalText(editor.store)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return say("There is no text to read.") }
        chat.reader = Chat.Reader(who: who, goal: goal)
        saveChat()
        aiBusy = true
        aiStopped = false
        editor.isEditable = false
        say("\(assistantName) reads the text… ⌘. stops")
        let run = AIRun()
        aiRun = run
        let prompt = "Reader: \(who.isEmpty ? "a busy person who sees this subject for the first time" : who)\nWhat the writer wants: \(goal.isEmpty ? "not given; find it in the draft" : goal)\n\nDraft:\n\(text.trimmingCharacters(in: .whitespacesAndNewlines))"
        run.ask(chatProvider, model: claudeModel, system: AI.reader, prompt: prompt, in: dir) { [weak self] result in
            guard let self else { return }
            self.endAi()
            if self.aiStopped { return self.say("Stopped.") }
            var notes: [[String: String]]
            switch result {
            case .failure(let e): return self.say("\(self.assistantName): " + Ask.short(e.message, 200), loud: true)
            case .success(let reply):
                guard let list = Ask.lastList(reply) else { return self.say("\(self.assistantName): the reply was not readable", loud: true) }
                notes = list
            }
            guard self.mode == .write, Format.finalText(self.editor.store) == text else {
                return self.say("The text changed while Claude was reading. Try again.")
            }
            notes = Array(notes.filter { !($0["note"] ?? "").isEmpty }.prefix(4))
            let n = notes.count, what = "Reader check\(who.isEmpty ? "" : " (\(Ask.short(who, 40)))"): \(n > 0 ? "\(n) comment\(n == 1 ? "" : "s")" : "no comments")."
            if n > 0 {
                self.editor.undoManager?.beginUndoGrouping()
                for x in notes { self.editor.addNote(x["quote"] ?? "", "\(self.assistantName): " + (x["note"] ?? "")) }
                self.editor.undoManager?.endUndoGrouping()
                self.showSidebar(.comments)
            }
            self.chatNote(what, what + notes.map { "\n- on \"\($0["quote"] ?? "")\": \($0["note"] ?? "")" }.joined())
            self.say(n > 0 ? "Claude added \(n) comment\(n == 1 ? "" : "s"). ⌘Z removes \(n == 1 ? "it" : "them")." : "No comments: this reader can act on the text as it is.")
        }
    }

    // MARK: settings

    @objc func openSettings(_ sender: Any?) {
        guard !busy else { return say("Stop the current request before changing models.") }
        let d = Dialog(title: "Settings", note: "Proofread, Tighten and Writing Styles send the selection or the whole draft and your style rules.")
        let codex = NSButton(radioButtonWithTitle: "Codex", target: nil, action: nil)
        let apple = NSButton(radioButtonWithTitle: "Apple Intelligence", target: nil, action: nil)
        let ollama = NSButton(radioButtonWithTitle: "Ollama", target: nil, action: nil)
        let claude = NSButton(radioButtonWithTitle: "Claude", target: nil, action: nil)
        for b in [apple, ollama, claude, codex] { b.target = self; b.action = #selector(radioClicked(_:)) }
        let choice = ["codex": codex, "apple": apple, "ollama": ollama, "claude": claude]
        choice[defaults.string(forKey: "aiProvider") ?? "claude"]?.state = .on
        let appleState = Dialog.note(""), ollamaState = Dialog.note("checking…")
        let ollamaModels = NSPopUpButton(), claudeModels = NSPopUpButton()
        for (id, name) in AI.claudeModels { claudeModels.addItem(withTitle: name); claudeModels.lastItem?.representedObject = id }
        claudeModels.selectItem(at: AI.claudeModels.firstIndex { $0.0 == claudeModel } ?? 0)
        ollamaModels.isHidden = true
        let row = { (views: [NSView]) -> NSStackView in let s = NSStackView(views: views); s.spacing = 8; return s }
        d.add(row([apple, appleState]))
        d.add(row([ollama, ollamaModels, ollamaState]))
        d.add(row([claude, claudeModels, Dialog.note("about 1,000 tokens per paragraph")]))
        d.add(Dialog.note("If Claude fails (usage limit, sign-in, network), Redline uses Ollama if it is running, otherwise Apple Intelligence."))
        d.add(row([codex, Dialog.note("Uses your Codex CLI model.")]))
        let agent = NSPopUpButton()
        agent.addItems(withTitles: ["Claude", "Codex"])
        agent.selectItem(at: defaults.string(forKey: "chatProvider") == "codex" ? 1 : 0)
        d.add(row([Dialog.note("Chat and Reader Check · whole draft"), agent]))
        let local = NSButton(checkboxWithTitle: "Local only · Apple Intelligence for all requests", target: nil, action: nil)
        local.state = localOnly ? .on : .off
        d.add(local)
        d.add(Dialog.note("Local only disables network models and automatic rule suggestions. If Apple Intelligence is unavailable, the request stops."))
        let status = AIRun.appleStatus
        appleState.stringValue = status == "available" ? "on this Mac" : "not available: \(status)"
        if localOnly {
            ollamaState.stringValue = "off in local mode"
        } else {
            AIRun.ollamaModels { [weak self] models in
                guard let models else { return ollamaState.stringValue = "not running" }
                ollamaModels.addItems(withTitles: models)
                if let m = self?.ollamaModel, models.contains(m) { ollamaModels.selectItem(withTitle: m) }
                ollamaModels.isHidden = models.isEmpty
                ollamaState.stringValue = models.isEmpty ? "no models installed" : ""
            }
        }
        d.buttons(main: "Save") { [weak self] in
            guard let self else { return }
            let provider = choice.first { $0.value.state == .on }?.key ?? "claude"
            guard !self.busy else { return self.say("Finish the request before changing models.") }
            self.defaults.set(local.state == .on, forKey: "localOnly")
            self.defaults.set(agent.indexOfSelectedItem == 1 ? "codex" : "claude", forKey: "chatProvider")
            if self.localOnly { self.learnRun?.stop() }
            self.defaults.set(provider, forKey: "aiProvider")
            self.renderChat()
            if let m = ollamaModels.titleOfSelectedItem { self.defaults.set(m, forKey: "ollamaModel") }
            self.defaults.set(claudeModels.selectedItem?.representedObject as? String ?? "sonnet", forKey: "claudeModel")
            self.say("AI suggestions use \(self.modelName(self.aiProvider, nil)).")
        }
        dialog = d
        d.open(in: window)
    }

    @objc private func radioClicked(_ sender: NSButton) {
        guard let row = sender.superview?.superview else { return }
        for case let s as NSStackView in row.subviews {
            for case let b as NSButton in s.views where b !== sender && b.action == #selector(radioClicked(_:)) { b.state = .off }
        }
    }

    // MARK: the style sheet

    var sheetURL: URL? { draftsFolder(ask: false)?.appendingPathComponent("style-sheet.md") }

    /// The user's rules for all drafts, at the end of the system prompt.
    func sheetRules() -> String {
        let s = sheetText()
        return s.isEmpty ? "" : "\n\nThe user's style sheet for all drafts. Follow it in every edit, unless the user asks for something else:\n\(s)"
    }

    private func sheetText() -> String {
        guard let u = sheetURL, let raw = try? String(contentsOf: u, encoding: .utf8) else { return "" }
        return Format.plain(Format.splitLog(raw).body).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @objc func openStyleSheet(_ sender: Any?) {
        if busy { return say("Claude is still working. Press ⌘. to stop.") }
        if mode != .write { return say("Finish the review first.") }
        guard let u = draftsFolder(ask: true)?.appendingPathComponent("style-sheet.md") else { return }
        guard save() == .ready else { return }
        if !FileManager.default.fileExists(atPath: u.path) {
            do { try Data(AI.sheetNew.utf8).write(to: u, options: .withoutOverwriting) }
            catch { return say(error.localizedDescription, loud: true) }
        }
        open(u)
    }

    /// Claude suggests rules from the changes that you rejected one at a time; you add or skip each rule in the Claude tab.
    /// It runs in the background when you have decided on the last change.
    func learnRules() {
        guard chatProvider == "claude", !learning, !learn.no.isEmpty, let dir = dir ?? draftsFolder(ask: false) else { return }
        learning = true
        let no = learn.no
        let sheet = ([sheetText()] + learn.rules.map { "- " + $0 }).filter { !$0.isEmpty }.joined(separator: "\n")
        let run = AIRun()
        learnRun = run
        run.ask("claude", model: claudeModel, system: AI.rules, prompt: "Current sheet:\n\(sheet.isEmpty ? "(empty)" : sheet)\n\nChanges that the writer rejected:\n\(Ask.asEdits(Array(no.suffix(30))))", in: dir) { [weak self] result in
            guard let self else { return }
            self.learning = false
            self.learnRun = nil
            guard case .success(let reply) = result, let rules = Ask.lastStrings(reply) else { return }  // Claude is not there: the changes wait
            self.learn.no.removeAll { no.contains($0) }
            self.learn.rules += rules
            self.learn.save()
            self.renderChat()
            if !rules.isEmpty { self.say("Claude suggests \(rules.count == 1 ? "a rule" : "\(rules.count) rules") for all drafts. See the Claude tab (⌘K).") }
        }
    }

    func dropRule(_ rule: String) {
        learn.rules.removeAll { $0 == rule }
        learn.save()
        renderChat()
    }

    func addRule(_ rule: String) {
        guard let u = draftsFolder(ask: true)?.appendingPathComponent("style-sheet.md") else { return }
        let isOpen = url == u
        if isOpen && mode != .write { return say("Finish the review first.") }
        if isOpen && save() != .ready { return }
        let exists = FileManager.default.fileExists(atPath: u.path)
        let raw: String
        do { raw = exists ? try String(contentsOf: u, encoding: .utf8) : AI.sheetNew }
        catch { return say(error.localizedDescription, loud: true) }
        let (body, log) = Format.splitLog(raw)
        let old = body.replacing(#"\s+$"#, with: "")
        let text = Format.joinLog(old + (old.range(of: #"(^|\n)- [^\n]*$"#, options: .regularExpression) != nil ? "\n" : "\n\n") + "- \(rule)\n", log)
        do {
            if exists { try Store.replace(u, expecting: raw, with: text) }
            else { try Data(text.utf8).write(to: u, options: .withoutOverwriting) }
        } catch { return say("Style sheet: \(error.localizedDescription)", loud: true) }
        if (isOpen ? session.baseline : Store.baseline(u)) == raw {
            if isOpen { setBaseline(text) } else if !Store.setBaseline(text, u) { say("Cannot save the style sheet baseline.", loud: true) }
        }
        if isOpen { checkDisk(force: true) }
        dropRule(rule)
        say("Added to your style sheet (Review menu).")
    }
}

/// A writing style that waits for your choice: the new or the old text.
struct Rewrite {
    var range: NSRange
    var old: String
    var new: String
    var style: String
    var note: String            // for the chat ("" : no note)
    var saved: NSAttributedString
    var caret: Int
}

/// The changes that you rejected (across files), and the rules that wait for you.
struct Learn: Codable {
    var no: [Chat.Edit] = []
    var rules: [String] = []

    static func load() -> Learn {
        (try? Data(contentsOf: Store.dir.appendingPathComponent("learn.json"))).flatMap { try? JSONDecoder().decode(Learn.self, from: $0) } ?? Learn()
    }

    func save() {
        try? FileManager.default.createDirectory(at: Store.dir, withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: Store.dir.appendingPathComponent("learn.json"), options: .atomic)
    }
}
