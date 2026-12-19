import AppKit

// Command line checks, before the app starts:
//   Redline --roundtrip <file>...   each file must stay the same after it is read and written again
//   Redline --dump <file>           shows the runs of text with their marks
let args = CommandLine.arguments
if args.count > 2, args[1] == "--roundtrip" || args[1] == "--dump" {
    var bad = 0
    for path in args.dropFirst(2) {
        guard let raw = try? String(contentsOfFile: path, encoding: .utf8) else { print("cannot read: \(path)"); bad += 1; continue }
        let doc = Format.parse(raw)
        if args[1] == "--dump" {
            doc.text.enumerateAttributes(in: NSRange(location: 0, length: doc.text.length)) { a, r, _ in
                var marks: [String] = []
                if let c = a[.change] as? String { marks.append(c) }
                if let t = a[.thread] as? CommentThread { marks.append("thread \(t.comments)") }
                if let t = a[.pin] as? CommentThread { marks.append("pin \(t.comments)") }
                print(marks.joined(separator: ", "), (doc.text.string as NSString).substring(with: r).debugDescription)
            }
            print("log lines: \(doc.log.count)")
        } else {
            let back = Format.serialize(doc.text, log: doc.log)
            if back == raw { print("same: \((path as NSString).lastPathComponent)") } else {
                bad += 1
                let a = Array(raw.utf16), b = Array(back.utf16)
                let i = (0..<min(a.count, b.count)).first { a[$0] != b[$0] } ?? min(a.count, b.count)
                print("DIFFERENT at \(i): \((path as NSString).lastPathComponent)")
            }
        }
    }
    exit(bad == 0 ? 0 : 1)
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.regular)
app.run()
