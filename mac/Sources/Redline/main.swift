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

//   Redline --diff <cases.json> <out.json>   the word diff of each [old, new] pair, to compare with the web editor
if args.count == 4, args[1] == "--diff" {
    let data = try! Data(contentsOf: URL(fileURLWithPath: args[2]))
    let cases = try! JSONSerialization.jsonObject(with: data) as! [[String]]
    let out: [[String: Any]] = cases.map { c in
        ["segs": Diff.segments(c[0], c[1]).map { s -> [String: String] in s.eq.map { ["eq": $0] } ?? ["del": s.del, "ins": s.ins] },
         "cmp": Diff.compareMarkup(c[0], c[1])]
    }
    try! JSONSerialization.data(withJSONObject: out).write(to: URL(fileURLWithPath: args[3]))
    exit(0)
}

//   Redline --md2html <cases.json> <out.json>   Markdown to HTML for each text, to compare with the web editor
if args.count == 4, args[1] == "--md2html" {
    let cases = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [String]
    try! JSONSerialization.data(withJSONObject: cases.map { ["html": Markdown.html($0), "clean": Markdown.clean($0)] })
        .write(to: URL(fileURLWithPath: args[3]))
    exit(0)
}

//   Redline --html2md <cases.json> <out.json>   HTML to Markdown for each HTML text, to compare with the web editor
if args.count == 4, args[1] == "--html2md" {
    let cases = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [String]
    try! JSONSerialization.data(withJSONObject: cases.map { Markdown.fromHTML($0) ?? "(nil)" }).write(to: URL(fileURLWithPath: args[3]))
    exit(0)
}

// the parity check of the style check: [text, own words] -> [[start, end, tip]]
if args.count == 4, args[1] == "--style" {
    let cases = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2]))) as! [[String]]
    let out = cases.map { c in StyleCheck.hits(c[0], StyleCheck.words(off: [], own: c[1]), off: []).map { [$0.range.location, NSMaxRange($0.range), $0.tip] as [Any] } }
    try! JSONSerialization.data(withJSONObject: out).write(to: URL(fileURLWithPath: args[3]))
    exit(0)
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
// a test run has no Dock icon and no menu bar, and is not in the app switcher
app.setActivationPolicy(ProcessInfo.processInfo.environment["REDLINE_TEST"] == nil ? .regular : .accessory)
app.run()
