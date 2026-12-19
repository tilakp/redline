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
            app.window.displayIfNeeded()  // the time includes layout and drawing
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
            if let item = find(NSApp.mainMenu), let action = item.action {
                if !editor.tryToPerform(action, with: item) { log += "no one did: \(arg)\n" }
            } else { log += "no menu item for: \(arg)\n" }
        case "select", "caret":
            let r = (editor.string as NSString).range(of: arg)
            if r.location == NSNotFound { log += "not found: \(arg)\n" }
            else { editor.setSelectedRange(cmd == "select" ? r : NSRange(location: NSMaxRange(r), length: 0)) }
        case "wait": return Double(arg) ?? 1
        case "write":
            let p = arg.split(separator: " ", maxSplits: 1).map(String.init)
            try? (p.count > 1 ? p[1] : "").replacingOccurrences(of: "\\n", with: "\n").write(toFile: p[0], atomically: true, encoding: .utf8)
        case "dump": log += "\(arg): " + Format.serialize(editor.store, log: []).debugDescription + "\n"
        case "file":
            let text = app.url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "(none)"
            log += "\(arg): " + text.debugDescription + "\n"
        case "shot":
            guard let view = app.window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { break }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arg))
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
        case "quit": steps = []
        default: log += "unknown step: \(line)\n"
        }
        return 0.08
    }

    private func fn(_ c: Int) -> String { String(Character(UnicodeScalar(c)!)) }


    private func event(_ chars: String, _ code: UInt16, _ mods: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: app.window.windowNumber, context: nil, characters: chars,
                         charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
    }

    private func key(_ chars: String, _ code: UInt16, _ mods: NSEvent.ModifierFlags = []) {
        app.window.sendEvent(event(chars, code, mods))
    }
}
