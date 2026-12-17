// Redline for Mac: a native window around index.html.
// WebKit has no File System Access API, so the page calls the "redline" message handler
// (see the native bridge in index.html) and this file does the file work.
import AppKit
import NaturalLanguage
#if canImport(FoundationModels)
import FoundationModels
#endif
import UniformTypeIdentifiers
import WebKit

let testing = ProcessInfo.processInfo.environment["REDLINE_TEST_JS"] != nil  // a test run: see test/run.sh

/// Serves the bundled index.html at redline://app/, a stable origin so IndexedDB and localStorage persist.
final class PageScheme: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url,
              let file = Bundle.main.url(forResource: "index", withExtension: "html"),
              let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                        headerFields: ["Content-Type": "text/html; charset=utf-8"])!)
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

/// Answers the page's file requests. Each reply resolves (or rejects) the page's promise.
@MainActor final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
    weak var window: NSWindow?
    private let markdown = [UTType(filenameExtension: "md"), UTType(filenameExtension: "markdown"), .plainText].compactMap { $0 }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard let body = message.body as? [String: Any], let op = body["op"] as? String else {
            return replyHandler(nil, "Bad message")
        }
        let path = body["path"] as? String ?? ""
        do {
            switch op {
            case "stat":
                let date = try FileManager.default.attributesOfItem(atPath: realFile(path).path)[.modificationDate] as? Date
                replyHandler((date ?? .distantPast).timeIntervalSince1970 * 1000, nil)
            case "read":
                replyHandler(try String(contentsOfFile: path, encoding: .utf8), nil)
            case "write":
                try save(body["text"] as? String ?? "", to: realFile(path))
                replyHandler(true, nil)
            case "open":
                let panel = NSOpenPanel()
                panel.allowedContentTypes = markdown
                run(panel) { replyHandler($0, nil) }
            case "save":
                let panel = NSSavePanel()
                let name = body["name"] as? String ?? "draft.md"
                panel.nameFieldStringValue = name
                if let dir = body["dir"] as? String { panel.directoryURL = URL(fileURLWithPath: dir); panel.prompt = "Move" }  // Rename or Move
                panel.allowedContentTypes = name.hasSuffix(".html") ? [.html] : markdown
                run(panel) { replyHandler($0, nil) }
            case "move":  // the save window has asked before it replaces a file
                let to = body["to"] as? String ?? ""
                if rename(path, to) != 0 {
                    guard errno == EXDEV else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                    if FileManager.default.fileExists(atPath: to) { try FileManager.default.removeItem(atPath: to) }  // another disk
                    try FileManager.default.moveItem(atPath: path, toPath: to)
                }
                replyHandler(true, nil)
            case "drafts":  // the text files in a folder and its subfolders, as JSON: path, date, text
                let dir = body["dir"] as? String ?? ""
                DispatchQueue.global().async {
                    let files = FileManager.default.enumerator(atPath: dir)
                    var out: [[String: Any]] = []
                    while let name = files?.nextObject() as? NSString, out.count < 2000 {
                        if name.lastPathComponent.hasPrefix(".") { files?.skipDescendants(); continue }
                        let info = files?.fileAttributes, path = dir + "/" + (name as String)
                        guard ["md", "markdown", "txt"].contains(name.pathExtension.lowercased()), info?[.size] as? Int ?? 0 < 1_000_000,
                              let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
                        out.append(["path": path, "date": (info?[.modificationDate] as? Date ?? .distantPast).timeIntervalSince1970 * 1000, "text": text])
                    }
                    let json = (try? JSONSerialization.data(withJSONObject: out)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
                    DispatchQueue.main.async { replyHandler(json, nil) }
                }
            case "print":
                printer = PagePrinter(body["html"] as? String ?? "", title: body["title"] as? String ?? "Redline", window: window, pdf: body["pdf"] as? String, done: { replyHandler(true, nil) })
            case "link":
                if let url = URL(string: body["url"] as? String ?? ""), ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
                replyHandler(true, nil)
            case "copy":  // rich text for Mail, Outlook, Word, with plain text as fallback
                let board = NSPasteboard.general
                board.clearContents()
                board.setString(body["html"] as? String ?? "", forType: .html)
                board.setString(body["text"] as? String ?? "", forType: .string)
                replyHandler(true, nil)
            case "paste":
                let board = NSPasteboard.general
                replyHandler(["text": board.string(forType: .string) ?? "", "html": board.string(forType: .html) ?? ""], nil)
            case "exists":
                replyHandler(FileManager.default.fileExists(atPath: path), nil)
            case "opened":
                // test files do not go into the user's Open Recent list
                if !testing { NSDocumentController.shared.noteNewRecentDocumentURL(URL(fileURLWithPath: path)) }
                replyHandler(true, nil)
            case "clearUndo":  // the page changed the text itself: the undo steps of the web view no longer fit
                window?.contentView?.undoManager?.removeAllActions()
                replyHandler(true, nil)
            case "folder":
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.canCreateDirectories = true
                panel.message = "Choose the folder for your drafts. New drafts and your style sheet go there. Redline asks this one time."
                panel.prompt = "Use This Folder"
                if let dir = body["dir"] as? String, !dir.isEmpty { panel.directoryURL = URL(fileURLWithPath: dir) }  // the folder of the open file
                run(panel) { replyHandler($0, nil) }
            case "git":
                runProcess("/usr/bin/git", body["args"] as? [String] ?? [], in: body["dir"] as? String ?? "", reply: replyHandler)
            case "claude":
                // Claude Code in headless mode: the prompt goes in on stdin; it may only read and edit files
                // JSON output gives the session id, so a follow-up can continue the same session with --resume
                var args = ["claude", "-p", "--permission-mode", "acceptEdits", "--allowedTools", "Read,Edit",
                            "--output-format", "json", "--append-system-prompt", body["system"] as? String ?? ""]
                if let resume = body["resume"] as? String, !resume.isEmpty { args += ["--resume", resume] }
                claude = runProcess("/usr/bin/env", args, in: body["dir"] as? String ?? "",
                                    input: body["prompt"] as? String ?? "", reply: replyHandler)
            case "ai":
                let system = body["system"] as? String ?? "", prompt = body["prompt"] as? String ?? ""
                switch body["provider"] as? String ?? "apple" {
                case "ollama":
                    let payload: [String: Any] = ["model": body["model"] as? String ?? "", "stream": false, "think": false,
                                                  "options": ["temperature": 0.2],
                                                  "messages": [["role": "system", "content": system], ["role": "user", "content": prompt]]]
                    ollama("api/chat", payload) { json, error in
                        if let text = (json?["message"] as? [String: Any])?["content"] as? String { replyHandler(text, nil) }
                        else { replyHandler(nil, error ?? "No answer from Ollama") }
                    }
                case "claude":
                    // a lean call: no Claude Code prompt, tools, settings, CLAUDE.md or MCP servers (about 1,000 tokens, not 29,000)
                    aiProc = runProcess("/usr/bin/env", ["claude", "-p", "--system-prompt", system, "--tools", "", "--strict-mcp-config",
                                                         "--setting-sources", "", "--no-session-persistence",
                                                         "--model", body["model"] as? String ?? "sonnet"],
                                        in: body["dir"] as? String ?? NSHomeDirectory(), input: prompt, reply: replyHandler)
                default:
                    apple(system, prompt, replyHandler)
                }
            case "aiStop":
                aiTask?.cancel(); ollamaTask?.cancel(); aiProc?.terminate()
                replyHandler(true, nil)
            case "aiStatus":
                replyHandler(Self.appleStatus(), nil)
            case "ollamaModels":
                ollama("api/tags", nil) { json, error in
                    if let models = json?["models"] as? [[String: Any]] { replyHandler(models.compactMap { $0["name"] as? String }, nil) }
                    else { replyHandler(nil, error ?? "Ollama is not running") }
                }
            case "pos":  // parts of speech, as [start, end, kind] in UTF-16 offsets (JavaScript string indexes)
                let text = body["text"] as? String ?? ""
                let tagger = NLTagger(tagSchemes: [.lexicalClass])
                tagger.string = text
                let kinds: [NLTag: String] = [.noun: "noun", .verb: "verb", .adjective: "adj", .adverb: "adv", .conjunction: "conj"]
                var out: [[Any]] = []
                tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass,
                                     options: [.omitWhitespace, .omitPunctuation, .omitOther]) { tag, range in
                    if let tag, let kind = kinds[tag] { let r = NSRange(range, in: text); out.append([r.location, r.location + r.length, kind]) }
                    return true
                }
                replyHandler(out, nil)
            case "claudeStop":
                claude?.terminate()
                replyHandler(true, nil)
            case "fullscreen":
                window?.toggleFullScreen(nil)
                replyHandler(true, nil)
            case "background":
                window?.backgroundColor = Self.color(body["color"] as? String ?? "")
                replyHandler(true, nil)
            default:
                replyHandler(nil, "Unknown operation: \(op)")
            }
        } catch {
            replyHandler(nil, error.localizedDescription)
        }
    }

    private func realFile(_ path: String) -> URL { URL(fileURLWithPath: path).resolvingSymlinksInPath() }  // a link stays a link

    /// The new text takes the place of the old file in one step, and the Finder tags, the creation date and the permissions stay.
    private func save(_ text: String, to file: URL) throws {
        let data = Data(text.utf8), files = FileManager.default
        do {
            let dir = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
            defer { try? files.removeItem(at: dir) }
            let new = dir.appendingPathComponent(file.lastPathComponent)
            try data.write(to: new)
            _ = try files.replaceItemAt(file, withItemAt: new)
        } catch { try data.write(to: file, options: .atomic) }  // a new file, or a disk that cannot do this
    }

    private var printer: PagePrinter?
    private var claude: Process?
    private var aiProc: Process?
    private var aiTask: Task<Void, Never>?
    private var ollamaTask: URLSessionDataTask?

    /// Apple Intelligence: Apple's on-device language model (FoundationModels, macOS 26 and later).
    private func apple(_ system: String, _ prompt: String, _ reply: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let model = SystemLanguageModel.default
            guard case .available = model.availability else { return reply(nil, "Apple Intelligence is not available (\(model.availability)).") }
            aiTask = Task { @MainActor in
                do {
                    let session = LanguageModelSession(instructions: system)
                    let response = try await session.respond(to: prompt)
                    reply(response.content, nil)
                } catch { reply(nil, Task.isCancelled ? "terminated" : error.localizedDescription) }
            }
            return
        }
        #endif
        reply(nil, "Apple Intelligence needs macOS 26 or later.")
    }

    static func appleStatus() -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let a = SystemLanguageModel.default.availability
            if case .available = a { return "available" }
            return "\(a)"
        }
        #endif
        return "needs macOS 26"
    }

    /// Ollama's local HTTP API. A nil payload is a GET.
    private func ollama(_ path: String, _ payload: [String: Any]?, done: @escaping @MainActor ([String: Any]?, String?) -> Void) {
        var req = URLRequest(url: URL(string: "http://127.0.0.1:11434/" + path)!)
        req.timeoutInterval = 600
        if let payload {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        }
        let task = URLSession.shared.dataTask(with: req) { data, _, error in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let message = error.map { ($0 as NSError).code == NSURLErrorCancelled ? "terminated" : $0.localizedDescription } ?? (json?["error"] as? String)
            DispatchQueue.main.async { MainActor.assumeIsolated { message == nil && json != nil ? done(json, nil) : done(nil, message ?? "No answer from Ollama") } }
        }
        ollamaTask = task
        task.resume()
    }


    /// Runs a program off the main thread and replies with its output, or with its error text if it fails.
    @discardableResult
    private func runProcess(_ exe: String, _ args: [String], in dir: String, input: String? = nil,
                            reply: @escaping @MainActor @Sendable (Any?, String?) -> Void) -> Process {
        let p = Process(), out = Pipe(), err = Pipe(), inp = Pipe()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.currentDirectoryURL = URL(fileURLWithPath: dir)
        var env = ProcessInfo.processInfo.environment  // apps start with a short PATH: add the usual install places
        env["PATH"] = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        p.environment = env
        p.standardOutput = out; p.standardError = err; p.standardInput = inp
        DispatchQueue.global().async {
            do { try p.run() } catch {
                let msg = error.localizedDescription
                DispatchQueue.main.async { reply(nil, msg) }
                return
            }
            if let input { inp.fileHandleForWriting.write(Data(input.utf8)) }
            try? inp.fileHandleForWriting.close()
            let o = out.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let signal = p.terminationReason == .uncaughtSignal, ok = !signal && p.terminationStatus == 0
            let text = String(decoding: o, as: UTF8.self), etext = String(decoding: e, as: UTF8.self)
            // Claude prints its reason (such as a usage limit) on stdout and warnings on stderr; git prints errors on stderr
            let fail = signal ? "terminated" : (text.isEmpty ? (etext.isEmpty ? "exit \(p.terminationStatus)" : etext) : text)
            DispatchQueue.main.async { ok ? reply(text, nil) : reply(nil, fail) }
        }
        return p
    }

    private func run(_ panel: NSSavePanel, done: @escaping (String?) -> Void) {
        guard let window else { return done(panel.runModal() == .OK ? panel.url?.path : nil) }
        panel.beginSheetModal(for: window) { done($0 == .OK ? panel.url?.path : nil) }
    }

    /// Parses CSS "rgb(r, g, b)" so the title bar matches the page.
    static func color(_ css: String) -> NSColor {
        let n = css.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
        guard n.count >= 3 else { return .windowBackgroundColor }
        return NSColor(srgbRed: n[0] / 255, green: n[1] / 255, blue: n[2] / 255, alpha: 1)
    }
}

/// Prints the clean page (the same HTML as the export). The print window of macOS can also save it as a PDF.
@MainActor final class PagePrinter: NSObject, WKNavigationDelegate {
    private let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 595, height: 842))
    private let title: String, pdf: String?, done: () -> Void
    private weak var window: NSWindow?

    init(_ html: String, title: String, window: NSWindow?, pdf: String?, done: @escaping () -> Void) {
        (self.title, self.window, self.pdf, self.done) = (title, window, pdf, done)
        super.init()
        web.navigationDelegate = self
        web.appearance = NSAppearance(named: .aqua)  // black on white, also in the dark theme
        web.loadHTMLString(html, baseURL: nil)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (64, 64, 72, 72)
        if let pdf {  // the tests save a PDF without a window
            info.jobDisposition = .save
            info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = URL(fileURLWithPath: pdf)
        }
        let op = web.printOperation(with: info)
        op.view?.frame = web.bounds
        op.jobTitle = title
        op.showsPrintPanel = pdf == nil
        op.showsProgressPanel = pdf == nil
        if let window { op.runModal(for: window, delegate: self, didRun: #selector(finished), contextInfo: nil) }
    }
    @objc func finished(_ op: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) { done() }
}

/// A file that you drop on the window opens in the editor. Without this, WebKit shows the file in place of the editor, or puts its path in the text.
final class EditorView: WKWebView {
    var openFile: (String) -> Void = { _ in }
    private func file(_ drag: NSDraggingInfo) -> URL? {
        (drag.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first
    }
    override func draggingEntered(_ drag: NSDraggingInfo) -> NSDragOperation { file(drag) == nil ? super.draggingEntered(drag) : .copy }
    override func draggingUpdated(_ drag: NSDraggingInfo) -> NSDragOperation { file(drag) == nil ? super.draggingUpdated(drag) : .copy }
    override func prepareForDragOperation(_ drag: NSDraggingInfo) -> Bool { file(drag) != nil || super.prepareForDragOperation(drag) }
    override func performDragOperation(_ drag: NSDraggingInfo) -> Bool {
        guard let file = file(drag) else { return super.performDragOperation(drag) }
        openFile(file.path)
        return true
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, NSMenuDelegate {
    var window: NSWindow!
    var webView: EditorView!
    let bridge = Bridge()
    var loaded = false
    var pending: [String] = []   // files opened from Finder before the page was ready
    var titleWatch: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ note: Notification) {
        // grammar underlines next to spelling (macOS's own checker); Edit > Spelling and Grammar changes it
        // no smart dashes: they change the Markdown marks "---" and "| --- |"; Edit > Substitutions can turn them on
        UserDefaults.standard.register(defaults: ["WebContinuousSpellCheckingEnabled": true, "WebGrammarCheckingEnabled": true, "WebAutomaticDashSubstitutionEnabled": false])
        let config = WKWebViewConfiguration()
        // test runs get their own empty storage, so they never touch the user's settings or last file
        if testing { config.websiteDataStore = .nonPersistent() }
        config.setURLSchemeHandler(PageScheme(), forURLScheme: "redline")
        config.userContentController.addScriptMessageHandler(bridge, contentWorld: .page, name: "redline")
        webView = EditorView(frame: .zero, configuration: config)
        webView.openFile = { [weak self] in self?.open($0) }
        webView.navigationDelegate = self
        webView.isInspectable = true
        webView.setValue(false, forKey: "drawsBackground")

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = webView
        window.makeFirstResponder(webView)
        window.center()
        window.setFrameAutosaveName("Redline")
        window.tabbingMode = .disallowed
        bridge.window = window
        titleWatch = webView.observe(\.title) { [weak self] view, _ in
            let title = view.title ?? "Redline"
            Task { @MainActor in self?.window.title = title }
        }

        buildMenu()
        webView.load(URLRequest(url: URL(string: "redline://app/index.html")!))
        if testing { return window.orderBack(nil) }  // a test does not take your focus
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        pending.forEach(open)
        pending = []
        // Debug entry point: REDLINE_TEST_JS="<async JS body>" runs it in the page, prints the result, and quits.
        if let script = ProcessInfo.processInfo.environment["REDLINE_TEST_JS"] {
            // an undo step ends with the event that made it: empty events do here what key presses do in normal use
            Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in
                let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)
                DispatchQueue.main.async { NSApp.postEvent(event!, atStart: false) }
            }
            webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
                switch result {
                case .success(let value): print("RESULT", value)
                case .failure(let error): print("ERROR", error)
                }
                exit(0)
            }
        }
    }

    /// The editor never leaves the window, for example when you drop a web link on it.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.scheme == "redline" ? .allow : .cancel)
    }

    /// macOS can stop the web process, for example when memory is low. Load the page again: it opens the last file, with the cursor where it was.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    func application(_ app: NSApplication, open urls: [URL]) {
        urls.map(\.path).forEach(open)
    }

    func open(_ path: String) {
        guard loaded else { return pending.append(path) }
        js("await openPath(p)", ["p": path])
        window.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    /// Save pending text before quitting. The page also keeps a backup if this fails.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        guard loaded else { return .terminateNow }
        webView.callAsyncJavaScript("await flushSave()", arguments: [:], in: nil, in: .page) { _ in
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func js(_ code: String, _ args: [String: Any] = [:]) {
        webView.callAsyncJavaScript("try { \(code) } catch (e) { status(e.message, true); throw e }", arguments: args, in: nil, in: .page) { result in
            if case .failure(let error) = result { NSLog("Redline JS error: \(error)") }
        }
    }

    @objc func newDraft() { js("await newDraft()") }
    @objc func openDrafts() { js("await openDrafts()") }
    @objc func openFile() { js("await pickOpen()") }
    @objc func moveFile() { js("await moveFile()") }
    @objc func printPage() { js("await printPage()") }
    @objc func readAloud() { js("readAloud()") }
    @objc func pastePlain() { js("await pastePlain()") }
    @objc func findNext() { js("findAgain(1)") }
    @objc func findPrevious() { js("findAgain(-1)") }
    @objc func help() { NSWorkspace.shared.open(URL(string: "https://github.com/tilakp/redline#features")!) }
    @objc func exportHTML() { js("await exportHtml()") }
    @objc func toggleComments() { js("toggleComments()") }
    @objc func toggleTrack() { js("toggleTrack()") }
    @objc func copyForEmail() { js("await copyForEmail()") }
    @objc func compare() { js("openCompare()") }
    @objc func find() { js("openFind()") }
    @objc func newFromClipboard() { js("await newFromClipboard()") }
    @objc func draftsFolder() { js("await chooseDraftsFolder()") }
    @objc func versions() { js("await openVersions()") }
    @objc func askClaude() { js("openAsk()") }
    @objc func stopClaude() { js("stopClaude()") }
    @objc func proofread() { js("await aiSuggest('proofread')") }
    @objc func tighten() { js("await aiSuggest('tighten')") }
    @objc func writingStyles() { js("openStyles()") }
    @objc func readerCheck() { js("openReader()") }
    @objc func styleSheet() { js("await openSheet()") }
    @objc func settings() { js("openSettings()") }
    @objc func syntax() { js("toggleSyntax()") }
    @objc func openRecent(_ sender: NSMenuItem) { if let url = sender.representedObject as? URL { open(url.path) } }
    @objc func clearRecent() { NSDocumentController.shared.clearRecentDocuments(nil) }

    /// Open Recent lists the files Redline opened, newest first.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for url in NSDocumentController.shared.recentDocumentURLs {
            let i = NSMenuItem(title: url.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
            i.representedObject = url
            i.toolTip = url.path
            menu.addItem(i)
        }
        if menu.items.isEmpty { menu.addItem(NSMenuItem(title: "No Recent Files", action: nil, keyEquivalent: "")) }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Clear Menu", action: #selector(clearRecent), keyEquivalent: ""))
    }
    @objc func pasteEdits() { js("await pasteEdits()") }
    @objc func headings() { js("openHeadings()") }
    @objc func focusMode() { js("toggleFocus()") }
    @objc func styleCheck() { js("toggleStyle()") }
    @objc func styleWords() { js("editStyleWords()") }
    @objc func bold() { js("toggleMark('**')") }
    @objc func italic() { js("toggleMark('_')") }
    @objc func biggerText() { js("textSize(1)") }
    @objc func smallerText() { js("textSize(-1)") }
    @objc func defaultText() { js("textSize(0)") }
    @objc func nextChange() { js("navGo(1)") }
    @objc func previousChange() { js("navGo(-1)") }
    @objc func acceptNext() { js("navDecide(true)") }
    @objc func rejectNext() { js("navDecide(false)") }
    @objc func undo() { js("editUndo()") }
    @objc func redo() { js("editRedo()") }

    private func buildMenu() {
        let main = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = NSMenu(title: title)
            items.forEach { item.submenu!.addItem($0) }
            main.addItem(item)
        }
        func item(_ title: String, _ action: Selector?, _ key: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            return i
        }
        let spelling = NSMenuItem(title: "Spelling and Grammar", action: nil, keyEquivalent: "")
        spelling.submenu = NSMenu(title: "Spelling and Grammar")
        for i in [item("Show Spelling and Grammar", NSSelectorFromString("showGuessPanel:"), ":"),
                  item("Check Document Now", NSSelectorFromString("checkSpelling:"), ";"),
                  .separator(),
                  item("Check Spelling While Typing", NSSelectorFromString("toggleContinuousSpellChecking:"), ""),
                  item("Check Grammar With Spelling", NSSelectorFromString("toggleGrammarChecking:"), ""),
                  item("Correct Spelling Automatically", NSSelectorFromString("toggleAutomaticSpellingCorrection:"), "")] {
            spelling.submenu!.addItem(i)
        }
        let substitutions = NSMenuItem(title: "Substitutions", action: nil, keyEquivalent: "")
        substitutions.submenu = NSMenu(title: "Substitutions")
        for i in [item("Smart Quotes", NSSelectorFromString("toggleAutomaticQuoteSubstitution:"), ""),
                  item("Smart Dashes", NSSelectorFromString("toggleAutomaticDashSubstitution:"), ""),
                  item("Text Replacement", NSSelectorFromString("toggleAutomaticTextReplacement:"), "")] {
            substitutions.submenu!.addItem(i)
        }
        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        recent.submenu = NSMenu(title: "Open Recent")
        recent.submenu!.delegate = self
        menu("Redline", [
            item("About Redline", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            .separator(),
            item("Settings…", #selector(settings), ","),
            .separator(),
            item("Hide Redline", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            .separator(),
            item("Quit Redline", #selector(NSApplication.terminate(_:)), "q"),
        ])
        menu("File", [
            item("New Draft", #selector(newDraft), "n"),
            item("New from Clipboard", #selector(newFromClipboard), "n", [.command, .shift]),
            item("Open Draft…", #selector(openDrafts), "o", [.command, .shift]),
            item("Open File…", #selector(openFile), "o"),
            recent,
            .separator(),
            item("Rename or Move…", #selector(moveFile), ""),
            item("Past Versions…", #selector(versions), ""),
            item("Compare with Another Version…", #selector(compare), ""),
            .separator(),
            item("Export HTML…", #selector(exportHTML), "e"),
            item("Print or Save as PDF…", #selector(printPage), "p"),
            .separator(),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
            .separator(),
            item("Set Drafts Folder…", #selector(draftsFolder), ""),
        ])
        menu("Edit", [
            item("Undo", #selector(undo), "z"),
            item("Redo", #selector(redo), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Paste as Plain Text", #selector(pastePlain), "v", [.command, .shift]),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            item("Copy for Email", #selector(copyForEmail), "c", [.command, .shift]),
            item("Paste Edits", #selector(pasteEdits), "v", [.command, .option, .shift]),
            .separator(),
            item("Find and Replace…", #selector(find), "f"),
            item("Find Next", #selector(findNext), "g"),
            item("Find Previous", #selector(findPrevious), "g", [.command, .shift]),
            .separator(),
            spelling,
            substitutions,
            item("Read Aloud", #selector(readAloud), "l", [.command, .option]),
        ])
        menu("Format", [
            item("Bold", #selector(bold), "b"),
            item("Italic", #selector(italic), "i"),
            .separator(),
            item("Bigger Text", #selector(biggerText), "+"),
            item("Smaller Text", #selector(smallerText), "-"),
            item("Default Text Size", #selector(defaultText), "0"),
        ])
        let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!)), up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        menu("Review", [
            item("Ask Claude…", #selector(askClaude), "k"),
            item("Proofread", #selector(proofread), "p", [.command, .option]),
            item("Tighten", #selector(tighten), "t", [.command, .option]),
            item("Writing Styles…", #selector(writingStyles), "s", [.command, .option]),
            item("Reader Check…", #selector(readerCheck), ""),
            item("Stop", #selector(stopClaude), "."),
            item("Open Style Sheet", #selector(styleSheet), ""),
            .separator(),
            item("Track Changes", #selector(toggleTrack), "e", [.command, .shift]),
            .separator(),
            item("Next Change or Comment", #selector(nextChange), down, [.command, .option]),
            item("Previous Change or Comment", #selector(previousChange), up, [.command, .option]),
            item("Accept and Move to Next", #selector(acceptNext), "a", [.command, .option]),
            item("Reject and Move to Next", #selector(rejectNext), "r", [.command, .option]),
        ])
        menu("View", [
            item("Show or Hide Comments", #selector(toggleComments), "c", [.command, .option]),
            item("Go to Heading…", #selector(headings), "j"),
            .separator(),
            item("Focus: Off, Sentence, Paragraph", #selector(focusMode), "d"),
            item("Style Check", #selector(styleCheck), "d", [.command, .option, .shift]),
            item("Style Check Words…", #selector(styleWords), ""),
            item("Syntax Highlight", #selector(syntax), ""),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:)), ""),
        ])
        menu("Help", [item("Redline Help", #selector(help), "?")])  // macOS adds a search field that finds each command
        NSApp.helpMenu = main.items.last?.submenu
        NSApp.mainMenu = main
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
