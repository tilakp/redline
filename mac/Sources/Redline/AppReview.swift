import AppKit

/// Review mode: another app (Claude, for example) changed the file. You see each change and accept or reject it.
extension AppController {
    /// The text of the file decides: the text that you last saw (the baseline) opens for writing, another text for a review.
    func show(_ text: String, prepared: ReviewController? = nil) {
        window.isDocumentEdited = false
        setPreview(false)
        stopReading()
        sendBar.isHidden = true
        session.revision += 1
        if text == session.baseline { enterWrite(text) } else { enterReview(text, prepared: prepared) }
    }

    func setBaseline(_ text: String) {
        session.baseline = text
        if let url, !Store.setBaseline(text, url) { reportStorageError("Cannot save the review baseline.") }
    }

    // MARK: write mode

    func enterWrite(_ text: String, caret: Int? = nil) {
        let y = scroll.contentView.bounds.origin.y
        mode = .write
        updateFileStatus()
        rewrite = nil
        rewriteBar.isHidden = true
        review = nil
        hidePopup()
        (editor.layoutManager as? PageLayoutManager)?.active = nil
        reviewBar.isHidden = true
        let doc = Format.parse(text)
        log = doc.log
        editor.isEditable = true
        editor.load(doc.text)
        session.savedText = Format.serialize(editor.store, log: log)  // the file can be in another form (line ends, blank lines)
        if let caret { editor.setSelectedRange(NSRange(location: min(caret, editor.store.length), length: 0)) }
        keepScroll(y)
        updateCounts()
        renderComments()
        say("Saved")
    }

    /// The page stays where it was when its text changes.
    func keepScroll(_ y: CGFloat) {
        editor.layoutSubtreeIfNeeded()
        smooth.go(to: y, animated: false)
    }

    // MARK: review mode

    func enterReview(_ current: String, prepared: ReviewController? = nil) {
        guard let base = session.baseline else { return }
        let y = scroll.contentView.bounds.origin.y
        if mode == .write { keepReply() }
        let old = mode == .review ? review : nil  // the file changed again during the review
        mode = .review
        updateFileStatus()
        rewrite = nil
        rewriteBar.isHidden = true
        let r = prepared ?? ReviewController(baseline: base, current: current)
        if let old { r.keepDecisions(of: old) }
        else if let url { r.resumeDecisions(url, base: base) }
        r.author = session.editAuthor
        session.editAuthor = nil
        review = r
        noteClaudeComments(old?.current ?? base, current)  // only what is new since the last text
        navIndex = nil
        log = r.log
        hidePopup()
        (editor.layoutManager as? PageLayoutManager)?.active = nil
        selectionButton.isHidden = true
        editor.isEditable = false
        editor.load(r.render())
        keepScroll(y)
        changeBar.isHidden = true
        reviewBar.isHidden = false
        updateReviewBar()
        updateCounts()
        renderComments()
        say("Reviewing changes")
    }

    func updateReviewBar() {
        guard let r = review else { return }
        reviewCount.stringValue = r.summary
        finishButton.title = r.undecided == 0 ? "Done" : "Accept \(r.undecided) remaining"
        finishButton.setAccessibilityLabel(finishButton.title)
        if let url, let base = session.baseline {
            do { try r.saveDecisions(url, base: base) }
            catch { reportStorageError("Cannot save review decisions.") }
        }
    }

    /// Accept all, Reject all or Done (nil: each change as you decided it; undecided changes are accepted).
    func finishReview(_ all: Diff.Decision?) {
        guard mode == .review, let r = review, let url else { return }
        let result = r.result(all: all)
        do {
            try Store.replace(url, expecting: r.current, with: result)
        } catch Store.FileChanged.onDisk {
            checkDisk(force: true)
            return say("The file changed again. Check the new changes before you finish.", loud: true)
        } catch {
            return say("Cannot finish review: \(error.localizedDescription)", loud: true)
        }
        session.lastText = result
        session.lastDate = Self.date(url)
        Store.clearReview(url)
        setBaseline(result)
        let segs = r.segs, rejected = segs.indices.compactMap { i -> Chat.Edit? in
            guard segs[i].isChange, (all ?? segs[i].d) == .reject else { return nil }
            return Ask.inWords(i > 0 ? segs[i - 1].eq : nil, segs[i].del, segs[i].ins, i + 1 < segs.count ? segs[i + 1].eq : nil)
        }
        noteDecision(rejected, accept: false, all: all == .reject && r.changeCount > 1)
        enterWrite(result, caret: Places.get(url.path, in: defaults))
        learnRules()
        if let (quote, text) = session.pendingReply {
            session.pendingReply = nil
            editor.addNote(quote, text)
        }
    }

    @objc func reviewAcceptAll(_ sender: Any?) { finishReview(.accept) }
    @objc func reviewRejectAll(_ sender: Any?) { finishReview(.reject) }
    @objc func reviewDone(_ sender: Any?) { finishReview(nil) }

    /// A reply that you were writing when the review started: it goes into its thread after the review.
    private func keepReply() {
        guard let f = window.firstResponder as? GrowingText, f.isDescendant(of: sidebar), let t = f.thread,
              let a = editor.anchors().first(where: { $0.thread === t }) else { return }
        let text = f.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let line = f.prefixForAuthor + text
        if !text.isEmpty, !t.comments.contains(line) { session.pendingReply = (editor.quote(a), line) }
    }

    // MARK: one change

    /// Accept or reject one change of the review. The same decision again makes it undecided.
    func decideReview(_ i: Int, _ d: Diff.Decision) {
        guard let r = review else { return }
        let new: Diff.Decision? = r.segs[i].d == d ? nil : d
        r.decide(i, new, in: editor.store, base: editor.base)
        session.revision += 1
        announce(r.segs[i].status)
        editor.paint()
        if navIndex == i, let range = r.range(of: i) { (editor.layoutManager as? PageLayoutManager)?.active = range }
        updateReviewBar()
        updateCounts()
        renderComments()
    }

    /// The next or the previous change: in the middle of the window, with an outline.
    func goToChange(_ forward: Bool) {
        guard let r = review else { return }
        let all = r.changeIndexes
        guard !all.isEmpty else { return say("No changes.") }
        var k: Int
        if let n = navIndex, let p = all.firstIndex(of: n) {
            k = (p + (forward ? 1 : -1) + all.count) % all.count
        } else {
            // from the middle of the window
            let mid = scroll.contentView.bounds.midY
            let below = all.firstIndex { (r.range(of: $0).flatMap { editor.rect(of: $0) }?.minY ?? 0) >= mid - 40 }
            k = forward ? (below ?? 0) : ((below ?? all.count) - 1 + all.count) % all.count
        }
        focusChange(all[k])
    }

    func focusChange(_ i: Int) {
        guard let r = review, let range = r.range(of: i) else { return }
        navIndex = i
        let seg = r.segs[i]
        announce("Change from \(seg.del) to \(seg.ins). \(seg.status)")
        (editor.layoutManager as? PageLayoutManager)?.active = range
        if let rect = editor.rect(of: range) { smooth.go(to: rect.midY - scroll.contentView.bounds.height / 2) }
        hidePopup()
    }

    /// ⌥⌘A or ⌥⌘R: the decision for the change with the outline, then the next change. With no change chosen, it goes to the next one first.
    func decideAndGo(_ accept: Bool) {
        guard let r = review else { return }
        guard let i = navIndex, r.segs.indices.contains(i) else { return goToChange(true) }
        let d: Diff.Decision = accept ? .accept : .reject
        if r.segs[i].d != d { decideReview(i, d) }
        goToChange(true)
    }

    // MARK: the box over a change

    /// The mouse is over a character: over a change, the box with Accept and Reject opens above it.
    func hoverChange(_ i: Int?) {
        guard let i else { return hideSoon() }
        if mode == .review, let r = review, let seg = r.change(at: i, in: editor.store) {
            showPopup(review: seg)
        } else if mode == .write, !editor.previewing, i < editor.store.length, editor.store.attribute(.change, at: i, effectiveRange: nil) != nil,
                  let range = Tracking.change(at: i, in: editor.store) {
            showPopup(tracked: range)
        } else {
            hideSoon()
        }
    }

    private func showPopup(review seg: Int) {
        guard let r = review, let range = r.range(of: seg), range.length > 0 else { return hideSoon() }
        popupHide?.invalidate()
        if popupFor == .review(seg), !popup.isHidden { return }
        popupFor = .review(seg)
        popup.onAccept = { [weak self] in self?.decideReview(seg, .accept); self?.refreshPopup() }
        popup.onReject = { [weak self] in self?.decideReview(seg, .reject); self?.refreshPopup() }
        popup.set(why: chat.why(r.segs[seg].del, r.segs[seg].ins), font: sideFont.withSize(13), decision: r.segs[seg].d)
        place(popup, over: range)
    }

    private func showPopup(tracked range: NSRange) {
        popupHide?.invalidate()
        if popupFor == .tracked(range.location), !popup.isHidden { return }
        popupFor = .tracked(range.location)
        popup.onAccept = { [weak self] in self?.decideTracked(range, true) }
        popup.onReject = { [weak self] in self?.decideTracked(range, false) }
        let part = editor.store.attributedSubstring(from: range)  // a change from Claude has its reason
        popup.set(why: chat.why(Format.originalText(part), Format.finalText(part)), font: sideFont.withSize(13), decision: nil)
        place(popup, over: range)
    }

    private func decideTracked(_ range: NSRange, _ accept: Bool) {
        hidePopup()
        guard NSMaxRange(range) <= editor.store.length, Tracking.change(at: range.location, in: editor.store) == range else { return }
        _ = decideChanges([range], accept: accept)
    }

    /// After a decision the change has other words: the box moves with them, or goes if no words are left.
    private func refreshPopup() {
        guard case .review(let seg) = popupFor, let r = review else { return }
        guard let range = r.range(of: seg), range.length > 0 else { return hidePopup() }
        popup.set(why: chat.why(r.segs[seg].del, r.segs[seg].ins), font: sideFont.withSize(13), decision: r.segs[seg].d)
        place(popup, over: range)
    }

    /// Above the first line of the words, and inside the column.
    func place(_ box: NSView, over range: NSRange) {
        guard let first = editor.rect(of: NSRange(location: range.location, length: 1)) else { return }
        if box.superview !== editor { editor.addSubview(box) }
        let right = editor.textContainerOrigin.x + (editor.textContainer?.size.width ?? 600)
        let x = max(8, min(first.minX, right - box.frame.width))
        box.setFrameOrigin(NSPoint(x: x, y: first.minY - box.frame.height - 2))
        box.isHidden = false
    }

    func hideSoon() {
        guard !popup.isHidden, popupHide?.isValid != true else { return }
        popupHide = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in self?.hidePopup() }
    }

    func hidePopup() {
        popupHide?.invalidate()
        popup.isHidden = true
        popupFor = nil
    }

    func setupPopup() {
        popup.isHidden = true
        popup.inside = { [weak self] on in
            guard let self else { return }
            if on { self.popupHide?.invalidate() } else { self.hideSoon() }
        }
    }

    // MARK: comments in a review

    /// A click on a highlight or a ✱ in a review opens its thread in the side bar.
    func clickedReview(_ i: Int) {
        guard i < editor.store.length else { return }
        var key: String?
        var r = NSRange()
        if editor.store.attribute(.reviewHL, at: i, effectiveRange: &r) != nil {
            key = (editor.store.string as NSString).substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let c = editor.store.attribute(.reviewPin, at: i, effectiveRange: nil) as? String {
            key = c.replacingOccurrences(of: #"^(claude|codex|apple intelligence):\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let key, !key.isEmpty else { return }
        if !sidebarOpen || sidebar.tab != .comments { showSidebar(.comments) }
        if let (_, item) = reviewItems.first(where: { $0.0.quote.contains(key) || $0.0.comments.contains { $0.0.contains(key) } }) {
            sidebar.list.reveal(item)
            item.active = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak item] in item?.active = false }
        }
    }

    /// "Show in text" for a thread of a review: the highlighted words that it is about.
    func showInReview(quote: String) {
        let w = quote.trimmingCharacters(in: .whitespacesAndNewlines)
        var found: [NSRange] = []
        editor.store.enumerateAttribute(.reviewHL, in: NSRange(location: 0, length: editor.store.length)) { v, r, _ in
            guard v != nil, editor.store.attribute(.reviewSide, at: r.location, effectiveRange: nil) as? String != "del" else { return }
            found.append(r)
        }
        let ns = editor.store.string as NSString
        let text = { (r: NSRange) in ns.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let hit = found.first(where: { text($0) == w }) ?? found.first(where: { !text($0).isEmpty && w.contains(text($0)) }),
              let rect = editor.rect(of: hit) else { return }
        smooth.go(to: rect.midY - scroll.contentView.bounds.height / 2)
        let lm = editor.layoutManager as? PageLayoutManager
        lm?.active = hit
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if lm?.active == hit { lm?.active = nil } }
    }

    // MARK: your version, when it cannot go to the file

    /// The file changed while you were typing, or a save failed: your text is kept, and the banner offers it.
    func keepMine(_ text: String, _ message: String) -> Bool {
        guard let url else { return false }
        do {
            try Store.setBackup(text, url)
            banner.show(message)
            return true
        } catch {
            say("Backup failed. Your text is still in the editor. Use Save As.", loud: true)
            return false
        }
    }

    /// When a file opens: unsaved text from before is offered, if it is not the text of the file.
    func checkBackup(_ fileText: String) {
        guard let url, let (text, date) = Store.backup(url) else { return banner.hide() }
        if text == fileText { Store.removeBackup(url); return banner.hide() }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        banner.show("Unsaved text from \(f.string(from: date)) was found.")
    }

    @objc func restoreMine(_ sender: Any?) {
        guard let url, let (text, _) = Store.backup(url) else { return banner.hide() }
        guard !busy, mode != .rewrite else { return say("Finish the current task before restoring.") }
        do {
            if let current = session.lastText, current != text {
                try Checkpoint(title: "Before restore", date: Date(), text: current).save(url)
            }
            if mode == .write {
                let pending = Format.serialize(editor.store, log: log)
                if pending != session.savedText { try Checkpoint(title: "Unsaved before restore", date: Date(), text: pending).save(url) }
            }
            try Store.replace(url, expecting: session.lastText, with: text)
        } catch { return say("Restore failed: \(error.localizedDescription)", loud: true) }
        session.lastText = text
        session.lastDate = Self.date(url)
        window.isDocumentEdited = false
        setBaseline(text)
        Store.removeBackup(url)
        Store.clearReview(url)
        banner.hide()
        enterWrite(text, caret: editor.selectedRange().location)
    }

    @objc func copyMine(_ sender: Any?) {
        guard let url, let (text, _) = Store.backup(url) else { return }
        board.clearContents()
        board.setString(Format.splitLog(text).body, forType: .string)
        say("Your version is copied")
    }

    @objc func discardMine(_ sender: Any?) {
        if let url { Store.removeBackup(url) }
        banner.hide()
    }
}

/// What the box over a change is for: a change of a review, or a tracked change (at its start).
enum PopupTarget: Equatable { case review(Int), tracked(Int) }

/// A message at the bottom of the window, with its buttons: for your text when it could not go to the file.
final class Banner: NSView {
    private let label = NSTextField(labelWithString: "")
    private let stack: NSStackView

    init(buttons: [NSButton]) {
        stack = NSStackView(views: [label] + buttons)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
        shadow = NSShadow()
        layer?.shadowOpacity = 0.15
        layer?.shadowRadius = 8
        layer?.shadowOffset = NSSize(width: 0, height: -4)
        label.font = .systemFont(ofSize: 13)
        label.textColor = Look.text
        stack.spacing = 6
        stack.setCustomSpacing(12, after: label)
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    var message: String { label.stringValue }
    func show(_ message: String) { label.stringValue = message; isHidden = false }
    func hide() { isHidden = true }

    override func updateLayer() {
        layer?.backgroundColor = Look.note.cgColor
        layer?.borderColor = Look.deleted.cgColor
    }
}

extension Store {
    /// Your text, when it could not go to the file: with the time when it was kept.
    static func backup(_ url: URL) -> (String, Date)? {
        let f = file("backups", url, "md")
        guard let text = try? String(contentsOf: f, encoding: .utf8) else { return nil }
        return (text, AppController.date(f) ?? Date())
    }

    static func setBackup(_ text: String, _ url: URL) throws {
        let f = file("backups", url, "md")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let (previous, date) = backup(url), previous != text {
            try Checkpoint(title: "Earlier recovery", date: date, text: previous).save(url)
        }
        try Data(text.utf8).write(to: f, options: .atomic)
    }

    static func removeBackup(_ url: URL) { try? FileManager.default.removeItem(at: file("backups", url, "md")) }
}
