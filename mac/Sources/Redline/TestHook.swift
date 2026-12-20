import AppKit

/// Test runs of the whole app: REDLINE_TEST=<steps file> REDLINE_TEST_OUT=<result file>.
/// The steps send key events to the app's own window and menu, so a test never takes the focus from other apps.
/// One step per line:
///   open <path> | type <text> | key <backspace|delete|left|right|up|down|return> [option] | menu <key> [shift] [option]
///   select <text> | caret <text> | wait <seconds> | write <path> <text with \n> | dump <label> | file <label> | shot <png path> | quit
final class TestHook {
    private let app: AppController
    private var steps: [String]
    private let out: URL
    private var log = ""
    private var times: [Double] = []
    private var recorder: ScrollRecorder?

    init?(app: AppController) {
        let env = ProcessInfo.processInfo.environment
        guard let script = env["REDLINE_TEST"], let text = try? String(contentsOfFile: script, encoding: .utf8),
              let out = env["REDLINE_TEST_OUT"] else { return nil }
        self.app = app
        self.steps = text.components(separatedBy: "\n").filter { !$0.isEmpty && !$0.hasPrefix("#") }
        self.out = URL(fileURLWithPath: out)
    }

    func start() { next(after: 0.3) }

    private func next(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            guard !steps.isEmpty else { finish(); return }
            let line = steps.removeFirst()
            let wait = run(line)
            // an empty event: the app's event loop ends it, and with it the undo group, as after a real key press
            NSApp.postEvent(NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                               windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: false)
            next(after: wait)
        }
    }

    private func finish() {
        try? log.write(to: out, atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
    }

    /// Runs one step; returns the time to wait before the next step.
    private func run(_ line: String) -> TimeInterval {
        let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let cmd = parts[0], arg = parts.count > 1 ? parts[1] : ""
        let editor = app.editor!
        switch cmd {
        case "open": app.open(URL(fileURLWithPath: arg))
        case "type": steps.insert(contentsOf: arg.map { "char " + String($0) }, at: 0)  // one event for each key
        case "char":
            let start = Date()
            key(arg, 0)
            editor.paint()  // the colors and marks come just after a key press: the time includes them
            app.window.displayIfNeeded()  // and layout and drawing
            times.append(Date().timeIntervalSince(start) * 1000)
            return 0.03
        case "times":
            log += String(format: "time \(arg): %d keys, %.2f ms on average, %.2f ms at most\n", times.count,
                          times.reduce(0, +) / Double(max(times.count, 1)), times.max() ?? 0)
            times = []
        case "key":
            let words = arg.split(separator: " ")
            let mods: NSEvent.ModifierFlags = words.contains("option") ? [.option] : []
            switch words.first {
            case "backspace": key("\u{7f}", 51, mods)
            case "delete": key(fn(NSDeleteFunctionKey), 117, mods.union(.function))
            case "left": key(fn(NSLeftArrowFunctionKey), 123, mods.union([.function, .numericPad]))
            case "right": key(fn(NSRightArrowFunctionKey), 124, mods.union([.function, .numericPad]))
            case "up": key(fn(NSUpArrowFunctionKey), 126, mods.union([.function, .numericPad]))
            case "down": key(fn(NSDownArrowFunctionKey), 125, mods.union([.function, .numericPad]))
            case "return": key("\r", 36, mods)
            case "escape": key("\u{1b}", 53, mods)
            default: log += "unknown key: \(arg)\n"
            }
        case "menu":  // a shortcut: the menu gets it as from the keyboard
            let words = arg.split(separator: " ").map(String.init)
            var mods: NSEvent.ModifierFlags = [.command]
            if words.contains("shift") { mods.insert(.shift) }
            if words.contains("option") { mods.insert(.option) }
            var k = words[0]
            if k == "down" { k = fn(NSDownArrowFunctionKey) } else if k == "up" { k = fn(NSUpArrowFunctionKey) }
            // the menu item for the shortcut; its command starts at the editor, as when the window is key
            func find(_ m: NSMenu?) -> NSMenuItem? {
                for i in m?.items ?? [] {
                    if i.keyEquivalent == k && i.keyEquivalentModifierMask == mods { return i }
                    if let f = find(i.submenu) { return f }
                }
                return nil
            }
            // as macOS does: the first in the chain that does the command must say that the item is on
            guard let item = find(NSApp.mainMenu), let action = item.action else { log += "no menu item for: \(arg)\n"; break }
            var r: NSResponder? = (app.window.firstResponder as? NSView).map { _ in app.window.firstResponder } ?? editor
            var target: AnyObject?
            while let x = r, target == nil { if x.responds(to: action) { target = x }; r = x.nextResponder }
            for x in [app.window.delegate as AnyObject?, NSApp, NSApp.delegate as AnyObject?] where target == nil {
                if let x, x.responds(to: action) { target = x }
            }
            guard let target else { log += "no one did: \(arg)\n"; break }
            let on = (target as? NSMenuItemValidation)?.validateMenuItem(item) ?? (target as? NSUserInterfaceValidations)?.validateUserInterfaceItem(item) ?? true
            if on { NSApp.sendAction(action, to: target, from: item) } else { log += "off in the menu: \(arg)\n" }
        case "select", "caret":
            let r = (editor.string as NSString).range(of: arg)
            if r.location == NSNotFound { log += "not found: \(arg)\n" }
            else { editor.setSelectedRange(cmd == "select" ? r : NSRange(location: NSMaxRange(r), length: 0)) }
        case "wait": return Double(arg) ?? 1
        case "write", "writeThenReject":
            let p = arg.split(separator: " ", maxSplits: 1).map(String.init)
            try? (p.count > 1 ? p[1] : "").replacingOccurrences(of: "\\n", with: "\n").write(toFile: p[0], atomically: true, encoding: .utf8)
            if cmd == "writeThenReject" { app.finishReview(.reject) } // before the next watcher tick
        case "providers": log += "\(arg): \(app.aiProvider) / \(app.chatProvider)\n"
        case "dump": log += "\(arg): " + Format.serialize(editor.store, log: []).debugDescription + "\n"
        case "clip", "cliphtml":  // the test clipboard: plain text, or HTML (with its words as plain text); \n is a new line
            let t = arg.replacingOccurrences(of: "\\n", with: "\n")
            app.board.clearContents()
            if cmd == "cliphtml" { app.board.setString(t, forType: .html) }
            app.board.setString(cmd == "cliphtml" ? t.replacing(#"<[^>]*>"#, with: "") : t, forType: .string)
        case "board":  // what is on the test clipboard
            log += "\(arg): " + (app.board.string(forType: .string) ?? "").debugDescription + " | html: " + (app.board.string(forType: .html) ?? "").debugDescription + "\n"
        case "export": app.export(to: URL(fileURLWithPath: arg))
        case "pdf": app.printPage(pdf: arg)  // then wait: WebKit lays out the page
        case "moveto": app.move(to: URL(fileURLWithPath: arg))
        case "saveas": app.save(as: URL(fileURLWithPath: arg))
        case "url": log += "\(arg): " + (app.url?.lastPathComponent ?? "none") + "\n"
        case "mvfile":  // mvfile <from> <to>: another app moves a file (paths without spaces)
            let p = arg.split(separator: " ").map(String.init)
            do { try FileManager.default.moveItem(atPath: p[0], toPath: p[1]) } catch { log += "mvfile failed: \(error.localizedDescription)\n" }
        case "exists": log += "\(arg): " + (FileManager.default.fileExists(atPath: arg) ? "yes" : "no") + "\n"
        case "file":
            let text = app.url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "(none)"
            log += "\(arg): " + text.debugDescription + "\n"
        case "shot", "sheetshot":  // the window, or the dialog on it
            guard let view = cmd == "shot" ? app.window.contentView : app.window.attachedSheet?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { break }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arg))
        case "reveal":  // the test window shows behind all other windows, with no focus (for winshot after a wait)
            app.window.alphaValue = 1
            app.window.orderBack(nil)
        case "winshot":  // winshot <path>: only this window, with its frame, as macOS shows it
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-o", "-l", String(app.window.windowNumber), arg]
            try? p.run()
            while p.isRunning { usleep(20_000) }  // not waitUntilExit: it runs the run loop, and with it the next steps
            app.window.alphaValue = 0
        case "undoinfo":
            let u = editor.undoManager!
            log += "undo \(arg): level \(u.groupingLevel), canUndo \(u.canUndo), name '\(u.undoActionName)', byEvent \(u.groupsByEvent), same \(u === app.window.undoManager)\n"
        case "theme", "font":
            let item = NSMenuItem()
            item.representedObject = arg
            if cmd == "theme" { app.chooseTheme(item) } else { app.chooseFont(item) }
        case "profile":  // the parts of one key press: coloring the text, and the layout and drawing
            var t = Date()
            for _ in 0..<10 { Look.paint(editor.layoutManager!, editor.store) }
            let paint = Date().timeIntervalSince(t) * 100
            t = Date()
            for _ in 0..<10 { _ = Format.serialize(editor.store, log: []) }
            let serialize = Date().timeIntervalSince(t) * 100
            t = Date()
            for _ in 0..<10 { _ = Tracking.changes(in: editor.store); _ = Format.finalText(editor.store) }
            let counts = Date().timeIntervalSince(t) * 100
            log += String(format: "profile: paint %.2f ms, serialize %.2f ms, counts %.2f ms\n", paint, serialize, counts)
        case "check":  // the state of a menu item, as macOS sets it before it shows the menu
            func find(_ m: NSMenu?) -> NSMenuItem? {
                for i in m?.items ?? [] { if i.title == arg { return i }; if let f = find(i.submenu) { return f } }
                return nil
            }
            if let item = find(NSApp.mainMenu) {
                item.menu?.update()
                log += "check \(arg): \(item.state == .on ? "on" : "off"), \(item.isEnabled ? "enabled" : "disabled")\n"
            } else { log += "no menu item: \(arg)\n" }
        case "scrolltrack":  // records the place of the page at each screen frame, to see jumps
            if arg == "start" {
                recorder = ScrollRecorder(editor.enclosingScrollView!)
            } else if let r = recorder {
                log += r.report(arg) + "\n"
                recorder = nil
            }
        case "caretinfo":  // how far the caret line is from the top and the bottom of the page that shows
            let clip = editor.enclosingScrollView!.contentView
            if let r = editor.caretLineRect() {
                log += "\(arg): \(Int((r.minY - clip.bounds.minY).rounded())) pt from the top, \(Int((clip.bounds.maxY - r.maxY).rounded())) pt from the bottom; "
                    + "insets \(Int(editor.enclosingScrollView!.contentInsets.top))/\(Int(editor.enclosingScrollView!.contentInsets.bottom))\n"
            }
        case "focusinfo":  // the text in focus, and how far the caret line is from the middle of the window
            let lm = editor.layoutManager as! PageLayoutManager
            let text = lm.focus.map { Format.serialize(editor.store.attributedSubstring(from: $0), log: []) } ?? "(none)"
            let clip = editor.enclosingScrollView!.contentView
            let off = editor.caretLineRect().map { $0.midY - clip.bounds.midY } ?? .nan
            log += "\(arg): focus \(text.debugDescription), caret line \(Int(off.rounded())) pt from the middle\n"
        case "press":  // press <title> [n]: clicks the n-th visible button with this title (the first if no n)
            var words = arg.split(separator: " ").map(String.init)
            let n = words.count > 1 ? Int(words.last!) : nil
            if n != nil { words.removeLast() }
            let title = words.joined(separator: " ")
            func buttons(_ v: NSView) -> [NSButton] {
                (v.isHidden ? [] : [v as? NSButton].compactMap { $0 }.filter { $0.title == title }) + (v.isHidden ? [] : v.subviews.flatMap(buttons))
            }
            let all = (app.window.attachedSheet?.contentView.map(buttons) ?? []) + buttons(app.window.contentView!)
            if let b = all.dropFirst((n ?? 1) - 1).first { b.performClick(nil) } else { log += "no button: \(title)\n" }
        case "sidebar":  // the text of the side bar list
            func texts(_ v: NSView) -> [String] {
                if v.isHidden { return [] }
                if let t = v as? NSTextView { return [t.string] }
                if let l = v as? NSTextField { return [l.stringValue] }
                return v.subviews.flatMap(texts)
            }
            log += "\(arg): " + texts(app.sidebar.list).joined(separator: " | ") + "\n"
        case "responder":
            let r = app.window.firstResponder
            log += "\(arg): first responder \(r.map { String(describing: type(of: $0)) } ?? "none")\n"
        case "hover", "click":  // hover <words> / click <words>: the mouse over (or a click on) the first character of the words
            let r = (editor.store.string as NSString).range(of: arg)
            if r.location == NSNotFound { log += "not found: \(arg)\n"; break }
            if cmd == "hover" { app.hoveredText(r.location) } else { app.clickedText(r.location) }
        case "status":  // the message in the bottom bar
            log += "\(arg): \(app.status.stringValue)\n"
        case "tab":  // tab comments / tab claude: the tab of the side bar
            app.showSidebar(arg == "claude" ? .claude : .comments)
        case "sideclick":  // sideclick [edge] <words>: a mouse click on the words in the side bar list, or (edge) on the free space
            // of their card, to the left of them
            let edge = arg.hasPrefix("edge "), words = edge ? String(arg.dropFirst(5)) : arg
            func find(_ v: NSView) -> NSView? {
                if v.isHidden { return nil }
                if let t = v as? NSTextView, t.string == words { return t }
                if let l = v as? NSTextField, l.stringValue == words { return l }
                return v.subviews.lazy.compactMap(find).first
            }
            guard let v = find(app.sidebar.list) else { log += "not in the side bar: \(words)\n"; break }
            var p = v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil)
            if edge, let card = sequence(first: v, next: \.superview).first(where: { $0 is ItemView }) {
                p.x = card.convert(NSPoint(x: 6, y: 0), to: nil).x
            }
            guard let hit = app.window.contentView?.hitTest(p) else { log += "\(arg): no view there\n"; break }
            log += "\(arg): a click on \(String(describing: type(of: hit)))\n"
            func event(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: app.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            NSApp.postEvent(event(.leftMouseUp), atStart: false)  // a text box waits for the mouse-up in its own loop
            hit.mouseDown(with: event(.leftMouseDown))  // as a key window gives it (the test window is never key: the app is not active)
        case "place":  // place <words>: how far the words are from the middle of the page that shows
            let r = (editor.store.string as NSString).range(of: arg)
            guard r.location != NSNotFound, let rect = editor.rect(of: r) else { log += "not found: \(arg)\n"; break }
            log += "\(arg): \(Int((rect.midY - editor.enclosingScrollView!.contentView.bounds.midY).rounded())) pt from the middle\n"
        case "state":  // the mode, the words of the top bars and of the banner
            let bars = [app.reviewBar.isHidden ? nil : app.reviewCount.stringValue, app.changeBar.isHidden ? nil : "tracked bar",
                        app.rewriteBar.isHidden ? nil : "rewrite: \(app.rewriteTitle.stringValue) \(app.rewriteFacts.stringValue)",
                        app.banner.isHidden ? nil : "banner: " + app.banner.message, app.popup.isHidden ? nil : "popup" + (app.popup.reason.isEmpty ? "" : ": " + app.popup.reason),
                        app.styleTip.isHidden ? nil : "tip: " + app.styleTip.text, app.editor.previewing ? "preview" : nil,
                        app.editor.speaking.map { "speaking: " + (editor.store.string as NSString).substring(with: $0) },
                        app.reader == nil ? nil : "reading", editor.isEditable ? nil : "read-only", "count: " + app.words.stringValue,
                        app.sendBar.isHidden ? nil : "send: " + app.sendText.stringValue,
                        app.missingBanner.isHidden ? nil : "missing: " + app.missingBanner.message].compactMap { $0 }
            log += "\(arg): \(app.mode) | " + bars.joined(separator: " | ") + "\n"
        case "text":  // the text of the editor as it is on the screen (in a review: old and new words)
            log += "\(arg): " + editor.store.string.debugDescription + "\n"
        case "chat":  // the messages of the chat (what Claude gets in braces), and whether Claude works
            let m = app.chat.msgs.map { m in
                "\(m.who): \(m.text)" + (m.sel.map { " [sel: \($0)]" } ?? "") + (m.meta.map { " [\($0)]" } ?? "")
                    + (m.ctx.map { " {\($0.debugDescription)}" } ?? "") + (m.sent == true ? " (sent)" : "")
            }
            log += "\(arg): session \(app.chat.session.isEmpty ? "none" : app.chat.session)\(app.asking ? ", working" : "") | "
                + m.joined(separator: " | ") + (app.asking && !app.askSteps.isEmpty ? " | steps: " + app.askSteps.joined(separator: "; ") : "") + "\n"
        case "link":  // link <n>: a click on the link of the n-th chat message (from 0)
            if let i = Int(arg), i < app.chat.msgs.count, let l = app.chat.msgs[i].link { app.chatLink(l) } else { log += "no link: \(arg)\n" }
            log += "link \(arg): tab \(app.sidebar.tab), \(app.activeThread.map { "active: " + $0.comments.joined(separator: " / ") } ?? "no active comment")\n"
        case "pick":  // pick <title>: a click on the row of the open picker
            guard let p = app.picker, let i = p.shown.firstIndex(where: { $0.title.trimmingCharacters(in: .whitespaces) == arg }) else { log += "no row: \(arg)\n"; break }
            p.pick(i)
        case "rows":  // the rows that the open picker shows: title (info)
            let w = app.picker?.searchWord ?? ""
            let rows = app.picker?.shown.map { r -> String in
                let info = w.isEmpty ? r.info : r.show?(w) ?? r.info
                return r.title.trimmingCharacters(in: .whitespaces) + (info.isEmpty ? "" : " (\(info))")
            } ?? []
            log += "\(arg): " + rows.joined(separator: " | ") + "\n"
        case "selection":  // the selected text, or the line of the caret with | at the caret
            let ns = editor.store.string as NSString, r = editor.selectedRange()
            if r.length > 0 { log += "\(arg): [\(ns.substring(with: r))]\n" } else {
                let line = ns.lineRange(for: r)
                log += "\(arg): " + (ns.substring(with: NSRange(location: line.location, length: r.location - line.location)) + "|"
                    + ns.substring(with: NSRange(location: r.location, length: NSMaxRange(line) - r.location))).trimmingCharacters(in: .newlines) + "\n"
            }
        case "field":  // field <n> <text>: the text of the n-th field (or text box) of the open dialog, from 1; \n is a new line
            let words = arg.split(separator: " ", maxSplits: 1).map(String.init)
            func fields(_ v: NSView) -> [NSView] {
                let me = (v as? NSTextField)?.isEditable == true || (v as? NSTextView)?.isEditable == true ? [v] : []
                return me + v.subviews.flatMap(fields)
            }
            let value = words.count > 1 ? words[1].replacingOccurrences(of: "\\n", with: "\n") : ""
            if let sheet = app.window.attachedSheet?.contentView, let n = Int(words[0]), n <= fields(sheet).count {
                let f = fields(sheet)[n - 1]
                if let t = f as? NSTextView { t.string = value } else if let t = f as? NSTextField {
                    t.stringValue = value  // as typing: the field's delegate hears of it (the search of a picker)
                    t.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: t))
                }
            } else { log += "no field: \(arg)\n" }
        case "marks":  // the marks of the style check (words and reason), the button, and the first syntax colors
            let ns = editor.store.string as NSString
            log += "\(arg): \(app.styleButton.title)" + (app.styleEdit.isHidden ? "" : " ✎") + "\n"
            for h in editor.styleHits { log += "  [\(ns.substring(with: h.range))] \(h.tip)\n" }
            let names = ["noun", "verb", "adj", "adv", "conj"], v = Visible(editor.store)
            let tags = editor.syntax?.tags(for: v.text) ?? []
            if editor.syntax != nil { log += "  syntax: " + tags.prefix(8).map { "\(v.text.substring(with: $0.range))=\(names[$0.kind])" }.joined(separator: " ") + "\n" }
        case "dialog":  // the words of the open dialog
            func words(_ v: NSView) -> [String] {
                if v.isHidden { return [] }
                if let b = v as? NSButton { return ["[\(b.title)\(b.state == .on && b.title != "" ? " ●" : "")]"] }
                if let t = v as? NSTextField { return t.stringValue.isEmpty ? [] : [t.stringValue] }
                if let p = v as? NSPopUpButton { return ["<\(p.titleOfSelectedItem ?? "")>"] }
                return v.subviews.flatMap(words)
            }
            log += "\(arg): " + (app.window.attachedSheet?.contentView.map(words)?.joined(separator: " | ") ?? "no dialog") + "\n"
        case "rules":  // the rules that wait, and the number of rejected changes to learn from
            log += "\(arg): \(app.learn.rules) | \(app.learn.no.count) to learn\n"
        case "pref":  // pref <key> <value>: a setting of the test run
            let words = arg.split(separator: " ", maxSplits: 1).map(String.init)
            app.defaults.set(words.count > 1 ? words[1] : "", forKey: words[0])
        case "action":  // action <selector:>: a menu command, as from the menu
            if !NSApp.sendAction(NSSelectorFromString(arg), to: nil, from: nil) { log += "no action: \(arg)\n" }
        case "size":  // size <width> <height>: the size of the window's content
            let wh = arg.split(separator: " ").compactMap { Double($0) }
            if wh.count == 2 { app.window.setContentSize(NSSize(width: wh[0], height: wh[1])) }
        case "quit": steps = []
        default: log += "unknown step: \(line)\n"
        }
        return 0.08
    }

    private func fn(_ c: Int) -> String { String(Character(UnicodeScalar(c)!)) }

    /// The place of the page at each frame of the screen.
    private final class ScrollRecorder: NSObject {
        private let scroll: NSScrollView
        private var link: CADisplayLink?
        private var ys: [CGFloat] = []
        init(_ scroll: NSScrollView) {
            self.scroll = scroll
            super.init()
            link = scroll.displayLink(target: self, selector: #selector(frame))
            link?.add(to: .main, forMode: .common)
        }
        @objc private func frame() { ys.append(scroll.contentView.bounds.origin.y) }
        func report(_ label: String) -> String {
            link?.invalidate()
            let steps = zip(ys.dropFirst(), ys).map { abs($0 - $1) }.filter { $0 > 0 }
            return String(format: "\(label): %d frames, %d with movement, %.0f pt in all, %.1f pt at most in one frame",
                          ys.count, steps.count, steps.reduce(0, +), steps.max() ?? 0)
        }
    }


    private func event(_ chars: String, _ code: UInt16, _ mods: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: app.window.windowNumber, context: nil, characters: chars,
                         charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
    }

    private func key(_ chars: String, _ code: UInt16, _ mods: NSEvent.ModifierFlags = []) {
        (app.window.attachedSheet ?? app.window).sendEvent(event(chars, code, mods))
    }
}
