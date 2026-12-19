import AppKit

/// The editor. macOS does the typing, the caret, undo, spelling, dictation and input methods.
///
/// Track changes: with it on, every change of the text goes through one check (`allowChange`).
/// Typed text gets the "ins" attribute from the typing attributes. A change of original text does not
/// remove it: the text stays, marked "del", and the new text goes after it. The caret steps over deleted text.
final class EditorView: NSTextView, NSTextViewDelegate {
    var tracking = false {
        didSet { insertionPointColor = tracking ? Look.deleted : Look.accent; sanitizeTyping() }
    }
    /// The font, line height and color of all text.
    var base: [NSAttributedString.Key: Any] = [:]
    /// The space above the text, and below it (so that the last line can come up to the middle).
    var topSpace: CGFloat = 100 { didSet { updateInsets() } }
    var bottomSpace: CGFloat = 300 { didSet { updateInsets() } }

    var store: NSTextStorage { textStorage! }

    private var ownEdit = false        // a change that this class makes itself: no check
    var cutting = false                // in cut: the copy keeps the marks
    private var typing = false         // in insertText or setMarkedText: the typing attributes give the new text its look
    private var keepThread: CommentThread?    // new text that takes the place of highlighted text stays in the highlight
    /// Focus: the sentence or the paragraph of the caret is at full strength, and the caret line stays in the middle.
    var focusMode = FocusMode.off {
        didSet { updateFocus(); if focusMode != .off { centerCaret() } }
    }
    /// Moves the page softly (the app sets it).
    var smooth: SmoothScroll?
    /// The app's part: a comment changed; the mouse is over a character (nil: over no text); a click on a character.
    var commentsChanged: () -> Void = {}
    var hovered: (Int?) -> Void = { _ in }
    var clicked: (Int) -> Void = { _ in }
    /// The highlights and the ✱ show only when the comments are open, as in the web editor.
    var showComments = true { didSet { if showComments != oldValue { paint() } } }
    /// Style check and syntax highlight (the app sets them; nil: off). They use the text that you see, without deleted text.
    var styleCheck: StyleCheck.Checker? { didSet { if styleCheck !== oldValue { paint() } } }
    /// The sentence that Read aloud reads.
    var speaking: NSRange? { didSet { if speaking != oldValue { paint() } } }
    /// Preview final: the text as it reads when all changes are accepted. Deleted text is hidden, and new text has no color.
    var previewing = false {
        didSet {
            guard previewing != oldValue, let lm = pageLayout else { return }
            lm.hideDeleted = previewing
            let all = NSRange(location: 0, length: store.length)
            lm.invalidateGlyphs(forCharacterRange: all, changeInLength: 0, actualCharacterRange: nil)
            lm.invalidateLayout(forCharacterRange: all, actualCharacterRange: nil)
            paint()
        }
    }
    var syntax: Syntax? {
        didSet {
            guard syntax !== oldValue else { return }
            oldValue?.stop()
            syntax?.changed = { [weak self] in self?.paint() }
            paint()
        }
    }
    /// The marks of the style check, in the storage (for the tips). `marksChanged`: there are other marks now.
    private(set) var styleHits: [StyleCheck.Hit] = []
    var marksChanged: () -> Void = {}
    private var centerTimer: Timer?

    private enum Way { case none, back, forward }
    private var way = Way.none         // the direction of a delete key, for the place of the caret after it
    private var stepping = false       // an arrow key moves the caret: it steps over deleted text

    convenience init(width: CGFloat) {
        let storage = NSTextStorage()
        let layout = PageLayoutManager()  // TextKit 1: temporary attributes color the text
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.widthTracksTextView = false
        layout.addTextContainer(container)
        self.init(frame: NSRect(x: 0, y: 0, width: width, height: 400), textContainer: container)
        delegate = self
        isRichText = false
        importsGraphics = false
        usesFontPanel = false
        allowsUndo = true
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        drawsBackground = false
        insertionPointColor = Look.accent
        selectedTextAttributes = [.backgroundColor: Look.accent.withAlphaComponent(0.3)]
    }

    // MARK: the column in the middle

    override var textContainerOrigin: NSPoint {
        let w = textContainer?.size.width ?? 0
        return NSPoint(x: max(24, ((bounds.width - w) / 2).rounded()), y: topSpace)
    }

    /// The text column is never wider than `column` and leaves some space at the sides.
    var column: CGFloat = 680 { didSet { fitColumn() } }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        fitColumn()
    }

    private func fitColumn() {
        guard let c = textContainer else { return }
        let w = max(120, min(column, bounds.width - 48))
        if abs(c.size.width - w) > 0.5 { c.size = NSSize(width: w, height: .greatestFiniteMagnitude) }
    }

    /// The text view is as high as its text plus two times the inset; the origin puts `topSpace` above.
    private func updateInsets() {
        textContainerInset = NSSize(width: 0, height: ((topSpace + bottomSpace) / 2).rounded())
        invalidateTextContainerOrigin()
    }

    // MARK: the text

    /// Puts new text in the editor, with the base look. Undo starts again.
    func load(_ text: NSAttributedString) {
        let t = NSMutableAttributedString(attributedString: text)
        applyBase(t)
        ownEdit = true
        store.setAttributedString(t)
        ownEdit = false
        undoManager?.removeAllActions()
        setSelectedRange(NSRange(location: 0, length: 0))
        sanitizeTyping()
        paint()
    }

    /// Shows another text for a time (a writing style), and keeps the undo steps: the text that they fit comes back later.
    func display(_ text: NSAttributedString) {
        let t = NSMutableAttributedString(attributedString: text)
        applyBase(t)
        ownEdit = true
        store.setAttributedString(t)
        ownEdit = false
        sanitizeTyping()
        paint()
    }

    /// A new base look (font or size): the text keeps its marks.
    func restyle(_ newBase: [NSAttributedString.Key: Any]) {
        base = newBase
        store.beginEditing()
        applyBase(store)
        store.endEditing()
        sanitizeTyping()
        paint()
    }

    /// Takes the place of all text in one step that undo can take back (a new version of the file, for example).
    func replaceAll(with text: NSAttributedString) {
        let t = NSMutableAttributedString(attributedString: text)
        applyBase(t)
        let caret = min(selectedRange().location, t.length)
        replace(NSRange(location: 0, length: store.length), with: t, caret: caret)
    }

    /// The base look on all text; a ✱ is a little smaller, as in the web editor.
    private func applyBase(_ t: NSMutableAttributedString) {
        let all = NSRange(location: 0, length: t.length)
        t.addAttributes(base, range: all)
        guard let font = base[.font] as? NSFont else { return }
        let small = NSFont(descriptor: font.fontDescriptor, size: font.pointSize * 0.8) ?? font
        t.enumerateAttribute(.pin, in: all) { v, r, _ in if v != nil { t.addAttribute(.font, value: small, range: r) } }
        t.enumerateAttribute(.reviewPin, in: all) { v, r, _ in if v != nil { t.addAttribute(.font, value: small, range: r) } }
    }

    func paint() {
        guard let lm = layoutManager, !hasMarkedText() else { return }
        let v = styleCheck != nil || syntax != nil ? Visible(store) : nil
        paintSyntax(v)
        Look.paint(lm, store, comments: showComments, changes: !previewing)
        paintStyle(lm, v)
        if let r = speaking, NSMaxRange(r) <= store.length { lm.addTemporaryAttribute(.backgroundColor, value: Look.speak, forCharacterRange: r) }
    }

    /// The colors of syntax highlight go to the layout manager, which uses them only for the text that it draws
    /// (thousands of colors as attributes make each key press slow). The page is drawn again for new tags only:
    /// after a key press, the old tags move with the text.
    private var syntaxShown = -1
    private func paintSyntax(_ v: Visible?) {
        guard let page = pageLayout else { return }
        if let v, let syntax {
            page.syntax = syntax.tags(for: v.text).map { (v.range($0.range.location, NSMaxRange($0.range)), Syntax.colors[$0.kind]) }
        } else {
            page.syntax = []
        }
        let shown = syntax?.version ?? -1
        if shown != syntaxShown {
            syntaxShown = shown
            needsDisplay = true
        }
    }

    /// A word to remove is struck through; a long sentence has a shade. Deleted text keeps its own line,
    /// and a highlight of a comment keeps its color.
    private func paintStyle(_ lm: NSLayoutManager, _ v: Visible?) {
        let old = styleHits
        styleHits = []
        if let v, let styleCheck {
            for h in styleCheck.hits(v.text as String) {
                let r = v.range(h.range.location, NSMaxRange(h.range))
                styleHits.append(StyleCheck.Hit(range: r, tip: h.tip, long: h.long))
                store.enumerateAttributes(in: r) { a, part, _ in
                    if h.long {
                        if !(showComments && a[.thread] != nil) { lm.addTemporaryAttribute(.backgroundColor, value: Look.shade, forCharacterRange: part) }
                    } else if a[.change] as? String != "del" {
                        lm.addTemporaryAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: Look.dim],
                                                  forCharacterRange: part)
                    }
                }
            }
        }
        if styleHits != old { marksChanged() }
    }

    /// One key press can change the text more than one time: the colors come one time, after the key press.
    private var paintSoon = false
    override func didChangeText() {
        super.didChangeText()
        guard !paintSoon else { return }
        paintSoon = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.paintSoon = false
            self.paint()
            self.updateFocus()
            if self.focusMode != .off { self.centerCaret() }
        }
    }

    // MARK: focus

    private var pageLayout: PageLayoutManager? { layoutManager as? PageLayoutManager }

    /// The new range at full strength. Only the old and the new range are drawn again, not the whole page.
    func updateFocus() {
        guard let lm = pageLayout else { return }
        let new = hasMarkedText() ? lm.focus : isEditable ? Focus.range(in: store, caret: selectedRange().location, mode: focusMode) : nil
        let old = lm.focus
        guard new != old else { return }
        lm.focus = new
        if let old, new != nil { lm.invalidateDisplay(forCharacterRange: old) } else { needsDisplay = true }
        if let new { lm.invalidateDisplay(forCharacterRange: new) }
    }

    /// The line of the caret, in the coordinates of this view.
    func caretLineRect() -> NSRect? {
        guard let lm = layoutManager else { return nil }
        let c = selectedRange().location
        // the layout up to the caret is enough (it is contiguous); all of a long text at each key press is slow
        lm.ensureLayout(forCharacterRange: NSRange(location: 0, length: min(c + 1, store.length)))
        var r: NSRect
        if c >= store.length, lm.extraLineFragmentTextContainer != nil {
            r = lm.extraLineFragmentRect
        } else if store.length > 0 {
            r = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: min(c, store.length - 1)), effectiveRange: nil)
        } else { return nil }
        r.origin.x += textContainerOrigin.x
        r.origin.y += textContainerOrigin.y
        return r
    }

    /// Puts the line of the caret in the middle of the window, with a soft movement.
    func centerCaret(animated: Bool = true) {
        centerTimer?.invalidate()
        guard let smooth, let clip = enclosingScrollView?.contentView, let r = caretLineRect() else { return }
        smooth.go(to: (r.midY - clip.bounds.height / 2).rounded(), animated: animated && window?.isVisible == true)
    }

    /// A click puts its line in the middle too, after the time of a double click. Not for a selection, and not when you scroll.
    override func mouseDown(with event: NSEvent) {
        centerTimer?.invalidate()
        let at = characterIndex(at: convert(event.locationInWindow, from: nil))
        if event.modifierFlags.contains(.command), let at, let u = link(at: at) { NSWorkspace.shared.open(u); return }  // ⌘-click opens a link
        super.mouseDown(with: event)
        if let at, selectedRange().length == 0 { clicked(at) }
        guard focusMode != .off else { return }
        centerTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            guard let self, self.selectedRange().length == 0 else { return }
            self.centerCaret()
        }
    }

    func stopCentering() { centerTimer?.invalidate() }

    // MARK: the mouse over the text

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas where t.owner === self && t.options.contains(.mouseMoved) { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let p = convert(event.locationInWindow, from: nil)
        if subviews.contains(where: { !$0.isHidden && $0.hitTest(p) != nil }) { return }  // over a box on the text (a tip lets the mouse through)
        hovered(characterIndex(at: p))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hovered(nil)
    }

    // MARK: one check for all changes

    func textView(_ view: NSTextView, shouldChangeTextInRanges ranges: [NSValue], replacementStrings strings: [String]?) -> Bool {
        // undo and redo put back text exactly as it was: they are not new edits
        if ownEdit || !tracking || undoManager?.isUndoing == true || undoManager?.isRedoing == true { return true }
        guard let strings, strings.count == ranges.count else { return true }  // only attributes change
        if hasMarkedText() { return true }
        let rs = ranges.map(\.rangeValue)
        if rs.count == 1 {
            let r = rs[0], s = strings[0]
            // typed text: the typing attributes make it new text; own new text can change with no record
            if typing && (r.length == 0 || Tracking.allNew(store, r)) { return true }
            if !typing && s.isEmpty && Tracking.allNew(store, r) { return true }
        }
        // paste, drop, cut, delete keys, spelling corrections, find and replace:
        // the original text stays as deleted text. The last range first, so that the others do not move.
        for (r, s) in zip(rs, strings).sorted(by: { $0.0.location > $1.0.location }) { trackedReplace(r, with: s) }
        return false
    }

    /// The original text in the range stays, as deleted text, and the new text goes after it.
    private func trackedReplace(_ range: NSRange, with string: String) {
        let gone = Tracking.deleted(store, range)
        let new = NSMutableAttributedString(attributedString: gone)
        var caret = range.location + gone.length
        if !string.isEmpty {
            var a = newTextAttributes(at: range.location)
            if range.length > 0, let t = store.attribute(.thread, at: range.location, effectiveRange: nil) as? CommentThread { a[.thread] = t }
            new.append(NSAttributedString(string: string, attributes: a))
            caret = range.location + new.length
        } else if way == .back {
            caret = range.location
        }
        replace(range, with: new, caret: caret)
        normalizeAtCaret()
    }

    /// Changes a range as one step that undo can take back.
    func replace(_ range: NSRange, with text: NSAttributedString, caret: Int) {
        ownEdit = true
        defer { ownEdit = false }
        breakUndoCoalescing()
        if shouldChangeText(in: range, replacementString: text.string) {
            store.replaceCharacters(in: range, with: text)
            didChangeText()
        }
        breakUndoCoalescing()
        setSelectedRange(NSRange(location: caret, length: 0))
    }

    /// The line that you type on is never behind the bars at the top and the bottom of the window (as the scroll padding
    /// of the web editor: 72 pt at the top, 88 pt at the bottom). In Focus, the line has its own place: the middle.
    override func scrollRangeToVisible(_ range: NSRange) {
        super.scrollRangeToVisible(range)
        guard focusMode == .off, let smooth, let clip = enclosingScrollView?.contentView,
              let r = range.length == 0 ? caretLineRect() : rect(of: range) else { return }
        let seen = clip.bounds, top: CGFloat = 72, bottom: CGFloat = 88
        guard r.height < seen.height - top - bottom else { return }
        if r.maxY > seen.maxY - bottom { smooth.go(to: r.maxY + bottom - seen.height, animated: false) }
        else if r.minY < seen.minY + top { smooth.go(to: r.minY - top, animated: false) }
    }

    /// Puts text with CriticMarkup (comments, tracked changes) in place of a range, as one step that ⌘Z undoes.
    func replace(_ range: NSRange, markup raw: String, caret: Int) {
        let t = Format.parse(raw).text
        t.addAttributes(base, range: NSRange(location: 0, length: t.length))
        replace(range, with: t, caret: min(caret, range.location + t.length))
        commentsChanged()
    }

    /// Makes the change at the caret smaller, if it can (see Tracking.normalized).
    private func normalizeAtCaret() {
        let sel = selectedRange()
        guard tracking, sel.length == 0, let r = Tracking.change(at: sel.location, in: store),
              let n = Tracking.normalized(store.attributedSubstring(from: r), caret: sel.location - r.location) else { return }
        replace(r, with: n.text, caret: r.location + (n.caret ?? n.text.length))
    }

    // MARK: typing

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let target = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
        typing = true
        defer { typing = false }
        if !hasMarkedText(), target.length > 0 { keepHighlight(target) }
        if tracking, !hasMarkedText(), target.length > 0, !Tracking.allNew(store, target) {
            keepOriginal(target)
            super.insertText(string, replacementRange: NSRange(location: NSNotFound, length: 0))
        } else {
            super.insertText(string, replacementRange: replacementRange)
        }
        if !hasMarkedText() { normalizeAtCaret() }
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let target = replacementRange.location == NSNotFound ? self.selectedRange() : replacementRange
        typing = true
        defer { typing = false }
        if !hasMarkedText(), target.length > 0 { keepHighlight(target) }
        if tracking, !hasMarkedText(), target.length > 0, !Tracking.allNew(store, target) {
            keepOriginal(target)
            super.setMarkedText(string, selectedRange: selectedRange, replacementRange: NSRange(location: NSNotFound, length: 0))
        } else {
            super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        }
    }

    /// Text that you type in place of highlighted text stays in the highlight, until the caret goes somewhere else.
    private func keepHighlight(_ target: NSRange) {
        keepThread = store.attribute(.thread, at: target.location, effectiveRange: nil) as? CommentThread
    }

    /// Before typing over a selection: its original text stays as deleted text, and the caret goes after it.
    private func keepOriginal(_ target: NSRange) {
        let gone = Tracking.deleted(store, target)
        replace(target, with: gone, caret: target.location + gone.length)
        sanitizeTyping()
    }

    // MARK: delete keys

    override func deleteBackward(_ sender: Any?) { deleting(.back) { super.deleteBackward(sender) } }
    override func deleteForward(_ sender: Any?) { deleting(.forward) { super.deleteForward(sender) } }
    override func deleteWordBackward(_ sender: Any?) { deleting(.back) { super.deleteWordBackward(sender) } }
    override func deleteWordForward(_ sender: Any?) { deleting(.forward) { super.deleteWordForward(sender) } }
    override func deleteToBeginningOfLine(_ sender: Any?) { deleting(.back) { super.deleteToBeginningOfLine(sender) } }
    override func deleteToEndOfLine(_ sender: Any?) { deleting(.forward) { super.deleteToEndOfLine(sender) } }
    override func deleteToBeginningOfParagraph(_ sender: Any?) { deleting(.back) { super.deleteToBeginningOfParagraph(sender) } }
    override func deleteToEndOfParagraph(_ sender: Any?) { deleting(.forward) { super.deleteToEndOfParagraph(sender) } }
    override func deleteBackwardByDecomposingPreviousCharacter(_ sender: Any?) {
        deleting(.back) { super.deleteBackwardByDecomposingPreviousCharacter(sender) }
    }

    private func deleting(_ w: Way, _ body: () -> Void) {
        let sel = selectedRange()
        if sel.length == 0 {
            // deleted text is not there for the delete keys: they delete the text before (or after) it.
            // With Track changes on, a ✱ comment is not deleted either.
            func skip(_ i: Int) -> Bool {
                Tracking.kind(store, i) == "del" || (tracking && i >= 0 && i < store.length && store.attribute(.pin, at: i, effectiveRange: nil) != nil)
            }
            var i = sel.location
            if w == .back {
                while skip(i - 1) { i = Tracking.kind(store, i - 1) == "del" ? Tracking.run(at: i - 1, in: store).location : i - 1 }
            } else if w == .forward {
                while skip(i) { i = Tracking.kind(store, i) == "del" ? NSMaxRange(Tracking.run(at: i, in: store)) : i + 1 }
            }
            if i != sel.location { setSelectedRange(NSRange(location: i, length: 0)) }
        }
        way = sel.length == 0 ? w : .none
        typing = true
        defer { way = .none; typing = false }
        body()
        normalizeAtCaret()
    }

    // MARK: arrow keys

    override func moveLeft(_ sender: Any?) { step { super.moveLeft(sender) } }
    override func moveRight(_ sender: Any?) { step { super.moveRight(sender) } }
    override func moveBackward(_ sender: Any?) { step { super.moveBackward(sender) } }
    override func moveForward(_ sender: Any?) { step { super.moveForward(sender) } }
    override func moveWordLeft(_ sender: Any?) { step { super.moveWordLeft(sender) } }
    override func moveWordRight(_ sender: Any?) { step { super.moveWordRight(sender) } }
    override func moveWordBackward(_ sender: Any?) { step { super.moveWordBackward(sender) } }
    override func moveWordForward(_ sender: Any?) { step { super.moveWordForward(sender) } }

    override func moveUp(_ sender: Any?) { super.moveUp(sender); if focusMode != .off { centerCaret() } }
    override func moveDown(_ sender: Any?) { super.moveDown(sender); if focusMode != .off { centerCaret() } }

    private func step(_ body: () -> Void) {
        stepping = true
        defer { stepping = false }
        body()
        if focusMode != .off { centerCaret() }
    }

    // MARK: the caret and the typing attributes

    /// Deleted text gets no spelling marks: it goes away, and with new text next to it ("late" and "ready") it is not one word.
    func textView(_ view: NSTextView, shouldSetSpellingState value: Int, range: NSRange) -> Int {
        guard value != 0, NSMaxRange(range) <= store.length else { return value }
        var deleted = false
        store.enumerateAttribute(.change, in: range) { v, _, stop in if v as? String == "del" { deleted = true; stop.pointee = true } }
        return deleted ? 0 : value
    }

    /// The caret never stops inside deleted text. An arrow key steps over it; a click goes to the nearer edge.
    func textView(_ view: NSTextView, willChangeSelectionFromCharacterRange old: NSRange, toCharacterRange new: NSRange) -> NSRange {
        guard new.length == 0, let run = Tracking.deletedRun(around: new.location, in: store) else { return new }
        let start = NSRange(location: run.location, length: 0), end = NSRange(location: NSMaxRange(run), length: 0)
        if stepping { return new.location > old.location ? end : start }
        return new.location - run.location <= NSMaxRange(run) - new.location ? start : end
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        if !typing && !ownEdit { keepThread = nil }
        sanitizeTyping()
        if !ownEdit { updateFocus() }
    }

    func textView(_ view: NSTextView, shouldChangeTypingAttributes old: [String: Any],
                  toAttributes new: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        typingAttributes(from: new)
    }

    private func sanitizeTyping() {
        let a = typingAttributes(from: typingAttributes)
        if !NSDictionary(dictionary: a).isEqual(to: typingAttributes) { typingAttributes = a }
    }

    /// New text is "ins" when tracking, is never deleted text or a ✱, and is in a highlight only inside it (not at its end).
    private func typingAttributes(from a: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        var a = a
        for (k, v) in base { a[k] = v }
        a[.pin] = nil
        a[.change] = tracking ? "ins" : nil
        a[.thread] = keepThread ?? thread(inside: selectedRange().location)
        return a
    }

    private func newTextAttributes(at i: Int) -> [NSAttributedString.Key: Any] {
        var a = base
        if tracking { a[.change] = "ins" }
        if let t = thread(inside: i) { a[.thread] = t }
        return a
    }

    /// The highlight that position i is inside of: the characters before and after it are in the same highlight.
    private func thread(inside i: Int) -> CommentThread? {
        guard i > 0, i < store.length, let t = store.attribute(.thread, at: i - 1, effectiveRange: nil) as? CommentThread,
              store.attribute(.thread, at: i, effectiveRange: nil) as? CommentThread === t else { return nil }
        return t
    }

    // MARK: drop a file

    /// A Markdown or text file dropped on the page opens (other drops go into the text as usual).
    var openFile: (URL) -> Void = { _ in }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if let u = urls.first(where: { ["md", "markdown", "txt", "text"].contains($0.pathExtension.lowercased()) }) {
            openFile(u)
            return true
        }
        return super.performDragOperation(sender)
    }

    // MARK: paste and copy

    /// A URL pasted on selected words makes a link of them. Text cut in Redline keeps its comments and changes.
    /// Rich text from another app (Word, Outlook, Google Docs, a web page) comes in as Markdown.
    override func readSelection(from pboard: NSPasteboard) -> Bool {
        guard isEditable else { return false }
        if pasteLink(pboard) || pasteOwn(pboard) { return true }
        if let md = Markdown.fromPaste(pboard.string(forType: .html)) {
            insertText(md, replacementRange: NSRange(location: NSNotFound, length: 0))
            return true
        }
        return super.readSelection(from: pboard)
    }

    static let markupType = NSPasteboard.PasteboardType("io.github.tilakp.redline.markup")

    private func pasteOwn(_ pb: NSPasteboard) -> Bool {
        guard let raw = pb.string(forType: Self.markupType), raw == Format.serialize(Format.parse(raw).text, log: []) else { return false }
        let plain = Format.plain(raw), sel = selectedRange()
        // with Track changes on, or in a comment or a change, the text comes in plain: a comment cannot be in a comment
        let inside = sel.location > 0 && sel.location < store.length && [NSAttributedString.Key.thread, .change].contains { k in
            store.attribute(k, at: sel.location - 1, effectiveRange: nil) != nil && store.attribute(k, at: sel.location, effectiveRange: nil) != nil
        }
        if tracking || raw == plain || inside {
            insertText(plain, replacementRange: NSRange(location: NSNotFound, length: 0))
            return true
        }
        let t = Format.parse(raw).text
        t.addAttributes(base, range: NSRange(location: 0, length: t.length))
        replace(sel, with: t, caret: sel.location + t.length)
        return true
    }

    override func cut(_ sender: Any?) {
        cutting = true
        defer { cutting = false }
        super.cut(sender)
    }

    /// The text only, with "\n" for each new line.
    override func pasteAsPlainText(_ sender: Any?) {
        guard let s = NSPasteboard.general.string(forType: .string), isEditable else { return }
        insertText(s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"),
                   replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// Other apps get the text as it reads (no deleted text and no comments), and HTML with its formatting and without
    /// the Markdown marks. Text that you cut takes its comments and tracked changes with it, to a paste in Redline.
    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let sel = selectedRange()
        guard sel.length > 0 else { return false }
        let part = store.attributedSubstring(from: sel)
        let text = isEditable ? Format.finalText(part) : Review.readText(part)
        let html = Markdown.clean(text)
        pboard.declareTypes(html.isEmpty ? [.string, Self.markupType] : [.html, .string, Self.markupType], owner: nil)
        if !html.isEmpty { pboard.setString(html, forType: .html) }
        pboard.setString(cutting && isEditable ? Format.serialize(part, log: []) : text, forType: Self.markupType)
        return pboard.setString(text, forType: .string)
    }

    // MARK: accept and reject

    /// The changes that the selection touches, or the change at the caret.
    func changeRanges() -> [NSRange] {
        let sel = selectedRange()
        if sel.length == 0 { return Tracking.change(at: sel.location, in: store).map { [$0] } ?? [] }
        return Tracking.changes(in: store).filter { NSIntersectionRange($0, sel).length > 0 }
    }

    /// Accepts or rejects changes, as one step that undo can take back. Returns false when there is no change there.
    @discardableResult
    func decide(_ ranges: [NSRange], accept: Bool) -> Bool {
        guard let first = ranges.first, let last = ranges.last else { return false }
        let whole = NSUnionRange(first, last)
        let text = Tracking.decided(store, whole, accept: accept)
        replace(whole, with: text, caret: whole.location + text.length)
        return true
    }
}

/// Highlights have their color behind the letters only, with round corners (as the web editor's mark),
/// not across the whole height of the line. In Focus, the text outside `focus` is drawn with less alpha.
final class PageLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    var focus: NSRange?
    /// The colors of syntax highlight: ranges in the storage, in order. All other colors cover them.
    var syntax: [(NSRange, NSColor)] = []
    /// Preview final: deleted text has no glyphs that show.
    var hideDeleted = false

    override init() {
        super.init()
        delegate = self
    }
    required init?(coder: NSCoder) { fatalError() }

    /// In Preview final, deleted text gets null glyphs: they take no room and do not draw. Line ends stay, so lines do not join.
    func layoutManager(_ lm: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>, properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
                       characterIndexes chars: UnsafePointer<Int>, font: NSFont, forGlyphRange range: NSRange) -> Int {
        guard hideDeleted, let s = textStorage, range.length > 0 else { return 0 }
        let own = UnsafeMutablePointer<NSLayoutManager.GlyphProperty>.allocate(capacity: range.length)
        defer { own.deallocate() }
        var hidden = false
        for i in 0..<range.length {
            own[i] = props[i]
            if !props[i].contains(.controlCharacter), s.attribute(.change, at: chars[i], effectiveRange: nil) as? String == "del" { own[i] = .null; hidden = true }
        }
        guard hidden else { return 0 }
        lm.setGlyphs(glyphs, properties: own, characterIndexes: chars, font: font, forGlyphRange: range)
        return range.length
    }

    /// Adds the color of syntax highlight to the text that is drawn, where no other color is.
    func layoutManager(_ lm: NSLayoutManager, shouldUseTemporaryAttributes attrs: [NSAttributedString.Key: Any], forDrawingToScreen toScreen: Bool,
                       atCharacterIndex i: Int, effectiveRange range: NSRangePointer?) -> [NSAttributedString.Key: Any]? {
        guard !syntax.isEmpty, attrs[.foregroundColor] == nil else { return attrs }
        var lo = 0, hi = syntax.count  // the first color that ends after i
        while lo < hi { let mid = (lo + hi) / 2; if NSMaxRange(syntax[mid].0) <= i { lo = mid + 1 } else { hi = mid } }
        var r = range?.pointee ?? NSRange(location: i, length: 1), out = attrs
        if lo < syntax.count, syntax[lo].0.location <= i {
            out[.foregroundColor] = syntax[lo].1
            r = NSIntersectionRange(r, syntax[lo].0)
        } else {
            let end = lo < syntax.count ? syntax[lo].0.location : Int.max
            r = NSIntersectionRange(r, NSRange(location: i, length: end - i))
        }
        if NSLocationInRange(i, r) { range?.pointee = r }
        return out
    }
    /// A comment that has an outline: the mouse is over it or over its thread in the side bar.
    var active: NSRange? {
        didSet {
            if let o = oldValue { invalidateDisplay(forCharacterRange: o) }
            if let a = active { invalidateDisplay(forCharacterRange: a) }
        }
    }
    /// The strength of dim text: the web editor mixes 25% of the text color into the page color.
    static let dimAlpha: CGFloat = 0.25

    /// Calls draw for the parts of a glyph range: the part in focus at full strength, the others dim.
    private func inParts(_ glyphs: NSRange, _ draw: (NSRange) -> Void) {
        guard let f = focus, let ctx = NSGraphicsContext.current?.cgContext else { return draw(glyphs) }
        let fg = glyphRange(forCharacterRange: f, actualCharacterRange: nil)
        let parts = [NSRange(location: glyphs.location, length: max(0, min(NSMaxRange(glyphs), fg.location) - glyphs.location)),
                     NSIntersectionRange(glyphs, fg),
                     NSRange(location: max(glyphs.location, NSMaxRange(fg)), length: max(0, NSMaxRange(glyphs) - max(glyphs.location, NSMaxRange(fg))))]
        for (i, p) in parts.enumerated() where p.length > 0 {
            if i == 1 { draw(p); continue }
            ctx.saveGState()
            ctx.setAlpha(Self.dimAlpha)
            draw(p)
            ctx.restoreGState()
        }
    }

    override func drawGlyphs(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        inParts(glyphs) { super.drawGlyphs(forGlyphRange: $0, at: origin) }
    }

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        inParts(glyphs) {
            super.drawBackground(forGlyphRange: $0, at: origin)
            drawBands($0, at: origin)
        }
        guard let a = active, let tc = textContainers.first, let storage = textStorage, NSMaxRange(a) <= storage.length else { return }
        let g = glyphRange(forCharacterRange: a, actualCharacterRange: nil)
        guard NSIntersectionRange(g, glyphs).length > 0 || g.length == 0,
              let font = storage.attribute(.font, at: a.location, effectiveRange: nil) as? NSFont else { return }
        let h = (font.ascender - font.descender + 4).rounded()
        Look.accent.setStroke()
        lineRects(g, in: tc) { r in
            let box = r.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -1, dy: max(0, (r.height - h) / 2) - 1)
            let p = NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3)
            p.lineWidth = 2
            p.stroke()
        }
    }

    /// A highlight and the shade of a long sentence are drawn by drawBands.
    override func fillBackgroundRectArray(_ rects: UnsafePointer<NSRect>, count: Int, forCharacterRange range: NSRange, color: NSColor) {
        if color == Look.highlight || color == Look.shade || color == Look.speak { return }
        super.fillBackgroundRectArray(rects, count: count, forCharacterRange: range, color: color)
    }

    /// A highlight (or a shade) in one piece for each line, behind the letters only. AppKit fills each run of other
    /// attributes alone, with its own rounding: the colors of syntax highlight would cut a highlight with thin lines.
    private func drawBands(_ glyphs: NSRange, at origin: NSPoint) {
        guard let tc = textContainers.first, let storage = textStorage else { return }
        let chars = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var i = chars.location
        while i < NSMaxRange(chars) {
            var run = NSRange()
            let color = temporaryAttribute(.backgroundColor, atCharacterIndex: i, longestEffectiveRange: &run, in: chars) as? NSColor
            defer { i = max(NSMaxRange(run), i + 1) }
            guard let color, color == Look.highlight || color == Look.shade || color == Look.speak,
                  let font = storage.attribute(.font, at: run.location, effectiveRange: nil) as? NSFont else { continue }
            let h = (font.ascender - font.descender + 4).rounded(), corner: CGFloat = color == Look.shade ? 0 : 2  // a long sentence: a plain band
            color.setFill()
            lineRects(glyphRange(forCharacterRange: run, actualCharacterRange: nil), in: tc) { r in
                let box = r.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: 0, dy: max(0, (r.height - h) / 2))
                NSBezierPath(roundedRect: box, xRadius: corner, yRadius: corner).fill()
            }
        }
    }

    /// One rectangle for each line of the glyphs (AppKit joins full lines into one rectangle).
    private func lineRects(_ glyphs: NSRange, in tc: NSTextContainer, _ body: (NSRect) -> Void) {
        var rects: [NSRect] = []
        enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, line, _ in
            let part = NSIntersectionRange(line, glyphs)
            guard part.length > 0 else { return }
            self.enumerateEnclosingRects(forGlyphRange: part, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: tc) { r, _ in rects.append(r) }
        }
        rects.forEach(body)
    }
}
