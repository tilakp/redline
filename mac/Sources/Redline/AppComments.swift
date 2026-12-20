import AppKit

/// The comments: the threads in the side bar, a new comment, reply, resolve, and the log of resolved comments.
extension AppController {
    var sideFont: NSFont { Look.sideFont(defaults.string(forKey: "font") ?? "duo", size: CGFloat(defaults.double(forKey: "size"))) }

    // MARK: the side bar

    /// Opens the side bar on a tab. One setting shows or hides everything about comments: the highlights and the side bar.
    func showSidebar(_ tab: Sidebar.Tab?) {
        keepComment()
        sidebarOpen = tab != nil
        if let tab { sidebar.show(tab) }
        sidebar.isHidden = !sidebarOpen
        scrollToEdge.isActive = !sidebarOpen
        scrollToSidebar.isActive = sidebarOpen
        editor.showComments = sidebarOpen
        renderComments()
        if tab == .claude { showChat() }
    }

    @objc func toggleComments(_ sender: Any?) {
        showSidebar(sidebarOpen && sidebar.tab == .comments ? nil : .comments)
    }

    /// The side bar width: drag its edge; a double-click brings back the default.
    func setupSidebarGrip() {
        var start: CGFloat = 0
        sidebar.grip.started = { [weak self] in start = self?.sidebarWidth.constant ?? 380 }
        sidebar.grip.drag = { [weak self] d in
            guard let self else { return }
            self.sidebarWidth.constant = self.fitWidth(start + d)
        }
        sidebar.grip.ended = { [weak self] in
            guard let self else { return }
            self.defaults.set(Double(self.sidebarWidth.constant), forKey: "panel")
        }
        sidebar.grip.reset = { [weak self] in
            guard let self else { return }
            self.defaults.removeObject(forKey: "panel")
            self.sidebarWidth.constant = self.fitWidth(380)
        }
    }

    /// The side bar is 260 points wide or more, and leaves 380 points for the text.
    func fitWidth(_ w: CGFloat) -> CGFloat {
        let room = (window.contentView?.bounds.width ?? 1200) - 380
        return max(260, min(w, max(260, room)))
    }

    // MARK: the threads

    /// Draws the list of comments again: the open threads, then the resolved ones (the last one first).
    /// Only when you see the list (showSidebar draws it when it opens): with many comments, drawing takes long.
    func renderComments() {
        guard sidebar != nil else { return }
        guard sidebarOpen, sidebar.tab == .comments else {
            shownComments = ""
            return setCommentsTitle(mode == .write ? editor.anchors().count : mode == .review ? review?.threads().count ?? 0 : 0)
        }
        let font = sideFont
        var views: [NSView] = []
        threadItems = [:]
        var n = 0
        if mode == .write {
            for a in editor.anchors() {
                let item = threadItem(a, font)
                threadItems[ObjectIdentifier(a.thread)] = item
                views.append(item)
                n += 1
            }
        } else if mode == .review, let r = review {
            reviewItems = r.threads().map { ($0, reviewItem($0, font)) }
            views += reviewItems.map(\.1)
            n = reviewItems.count
        }
        if n == 0 { views.append(padded(Label("Select text and click ✱ Comment.", font: .systemFont(ofSize: 12)))) }
        let lines = mode == .review ? review?.keptLog() ?? log : log  // in a review: with your decisions
        let resolved = lines.map(Format.parseLogLine)
        if !resolved.isEmpty {
            let head = NSStackView(views: [Label("Resolved · \(resolved.count)", font: .systemFont(ofSize: 13), lines: 1)])
            if mode == .write, resolved.count > 1 {
                let spacer = NSView()
                spacer.setContentHuggingPriority(.init(1), for: .horizontal)
                head.addArrangedSubview(spacer)
                head.addArrangedSubview(Sidebar.smallButton("Delete all", self, #selector(deleteAllResolved(_:))))
            }
            views.append(padded(head, top: 22))
        }
        resolvedItems = [:]
        for (i, e) in resolved.enumerated().reversed() {
            let item = resolvedItem(e, index: i, font)
            resolvedItems[lines[i]] = item
            views.append(item)
        }
        sidebar.list.set(views)
        setCommentsTitle(n)
        shownComments = mode == .write ? commentsKey() : ""
    }

    private func setCommentsTitle(_ n: Int) {
        let title = n > 0 ? "Comments (\(n))" : "Comments"
        commentsButton.title = title
        sidebar.commentsTab.title = title
    }

    /// After a pause in typing (you can type in the words of a highlight, or delete them): the list is drawn again
    /// only if the words on it changed.
    func refreshComments() {
        guard sidebar != nil, sidebarOpen, sidebar.tab == .comments, mode == .write else { return renderComments() }
        if commentsKey() != shownComments { renderComments() }
    }

    /// The words of the open threads and of the log, in short: the same key, the same list.
    private func commentsKey() -> String {
        var key = ""
        for a in editor.anchors() {
            key += "\(ObjectIdentifier(a.thread).hashValue) \(editor.quote(a))\u{1}" + a.thread.comments.joined(separator: "\u{1}") + "\u{0}"
        }
        return key + log.joined(separator: "\u{1}")
    }

    private func padded(_ v: NSView, top: CGFloat = 14) -> NSView {
        let box = FlippedView()
        v.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(v)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: box.topAnchor, constant: top),
            v.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -4),
            v.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 18),
            v.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -18),
        ])
        return box
    }

    /// A line of a thread: "Claude" above Claude's comments. You can edit your lines and Claude's in place.
    private func lineViews(_ text: String, font: NSFont, editable: Bool, new: Bool = false) -> (label: NSView?, body: NSView) {
        let claude = text.range(of: #"^(claude|codex|apple intelligence):\s*"#, options: [.regularExpression, .caseInsensitive])
        let author = claude.map { String(text[$0].prefix(while: { $0 != ":" })) } ?? ""
        let body = claude.map { String(text[$0.upperBound...]) } ?? text
        var label: NSView?
        if claude != nil || new {
            let l = Label(claude != nil ? (new ? author + " · new" : author) : "New", font: font, color: claude != nil ? Look.heading : Look.inserted, lines: 1)
            if new, claude != nil {
                let s = NSMutableAttributedString(string: author, attributes: [.font: font, .foregroundColor: Look.heading])
                s.append(NSAttributedString(string: " · new", attributes: [.font: font, .foregroundColor: Look.inserted]))
                l.attributedStringValue = s
            }
            label = l
        }
        guard editable else { return (label, Label(body, font: font, color: Look.text)) }
        let field = GrowingText(body, font: font)
        field.author = author
        field.placeholder = "Reply"
        field.textContainerInset = NSSize(width: 8, height: 2)
        return (label, field)
    }

    private func threadItem(_ a: Anchor, _ font: NSFont) -> ItemView {
        let item = ItemView()
        let q = Label(a.pin ? "Comment at a point" : editor.quote(a), font: font, color: a.pin ? Look.dim : Look.text, lines: 1)
        if !a.pin { q.back = Look.highlight }
        q.toolTip = "Show in text"
        q.click = { [weak self] in self?.showInText(a.thread) }
        item.add(q)
        let thread = a.thread
        for c in a.thread.comments { addLine(c, to: item, thread: thread, font: font) }
        let acts = NSStackView()
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        acts.addArrangedSubview(spacer)
        if canAskClaude {
            acts.addArrangedSubview(action("Ask \(assistantName)", "\(assistantName) does the work for this comment only") { [weak self] in self?.askComment(thread) })
        }
        acts.addArrangedSubview(action("Reply", nil) { [weak self, weak item] in
            guard let self, let item else { return }
            guard !self.busy else { return self.say("Claude is still working. Press ⌘. to stop.") }
            let (_, field) = self.lineViews("", font: font, editable: true)
            self.wire(field as! GrowingText, item: item, thread: thread)
            let box = self.outdented(field)
            item.stack.insertArrangedSubview(box, at: item.stack.arrangedSubviews.count - 1)
            box.widthAnchor.constraint(equalTo: item.stack.widthAnchor).isActive = true
            self.window.makeFirstResponder(field)
        })
        acts.addArrangedSubview(action("Resolve", nil) { [weak self] in self?.resolve(thread) })
        acts.spacing = 2
        item.add(acts)
        item.hover = { [weak self] on in self?.activate(thread, on) }
        item.click = { [weak self] in self?.showInText(thread) }
        return item
    }

    private func addLine(_ c: String, to item: ItemView, thread: CommentThread, font: NSFont) {
        let (label, field) = lineViews(c, font: font, editable: true)
        if let label { item.add(label) }
        item.add(outdented(field))
        if let g = field as? GrowingText { wire(g, item: item, thread: thread) }
    }

    /// An editable line has a box when you edit it: the box goes 8 points out at each side, so that the words stay in line with the quote.
    private func outdented(_ field: NSView) -> NSView {
        let box = FlippedView()
        field.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(field)
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: box.topAnchor),
            field.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            field.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: -8),
            field.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: 8),
        ])
        return box
    }

    /// The editing of a line ended: the thread gets the lines as they are now. No lines: the comment goes, with no record.
    private func wire(_ g: GrowingText, item: ItemView, thread: CommentThread) {
        g.thread = thread
        g.clicked = { [weak self] in self?.showInText(thread) }
        g.refuse = { [weak self] in
            guard let self, self.busy else { return false }
            self.say("Claude is still working. Press ⌘. to stop.")
            return true
        }
        g.done = { [weak self, weak item] _ in
            guard let self, let item else { return }
            let fields = item.stack.arrangedSubviews.compactMap { $0.subviews.first as? GrowingText }
            let lines = fields.compactMap { f -> String? in
                let t = f.string.trimmingCharacters(in: .whitespacesAndNewlines)
                return t.isEmpty ? nil : f.prefixForAuthor + t
            }
            DispatchQueue.main.async {  // after the field has given up the keyboard
                guard let a = self.editor.anchors().first(where: { $0.thread === thread }) else { return }
                if lines.isEmpty { self.editor.removeAnchor(a) }
                else if lines != thread.comments { self.editor.setComments(thread, lines) }
                else if fields.contains(where: { $0.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { self.renderComments() }
            }
        }
    }

    private func action(_ title: String, _ tip: String?, _ act: @escaping () -> Void) -> NSButton {
        let b = Sidebar.smallButton(title, nil, nil, tip: tip)
        let box = ActionBox(act)
        b.target = box
        b.action = #selector(ActionBox.run)
        objc_setAssociatedObject(b, &ActionBox.key, box, .OBJC_ASSOCIATION_RETAIN)
        return b
    }

    private func resolvedItem(_ e: Format.Resolved, index: Int, _ font: NSFont) -> ItemView {
        let item = ItemView()
        if !e.quote.isEmpty { item.add(Label(e.quote, font: font, color: Look.dim, lines: 1)) }
        for c in e.thread {
            let (label, body) = lineViews(c, font: font, editable: false)
            if let label { item.add(label) }
            item.add(body)
        }
        let acts = NSStackView()
        acts.addArrangedSubview(Label("Resolved by \(e.by)\(e.date.isEmpty ? "" : " · " + e.date)", lines: 1))
        if mode == .write {
            let spacer = NSView()
            spacer.setContentHuggingPriority(.init(1), for: .horizontal)
            acts.addArrangedSubview(spacer)
            acts.addArrangedSubview(action("Delete", nil) { [weak self] in self?.deleteResolved([index]) })
        }
        item.add(acts)
        return item
    }

    /// A thread of a review: you read it; you reply when the review is done. A comment that is not in your text is new.
    private func reviewItem(_ t: ReviewThread, _ font: NSFont) -> ItemView {
        let item = ItemView()
        let q = Label(t.quote.isEmpty ? "Comment at a point" : t.quote, font: font, color: t.quote.isEmpty ? Look.dim : Look.text, lines: 1)
        if !t.quote.isEmpty { q.back = Look.highlight }
        q.click = { [weak self] in self?.showInReview(quote: t.quote) }
        item.click = q.click
        item.add(q)
        for (c, new) in t.comments {
            let (label, body) = lineViews(c, font: font, editable: false, new: new)
            if let label { item.add(label) }
            item.add(body)
        }
        return item
    }

    // MARK: hover, click and show

    /// The mouse is over a comment in the text or over its thread: both get an outline.
    func activate(_ thread: CommentThread?, _ on: Bool) {
        let lm = editor.layoutManager as? PageLayoutManager
        if let thread, on, let a = editor.anchors().first(where: { $0.thread === thread }) {
            lm?.active = a.range
            activeThread = thread
        } else if !on || thread == nil {
            lm?.active = nil
            activeThread = nil
        }
        for (k, v) in threadItems { v.active = on && thread.map { ObjectIdentifier($0) == k } == true }
    }

    func flash(_ thread: CommentThread) {
        activate(thread, true)
        flashTimer?.invalidate()
        flashTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in self?.activate(thread, false) }
    }

    /// The comment in the text: in the middle of the window, with an outline for a moment. In Focus, the caret goes to the
    /// start of the commented words, so that their sentence is the one in focus.
    func showInText(_ thread: CommentThread) {
        guard let a = editor.anchors().first(where: { $0.thread === thread }), let r = editor.rect(of: a.range) else { return }
        if editor.focusMode != .off {
            editor.setSelectedRange(NSRange(location: a.range.location, length: 0))
            editor.centerCaret()
        } else {
            smooth.go(to: r.midY - scroll.contentView.bounds.height / 2)
        }
        flash(thread)
    }

    /// A click on a comment in the text opens its thread in the side bar, if the comments are open.
    func clickedText(_ i: Int) {
        if mode == .review { return clickedReview(i) }
        guard mode == .write, sidebarOpen, let a = editor.anchor(at: i) else { return }
        if sidebar.tab != .comments { showSidebar(.comments) }
        if let item = threadItems[ObjectIdentifier(a.thread)] { sidebar.list.reveal(item) }
        flash(a.thread)
    }

    func hoveredText(_ i: Int?) {
        let a = i.flatMap { editor.anchor(at: $0) }
        if a?.thread !== activeThread, flashTimer?.isValid != true { activate(a?.thread, a != nil) }
        hoverChange(i)
        hoverStyle(i)
    }

    // MARK: a new comment

    /// The box for a comment opens under the selected words (or at the caret, for a comment at a point).
    @objc func addComment(_ sender: Any?) {
        guard mode == .write, url != nil else { return say("Finish the review first.") }
        guard !busy else { return say("Claude is still working. Press ⌘. to stop.") }
        keepComment()
        let sel = editor.selectedRange()
        if editor.anchors().contains(where: { NSIntersectionRange($0.range, sel).length > 0 || (sel.length == 0 && $0.pin && $0.range.location == sel.location) }) {
            return say("This text already has a comment. Reply in the side bar.")
        }
        selectionButton.isHidden = true
        pendingComment = (sel, Format.finalText(editor.store.attributedSubstring(from: sel)))
        let saved = defaults.array(forKey: "note") as? [Double]
        let box = CommentBox(font: sideFont, size: saved.map { NSSize(width: $0[0], height: $0[1]) })
        box.resized = { [weak self] s in
            if s == .zero { self?.defaults.removeObject(forKey: "note") } else { self?.defaults.set([Double(s.width), Double(s.height)], forKey: "note") }
        }
        box.text.submit = { [weak self] _ in self?.finishComment(true) }
        box.text.cancel = { [weak self] in self?.finishComment(false) }
        box.translatesAutoresizingMaskIntoConstraints = true
        editor.addSubview(box)
        let size = box.fittingSize
        let r = editor.rect(of: sel) ?? .zero
        let x = max(8, min(r.minX, editor.bounds.width - size.width - 20))
        box.frame = NSRect(x: x, y: r.maxY + 8, width: size.width, height: size.height)
        box.autoresizingMask = []
        commentBox = box
        window.makeFirstResponder(box.text)
        box.text.done = { [weak self, weak box] _ in
            // the box lost the keyboard: the comment goes to its place (keepComment), unless the box is gone
            DispatchQueue.main.async { if let self, let box, self.commentBox === box { self.finishComment(true) } }
        }
    }

    /// Enter adds the comment, Escape cancels it.
    func finishComment(_ ok: Bool) {
        guard let box = commentBox else { return }
        let text = box.text.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if ok, !text.isEmpty, mode != .write { return say("Finish the review first.") }  // the box stays open
        if ok, !text.isEmpty, busy { return say("Claude is still working. Press ⌘. to stop.") }
        commentBox = nil
        box.text.done = { _ in }
        box.removeFromSuperview()
        let pending = pendingComment
        pendingComment = nil
        window.makeFirstResponder(editor)
        guard ok, !text.isEmpty, let (r, words) = pending else { return }
        // the text may have changed in the meantime (a change on disk): then the words are found again
        if NSMaxRange(r) <= editor.store.length, Format.finalText(editor.store.attributedSubstring(from: r)) == words {
            editor.addComment(text, at: r)
        } else {
            editor.addNote(words, text)
        }
        if !sidebarOpen { showSidebar(.comments) } else { renderComments() }
    }

    /// You do something else while you write a comment: it goes to its place.
    func keepComment() {
        if commentBox != nil { finishComment(true) }
        if let f = window.firstResponder as? GrowingText, f.isDescendant(of: sidebar) { window.makeFirstResponder(editor) }
    }

    /// The floating "✱ Comment" button over a selection.
    func updateSelectionButton() {
        let sel = editor.selectedRange()
        guard mode == .write, url != nil, sel.length > 0, commentBox == nil, let r = editor.rect(of: sel) else {
            selectionButton.isHidden = true
            return
        }
        if selectionButton.superview !== editor { editor.addSubview(selectionButton) }
        let s = selectionButton.intrinsicContentSize
        selectionButton.frame = NSRect(x: max(8, min(r.minX, editor.bounds.width - s.width - 8)), y: max(0, r.minY - s.height - 8),
                                       width: s.width, height: s.height)
        selectionButton.isHidden = false
    }

    // MARK: resolve and the log

    /// A resolved comment goes to the log at the end of the file, with what it was about. Undo brings it back.
    func resolve(_ thread: CommentThread) {
        guard !busy else { return say("Claude is still working. Press ⌘. to stop.") }
        guard let a = editor.anchors().first(where: { $0.thread === thread }), let um = editor.undoManager else { return }
        let e = Format.Resolved(quote: editor.quote(a), thread: thread.comments, by: "you", date: Format.today())
        um.beginUndoGrouping()
        editor.removeAnchor(a)
        setLog(log + [Format.logLine(e)])
        um.endUndoGrouping()
        um.setActionName("Resolve")
    }

    /// The log changes as a step that undo can take back.
    func setLog(_ new: [String]) {
        let old = log
        editor.undoManager?.registerUndo(withTarget: self) { $0.setLog(old) }
        log = new
        renderComments()
        textChanged()
    }

    @objc func deleteAllResolved(_ sender: Any?) { deleteResolved(Array(log.indices)) }

    func deleteResolved(_ indexes: [Int]) {
        guard !busy else { return say("Claude is still working. Press ⌘. to stop.") }
        let one = indexes.count == 1
        setLog(log.enumerated().filter { !indexes.contains($0.offset) }.map(\.element))
        editor.undoManager?.setActionName(one ? "Delete Comment" : "Delete Comments")
        say(one ? "Comment deleted. ⌘Z brings it back." : "\(indexes.count) comments deleted. ⌘Z brings them back.")
    }
}

/// A closure as the target of a button.
final class ActionBox: NSObject {
    static var key = 0
    let act: () -> Void
    init(_ act: @escaping () -> Void) { self.act = act }
    @objc func run() { act() }
}
