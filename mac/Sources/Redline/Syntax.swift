import AppKit
import NaturalLanguage

/// Syntax highlight: nouns, verbs, adjectives, adverbs and conjunctions in their colors, like iA Writer, with Apple's
/// on-device language tools. The tags come 250 ms after the last change, from another thread, as in the web editor.
/// Until then the old tags move with the text, and the changed words have no color.
final class Syntax {
    static let kinds: [NLTag: Int] = [.noun: 0, .verb: 1, .adjective: 2, .adverb: 3, .conjunction: 4]
    /// The colors of the web editor (--pos-noun, --pos-verb, --pos-adj, --pos-adv, --pos-conj).
    static let colors = [Look.color(0xb8483c, 0xe8857a), Look.color(0x2f6fc4, 0x79aef2), Look.color(0x9a6b2f, 0xd4a66a),
                         Look.color(0x8450b8, 0xb991e8), Look.color(0x2e8a55, 0x74c995)]

    struct Tag: Equatable {
        let range: NSRange  // in the visible text
        let kind: Int
    }

    private(set) var tags: [Tag] = []
    /// One more for each new set of tags from the tagger (not when they only move with the text).
    private(set) var version = 0
    private var text: NSString = ""      // the visible text that the tags are for
    private var seq = 0
    private var timer: Timer?
    /// New tags came: paint again.
    var changed: () -> Void = {}

    /// The tags for the visible text now. If it changed, the old tags before and after the change move with it,
    /// and a new tagging starts after a short time.
    func tags(for new: NSString) -> [Tag] {
        guard new != text else { return tags }
        let old = text, a = Self.prefix(old, new), b = Self.suffix(old, new, max: min(old.length, new.length) - a)
        let delta = new.length - old.length
        tags = tags.compactMap { t in
            if NSMaxRange(t.range) <= a { return t }
            if t.range.location >= old.length - b { return Tag(range: NSRange(location: t.range.location + delta, length: t.range.length), kind: t.kind) }
            return nil
        }
        text = new.copy() as! NSString
        seq += 1
        let mine = seq, copy = text as String
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            DispatchQueue.global(qos: .userInitiated).async {
                let out = Self.tag(copy)
                DispatchQueue.main.async {
                    guard let self, self.seq == mine else { return }  // the text changed meanwhile
                    self.use(out, for: self.text)
                    self.changed()
                }
            }
        }
        return tags
    }

    /// New tags for a text: from the tagger (or from a test).
    func use(_ new: [Tag], for t: NSString) {
        text = t.copy() as! NSString
        tags = new
        version += 1
    }

    /// Stops a tagging that waits (Syntax highlight is off).
    func stop() {
        timer?.invalidate()
        seq += 1
    }

    static func tag(_ text: String) -> [Tag] {
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = text
        var out: [Tag] = []
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass,
                             options: [.omitWhitespace, .omitPunctuation, .omitOther]) { tag, range in
            if let tag, let kind = kinds[tag] { out.append(Tag(range: NSRange(range, in: text), kind: kind)) }
            return true
        }
        return out
    }

    private static func prefix(_ a: NSString, _ b: NSString) -> Int {
        let n = min(a.length, b.length)
        var i = 0
        while i < n, a.character(at: i) == b.character(at: i) { i += 1 }
        return i
    }

    private static func suffix(_ a: NSString, _ b: NSString, max n: Int) -> Int {
        var i = 0
        while i < n, a.character(at: a.length - 1 - i) == b.character(at: b.length - 1 - i) { i += 1 }
        return i
    }
}
