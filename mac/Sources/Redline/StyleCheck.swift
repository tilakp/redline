import Foundation

/// Style check: marks on words to remove and on long sentences while you write, on this computer only (iA Writer Style Check,
/// Hemingway). The words and the rules are those of the web editor.
enum StyleCheck {
    static let builtin: [(String, String)] = [
        ("Fillers", "actually, basically, literally, really, very, quite, rather, somewhat, simply, totally, completely, absolutely, definitely, certainly, extremely, honestly, obviously, clearly, essentially, kind of, sort of, a bit, a little bit, in order to, the fact that, needless to say, it goes without saying, as a matter of fact, for all intents and purposes"),
        ("Redundancies", "absolutely essential, added bonus, advance planning, advance warning, basic fundamentals, close proximity, collaborate together, completely eliminate, each and every, end result, final outcome, first and foremost, free gift, future plans, join together, merge together, new innovation, past history, plan ahead, reason why, repeat again, revert back, still remains, true facts, unexpected surprise, ATM machine, PIN number, at this point in time, at the present time, due to the fact that, in spite of the fact that, in the event that, for the purpose of, has the ability to, in the near future, with regard to, in terms of, make a decision, take into consideration"),
        ("Clichés", "at the end of the day, think outside the box, low-hanging fruit, move the needle, circle back, touch base, game changer, paradigm shift, going forward, deep dive, win-win, level the playing field, at this juncture, last but not least, in a nutshell, the bottom line, best of breed, best practices, synergy"),
        ("Weasel words", "many people say, some people say, people say, experts say, experts agree, studies show, research shows, it is said, it is believed, it is thought, it is widely believed, it has been suggested, some would say, critics say, arguably, reportedly, allegedly, so-called, as many as, virtually"),
        ("Hedges", "I think, I believe, I feel, I guess, I suppose, it seems, it appears, perhaps, maybe, possibly, probably, fairly, relatively, more or less, to some extent, in a sense, tend to"),
        ("AI phrases", "delve, delves, delving, tapestry, testament to, seamless, seamlessly, robust, vibrant, bustling, nestled, showcase, showcases, showcasing, underscores the, underscoring, fostering, harness the power, unlock the potential, unlock the power, unleash, embark on, navigate the complexities, navigating the complexities, ever-evolving, ever-changing, fast-paced, in today's world, in today's digital age, digital landscape, evolving landscape, intricate, intricacies, multifaceted, holistic, cutting-edge, groundbreaking, transformative, game-changing, revolutionize, supercharge, treasure trove, myriad, plethora, pivotal, crucial role, vital role, key takeaway, key takeaways, it's important to note, it is important to note, it's worth noting, it is worth noting, I hope this email finds you well, I hope this message finds you well, let's dive in, dive into, in conclusion, at its core, serves as a reminder, stands as a, setting the stage, resonate with, resonates with, meticulous, meticulously, here's the thing"),
        ("Difficult words", "accompany = go with, accomplish = do, accordingly = so, acquire = get, additional = more, additionally = also, aforementioned = this, albeit = though, alleviate = ease, alteration = change, ameliorate = improve, amongst = among, anticipate = expect, apparent = clear, approximately = about, ascertain = find out, assist = help, assistance = help, at your earliest convenience = soon, attain = reach, attempt = try, cease = stop, cognizant = aware, commence = start, comprise = include, conceal = hide, consequently = so, constitute = make up, deem = think, demonstrate = show, depict = show, disseminate = share, elucidate = explain, endeavor = try, endeavour = try, enumerate = list, envisage = expect, equitable = fair, evident = clear, expedite = speed up, facilitate = help, finalize = finish, forthwith = now, functionality = features, furnish = give, furthermore = also, henceforth = from now on, herein = here, in accordance with = by, in addition to = besides, in close proximity to = near, in conjunction with = with, in excess of = more than, in lieu of = instead of, in receipt of = have, in the amount of = for, in the vicinity of = near, inception = start, incumbent upon = must, indicate = show, initiate = start, inquire = ask, leverage = use, liaise = work with, magnitude = size, methodology = method, modification = change, modify = change, moreover = also, necessitate = need, nevertheless = but, nonetheless = but, notify = tell, notwithstanding = despite, numerous = many, obtain = get, optimal = best, optimum = best, per annum = a year, pertaining to = about, peruse = read, please be advised that = (cut it), possess = have, preclude = prevent, prior to = before, procure = get, proficiency = skill, purchase = buy, rationale = reason, reimburse = pay back, relinquish = give up, remainder = rest, remuneration = pay, reside = live, retain = keep, solicit = ask for, stipulate = say, subsequent to = after, subsequently = later, substantial = large, substantiate = prove, sufficient = enough, terminate = end, thereafter = then, the majority of = most, transmit = send, transpire = happen, undertake = do, utilisation = use, utilise = use, utilization = use, utilize = use, vacate = leave, whereas = but, wherein = where, whilst = while, with reference to = about, with respect to = about"),
        ("Hidden verbs", "make a decision = decide, make the decision = decide, make decisions = decide, make a recommendation = recommend, make recommendations = recommend, make an assumption = assume, make assumptions = assume, make a change to = change, make changes to = change, make a modification to = change, make modifications to = change, make an improvement to = improve, make improvements to = improve, make an adjustment to = adjust, make adjustments to = adjust, make a payment = pay, make use of = use, make contact with = contact, make reference to = mention, make an attempt = try, make an effort to = try to, make arrangements for = arrange, make an announcement = announce, make a suggestion = suggest, make a comparison = compare, make a request = ask, make a choice = choose, make a selection = choose, make a determination = decide, give consideration to = consider, give approval = approve, give an explanation of = explain, give a description of = describe, give an indication of = show, give assistance to = help, give advice to = advise, have a discussion = talk, have a discussion about = discuss, have a conversation = talk, have an effect on = affect, have an impact on = affect, have a need for = need, have the ability to = can, have a tendency to = tend to, have knowledge of = know, have an understanding of = understand, have a preference for = prefer, take a decision = decide, take into consideration = consider, take a look at = look at, come to a decision = decide, come to an agreement = agree, come to the conclusion = conclude, come to a conclusion = conclude, reach a decision = decide, reach an agreement = agree, reach the conclusion = conclude, reach a conclusion = conclude, conduct a review of = review, conduct an analysis of = analyze, conduct an evaluation of = evaluate, conduct an investigation into = investigate, perform a review of = review, perform an analysis of = analyze, perform an evaluation of = evaluate, provide assistance = help, provide an explanation of = explain, provide a description of = describe, provide a summary of = summarize, provide a recommendation = recommend, provide support for = support, provide support to = support, carry out = do, carry out a review of = review, carry out an analysis of = analyze, in agreement with = agree with, in need of = need"),
    ]

    static let passive = "Passive voice", long = "Long sentences", longMax = 25  // the limit of GOV.UK and of ASD-STE100 for descriptions
    static var groups: [String] { builtin.map(\.0) + [passive, long] }

    /// A mark: the words, and what you see when you point to them. A long sentence has a shade, not a line.
    struct Hit: Equatable {
        let range: NSRange
        let tip: String
        var long = false
    }

    // the usual endings of a word: utilize, utilizes, utilized, utilizing. In a phrase, the forms of its verb: make, makes, made, making a decision
    private static let verbs: [String: [String]] = Dictionary(uniqueKeysWithValues: [
        "make makes made making", "give gives gave given giving", "have has had having", "take takes took taken taking", "come comes came coming",
        "reach reaches reached reaching", "conduct conducts conducted conducting", "perform performs performed performing",
        "provide provides provided providing", "carry carries carried carrying",
    ].map { v in let all = v.components(separatedBy: " "); return (all[0], all) })

    static func forms(_ w: String) -> [String] {
        let parts = w.components(separatedBy: " ")
        if parts.count > 1 { return (verbs[parts[0]] ?? [parts[0]]).map { ([$0] + parts.dropFirst()).joined(separator: " ") } }
        if w.hasSuffix("ly") { return [w] }
        let last = w.last.map(String.init) ?? ""
        var out = [w] + ["s", "es", "ed", "ing", last + "ed", last + "ing"].map { w + $0 }
        if w.hasSuffix("e") { out += [w + "d", String(w.dropLast()) + "ing"] } else if w.hasSuffix("y") { out += [String(w.dropLast()) + "ies", String(w.dropLast()) + "ied"] }
        return out
    }

    static func key(_ s: String) -> String {
        s.lowercased().replacing(#"\s+"#, with: " ").replacingOccurrences(of: "’", with: "'")
    }

    /// The words to find with their tips, as one expression: a tree of letters, the longest word first.
    struct Words {
        let re: NSRegularExpression?
        let tips: [String: String]
    }

    static func words(off: Set<String>, own: String) -> Words {
        var keys: [String] = [], tips: [String: String] = [:]  // in order, as a Map in JavaScript
        func set(_ k: String, _ v: String) { if tips[k] == nil { keys.append(k) }; tips[k] = v }
        func delete(_ k: String) { if tips.removeValue(forKey: k) != nil { keys.removeAll { $0 == k } } }
        for (g, v) in builtin where !off.contains(g) {
            for x in v.components(separatedBy: try! NSRegularExpression(pattern: #"\s*,\s*"#)) {
                let parts = x.components(separatedBy: " = ")
                if parts.count > 1 { for f in forms(parts[0]) { set(f, "Simpler: \(parts[1])") } } else { set(key(parts[0]), g) }
            }
        }
        for line in own.components(separatedBy: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty {
            if line.hasPrefix("-") { forms(key(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))).forEach(delete) } else { set(key(line), "Your word") }
        }
        let sorted = keys.enumerated().sorted { a, b in
            let la = a.element.utf16.count, lb = b.element.utf16.count
            return la != lb ? la > lb : a.offset < b.offset
        }.map(\.element)
        let re = sorted.isEmpty ? nil : try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_'’-])(?:\(tree(sorted)))(?![\\p{L}\\p{N}_'’-])",
                                                                  options: [.caseInsensitive])
        return Words(re: re, tips: tips)
    }

    private static func esc(_ w: String) -> String {
        w.replacing(#"[.*+?^${}()|\[\]\\]"#, with: "\\\\$0").replacingOccurrences(of: " ", with: "\\s+").replacingOccurrences(of: "'", with: "['’]")
    }

    private static func tree(_ words: [String]) -> String {
        var firsts: [String] = [], by: [String: [String]] = [:]
        for w in words {
            let c = w.unicodeScalars.first.map { String($0) } ?? ""
            if by[c] == nil { firsts.append(c) }
            by[c, default: []].append(String(w.unicodeScalars.dropFirst(c.isEmpty ? 0 : 1)))
        }
        return firsts.map { c in let rest = by[c]!; return esc(c) + (rest.count > 1 ? "(?:\(tree(rest)))" : esc(rest[0])) }.joined(separator: "|")
    }

    // passive voice: a form of "be", an optional adverb, then a past participle ("was decided", "is being built")
    static let passiveRe = try! NSRegularExpression(pattern: #"(?<![\p{L}'’])(?:am|is|are|was|were|be|been|being)\s+(?:\p{L}+ly\s+)?(?!(?:indeed|need|speed|seed|feed|proceed|succeed|exceed)(?![\p{L}'’]))(?:\p{L}{2,}ed|written|made|done|given|taken|seen|known|shown|built|sent|found|told|held|kept|left|paid|sold|brought|bought|chosen|driven|forgotten|hidden|led|lost|meant|put|run|set|spent|thrown|understood|won|broken|spoken|begun|drawn|grown|worn|torn)(?![\p{L}'’])"#, options: [.caseInsensitive])
    // AI text: an em dash (with the words next to it), "not just X, but Y", "not about X. It's about Y"
    static let aiRe = try! NSRegularExpression(pattern: #"(?:[\p{L}\p{N}'’]+\s?)?—(?:\s?[\p{L}\p{N}'’]+)?|"# + aiPhrases, options: [.caseInsensitive])
    private static let aiPhrases = #"(?:\b(?:is|are|was|were|it['’]s|that['’]s) |\b)(?:not|\w+n['’]t) (?:just|merely|simply) [^.!?\n]{2,80}?[,;] ?(?:but|it['’]s|it is|they['’]re|they are)\b|\bnot about [^.!?\n]{1,60}[.,;] ?(?:it['’]s|it is) about\b"#
    /// The same without the em dash: the em dash part tries each letter of the text, so a block without "—" uses this one.
    private static let aiNoDash = try! NSRegularExpression(pattern: aiPhrases, options: [.caseInsensitive])
    private static let sentence = try! NSRegularExpression(pattern: #"\S.*?(?:[.!?…]+["'”’)\]*_]*(?=\s|$)|$)"#)
    private static let word = try! NSRegularExpression(pattern: #"\S*[\p{L}\p{N}]\S*"#)

    /// Sentences of more than 25 words: (range, number of words). Code blocks and tables do not count.
    /// `code` is true in a code block, at the start and at the end.
    static func longSentences(_ text: String, code: inout Bool) -> [(NSRange, Int)] {
        var out: [(NSRange, Int)] = [], at = 0
        for line in text.components(separatedBy: "\n") {
            let ns = line as NSString
            if line.range(of: #"^\s*```"#, options: .regularExpression) != nil { code.toggle() }
            if !code && !line.hasPrefix("|") {
                let links = EditorView.links(in: ns)
                var from: Int?  // the start of a sentence that goes on after a link
                for m in sentence.matches(in: line, range: NSRange(location: 0, length: ns.length)) where m.range.length > 0 {
                    let r = NSRange(location: from ?? m.range.location, length: NSMaxRange(m.range) - (from ?? m.range.location))
                    if EditorView.insideLink(NSMaxRange(r), links) { from = r.location; continue }
                    from = nil
                    let n = word.numberOfMatches(in: line, range: r)
                    if n > longMax { out.append((NSRange(location: at + r.location, length: r.length), n)) }
                }
            }
            at += ns.length + 1
        }
        return out
    }

    /// All marks of a text (the parity check with the web editor uses it).
    static func hits(_ text: String, _ w: Words, off: Set<String>) -> [Hit] { Checker(words: w, off: off).hits(text) }

    /// Finds the marks block by block: a block (the text between two blank lines) that did not change keeps its marks,
    /// so that a key press checks only its own block. No mark goes across a blank line.
    final class Checker {
        let words: Words
        let off: Set<String>
        private struct Block { let hits: [Hit]; let code: Bool }  // the marks from the start of the block; a code block open at its end
        private var blocks: [[NSString: Block]] = [[:], [:]]     // by "in a code block" at the start of the block (NSString: a fast hash)

        init(words: Words, off: Set<String>) {
            self.words = words
            self.off = off
        }

        func hits(_ text: String) -> [Hit] {
            let ns = text as NSString
            var out: [Hit] = [], kept: [[NSString: Block]] = [[:], [:]], at = 0, code = false
            while true {
                let sep = ns.range(of: "\n\n", range: NSRange(location: at, length: ns.length - at))
                let end = sep.location == NSNotFound ? ns.length : sep.location
                let part = ns.substring(with: NSRange(location: at, length: end - at)) as NSString, c = code ? 1 : 0
                let b = kept[c][part] ?? blocks[c][part] ?? check(part as String, code: code)
                kept[c][part] = b
                out += b.hits.map { Hit(range: NSRange(location: $0.range.location + at, length: $0.range.length), tip: $0.tip, long: $0.long) }
                code = b.code
                if sep.location == NSNotFound { break }
                at = NSMaxRange(sep)
            }
            blocks = kept
            return out
        }

        /// The marks of one block. In each block the order is that of the web editor: the words, passive voice,
        /// AI phrases, long sentences (a tip shows the first mark under the mouse).
        private func check(_ text: String, code start: Bool) -> Block {
            let ns = text as NSString, all = NSRange(location: 0, length: ns.length)
            var out: [Hit] = [], code = start
            if let re = words.re {
                for m in re.matches(in: text, range: all) { out.append(Hit(range: m.range, tip: words.tips[key(ns.substring(with: m.range))] ?? "")) }
            }
            if !off.contains(passive) { for m in passiveRe.matches(in: text, range: all) { out.append(Hit(range: m.range, tip: passive)) } }
            if !off.contains("AI phrases") {
                for m in (ns.range(of: "—").location == NSNotFound ? aiNoDash : aiRe).matches(in: text, range: all) { out.append(Hit(range: m.range, tip: ns.substring(with: m.range).contains("—") ? "Em dash" : "AI phrases")) }
            }
            let sentences = longSentences(text, code: &code)
            if !off.contains(long) { out += sentences.map { Hit(range: $0.0, tip: "Long sentence: \($0.1) words", long: true) } }
            return Block(hits: out, code: code)
        }
    }
}
