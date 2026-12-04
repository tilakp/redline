// Redline for Mac: a native window around index.html.
// WebKit has no File System Access API, so the page calls the "redline" message handler
// (see the native bridge in index.html) and this file does the file work.
import AppKit
import UniformTypeIdentifiers
import WebKit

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
                let date = try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date
                replyHandler((date ?? .distantPast).timeIntervalSince1970 * 1000, nil)
            case "read":
                replyHandler(try String(contentsOfFile: path, encoding: .utf8), nil)
            case "write":
                try (body["text"] as? String ?? "").write(toFile: path, atomically: true, encoding: .utf8)
                replyHandler(true, nil)
            case "open":
                let panel = NSOpenPanel()
                panel.allowedContentTypes = markdown
                run(panel) { replyHandler($0, nil) }
            case "save":
                let panel = NSSavePanel()
                let name = body["name"] as? String ?? "draft.md"
                panel.nameFieldStringValue = name
                panel.allowedContentTypes = name.hasSuffix(".html") ? [.html] : markdown
                run(panel) { replyHandler($0, nil) }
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
                NSDocumentController.shared.noteNewRecentDocumentURL(URL(fileURLWithPath: path))
                replyHandler(true, nil)
            case "folder":
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.canCreateDirectories = true
                panel.message = "Choose the folder for new drafts"
                run(panel) { replyHandler($0, nil) }
            case "git":
                runProcess("/usr/bin/git", body["args"] as? [String] ?? [], in: body["dir"] as? String ?? "", reply: replyHandler)
            case "claude":
                // Claude Code in headless mode: the prompt goes in on stdin; it may only read and edit files
                let args = ["claude", "-p", "--permission-mode", "acceptEdits", "--allowedTools", "Read,Edit",
                            "--append-system-prompt", body["system"] as? String ?? ""]
                claude = runProcess("/usr/bin/env", args, in: body["dir"] as? String ?? "",
                                    input: body["prompt"] as? String ?? "", reply: replyHandler)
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

    private var claude: Process?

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
            let fail = signal ? "terminated" : (etext.isEmpty ? (text.isEmpty ? "exit \(p.terminationStatus)" : text) : etext)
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

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, NSMenuDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    let bridge = Bridge()
    var loaded = false
    var pending: [String] = []   // files opened from Finder before the page was ready
    var titleWatch: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ note: Notification) {
        let config = WKWebViewConfiguration()
        // test runs get their own empty storage, so they never touch the user's settings or last file
        if ProcessInfo.processInfo.environment["REDLINE_TEST_JS"] != nil { config.websiteDataStore = .nonPersistent() }
        config.setURLSchemeHandler(PageScheme(), forURLScheme: "redline")
        config.userContentController.addScriptMessageHandler(bridge, contentWorld: .page, name: "redline")
        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.isInspectable = true
        webView.setValue(false, forKey: "drawsBackground")

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = webView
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
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        pending.forEach(open)
        pending = []
        // Debug entry point: REDLINE_TEST_JS="<async JS body>" runs it in the page, prints the result, and quits.
        if let script = ProcessInfo.processInfo.environment["REDLINE_TEST_JS"] {
            webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
                switch result {
                case .success(let value): print("RESULT", value)
                case .failure(let error): print("ERROR", error)
                }
                exit(0)
            }
        }
    }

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
        webView.callAsyncJavaScript(code, arguments: args, in: nil, in: .page) { result in
            if case .failure(let error) = result { NSLog("Redline JS error: \(error)") }
        }
    }

    @objc func newFile() { js("await pickNew()") }
    @objc func openFile() { js("await pickOpen()") }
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
    @objc func focusMode() { js("toggleFocus()") }
    @objc func styleCheck() { js("toggleStyle()") }
    @objc func styleWords() { js("editStyleWords()") }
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
        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        recent.submenu = NSMenu(title: "Open Recent")
        recent.submenu!.delegate = self
        menu("Redline", [
            item("About Redline", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            .separator(),
            item("Hide Redline", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            .separator(),
            item("Quit Redline", #selector(NSApplication.terminate(_:)), "q"),
        ])
        menu("File", [
            item("New…", #selector(newFile), "n"),
            item("New from Clipboard", #selector(newFromClipboard), "n", [.command, .shift]),
            item("Open…", #selector(openFile), "o"),
            recent,
            .separator(),
            item("Past Versions…", #selector(versions), ""),
            item("Compare with Another Version…", #selector(compare), ""),
            item("Export HTML…", #selector(exportHTML), "e"),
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
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            item("Copy for Email", #selector(copyForEmail), "c", [.command, .shift]),
            item("Paste Edits", #selector(pasteEdits), "v", [.command, .option, .shift]),
            .separator(),
            item("Find and Replace…", #selector(find), "f"),
        ])
        let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!)), up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        menu("Review", [
            item("Ask Claude…", #selector(askClaude), "k"),
            item("Stop Claude", #selector(stopClaude), "."),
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
            .separator(),
            item("Focus: Off, Sentence, Paragraph", #selector(focusMode), "d"),
            item("Style Check", #selector(styleCheck), "d", [.command, .option, .shift]),
            item("Style Check Words…", #selector(styleWords), ""),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:)), ""),
        ])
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
