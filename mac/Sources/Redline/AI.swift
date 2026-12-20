import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Suggestions from a model: Claude (the default), Ollama on this Mac, or Apple Intelligence. The words are those of the web editor.
enum AI {
    static let names = ["codex": "Codex", "apple": "Apple Intelligence", "ollama": "Ollama", "claude": "Claude"]
    static let claudeModels = [("sonnet", "Sonnet"), ("haiku", "Haiku"), ("opus", "Opus")]

    /// A task: Proofread, Tighten, or a writing style (a task with a name: you keep the new or the old text).
    struct Kind {
        let label: String
        let task: String
        var name: String?
        var about: String?
    }

    static let system = "You are a careful copy editor. The user gives you a task and a piece of Markdown text. Return only the revised text: no explanation, no notes, no heading, and no quotes or code fences around it. Keep the line breaks, the Markdown syntax, names, numbers and facts. If nothing needs to change, return the text unchanged."
    static let edits = "You are a careful copy editor. The user gives you a task and a piece of Markdown text. Reply with only a JSON array of edits, in the order of the text: [{\"old\":\"...\",\"new\":\"...\",\"why\":\"...\"}]. \"old\" is copied exactly from the text, with the punctuation next to it and with enough words to be unique. \"new\" replaces it. \"why\" is the reason, at most 8 words. Make each edit as small as possible: one edit for each separate problem. Edits must not overlap. Keep the line breaks, the Markdown syntax, names, numbers and facts. If nothing needs to change, reply []."
    static let rewrite = "You are a careful editor. The user gives you a style and a Markdown text. Write the text again in that style. Return only the new text: no explanation and no code fences. Keep every name, number, date, link, question and fact, and keep how sure each claim is. Never invent a fact. Keep the greeting and the sign-off of an email. The text can be one part of a longer text, so do not add a title, a subject line, a greeting or a sign-off that is not there."
    static let reader = "You read a draft as its reader, before it is sent. The user gives you the reader, what the writer wants from the reader, and the draft. Do not rewrite the draft. Reply with only a JSON array of at most 4 items, most important first: [{\"quote\":\"...\",\"note\":\"...\"}]. \"quote\" is copied exactly from the draft, 3 to 12 words from one line. \"note\" is what this reader would ask, miss or misread there, in one or two short sentences to the writer. Skip spelling and grammar. Skip small points: no item is better than a weak item. If the reader can act on the draft as it is, reply []."
    static let rules = "You keep the style sheet of one writer, as a professional copy editor does. The user gives you the current sheet and changes of yours that the writer rejected: the writer kept the old words. Reply with only a JSON array of new rules, for example [\"Keep \\\"touch base\\\"; do not replace it.\", \"Write dates as \\\"14 March\\\", not \\\"March 14\\\".\"]. Each rule is one short sentence that tells an editor what to do or what to leave alone. Make a rule only if the change is about style, such as a greeting, a date form, punctuation or a favorite phrase. Make no rule from a change about facts, or from one that fits only that text. Name the exact words in quotes. Never make a rule against a whole kind of edit, such as making text shorter, plainer or more formal: other texts still need those edits. Put changes of the same kind in one rule. Do not repeat the sheet. If there is no clear rule, reply []."
    static let sheetNew = "# Style sheet\n\nClaude follows these rules in every draft. Write one rule on each line.\n"
    static let kinds: [(id: String, kind: Kind)] = [
        ("proofread", Kind(label: "Proofreading", task: "Fix spelling, grammar and punctuation mistakes only. Do not change the wording, tone or meaning in any other way.")),
        ("tighten", Kind(label: "Tightening", task: "Make the text clearer and shorter: remove filler words and redundancies, and use the active voice where it reads better. If a noun hides the action, use the verb: \"decide\", not \"make a decision\". Keep the meaning and the tone. If the text says that something is uncertain or that other people say it (\"probably\", \"many people say\"), keep that in few words. Do not make it a firm statement. Keep a question as a question: \"Can you check it?\", not \"Please check it?\". Keep the exact limit of a date or a number: \"before Friday\" is not \"by Friday\".")),
        ("brief", Kind(label: "Rewriting", task: "Style: brief, for a busy reader. The first sentence gives the one thing that the reader must know or do. Then, only if the text gives a reason, one sentence that says why it matters to the reader. Then the other facts that the reader needs, as short bullets if there are three or more. Cut the rest. Short words, strong verbs, active voice. No labels such as \"Why it matters\". If there is a title or a subject line, make it six words or fewer.", name: "Brief", about: "For a busy reader: the main point first, then why it matters, then short facts.")),
        ("bluf", Kind(label: "Rewriting", task: "Style: bottom line first. The first one or two sentences give the request or the conclusion: who must do what, by when, and why. Then the background, with the most important fact first. Put facts about the same topic together. Active voice. The new text is not longer than the old text. No labels such as \"Bottom line\". If there is a title or a subject line, let it say the request or the conclusion.", name: "Bottom line first", about: "The request or the conclusion first, then the background.")),
        ("plain", Kind(label: "Rewriting", task: "Style: plain language. The most important information first. No sentence over 25 words and no paragraph over 5 sentences. Use \"you\" and \"we\", the active voice and everyday words. No jargon and no figures of speech. Use a list when there are three or more items of the same kind.", name: "Plain language", about: "Short sentences, everyday words and the active voice, as on GOV.UK.")),
        ("ste", Kind(label: "Rewriting", task: "Style: ASD-STE100 Simplified Technical English. No sentence over 20 words in instructions or 25 words in descriptions. One instruction in each sentence, in the imperative. Active voice. Simple present, past or future: do not change the future to the present. No -ing verb forms, no contractions, no semicolons and no em dashes. Keep the articles. One word has one meaning.", name: "Simplified Technical English", about: "The writing rules of ASD-STE100, without a check of the official word list.")),
    ]

    static func kind(_ id: String) -> Kind? { kinds.first { $0.id == id }?.kind }

    /// Groups of whole paragraphs, so that a small model gets short pieces.
    static func chunks(_ text: String, max: Int) -> [String] {
        var out: [String] = [], cur = ""
        for p in text.split(keeping: try! NSRegularExpression(pattern: #"\n{2,}"#)) {
            let blank = p.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if !cur.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, (cur as NSString).length + (p as NSString).length > max, !blank {
                out.append(cur)
                cur = ""
            }
            cur += p
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// A reply without a code fence or a "Revised text:" line around it.
    static func cleanReply(_ s: String) -> String {
        s.replacing(#"^\s*```[a-z]*\n([\s\S]*?)\n```\s*$"#, with: "$1", options: [.caseInsensitive])
            .replacing(#"^\s*(?:revised text|text)\s*:\s*\n"#, with: "", options: [.caseInsensitive])
    }

    /// Claude's edits [{old, new}] on the text. Two edits of the same words: the text stays as it is.
    static func applyEdits(_ text: String, _ edits: [[String: String]]) -> String {
        let ns = text as NSString
        var at = 0
        var hits: [(i: Int, end: Int, new: String, n: Int)] = []
        for e in edits {
            guard let old = e["old"], !old.isEmpty, ns.range(of: old).location != NSNotFound else { continue }
            let len = (old as NSString).length
            var i = ns.range(of: old, range: NSRange(location: min(at, ns.length), length: ns.length - min(at, ns.length))).location
            if i == NSNotFound { i = ns.range(of: old).location } else { at = i + len }
            hits.append((i, i + len, e["new"] ?? "", hits.count))
        }
        hits.sort { ($0.i, $0.n) < ($1.i, $1.n) }
        var out = ""
        at = 0
        for e in hits {
            if hits.contains(where: { $0.n != e.n && $0.i < e.end && e.i < $0.end }) { continue }
            out += ns.substring(with: NSRange(location: at, length: e.i - at)) + e.new
            at = e.end
        }
        return out + ns.substring(from: at)
    }

    static func checkedEdits(_ text: String, _ edits: [[String: String]]) -> String? {
        var output = "", start = text.startIndex
        for edit in edits {
            guard let old = edit["old"], !old.isEmpty, let new = edit["new"],
                  let range = text.range(of: old), range.lowerBound >= start,
                  text[range.upperBound...].range(of: old) == nil else { return nil }
            output += text[start..<range.lowerBound] + new
            start = range.upperBound
        }
        return output + text[start...]
    }

    // MARK: the facts of a new text

    static let nums = "one two three four five six seven eight nine ten eleven twelve".components(separatedBy: " ")
    static let nths = "first second third fourth fifth sixth seventh eighth ninth tenth eleventh twelfth".components(separatedBy: " ")
    private static let links = #"https?://[^\s)\]>]+|[A-Za-z0-9_.+-]+@[A-Za-z0-9_-]+\.[A-Za-z0-9_.]*[A-Za-z0-9_]"#

    /// Numbers, names and links that are in only one of two texts. A number and its word are the same: 3, three, third.
    static func factDiff(_ before: String, _ after: String) -> (gone: [String], added: [String]) {
        let a = facts(before), b = facts(after)
        func has(_ s: String, _ k: String) -> Bool {
            guard k.range(of: #"^[0-9.:]+$"#, options: .regularExpression) != nil else { return s.lowercased().contains(k) }
            let n = Int(k).map { $0 - 1 }
            let word = n.flatMap { $0 >= 0 && $0 < nums.count ? nums[$0] : nil } ?? k, nth = n.flatMap { $0 >= 0 && $0 < nths.count ? nths[$0] : nil } ?? k
            return s.range(of: "(?<![A-Za-z0-9_])(?:\(word)|\(nth))(?![A-Za-z0-9_])", options: [.regularExpression, .caseInsensitive]) != nil
        }
        func only(_ x: Facts, _ y: Facts, _ s: String) -> [String] { x.keys.filter { y.values[$0] == nil && !has(s, $0) }.map { x.values[$0]! } }
        return (only(a, b, after), only(b, a, before))
    }

    /// A map that keeps the order in which its keys came, as a Map in JavaScript.
    struct Facts {
        var keys: [String] = [], values: [String: String] = [:]
        mutating func set(_ k: String, _ v: String) { if values[k] == nil { keys.append(k) }; values[k] = v }
    }

    private static func facts(_ s: String) -> Facts {
        let t = s.replacing(#"^\s*[0-9]+[.)]\s"#, with: "", options: [.anchorsMatchLines])  // no list numbers
            .replacing(#"^#.*$"#, options: [.anchorsMatchLines]) { $0.lowercased() }  // and no capitals of a title
        var out = Facts()
        for m in t.matches(links) { out.set(m.lowercased(), m) }
        let rest = t.replacing(links, with: " ")
        for (whole, num) in rest.matchesWithGroup(#"([$€£]?[0-9](?:[0-9,.:]*[0-9])?%?)(?: \p{L}{4,})?"#) {
            out.set(num.replacing(#"[$€£,%]"#, with: ""), whole)  // you see "9 hours", not only "9"
        }
        for m in t.matches("(?<![A-Za-z0-9_])(?:\(nums.dropFirst().joined(separator: "|")))(?![A-Za-z0-9_])", options: [.caseInsensitive]) {
            let k = String((nums.firstIndex(of: m.lowercased()) ?? -1) + 1)
            if out.values[k] == nil { out.set(k, m) }
        }
        for m in t.matches(#"(?<=[\p{Ll}\p{N},;:] )(?!I['’])\p{Lu}[\p{L}'’-]+"#) {
            let k = m.lowercased().replacing(#"['’]s$"#, with: "")
            if !nums.contains(k) && !nths.contains(k) { out.set(k, m) }
        }
        return out
    }
}

extension String {
    /// Regular expression helpers with the rules of JavaScript's replace and matchAll.
    func replacing(_ pattern: String, with template: String, options: NSRegularExpression.Options = []) -> String {
        let r = try! NSRegularExpression(pattern: pattern, options: options)
        return r.stringByReplacingMatches(in: self, range: NSRange(location: 0, length: (self as NSString).length), withTemplate: template)
    }

    func replacing(_ pattern: String, options: NSRegularExpression.Options = [], _ change: (String) -> String) -> String {
        let r = try! NSRegularExpression(pattern: pattern, options: options), ns = self as NSString
        var out = "", at = 0
        for m in r.matches(in: self, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: at, length: m.range.location - at)) + change(ns.substring(with: m.range))
            at = NSMaxRange(m.range)
        }
        return out + ns.substring(from: at)
    }

    func matches(_ pattern: String, options: NSRegularExpression.Options = []) -> [String] {
        let r = try! NSRegularExpression(pattern: pattern, options: options), ns = self as NSString
        return r.matches(in: self, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    func matchesWithGroup(_ pattern: String) -> [(String, String)] {
        let r = try! NSRegularExpression(pattern: pattern), ns = self as NSString
        return r.matches(in: self, range: NSRange(location: 0, length: ns.length)).map { (ns.substring(with: $0.range), ns.substring(with: $0.range(at: 1))) }
    }

    /// The parts between the matches, with the matches, as split(/(...)/) in JavaScript.
    func split(keeping r: NSRegularExpression) -> [String] {
        let ns = self as NSString
        var out: [String] = [], at = 0
        for m in r.matches(in: self, range: NSRange(location: 0, length: ns.length)) {
            out.append(ns.substring(with: NSRange(location: at, length: m.range.location - at)))
            out.append(ns.substring(with: m.range))
            at = NSMaxRange(m.range)
        }
        out.append(ns.substring(from: at))
        return out
    }
}

/// One request to a model. stop() ends it; the reply is then "terminated".
final class AIRun {
    private var process: Process?
    private var task: URLSessionDataTask?
    private var apple: Task<Void, Never>?

    func ask(_ provider: String, model: String, system: String, prompt: String, in dir: URL,
             done: @escaping (Result<String, RunError>) -> Void) {
        switch provider {
        case "codex":
            process = Run.process(Run.codex, in: FileManager.default.temporaryDirectory,
                                  input: system + "\n\n" + prompt, done: done)
        case "claude":
            // a lean call: no Claude Code prompt, tools, settings, CLAUDE.md or MCP servers (about 1,000 tokens, not 29,000)
            process = Run.process(Run.claude + ["-p", "--system-prompt", system, "--tools", "", "--strict-mcp-config", "--setting-sources", "",
                                                "--no-session-persistence", "--model", model], in: dir, input: prompt, done: done)
        case "ollama":
            let payload: [String: Any] = ["model": model, "stream": false, "think": false, "options": ["temperature": 0.2],
                                          "messages": [["role": "system", "content": system], ["role": "user", "content": prompt]]]
            task = Self.ollama("api/chat", payload) { json, error in
                if let text = (json?["message"] as? [String: Any])?["content"] as? String { done(.success(text)) }
                else { done(.failure(RunError(message: error ?? "No answer from Ollama"))) }
            }
        default:
            askApple(system, prompt, done)
        }
    }

    func stop() {
        if let process, process.isRunning { process.terminate() }
        task?.cancel()
        apple?.cancel()
    }

    private func askApple(_ system: String, _ prompt: String, _ done: @escaping (Result<String, RunError>) -> Void) {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let model = SystemLanguageModel.default
            guard case .available = model.availability else {
                return done(.failure(RunError(message: "Apple Intelligence is not available (\(model.availability)).")))
            }
            apple = Task { @MainActor in
                do {
                    let session = LanguageModelSession(instructions: system)
                    let response = try await session.respond(to: prompt)
                    done(.success(response.content))
                } catch { done(.failure(RunError(message: Task.isCancelled ? "terminated" : error.localizedDescription))) }
            }
            return
        }
        #endif
        done(.failure(RunError(message: "Apple Intelligence needs macOS 26 or later.")))
    }

    static var appleStatus: String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let a = SystemLanguageModel.default.availability
            if case .available = a { return "available" }
            return "\(a)"
        }
        #endif
        return "needs macOS 26"
    }

    /// The models that Ollama has; nil if Ollama does not run.
    static func ollamaModels(_ done: @escaping ([String]?) -> Void) {
        _ = ollama("api/tags", nil) { json, _ in done((json?["models"] as? [[String: Any]])?.compactMap { $0["name"] as? String }) }
    }

    /// Ollama's local HTTP API (REDLINE_OLLAMA for tests). A nil payload is a GET.
    private static func ollama(_ path: String, _ payload: [String: Any]?, done: @escaping ([String: Any]?, String?) -> Void) -> URLSessionDataTask {
        let base = ProcessInfo.processInfo.environment["REDLINE_OLLAMA"] ?? "http://127.0.0.1:11434/"
        var req = URLRequest(url: URL(string: base + path)!)
        req.timeoutInterval = payload == nil ? 3 : 600
        if let payload {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        }
        let task = URLSession.shared.dataTask(with: req) { data, _, error in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let message = error.map { ($0 as NSError).code == NSURLErrorCancelled ? "terminated" : $0.localizedDescription } ?? (json?["error"] as? String)
            DispatchQueue.main.async { message == nil && json != nil ? done(json, nil) : done(nil, message ?? "No answer from Ollama") }
        }
        task.resume()
        return task
    }
}
