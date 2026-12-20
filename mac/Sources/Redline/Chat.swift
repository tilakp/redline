import Foundation

/// The Claude tab: one chat per file, kept in the app's store (not in the file). Follow-ups continue the same
/// Claude Code session. Notes are things that happened outside the chat; Claude gets them with the next request.
struct Chat: Codable {
    struct Link: Codable, Equatable { var comment: String?; var log: String? }
    /// A change that you rejected: the words around it, before and after.
    struct Edit: Codable, Equatable { var was: String; var now: String }
    struct Message: Codable {
        var t = Date().timeIntervalSince1970 * 1000
        var who: String             // "you", "claude" or "note"
        var text: String
        var sel: String?            // you: the selected text that went with the request
        var meta: String?           // claude: how many changes there are to review
        var ctx: String?            // note: what Claude gets (the text if none)
        var sent: Bool?             // note: Claude got it
        var link: Link?             // note: a comment or a resolved comment to show
        var no: [Edit]?             // note: the changes that you rejected
        var all: Bool?              // note: you rejected all changes of the last edit
    }
    var session = ""
    var msgs: [Message] = []
    var why: [String: String]?      // the reason of each change from Claude ("" if there is none), by its old and new words
    var reader: Reader?             // the last reader check: who reads the text, and what you want from this person
    struct Reader: Codable { var who = "", goal = "" }

    static func load(_ url: URL) -> Chat {
        (try? Data(contentsOf: Store.file("chats", url, "json"))).flatMap { try? JSONDecoder().decode(Chat.self, from: $0) } ?? Chat()
    }

    @discardableResult
    func save(_ url: URL) -> Bool {
        do {
            try Store.saveJSON(self, at: Store.file("chats", url, "json"))
            return true
        } catch { return false }
    }

    static func key(_ del: String, _ ins: String) -> String { del + "→" + ins }

    /// The reason of a change: nil if the change is not from Claude, "" if Claude gave none.
    func why(_ del: String, _ ins: String) -> String? { why?[Self.key(del, ins)] }

    /// Edits are [{old, new, why}]: a change gets the reason of the edit whose words it overlaps.
    mutating func learnWhy(_ segs: inout [Diff.Seg], _ edits: [[String: String]]) {
        var from: [String: Int] = [:]
        for e in edits {
            let newWords = e["new"] ?? "", side = newWords.isEmpty ? "del" : "ins"
            let words = newWords.isEmpty ? e["old"] ?? "" : newWords
            let all = segs.map { $0.eq ?? (side == "ins" ? $0.ins : $0.del) }.joined() as NSString
            guard !words.isEmpty else { continue }
            var i = all.range(of: words, range: NSRange(location: min(from[side] ?? 0, all.length), length: all.length - min(from[side] ?? 0, all.length))).location
            if i == NSNotFound { i = all.range(of: words).location }  // edits usually come in the order of the text
            guard i != NSNotFound else { continue }
            let end = i + (words as NSString).length
            from[side] = end
            var p = 0
            for k in segs.indices {
                let n = ((segs[k].eq ?? (side == "ins" ? segs[k].ins : segs[k].del)) as NSString).length
                if segs[k].isChange && segs[k].why == nil && (n > 0 ? p < end && p + n > i : p >= i && p <= end) { segs[k].why = e["why"] }
                p += n
            }
        }
        var w = why ?? [:]
        for s in segs where s.isChange { w[Self.key(s.del, s.ins)] = s.why ?? "" }
        why = w
    }

    /// The changes that you rejected one at a time in this file.
    var rejected: [Edit] { msgs.flatMap { $0.all == true ? [] : $0.no ?? [] } }
}

/// The words for Claude, as in the web editor.
enum Ask {
    static let rules = """
    You are editing a Markdown draft that is open in the Redline editor. The file path is given below.
    - Edit only that file, in place, with normal edits. Do not add diff markup: Redline shows your changes to the user, who accepts or rejects each one.
    - Comments use CriticMarkup: {==text==}{>>comment<<} is a comment on "text"; {>>comment<<} alone is a comment at that point. Comments that start with "Claude:" are yours; all others are the user's.
    - To address a comment: change the text as asked, remove the markup (keep "text"), and append one JSON line to the resolved log at the end of the file (create it if missing):
      <!-- resolved-comments
      {"quote":"<text>","thread":["<the original comments>","Claude: <what you did>"],"by":"Claude","date":"<today>"}
      -->
      Never change or delete existing log lines. The user can delete them: do not add those lines again.
    - If a comment is unclear or needs the user's decision, keep it and add {>>Claude: <question><<} after it.
    - {++new++} and {--old--} are the user's tracked edits. Keep their markup unless the user asks you to apply them.
    - Do not change text outside what the user asked for, unless the user asks for a general edit.
    - Do not run git: Redline commits before and after your edit.
    - When you are done, reply with one or two short sentences that say what you changed.
    - After your reply, add one last line: CHANGES: followed by a JSON array with one item per edit, {"new":"<the new words, copied exactly>","why":"<reason, at most 8 words>"}. For text you only removed, use {"old":"<removed words>","why":"..."}. Redline shows each reason next to its change.
    """

    /// One line of text, at most n characters.
    static func short(_ s: String, _ n: Int = 60) -> String {
        let t = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return (t as NSString).length > n ? (t as NSString).substring(to: n - 1) + "…" : t
    }

    /// The last JSON list in a reply: Claude may correct itself.
    static func lastList(_ s: String) -> [[String: String]]? {
        let ns = ("\n" + s) as NSString
        let start = ns.range(of: "\n[", options: .backwards).location, end = (s as NSString).range(of: "]", options: .backwards).location
        guard start != NSNotFound, end != NSNotFound, end + 1 > start else { return nil }
        let part = (s as NSString).substring(with: NSRange(location: start, length: end + 1 - start))
        guard let a = (try? JSONSerialization.jsonObject(with: Data(part.utf8))) as? [[String: Any]] else { return nil }
        return a.map { $0.compactMapValues { $0 as? String } }
    }

    /// The last JSON list of strings in a reply.
    static func lastStrings(_ s: String) -> [String]? {
        let ns = ("\n" + s) as NSString
        let start = ns.range(of: "\n[", options: .backwards).location, end = (s as NSString).range(of: "]", options: .backwards).location
        guard start != NSNotFound, end != NSNotFound, end + 1 > start else { return nil }
        let part = (s as NSString).substring(with: NSRange(location: start, length: end + 1 - start))
        return ((try? JSONSerialization.jsonObject(with: Data(part.utf8))) as? [Any])?.compactMap { $0 as? String }
    }

    /// A change with a few words around it: a comma on its own says nothing.
    static func inWords(_ before: String?, _ del: String, _ ins: String, _ after: String?) -> Chat.Edit {
        let b = String((before ?? "").suffix(60)), c = String((after ?? "").prefix(60))
        let a = b.range(of: #"(?:\S+\s+){0,4}\S*$"#, options: .regularExpression).map { String(b[$0]) } ?? ""
        let z = c.range(of: #"^\S*(?:\s+\S+){0,4}"#, options: .regularExpression).map { String(c[$0]) } ?? ""
        return Chat.Edit(was: a + del + z, now: a + ins + z)
    }

    static func asEdits(_ list: [Chat.Edit]) -> String {
        list.map { "- you changed \"\(short($0.was, 200))\" to \"\(short($0.now, 200))\"" }.joined(separator: "\n")
    }

    /// Claude's comment replies, from Ask Claude or from Claude Code in a terminal: (the words, the comment).
    static func claudeComments(_ body: String) -> [(String, String)] {
        let ns = body as NSString
        let r = try! NSRegularExpression(pattern: #"(?:\{==([\s\S]*?)==\})?((?:\{>>[\s\S]*?<<\})+)"#)
        var out: [(String, String)] = []
        for m in r.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            let quote = m.range(at: 1).location == NSNotFound ? "" : ns.substring(with: m.range(at: 1))
            for c in Format.commentList(ns.substring(with: m.range(at: 2))) where c.range(of: "^(claude|codex|apple intelligence):", options: [.regularExpression, .caseInsensitive]) != nil {
                out.append((quote, c))
            }
        }
        return out
    }
}

/// Runs a program, such as Claude Code or git, off the main thread, and gives its output (or its error text) on the main thread.
enum Run {
    /// Apps start with a short PATH: the usual install places come first.
    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        return env
    }

    /// The claude command; tests give a script of their own (REDLINE_CLAUDE).
    static var codex: [String] {
        let env = ProcessInfo.processInfo.environment
        let tool = env["REDLINE_CODEX"].map { [$0] } ?? (env["REDLINE_TEST"] == nil ? ["/usr/bin/env", "codex"] : ["/usr/bin/false"])
        return tool + ["exec", "--sandbox", "read-only", "--skip-git-repo-check", "--ephemeral", "-"]
    }

    static var claude: [String] { ProcessInfo.processInfo.environment["REDLINE_CLAUDE"].map { [$0] } ?? ["/usr/bin/env", "claude"] }

    /// A program that stops before it reads all of its input must not stop the app: the write gives an error, not SIGPIPE.
    private static let noPipeSignal: Void = { _ = signal(SIGPIPE, SIG_IGN) }()

    /// `line`, if given, gets each line of the output on the main thread as the program prints it (before `done`).
    @discardableResult
    static func process(_ command: [String], in dir: URL, input: String? = nil, line: ((String) -> Void)? = nil,
                        done: @escaping (Result<String, RunError>) -> Void) -> Process {
        let p = Process(), out = Pipe(), err = Pipe(), inp = Pipe()
        p.executableURL = URL(fileURLWithPath: command[0])
        p.arguments = Array(command.dropFirst())
        p.currentDirectoryURL = dir
        p.environment = environment
        p.standardOutput = out
        p.standardError = err
        p.standardInput = inp
        _ = noPipeSignal
        DispatchQueue.global().async {
            do { try p.run() } catch {
                let msg = error.localizedDescription
                DispatchQueue.main.async { done(.failure(RunError(message: msg))) }
                return
            }
            // both pipes at the same time: a full stderr pipe must not stop the program
            var e = Data()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global().async { e = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
            group.enter()
            DispatchQueue.global().async {
                if let input { try? inp.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }
                try? inp.fileHandleForWriting.close()
                group.leave()
            }
            var o = Data()
            if let line {
                var rest = Data()
                while case let chunk = out.fileHandleForReading.availableData, !chunk.isEmpty {  // empty: the end
                    o.append(chunk)
                    rest.append(chunk)
                    while let nl = rest.firstIndex(of: 10) {
                        let l = String(decoding: rest[..<nl], as: UTF8.self)
                        rest = Data(rest[(nl + 1)...])
                        DispatchQueue.main.async { line(l) }
                    }
                }
            } else {
                o = out.fileHandleForReading.readDataToEndOfFile()
            }
            group.wait()
            p.waitUntilExit()
            let signal = p.terminationReason == .uncaughtSignal, ok = !signal && p.terminationStatus == 0
            let text = String(decoding: o, as: UTF8.self), etext = String(decoding: e, as: UTF8.self)
            // Claude prints its reason (such as a usage limit) on stdout and warnings on stderr; git prints errors on stderr
            let fail = signal ? "terminated" : (text.isEmpty ? (etext.isEmpty ? "exit \(p.terminationStatus)" : etext) : text)
            DispatchQueue.main.async { done(ok ? .success(text) : .failure(RunError(message: fail))) }
        }
        return p
    }

    /// No history is required outside a repository. Inside one, report a failed checkpoint.
    static func checkpoint(_ url: URL, message: String, done: @escaping (String?) -> Void) {
        let dir = url.deletingLastPathComponent(), name = url.lastPathComponent
        let git = ["/usr/bin/git", "--literal-pathspecs"]
        process(git + ["rev-parse", "--is-inside-work-tree"], in: dir) { result in
            guard case .success = result else { return done(nil) }
            process(git + ["status", "--porcelain", "--", name], in: dir) { status in
                guard case .success(let changes) = status else { return done("Cannot check Git history.") }
                guard !changes.isEmpty else { return done(nil) }
                process(git + ["add", "--", name], in: dir) { added in
                    guard case .success = added else { return done("Cannot stage this draft in Git.") }
                    process(git + ["commit", "-qm", message, "--", name], in: dir) { committed in
                        if case .failure(let error) = committed { done("Git checkpoint failed. " + Ask.short(error.message)) }
                        else { done(nil) }
                    }
                }
            }
        }
    }
}

struct RunError: Error { let message: String }
