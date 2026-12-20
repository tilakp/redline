import AppKit
import UniformTypeIdentifiers

/// The window, the bars, the menus and the open file.
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSMenuItemValidation {
    var window: NSWindow!
    var editor: EditorView!
    var scroll: PageScrollView!
    var smooth: SmoothScroll!

    enum Mode { case write, review, rewrite }
    /// write: you edit the text. review: you decide on Claude's changes. rewrite: you keep the new or the old text of a writing style.
    var mode = Mode.write { didSet { if mode != .write { setPreview(false); stopReading() }; updateMarks() } }
    var review: ReviewController?
    /// Claude or a model is working on this file.
    var busy: Bool { asking || aiBusy }

    // AI suggestions, writing styles and the style sheet
    var aiBusy = false { didSet { if aiBusy { setPreview(false) } } }
    var aiStopped = false
    var aiRun: AIRun?
    var rewrite: Rewrite?
    var rewriteBar: NSStackView!
    let rewriteTitle = AppController.label(bold: true)
    let rewriteFacts = AppController.label()
    var rewriteShow: NSButton!
    var picker: Picker?
    var dialog: Dialog?
    // style check and syntax highlight
    var styleButton: NSButton!
    var styleEdit: NSButton!
    var bottomBar: NSStackView!
    var styleChecker: StyleCheck.Checker?
    var styleSetup = ""                 // the groups that are off and your words, of styleChecker
    let syntaxTags = Syntax()
    let styleTip = Tip()
    var reader: Reader?
    var total = (n: 0, q: 0)            // the words and questions of the text (see showWords)
    var previewButton: NSButton!
    // the text goes out: the check before you send, and print
    var sendBar: NSStackView!
    let sendText = AppController.label()
    var sendPart: NSRange?              // the part that you copied; nil: all of the text
    var sendNext = 0
    var printer: PagePrinter?
    /// Copy for Email, New from Clipboard and Paste Edits use it. A test run has a clipboard of its own.
    lazy var board = testing ? NSPasteboard(name: .init("io.github.tilakp.redline.test")) : .general
    // the file was moved or deleted
    var missingBanner: Banner!
    lazy var learn = Learn.load()
    var learning = false
    var learnRun: AIRun?
    private let undo = UndoManager(), noUndo = UndoManager()

    // the chat with Claude
    var chat = Chat()
    var chatView: ChatView!
    var askSel = ""                 // the selection that goes with the next request
    var asking = false { didSet { if asking { setPreview(false) } } }
    var stopping = false
    var claudeProcess: Process?
    var askSteps: [String] = []     // what Claude did so far in this request, for the chat while it works
    var askStarted = Date()
    var askTimer: Timer?            // the seconds in the chat while Claude works
    var pendingOpen: URL?           // a file to open when Claude is done
    var askButton: NSButton!
    var resolvedItems: [String: ItemView] = [:]

    // the side bar
    var sidebar: Sidebar!
    var sidebarOpen = false
    var sidebarWidth: NSLayoutConstraint!
    var scrollToEdge: NSLayoutConstraint!
    var scrollToSidebar: NSLayoutConstraint!
    var commentsButton: NSButton!
    var threadItems: [ObjectIdentifier: ItemView] = [:]
    var shownComments = ""  // the key of the comments that the side bar shows (refreshComments)
    var activeThread: CommentThread?
    var flashTimer: Timer?
    var pendingComment: (NSRange, String)?
    var commentBox: CommentBox?
    lazy var selectionButton = FloatButton("✱ Comment", target: self, action: #selector(addComment(_:)))

    // the review
    var reviewBar: NSStackView!
    var finishButton: NSButton!
    let reviewCount = AppController.label(bold: true)
    var navIndex: Int?              // the change that ⌥⌘↓ went to
    let popup = ChangePopup()
    var popupFor: PopupTarget?
    var popupHide: Timer?
    var reviewItems: [(ReviewThread, ItemView)] = []
    var banner: Banner!
    private let name = AppController.label()
    let status = AppController.label()  // the message in the bottom bar (the test hook reads it)
    let words = AppController.label()
    private var trackButton: NSButton!
    private var focusButton: NSButton!
    var changeBar: NSStackView!
    private let changeCount = AppController.label(bold: true)
    private let empty = AppController.label()

    // the open file
    var session = DocumentSession()
    var url: URL? { session.url }
    var log: [String] = []
    private var saveTimer: Timer?
    private var watchTimer: Timer?
    private var statusTimer: Timer?
    private var countTimer: Timer?
    private var hook: TestHook?

    /// Test runs use their own settings (REDLINE_DEFAULTS) and do not go into Open Recent.
    private let env = ProcessInfo.processInfo.environment
    lazy var testing = env["REDLINE_DEFAULTS"] != nil
    lazy var defaults = env["REDLINE_DEFAULTS"].flatMap { UserDefaults(suiteName: $0) } ?? .standard

    // MARK: start

    /// A test run must not get your keys: if macOS makes it the active app (when the app in front quits), it gives up the focus.
    func applicationDidBecomeActive(_ note: Notification) {
        if env["REDLINE_TEST"] != nil { NSApp.deactivate() }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        Places.moveOld(in: defaults)
        defaults.register(defaults: ["size": Double(Look.defaultSize), "font": "duo", "theme": "", "focus": "", "panel": 380.0, "ask": 64.0,
                                     "spelling": true, "grammar": true, "dashes": false,
                                     "quotes": NSSpellChecker.isAutomaticQuoteSubstitutionEnabled,
                                     "replacement": NSSpellChecker.isAutomaticTextReplacementEnabled,
                                     "autocorrect": NSSpellChecker.isAutomaticSpellingCorrectionEnabled])
        NSApp.mainMenu = buildMenu()
        buildWindow()
        applySettings()
        if let last = defaults.string(forKey: "lastFile"), FileManager.default.fileExists(atPath: last), url == nil {
            open(URL(fileURLWithPath: last))
        }
        if url == nil { showEmpty() }
        if env["REDLINE_TEST"] != nil {
            window.alphaValue = 0  // a test run shows nothing on the screen and takes no focus
            window.orderFront(nil)
        } else {
            window.makeKeyAndOrderFront(nil)
            if !testing { NSApp.activate(ignoringOtherApps: true) }
        }
        watchTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.checkDisk() }
        hook = TestHook(app: self)
        hook?.start()
    }

    func application(_ app: NSApplication, open urls: [URL]) {
        if let u = urls.first {
            if window == nil { DispatchQueue.main.async { self.open(u) } } else { open(u) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        canLeaveDraft() ? .terminateNow : .terminateCancel
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { canLeaveDraft() }

    func applicationWillTerminate(_ note: Notification) {
        rememberPlace()
        saveCheckingSettings()
    }

    func windowWillClose(_ note: Notification) { rememberPlace() }

    /// While a writing style shows, the text is not yours to change: undo waits until you keep the new or the old text.
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { mode == .rewrite ? noUndo : undo }

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = Look.background
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.isRestorable = false  // the app opens the last file itself
        window.center()
        if !testing { window.setFrameAutosaveName("Redline") }
        window.minSize = NSSize(width: 420, height: 300)
        let content = window.contentView!

        editor = EditorView(width: 680)
        editor.openFile = { [weak self] in self?.open($0) }
        editor.commentsChanged = { [weak self] in self?.renderComments(); self?.textChanged() }
        editor.hovered = { [weak self] in self?.hoveredText($0) }
        editor.marksChanged = { [weak self] in self?.showStyleCount() }
        editor.clicked = { [weak self] in self?.clickedText($0) }
        scroll = PageScrollView(frame: content.bounds)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Look.background
        scroll.documentView = editor
        editor.frame = NSRect(origin: .zero, size: scroll.contentSize)
        smooth = SmoothScroll(scroll)
        editor.smooth = smooth
        scroll.userScrolled = { [weak self] in self?.smooth.stop(); self?.editor.stopCentering() }
        content.addSubview(scroll)
        NotificationCenter.default.addObserver(self, selector: #selector(textChanged), name: NSText.didChangeNotification, object: editor)
        NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: editor.store, queue: nil) { [weak self] _ in
            self?.shiftSendPart()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged), name: NSTextView.didChangeSelectionNotification, object: editor)

        NotificationCenter.default.addObserver(self, selector: #selector(resized), name: NSView.frameDidChangeNotification, object: scroll)
        scroll.postsFrameChangedNotifications = true

        // the bottom bar
        let new = button("＋ New", #selector(newDraft(_:)), "Start an empty draft (⌘N)")
        trackButton = button("Track changes", #selector(toggleTracking(_:)), "Track your edits (⇧⌘E)")
        focusButton = button("Focus", #selector(nextFocus(_:)), "Dim all but the current sentence or paragraph (⌘D)")
        commentsButton = button("Comments", #selector(toggleComments(_:)), "Show or hide comments (⌥⌘C)")
        askButton = button("Ask Claude", #selector(askButtonClicked(_:)), "Ask Claude to edit this file (⌘K)")
        styleButton = button("Style check", #selector(toggleStyle(_:)),
                             "Mark fillers, clichés, difficult words, long sentences and more (⌥⇧⌘D). The file does not change.")
        styleEdit = button("✎", #selector(editStyleWords(_:)), "Edit the style check words")
        styleEdit.isHidden = true
        let copyButton = button("Copy", #selector(copyForEmail(_:)), "Copy clean text for email (⇧⌘C)")
        name.lineBreakMode = .byTruncatingMiddle
        status.lineBreakMode = .byTruncatingTail
        words.toolTip = "Click to show the time to read and the number of questions"
        words.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(toggleCount(_:))))
        let grow = NSView()
        grow.setContentHuggingPriority(.init(1), for: .horizontal)
        let bar = NSStackView(views: [new, name, status, grow, words, trackButton, commentsButton, askButton, focusButton, styleButton, styleEdit, copyButton])
        bar.spacing = 10
        bottomBar = bar
        // in a narrow window these go first: they have a shortcut and a menu item (as in the web editor)
        for b in [focusButton!, styleButton!, styleEdit!] { bar.setVisibilityPriority(.detachOnlyIfNecessary, for: b) }
        bar.setVisibilityPriority(.init(950), for: words)  // then the word count, then Copy
        bar.setVisibilityPriority(.init(960), for: copyButton)
        bar.setClippingResistancePriority(.defaultLow, for: .horizontal)  // so the window can be narrow: the bar drops those
        bar.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        name.setContentCompressionResistancePriority(.init(250), for: .horizontal)
        status.setContentCompressionResistancePriority(.init(240), for: .horizontal)
        let fade = Fade()
        for v in [fade, bar] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(v) }

        // the top bar: the number of tracked changes, and Accept all and Reject all
        previewButton = button("Preview final", #selector(togglePreview(_:)), "Read the text as if all changes were accepted. Editing pauses meanwhile.")
        changeBar = NSStackView(views: [changeCount, button("Accept all", #selector(acceptAll(_:)), "Accept all tracked changes"),
                                        button("Reject all", #selector(rejectAll(_:)), "Reject all tracked changes"), previewButton])
        changeBar.spacing = 8
        changeBar.isHidden = true
        // the check before you send, under it
        let check = AppController.label(bold: true)
        check.stringValue = "Check before you send:"
        sendBar = NSStackView(views: [check, sendText, button("Show", #selector(sendShow(_:)), "Go to each one"), button("Close", #selector(sendClose(_:)), "")])
        sendBar.spacing = 8
        sendBar.isHidden = true
        let tops = NSStackView(views: [changeBar, sendBar])
        tops.orientation = .vertical
        tops.spacing = 4
        tops.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(tops)

        // the top bar of a review
        let done = button("Done", #selector(reviewDone(_:)), "Keep your decisions; undecided changes stay")
        finishButton = done
        done.contentTintColor = Look.accent
        done.font = .systemFont(ofSize: 13, weight: .semibold)
        reviewBar = NSStackView(views: [reviewCount, button("Accept all", #selector(reviewAcceptAll(_:)), "Keep all proposed changes"),
                                        button("Reject all", #selector(reviewRejectAll(_:)), "Keep your text as it was"), done])
        reviewBar.spacing = 8
        reviewBar.translatesAutoresizingMaskIntoConstraints = false
        reviewBar.isHidden = true
        content.addSubview(reviewBar)
        setupPopup()

        // the top bar of a writing style: keep the new or the old text
        rewriteShow = button("Show old text", #selector(toggleRewriteText(_:)), "See the old text in its place")
        let keepNew = button("Keep new text", #selector(keepNewText(_:)), "⌥⌘A")
        keepNew.contentTintColor = Look.accent
        keepNew.font = .systemFont(ofSize: 13, weight: .semibold)
        rewriteFacts.textColor = Look.deleted
        rewriteFacts.lineBreakMode = .byTruncatingTail
        rewriteFacts.setContentCompressionResistancePriority(.init(100), for: .horizontal)
        rewriteBar = NSStackView(views: [rewriteTitle, rewriteFacts, rewriteShow,
                                         button("Keep old text", #selector(keepOldText(_:)), "⌥⌘R"), keepNew])
        rewriteBar.spacing = 8
        rewriteBar.setCustomSpacing(16, after: rewriteShow)
        rewriteBar.translatesAutoresizingMaskIntoConstraints = false
        rewriteBar.isHidden = true
        content.addSubview(rewriteBar)

        banner = Banner(buttons: [button("Compare", #selector(compareBackup(_:)), "Compare the saved draft with your recovery copy"),
                                  button("Restore mine", #selector(restoreMine(_:)), "Put your version in the file"),
                                  button("Copy mine", #selector(copyMine(_:)), "Copy your version"),
                                  button("Discard", #selector(discardMine(_:)), "Forget your version")])
        banner.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(banner)
        missingBanner = Banner(buttons: [button("Save as…", #selector(saveAs(_:)), "Save your text in a new file")])
        missingBanner.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(missingBanner)

        empty.stringValue = "⌘N: a new draft    ⌘O: open a file"
        empty.font = .systemFont(ofSize: 15)
        empty.translatesAutoresizingMaskIntoConstraints = false
        empty.isHidden = true
        content.addSubview(empty)

        sidebar = Sidebar(frame: .zero)
        sidebar.app = self
        sidebar.isHidden = true
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(sidebar)
        sidebarWidth = sidebar.widthAnchor.constraint(equalToConstant: CGFloat(defaults.double(forKey: "panel")))
        scrollToEdge = scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor)
        scrollToSidebar = scroll.trailingAnchor.constraint(equalTo: sidebar.leadingAnchor)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scrollToEdge,
            sidebar.topAnchor.constraint(equalTo: content.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -38),
            sidebar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            sidebarWidth,
        ])
        setupSidebarGrip()
        setupChat()
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            bar.heightAnchor.constraint(equalToConstant: 38),
            fade.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            fade.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            fade.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            fade.heightAnchor.constraint(equalToConstant: 66),
            tops.topAnchor.constraint(equalTo: content.topAnchor, constant: 6),
            tops.widthAnchor.constraint(lessThanOrEqualTo: scroll.widthAnchor, constant: -40),
            missingBanner.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            missingBanner.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -52),
            reviewBar.topAnchor.constraint(equalTo: content.topAnchor, constant: 6),
            rewriteBar.topAnchor.constraint(equalTo: content.topAnchor, constant: 6),
            rewriteBar.widthAnchor.constraint(lessThanOrEqualTo: scroll.widthAnchor, constant: -40),
            banner.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            banner.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -52),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])
        // the bars at the top are centered on the text, but never over the window buttons at the top left:
        // when the text is narrow, a bar moves to the right, and then its text is cut
        for top in [tops, reviewBar!, rewriteBar!] as [NSView] {
            let center = top.centerXAnchor.constraint(equalTo: scroll.centerXAnchor)
            center.priority = .init(200)  // the weakest: the bar moves away from the center before its text is cut
            NSLayoutConstraint.activate([center, top.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 78),
                                         top.trailingAnchor.constraint(lessThanOrEqualTo: scroll.trailingAnchor, constant: -8)])
        }
        for label in [changeCount, sendText, reviewCount, rewriteTitle] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.init(300), for: .horizontal)  // below 500: a long text never makes the window wider
        }
        resized()
    }

    static func label(bold: Bool = false) -> NSTextField {
        let l = NSTextField(labelWithString: "")
        l.font = bold ? .systemFont(ofSize: 13, weight: .semibold) : .systemFont(ofSize: 13)
        l.textColor = bold ? Look.text : Look.dim
        return l
    }

    private func button(_ title: String, _ action: Selector, _ tip: String) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.isBordered = false
        b.font = .systemFont(ofSize: 13)
        b.contentTintColor = Look.dim
        b.toolTip = tip
        b.setAccessibilityLabel(title == "✎" ? tip : title)
        return b
    }

    /// The space above the text is 14% of the window, and the last line can come up to 60% from the top.
    /// In Focus, both are half of the window: the first and the last line can be in the middle too.
    @objc private func resized() {
        let h = scroll.contentSize.height, focus = editor.focusMode != .off
        editor.topSpace = (h * (focus ? 0.5 : 0.14)).rounded()
        editor.bottomSpace = (h * (focus ? 0.5 : 0.40)).rounded()
    }

    private func showEmpty() {
        empty.isHidden = false
        editor.isEditable = false
        editor.load(NSAttributedString())
        name.stringValue = ""
    }

    // MARK: settings

    private func applySettings() {
        let size = CGFloat(defaults.double(forKey: "size"))
        editor.column = Look.columnWidth(size)
        editor.restyle(Look.base(font: Look.font(defaults.string(forKey: "font") ?? "duo", size: size)))
        renderChat()
        renderComments()
        switch defaults.string(forKey: "theme") {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
        let focus = FocusMode(rawValue: defaults.string(forKey: "focus") ?? "") ?? .off
        if focus != editor.focusMode {
            // the text stays where it is on the screen when the space above it changes; then the caret line moves to the middle
            let clip = scroll.contentView, was = editor.caretLineRect().map { $0.midY - clip.bounds.origin.y }
            editor.focusMode = focus
            resized()
            editor.layoutSubtreeIfNeeded()
            if let was, let now = editor.caretLineRect() { smooth.go(to: now.midY - was, animated: false) }
            if focus != .off { editor.centerCaret() }
        }
        focusButton.title = focus == .off ? "Focus" : "Focus: \(focus.rawValue)"
        focusButton.contentTintColor = focus == .off ? Look.dim : Look.accent
        editor.tracking = defaults.bool(forKey: "track")
        trackButton.title = editor.tracking ? "Tracking changes" : "Track changes"
        trackButton.contentTintColor = editor.tracking ? Look.deleted : Look.dim
        editor.isContinuousSpellCheckingEnabled = defaults.bool(forKey: "spelling")
        editor.isGrammarCheckingEnabled = defaults.bool(forKey: "grammar")
        editor.isAutomaticDashSubstitutionEnabled = defaults.bool(forKey: "dashes")
        editor.isAutomaticQuoteSubstitutionEnabled = defaults.bool(forKey: "quotes")
        editor.isAutomaticTextReplacementEnabled = defaults.bool(forKey: "replacement")
        editor.isAutomaticSpellingCorrectionEnabled = defaults.bool(forKey: "autocorrect")
        updateMarks()
    }

    /// The Edit menu changes these in the text view: keep them for the next start.
    private func saveCheckingSettings() {
        guard let e = editor else { return }
        defaults.set(e.isContinuousSpellCheckingEnabled, forKey: "spelling")
        defaults.set(e.isGrammarCheckingEnabled, forKey: "grammar")
        defaults.set(e.isAutomaticDashSubstitutionEnabled, forKey: "dashes")
        defaults.set(e.isAutomaticQuoteSubstitutionEnabled, forKey: "quotes")
        defaults.set(e.isAutomaticTextReplacementEnabled, forKey: "replacement")
        defaults.set(e.isAutomaticSpellingCorrectionEnabled, forKey: "autocorrect")
    }

    @objc func toggleTracking(_ sender: Any?) {
        defaults.set(!editor.tracking, forKey: "track")
        applySettings()
        say(editor.tracking ? "Track changes is on: your edits show as changes" : "Track changes is off")
    }

    @objc func nextFocus(_ sender: Any?) {
        defaults.set(editor.focusMode.next.rawValue, forKey: "focus")
        applySettings()
    }

    @objc func biggerText(_ sender: Any?) { textSize(1) }
    @objc func smallerText(_ sender: Any?) { textSize(-1) }
    @objc func defaultText(_ sender: Any?) { textSize(0) }
    private func textSize(_ step: Int) {
        let all = Look.sizes, now = CGFloat(defaults.double(forKey: "size"))
        let i = all.firstIndex(of: now) ?? all.firstIndex(of: Look.defaultSize)!
        let size = step == 0 ? Look.defaultSize : all[min(max(i + step, 0), all.count - 1)]
        defaults.set(Double(size), forKey: "size")
        applySettings()
    }

    @objc func chooseFont(_ sender: NSMenuItem) { defaults.set(sender.representedObject as? String, forKey: "font"); applySettings() }
    @objc func chooseTheme(_ sender: NSMenuItem) { defaults.set(sender.representedObject as? String, forKey: "theme"); applySettings() }

    // MARK: review

    @objc func acceptChange(_ sender: Any?) { decide(accept: true) }
    @objc func rejectChange(_ sender: Any?) { decide(accept: false) }
    /// Decides the change at the caret and goes to the next change or comment. With no change at the caret (a comment,
    /// or no place yet), it only goes to the next one, as in the web editor.
    private func decide(accept: Bool) {
        if mode == .review { return decideAndGo(accept) }
        setPreview(false)
        if mode == .rewrite { return endRewrite(accept) }
        let ranges = editor.changeRanges()
        if ranges.isEmpty || decideChanges(ranges, accept: accept) { goToItem(forward: true) }
    }
    @objc func acceptAll(_ sender: Any?) {
        if mode == .review { return finishReview(.accept) }
        setPreview(false)  // the text can change only when it is editable
        _ = decideChanges(Tracking.changes(in: editor.store), accept: true)
    }
    @objc func rejectAll(_ sender: Any?) {
        if mode == .review { return finishReview(.reject) }
        setPreview(false)
        _ = decideChanges(Tracking.changes(in: editor.store), accept: false)
    }
    @objc func nextChange(_ sender: Any?) {
        if mode == .review { return goToChange(true) }
        goToItem(forward: true)
    }
    @objc func previousChange(_ sender: Any?) {
        if mode == .review { return goToChange(false) }
        goToItem(forward: false)
    }

    // MARK: the file

    @objc func selectionChanged() {
        updateSelectionButton()
        showWords()
        trackSelection()
    }

    @objc func textChanged() {
        hideTip()
        stopReading()
        if !sendBar.isHidden { updateSendBar() }
        countTimer?.invalidate()  // the counts come when you stop for a moment: they are slow in a long text
        countTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in self?.updateCounts() }
        guard url != nil else { return }
        session.revision += 1
        window.isDocumentEdited = true
        updateFileStatus()
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in self?.save() }
    }

    func updateCounts() {
        let text = cleanText()
        total = Self.measure(text)
        if session.startWords == nil { session.startWords = total.n }
        showWords()
        refreshComments()
        let changes = mode == .review ? 0 : Tracking.changes(in: editor.store).count
        changeBar.isHidden = changes == 0
        if changes == 0 { setPreview(false) }
        changeCount.stringValue = changes == 1 ? "1 tracked change" : "\(changes) tracked changes"
    }

    func reportStorageError(_ message: String) {
        session.storageError = message
        updateFileStatus()
        say(message, loud: true)
    }

    func updateFileStatus() {
        guard let url else { return }
        let state = session.missing ? "Missing" : mode == .review ? "Review" : window.isDocumentEdited ? "Unsaved" : "Saved"
        name.stringValue = url.deletingPathExtension().lastPathComponent + " · " + state + (session.storageError == nil ? "" : " ⚠")
        name.toolTip = session.storageError ?? url.path
    }

    enum SaveResult { case ready, conflict, missing, failed }

    private func canLeaveDraft() -> Bool {
        guard mode == .write else { return true }
        if save() == .ready { return true }
        guard mode == .write, !testing else { return false }
        let alert = NSAlert()
        alert.messageText = "This draft has unsaved changes."
        alert.informativeText = "Save a copy before leaving this draft."
        alert.addButton(withTitle: "Save as…")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Discard changes")
        switch alert.runModal() {
        case .alertFirstButtonReturn: saveAs(nil); return !window.isDocumentEdited
        case .alertThirdButtonReturn: session.savedText = Format.serialize(editor.store, log: log); return true
        default: return false
        }
    }

    @discardableResult
    func save() -> SaveResult {
        saveTimer?.invalidate()
        guard let url, mode == .write else { return .ready }
        let text = Format.serialize(editor.store, log: log)
        guard text != session.savedText else { window.isDocumentEdited = false; updateFileStatus(); return .ready }
        do {
            try Store.replace(url, expecting: session.lastText, with: text)
            session.lastText = text
            session.savedText = text
            session.lastDate = Self.date(url)
            setMissing(false)
            window.isDocumentEdited = false
            updateFileStatus()
            setBaseline(text)
            say("Saved")
            return .ready
        } catch Store.FileChanged.onDisk {
            checkDisk(force: true)
            return .conflict
        } catch {
            if !FileManager.default.fileExists(atPath: url.path) {
                setMissing(true)
                return .missing
            }
            if keepMine(text, "Save failed. Your text is kept as a backup.") {
                say("Cannot save: \(error.localizedDescription)", loud: true)
            }
            return .failed
        }
    }

    static func date(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    func open(_ u: URL) {
        if u == url { return }
        if busy {  // the result of the work goes to the file and the chat that it is for
            pendingOpen = u
            return say("The other file opens after this work. ⌘. stops it.")
        }
        guard canLeaveDraft() else { return }
        if u == url { return }
        rememberPlace()
        guard let text = try? String(contentsOf: u, encoding: .utf8) else { say("Cannot open \(u.lastPathComponent): it is not UTF-8 text", loud: true); return }
        session = DocumentSession(url: u)
        missingBanner.hide()
        session.lastText = text
        session.lastDate = Self.date(u)
        empty.isHidden = true
        banner.hide()
        setMissing(false)
        let stored = Store.baseline(u)
        setBaseline(stored ?? text)
        loadChat()
        mode = .write
        show(text)
        showSidebar(nil)  // each file opens for writing: comments show only when you ask
        if mode == .write {
            let at = min(Places.get(u.path, in: defaults), editor.store.length)
            editor.setSelectedRange(NSRange(location: at, length: 0))
            editor.scrollRangeToVisible(editor.selectedRange())
        } else {
            smooth.go(to: -scroll.contentInsets.top, animated: false)
        }
        checkBackup(text)
        window.title = u.lastPathComponent
        window.representedURL = u
        updateFileStatus()
        defaults.set(u.path, forKey: "lastFile")
        if !testing { NSDocumentController.shared.noteNewRecentDocumentURL(u) }
        window.makeFirstResponder(editor)
        learnRules()
        updateCounts()
        say("")
    }

    private func rememberPlace() {
        if let url, let editor, mode == .write { Places.set(editor.selectedRange().location, url.path, in: defaults) }
    }

    /// Another app (Claude, git, a sync service) changed the file: you review the changes.
    /// If you typed in the meantime and it is not saved, your version is kept, and the banner offers it.
    func checkDisk(force: Bool = false) {
        guard let url, !asking || force, mode != .rewrite else { return }  // while Claude works, its edits wait for the end
        guard let d = Self.date(url) else { return setMissing(true) }
        let back = session.missing
        guard d != session.lastDate || force || back else { return }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return say("Cannot read the draft. Your text is still in the editor.", loud: true)
        }
        setMissing(false)
        if text == session.lastText {
            session.lastDate = d
            if back { save() }
            return
        }
        if !force, let base = session.baseline, text != base, max(base.utf8.count, text.utf8.count) > 64_000 {
            let active = session
            guard !active.comparing else { return }
            active.comparing = true
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let prepared = ReviewController(baseline: base, current: text)
                DispatchQueue.main.async {
                    active.comparing = false
                    guard let self, self.session === active, self.mode != .rewrite, !self.busy,
                          active.baseline == base, active.lastText != text, Self.date(url) == d else { return }
                    self.receiveChange(text, date: d, prepared: prepared)
                }
            }
            return
        }
        receiveChange(text, date: d)
    }

    private func receiveChange(_ text: String, date: Date, prepared: ReviewController? = nil) {
        if mode == .write {
            let mine = Format.serialize(editor.store, log: log)
            if mine != session.savedText && !keepMine(mine, "The file changed while you were typing. Your version is kept.") { return }
        }
        saveTimer?.invalidate()
        session.lastDate = date
        session.lastText = text
        show(text, prepared: prepared)
    }

    @objc func openDocument(_ sender: Any?) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText, .plainText]
        p.directoryURL = url?.deletingLastPathComponent() ?? draftsFolder(ask: false)
        if p.runModal() == .OK, let u = p.url { open(u) }
    }

    @objc func newDraft(_ sender: Any?) { openNew("draft", "") }

    func draftsFolder(ask: Bool) -> URL? {
        if let p = defaults.string(forKey: "draftsFolder"), FileManager.default.fileExists(atPath: p) { return URL(fileURLWithPath: p) }
        return ask ? chooseFolder() : nil
    }

    @objc func setDraftsFolder(_ sender: Any?) { _ = chooseFolder() }

    private func chooseFolder() -> URL? {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.message = "Choose the folder for your drafts. New drafts go there."
        p.prompt = "Use This Folder"
        guard p.runModal() == .OK, let u = p.url else { return nil }
        defaults.set(u.path, forKey: "draftsFolder")
        return u
    }

    /// Open Recent lists the files that this app opened, newest first.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for u in NSDocumentController.shared.recentDocumentURLs {
            let i = NSMenuItem(title: u.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
            i.representedObject = u
            i.toolTip = u.path
            menu.addItem(i)
        }
        if menu.items.isEmpty { menu.addItem(NSMenuItem(title: "No Recent Files", action: nil, keyEquivalent: "")) }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Clear Menu", action: #selector(clearRecent(_:)), keyEquivalent: ""))
    }
    @objc func openRecent(_ sender: NSMenuItem) { if let u = sender.representedObject as? URL { open(u) } }
    @objc func clearRecent(_ sender: Any?) { NSDocumentController.shared.clearRecentDocuments(nil) }

    @objc func openHelp(_ sender: Any?) { NSWorkspace.shared.open(URL(string: "https://github.com/tilakp/redline#features")!) }

    // MARK: messages


    func say(_ text: String, loud: Bool = false) {
        status.stringValue = text
        status.textColor = loud ? Look.deleted : Look.dim
        statusTimer?.invalidate()
        if !loud && !text.isEmpty {
            statusTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in self?.status.stringValue = "" }
        }
    }

    // MARK: menus

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleTracking(_:)): item.state = editor.tracking ? .on : .off
        case #selector(nextFocus(_:)): item.state = editor.focusMode != .off ? .on : .off
        case #selector(toggleStyle(_:)): item.state = defaults.bool(forKey: "style") ? .on : .off
        case #selector(toggleSyntax(_:)): item.state = defaults.bool(forKey: "syntax") ? .on : .off
        case #selector(toggleComments(_:)): item.state = sidebarOpen && sidebar.tab == .comments ? .on : .off
        case #selector(addComment(_:)): return mode == .write && url != nil
        case #selector(stopClaude(_:)): return asking || aiBusy || reader != nil
        case #selector(readAloud(_:)): return reader != nil || mode == .write && url != nil
        case #selector(proofread(_:)), #selector(tighten(_:)), #selector(writingStyles(_:)), #selector(readerCheck(_:)):
            return url != nil && mode == .write && !busy
        case #selector(pinDraft(_:)):
            item.state = pinned.contains(url?.resolvingSymlinksInPath().path ?? "") ? .on : .off
            return url != nil
        case #selector(groupDrafts(_:)): item.state = defaults.bool(forKey: "groupDrafts") ? .on : .off
        case #selector(openSettings(_:)): return !busy
        case #selector(openAsk(_:)): item.title = "Ask \(assistantName)"; return url != nil
        case #selector(chooseFont(_:)): item.state = item.representedObject as? String == defaults.string(forKey: "font") ? .on : .off
        case #selector(chooseTheme(_:)): item.state = item.representedObject as? String == defaults.string(forKey: "theme") ? .on : .off
        case #selector(acceptChange(_:)), #selector(rejectChange(_:)):  // a review has no tracked changes: it has its own
            return mode == .review ? (review?.changeCount ?? 0) > 0 : mode == .rewrite || !navItems().isEmpty
        case #selector(nextChange(_:)), #selector(previousChange(_:)):
            return mode == .review ? (review?.changeCount ?? 0) > 0 : mode == .write && !navItems().isEmpty
        case #selector(acceptAll(_:)), #selector(rejectAll(_:)):
            return mode == .review ? (review?.changeCount ?? 0) > 0 : mode == .write && !Tracking.changes(in: editor.store).isEmpty
        case #selector(nextUndecided(_:)), #selector(reviewList(_:)), #selector(acceptParagraph(_:)): return mode == .review
        case #selector(saveAs(_:)), #selector(saveCheckpoint(_:)): return url != nil && mode == .write && !busy
        case #selector(finalPreview(_:)), #selector(browseHistory(_:)): return url != nil && !busy
        case #selector(moveSection(_:)): return mode == .write && url != nil && editor.isEditable
        case #selector(writingGoal(_:)), #selector(goToHeading(_:)): return mode == .write && url != nil
        case #selector(copyForEmail(_:)), #selector(exportHTML(_:)), #selector(printPage(_:)), #selector(pastVersions(_:)), #selector(compareVersions(_:)),
             #selector(renameOrMove(_:)):
            return url != nil
        case #selector(pasteEdits(_:)): return url != nil && mode == .write && editor.selectedRange().length > 0
        default: break
        }
        return true
    }

    private func buildMenu() -> NSMenu {
        let main = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            top.submenu = m
            main.addItem(top)
            return m
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command,
                  tag: Int = 0, value: Any? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.tag = tag
            i.representedObject = value
            return i
        }
        func sub(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            i.submenu = NSMenu(title: title)
            items.forEach(i.submenu!.addItem)
            return i
        }
        let arrow = { (c: Int) in String(Character(UnicodeScalar(c)!)) }

        _ = menu("Redline", [
            item("About Redline", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Settings…", #selector(openSettings(_:)), ","),
            .separator(),
            item("Hide Redline", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit Redline", #selector(NSApplication.terminate(_:)), "q"),
        ])
        let recent = sub("Open Recent", [])
        recent.submenu!.delegate = self
        _ = menu("File", [
            item("New Draft", #selector(newDraft(_:)), "n"),
            item("New from Clipboard", #selector(newFromClipboard(_:)), "n", [.command, .shift]),
            item("Open Draft…", #selector(openDraft(_:)), "o", [.command, .shift]),
            item("Pin Draft", #selector(pinDraft(_:))),
            item("Group Drafts by Folder", #selector(groupDrafts(_:))),
            item("Open File…", #selector(openDocument(_:)), "o"),
            recent,
            .separator(),
            item("Save As…", #selector(saveAs(_:)), "s", [.command, .shift]),
            item("Save Checkpoint…", #selector(saveCheckpoint(_:))),
            item("Checkpoints and Recovery…", #selector(browseHistory(_:))),
            item("Final Preview…", #selector(finalPreview(_:))),
            item("Rename or Move…", #selector(renameOrMove(_:))),
            item("Past Versions…", #selector(pastVersions(_:))),
            item("Compare with Another Version…", #selector(compareVersions(_:))),
            .separator(),
            item("Export HTML…", #selector(exportHTML(_:)), "e"),
            item("Print or Save as PDF…", #selector(printPage(_:)), "p"),
            .separator(),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
            .separator(),
            item("Set Drafts Folder…", #selector(setDraftsFolder(_:))),
        ])
        _ = menu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Paste as Plain Text", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .shift]),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            item("Copy for Email", #selector(copyForEmail(_:)), "c", [.command, .shift]),
            item("Paste Edits", #selector(pasteEdits(_:)), "v", [.command, .option, .shift]),
            .separator(),
            sub("Find", [
                item("Find…", #selector(NSTextView.performFindPanelAction(_:)), "f", tag: NSTextFinder.Action.showFindInterface.rawValue),
                item("Find and Replace…", #selector(NSTextView.performFindPanelAction(_:)), "f", [.command, .option],
                     tag: NSTextFinder.Action.showReplaceInterface.rawValue),
                item("Find Next", #selector(NSTextView.performFindPanelAction(_:)), "g", tag: NSTextFinder.Action.nextMatch.rawValue),
                item("Find Previous", #selector(NSTextView.performFindPanelAction(_:)), "g", [.command, .shift],
                     tag: NSTextFinder.Action.previousMatch.rawValue),
            ]),
            sub("Spelling and Grammar", [
                item("Show Spelling and Grammar", #selector(NSText.showGuessPanel(_:)), ":"),
                item("Check Document Now", #selector(NSText.checkSpelling(_:)), ";"),
                .separator(),
                item("Check Spelling While Typing", #selector(NSTextView.toggleContinuousSpellChecking(_:))),
                item("Check Grammar With Spelling", #selector(NSTextView.toggleGrammarChecking(_:))),
                item("Correct Spelling Automatically", #selector(NSTextView.toggleAutomaticSpellingCorrection(_:))),
            ]),
            sub("Substitutions", [
                item("Smart Quotes", #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:))),
                item("Smart Dashes", #selector(NSTextView.toggleAutomaticDashSubstitution(_:))),
                item("Text Replacement", #selector(NSTextView.toggleAutomaticTextReplacement(_:))),
            ]),
            item("Read Aloud", #selector(readAloud(_:)), "l", [.command, .option]),
        ])
        _ = menu("Format", [
            item("Bold", #selector(EditorView.toggleBold(_:)), "b"),
            item("Italic", #selector(EditorView.toggleItalic(_:)), "i"),
            .separator(),
            item("Bigger Text", #selector(biggerText(_:)), "+"),
            item("Smaller Text", #selector(smallerText(_:)), "-"),
            item("Default Text Size", #selector(defaultText(_:)), "0"),
            .separator(),
            sub("Font", [item("Duo", #selector(chooseFont(_:)), value: "duo"), item("Serif", #selector(chooseFont(_:)), value: "serif"),
                         item("Sans", #selector(chooseFont(_:)), value: "sans")]),
            sub("Theme", [item("Light", #selector(chooseTheme(_:)), value: "light"), item("Dark", #selector(chooseTheme(_:)), value: "dark"),
                          item("Same as macOS", #selector(chooseTheme(_:)), value: "")]),
        ])
        _ = menu("Review", [
            item("Ask Claude", #selector(openAsk(_:)), "k"),
            item("Proofread", #selector(proofread(_:)), "p", [.command, .option]),
            item("Tighten", #selector(tighten(_:)), "t", [.command, .option]),
            item("Writing Styles…", #selector(writingStyles(_:)), "s", [.command, .option]),
            item("Reader Check…", #selector(readerCheck(_:))),
            item("Stop", #selector(stopClaude(_:)), "."),
            item("Open Style Sheet", #selector(openStyleSheet(_:))),
            .separator(),
            item("Add Comment", #selector(addComment(_:)), "m", [.command, .option]),
            .separator(),
            item("Track Changes", #selector(toggleTracking(_:)), "e", [.command, .shift]),
            .separator(),
            item("Review List…", #selector(reviewList(_:))),
            item("Next Undecided", #selector(nextUndecided(_:)), "u", [.command, .option]),
            item("Accept Paragraph", #selector(acceptParagraph(_:))),
            item("Next Change or Comment", #selector(nextChange(_:)), arrow(NSDownArrowFunctionKey), [.command, .option]),
            item("Previous Change or Comment", #selector(previousChange(_:)), arrow(NSUpArrowFunctionKey), [.command, .option]),
            item("Accept and Move to Next", #selector(acceptChange(_:)), "a", [.command, .option]),
            item("Reject and Move to Next", #selector(rejectChange(_:)), "r", [.command, .option]),
            .separator(),
            item("Accept All Changes", #selector(acceptAll(_:))),
            item("Reject All Changes", #selector(rejectAll(_:))),
        ])
        _ = menu("View", [
            item("Show or Hide Comments", #selector(toggleComments(_:)), "c", [.command, .option]),
            item("Writing Goal…", #selector(writingGoal(_:))),
            item("Move Section Up", #selector(moveSection(_:)), tag: -1),
            item("Move Section Down", #selector(moveSection(_:)), tag: 1),
            item("Go to Heading…", #selector(goToHeading(_:)), "j"),
            .separator(),
            item("Focus: Off, Sentence, Paragraph", #selector(nextFocus(_:)), "d"),
            item("Style Check", #selector(toggleStyle(_:)), "d", [.command, .option, .shift]),
            item("Style Check Words…", #selector(editStyleWords(_:))),
            item("Syntax Highlight", #selector(toggleSyntax(_:))),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        let windowMenu = menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
        ])
        NSApp.windowsMenu = windowMenu
        NSApp.helpMenu = menu("Help", [item("Redline Help", #selector(openHelp(_:)), "?")])  // macOS adds a search field that finds each command
        return main
    }
}

/// The bottom bar has the page color, and the text fades out above it.
private final class Fade: NSView {
    override func draw(_ dirty: NSRect) {
        let bar = NSRect(x: 0, y: 0, width: bounds.width, height: 38)
        Look.background.setFill()
        bar.fill()
        NSGradient(starting: Look.background.withAlphaComponent(0), ending: Look.background)?
            .draw(in: NSRect(x: 0, y: bar.maxY, width: bounds.width, height: bounds.height - bar.height), angle: -90)
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The caret place of each file that you opened, for the 200 files that you were in last.
/// One settings key, "places": the path of a file → [place, time].
enum Places {
    static func get(_ path: String, in d: UserDefaults) -> Int {
        (d.dictionary(forKey: "places")?[path] as? [Double])?.first.map { Int($0) } ?? 0
    }

    static func set(_ at: Int, _ path: String, in d: UserDefaults) {
        var all = d.dictionary(forKey: "places") as? [String: [Double]] ?? [:]
        all[path] = [Double(at), Date().timeIntervalSince1970]
        d.set(newest(all), forKey: "places")
    }

    /// Before, each file had a key of its own, "place:<path>": these places go into the list, as the oldest ones.
    static func moveOld(in d: UserDefaults) {
        let old = d.dictionaryRepresentation().filter { $0.key.hasPrefix("place:") }
        guard !old.isEmpty else { return }
        d.set(newest(merged(old, into: d.dictionary(forKey: "places") as? [String: [Double]] ?? [:])), forKey: "places")
        old.keys.forEach(d.removeObject)
    }

    static func merged(_ old: [String: Any], into all: [String: [Double]]) -> [String: [Double]] {
        var all = all
        for (key, value) in old {
            let path = String(key.dropFirst("place:".count))
            if all[path] == nil, let at = value as? Int { all[path] = [Double(at), 0] }
        }
        return all
    }

    /// Only the places of the files that you were in last.
    static func newest(_ all: [String: [Double]], most: Int = 200) -> [String: [Double]] {
        guard all.count > most else { return all }
        return Dictionary(uniqueKeysWithValues: all.sorted { ($0.value.last ?? 0) > ($1.value.last ?? 0) }.prefix(most).map { ($0.key, $0.value) })
    }
}
