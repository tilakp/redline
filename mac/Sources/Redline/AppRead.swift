import AppKit
import AVFoundation

/// Ways to read the text: Read aloud (⌥⌘L), the word count, and Preview final.
extension AppController {
    // MARK: read aloud: from the caret, or only the selection, one sentence at a time, so that you hear what you wrote

    @objc func readAloud(_ sender: Any?) {
        if reader != nil { return stopReading() }
        guard mode == .write, url != nil else { return }
        let v = Visible(editor.store), sel = editor.selectedRange()
        let a = v.index(sel.location), b = v.index(NSMaxRange(sel))
        let all = Self.sentences(v.text, a == b ? NSRange(location: 0, length: v.text.length) : NSRange(location: a, length: b - a))
        var list = all.filter { NSMaxRange($0.range) > a }
        if list.isEmpty { list = all }  // the caret is at the end: start again
        guard !list.isEmpty else { return }
        let r = Reader(list.map { (v.range($0.range.location, NSMaxRange($0.range)), $0.text) }, silent: testing)
        r.onSentence = { [weak self] range in
            self?.editor.speaking = range
            self?.intoView(range)
        }
        r.onEnd = { [weak self] in self?.stopReading() }
        reader = r
        say("Reading aloud. ⌘. stops.")
        r.start()
    }

    /// Stops the reading (also when the text changes: the places of the sentences are then old).
    func stopReading() {
        guard let r = reader else { return }
        reader = nil
        r.stop()
        editor.speaking = nil
        say("")
    }

    /// The sentences in a part of the text, as the words that a voice reads: without the Markdown marks, and only those with a letter or a number.
    static func sentences(_ text: NSString, _ part: NSRange) -> [(range: NSRange, text: String)] {
        var out: [(range: NSRange, text: String)] = []
        let links = EditorView.links(in: text)
        var from: Int?  // the start of a sentence that goes on after a link
        text.enumerateSubstrings(in: part, options: [.bySentences, .substringNotRequired]) { _, piece, enclosing, _ in
            let r = NSRange(location: from ?? piece.location, length: NSMaxRange(piece) - (from ?? piece.location))
            if NSMaxRange(enclosing) < NSMaxRange(part), EditorView.insideLink(NSMaxRange(enclosing), links) { from = r.location; return }
            from = nil
            let s = text.substring(with: r)
            let words = spoken(s)
            guard words.rangeOfCharacter(from: .alphanumerics) != nil else { return }
            let trimmed = s.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression) as NSString
            out.append((NSRange(location: r.location, length: trimmed.length), words))
        }
        return out
    }

    /// A range comes into view when it is near the top or the bottom: its top goes to a third of the window.
    func intoView(_ range: NSRange) {
        guard let r = editor.rect(of: range) else { return }
        let seen = scroll.contentView.bounds
        if r.minY < seen.minY + 60 || r.maxY > seen.maxY - 120 { smooth.go(to: (r.minY - seen.height / 3).rounded()) }
    }

    // MARK: the word count: click it to see the time to read and the questions. Select text to count only that part

    /// The words (parts between spaces) and the questions (question marks at the end of a word).
    static func measure(_ text: String) -> (n: Int, q: Int) {
        let all = NSRange(location: 0, length: (text as NSString).length)
        return (wordRe.numberOfMatches(in: text, range: all), questionRe.numberOfMatches(in: text, range: all))
    }
    private static let wordRe = try! NSRegularExpression(pattern: #"\S+"#)
    private static let questionRe = try! NSRegularExpression(pattern: #"\?+(?=["'”’)\]*_]*(?:\s|$))"#)

    func showWords() {
        let sel = editor.selectedRange()
        let part = mode == .write && sel.length > 0 ? Self.measure(Format.finalText(editor.store.attributedSubstring(from: sel))) : nil
        let (n, q) = (part?.n ?? 0) > 0 ? part! : total
        let s = Int((Double(n) / 238 * 12).rounded(.up)) * 5, min = Int((Double(s) / 60).rounded())  // 238 words a minute: the average for silent reading (Brysbaert, 2019)
        var t = ((part?.n ?? 0) > 0 ? "\(n) of " : "") + "\(total.n) word" + (total.n == 1 ? "" : "s")
        if defaults.bool(forKey: "count") {
            t += " · " + (s < 60 ? "\(s) seconds" : "\(min) minute" + (min == 1 ? "" : "s")) + " to read · \(q) question" + (q == 1 ? "" : "s")
        }
        let goal = defaults.integer(forKey: "wordGoal")
        if goal > 0 {
            let delta = total.n - (session.startWords ?? total.n)
            t += " · \(delta >= 0 ? "+" : "")\(delta) this session · goal \(goal)"
        }
        if words.stringValue != t { words.stringValue = t }
    }

    @objc func writingGoal(_ sender: Any?) {
        let d = Dialog(title: "Writing goal", note: "Set a target word count. Enter 0 to hide the goal and session count.")
        let field = NSTextField(string: String(defaults.integer(forKey: "wordGoal")))
        d.add(field)
        d.buttons(main: "Save") { [weak self] in
            guard let n = Int(field.stringValue), n >= 0 else { self?.say("Enter a whole number."); return }
            self?.defaults.set(n, forKey: "wordGoal")
            self?.showWords()
        }
        dialog = d
        d.open(in: window)
    }

    @objc func toggleCount(_ sender: Any?) {
        defaults.set(!defaults.bool(forKey: "count"), forKey: "count")
        showWords()
    }

    // MARK: preview final: the text as it reads when all changes are accepted. Editing pauses meanwhile

    @objc func togglePreview(_ sender: Any?) {
        if !editor.previewing, busy { return say("Claude is still working. Press ⌘. to stop.") }
        setPreview(!editor.previewing)
    }

    func setPreview(_ on: Bool) {
        guard on != editor.previewing, mode == .write || !on else { return }
        editor.previewing = on
        editor.isEditable = !on && mode == .write && !busy
        previewButton.title = on ? "Show changes" : "Preview final"
        if on { hidePopup() }
    }
}

/// Speaks sentences one after the other with the voice of macOS, and tells which one it speaks.
/// Its state is used only on the main thread: the call of the synthesizer goes there first.
final class Reader: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let synth = AVSpeechSynthesizer()
    private var list: [(NSRange, String)]
    private let silent: Bool
    private var stopped = false
    var onSentence: (NSRange) -> Void = { _ in }
    var onEnd: () -> Void = {}

    /// silent: for a test run, which makes no sound.
    init(_ list: [(NSRange, String)], silent: Bool) {
        self.list = list
        self.silent = silent
        super.init()
        synth.delegate = self
    }

    func start() { next() }

    func stop() {
        stopped = true
        synth.stopSpeaking(at: .immediate)
    }

    private func next() {
        guard !stopped else { return }
        guard !list.isEmpty else { return onEnd() }
        let (range, text) = list.removeFirst()
        onSentence(range)
        let u = AVSpeechUtterance(string: text)
        if silent { u.volume = 0; u.rate = AVSpeechUtteranceMaximumSpeechRate }
        synth.speak(u)
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        DispatchQueue.main.async { self.next() }
    }
}
