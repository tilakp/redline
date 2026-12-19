import Foundation

/// Markdown to HTML, as mdToHtml in the web editor: for copy, Copy for Email, export and print.
/// A check against index.html in Node (many texts) found no difference.
enum Markdown {
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }

    /// Each match is replaced with what the function gives for its groups (nil: a group that did not match).
    static func replace(_ r: NSRegularExpression, _ s: String, _ f: ([String?]) -> String) -> String {
        let ns = s as NSString
        var out = "", i = 0
        for m in r.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: i, length: m.range.location - i))
            out += f((0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? nil : ns.substring(with: m.range(at: $0)) })
            i = NSMaxRange(m.range)
        }
        return out + ns.substring(from: i)
    }

    static func sub(_ r: NSRegularExpression, _ s: String, _ template: String) -> String {
        r.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: template)
    }

    static func test(_ r: NSRegularExpression, _ s: String) -> Bool {
        r.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// JavaScript's trim(): white space and line ends at both ends.
    static func trim(_ s: String) -> String { s.trimmingCharacters(in: jsSpace) }
    static let jsSpace = CharacterSet(charactersIn: "\u{09}\u{0A}\u{0B}\u{0C}\u{0D}\u{20}\u{A0}\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200A}\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}\u{FEFF}")

    // \w in JavaScript (with no u flag) is ASCII only
    private static let code = re("`([^`]+)`")
    private static let image = re(#"!\[([^\]]*)\]\(([^)\s]+)\)"#)
    private static let link = re(#"\[([^\]]+)\]\(([^)\s]+)\)"#)
    private static let url = re(#"https?://[^\s<>\u0000]*[^\s<>\u0000.,;:!?'"”’)\]*_]"#)
    private static let strong = re(#"(\*\*|__)(?=\S)([\s\S]*?\S)\1"#)
    private static let emStar = re(#"(^|[^A-Za-z0-9_*])\*(?=\S)([^*]*?\S)\*"#)
    private static let emLine = re(#"(^|[^A-Za-z0-9_])_(?=\S)([^_]*?\S)_(?![A-Za-z0-9_])"#)
    private static let strike = re(#"~~(?=\S)([\s\S]*?\S)~~"#)
    private static let kept = re(#"\u0000([0-9]+)\u0000"#)

    static func inline(_ input: String) -> String {
        var keep: [String] = []
        func k(_ html: String) -> String { keep.append(html); return "\u{0}\(keep.count - 1)\u{0}" }
        var s = replace(code, input) { k("<code>\(esc($0[1]!))</code>") }
        s = replace(image, s) { k("<img alt=\"\(esc($0[1]!))\" src=\"\(esc($0[2]!))\">") }
        s = replace(link, s) { k("<a href=\"\(esc($0[2]!))\">") + $0[1]! + k("</a>") }
        s = replace(url, s) { k("<a href=\"\(esc($0[0]!))\">\(esc($0[0]!))</a>") }
        s = esc(s)
        s = sub(strong, s, "<strong>$2</strong>")
        s = sub(emStar, s, "$1<em>$2</em>")
        s = sub(emLine, s, "$1<em>$2</em>")
        s = sub(strike, s, "<del>$1</del>")
        return replace(kept, s) { keep[Int($0[1]!)!] }
    }

    private static let li = re(#"^([ \t]*)([-*+]|[0-9]+[.)])[ \t]+(.*)$"#)
    private static let heading = re(#"^(#{1,6})\s+(.*?)(?:\s+#+)?\s*$"#)
    private static let rule = re(#"^(\*{3,}|-{3,}|_{3,})\s*$"#)
    private static let block = re(#"^(#{1,6}\s|```|>|\s*([-*+]|[0-9]+[.)])\s|(\*{3,}|-{3,}|_{3,})\s*$)"#)
    private static let tableLine = re(#"^[\s|:-]*-[\s|:-]*$"#)
    private static let cellEnds = re(#"^\||(?<!\\)\|$"#)
    private static let cellSplit = re(#"(?<!\\)\|"#)
    private static let digit = re("[0-9]")

    private static func num(_ x: String) -> Int {
        guard test(digit, x) else { return 0 }
        return Int(x.prefix { $0.isASCII && $0.isNumber }) ?? 0
    }
    private static func len(_ s: String) -> Int { (s as NSString).length }
    private static func wide(_ t: String) -> Int { len(t.replacingOccurrences(of: "\t", with: "    ")) }
    private static func match(_ r: NSRegularExpression, _ s: String) -> [String?]? {
        let ns = s as NSString
        guard let m = r.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? nil : ns.substring(with: m.range(at: $0)) }
    }

    /// Rows are (indent, mark, text); deeper rows are a list in the item before them.
    private static func list(_ rows: [(Int, String, String)]) -> String {
        let (d, mark, _) = rows[0], tag = num(mark) != 0 ? "ol" : "ul"
        var html = "", i = 0
        while i < rows.count {
            var j = i + 1
            while j < rows.count && rows[j].0 > d { j += 1 }
            var t = rows[i].2
            if t.hasPrefix("[ ] ") { t = "☐ " + t.dropFirst(4) } else if t.hasPrefix("[x] ") || t.hasPrefix("[X] ") { t = "☑ " + t.dropFirst(4) }
            html += "<li>\(inline(t).replacingOccurrences(of: "\n", with: "<br>"))\(j > i + 1 ? list(Array(rows[(i + 1)..<j])) : "")</li>"
            i = j
        }
        return "<\(tag)\(num(mark) > 1 ? " start=\"\(num(mark))\"" : "")>\(html)</\(tag)>"
    }

    static func html(_ md: String) -> String {
        let lines = md.components(separatedBy: "\n")
        var out: [String] = []
        func isTable(_ i: Int) -> Bool {
            let next = i + 1 < lines.count ? lines[i + 1] : ""
            return lines[i].contains("|") && test(tableLine, next) && next.contains("|")
        }
        var i = 0
        while i < lines.count {
            let l = lines[i]
            if trim(l).isEmpty { i += 1; continue }
            if l.hasPrefix("```") {
                var body: [String] = []
                i += 1
                while i < lines.count && !lines[i].hasPrefix("```") { body.append(lines[i]); i += 1 }
                i += 1
                out.append("<pre><code>\(esc(body.joined(separator: "\n")))</code></pre>")
                continue
            }
            if let m = match(heading, l) {
                let n = len(m[1]!)
                out.append("<h\(n)>\(inline(m[2]!))</h\(n)>")
                i += 1
                continue
            }
            if test(rule, l) { out.append("<hr>"); i += 1; continue }
            if l.hasPrefix(">") {
                var body: [String] = []
                while i < lines.count && lines[i].hasPrefix(">") {
                    body.append(lines[i].replacingOccurrences(of: #"^>\s?"#, with: "", options: .regularExpression))
                    i += 1
                }
                out.append("<blockquote>\(html(body.joined(separator: "\n")))</blockquote>")
                continue
            }
            if test(li, l) {
                var rows: [(Int, String, String)] = []
                var last: [Int: Int] = [:]  // the last number on each level
                while i < lines.count {
                    let gap = !rows.isEmpty && trim(lines[i - 1]).isEmpty
                    if let x = match(li, lines[i]) {
                        let d = wide(x[1]!), n = num(x[2]!)
                        // a number after a bullet starts a new list. So does a number that is not the next one after an empty line
                        if !rows.isEmpty && d <= rows[0].0 && ((n == 0) != (num(rows[0].1) == 0) || gap && n != 0 && last[d] != n - 1) { break }
                        rows.append((d, x[2]!, x[3]!))
                        last[d] = n
                    } else if trim(lines[i]).isEmpty {
                        if !test(li, lines[i...].first { !trim($0).isEmpty } ?? "") { break }
                    } else if !gap, lines[i].first.map({ String($0).rangeOfCharacter(from: jsSpace) != nil }) == true {
                        rows[rows.count - 1].2 += "\n" + trim(lines[i])  // more text of the item
                    } else { break }
                    i += 1
                }
                out.append(list(rows))
                continue
            }
            if isTable(i) {  // the styles are in the cells, because email programs remove all others
                func row(_ r: String, _ tag: String) -> String {
                    let cells = sub(cellEnds, trim(r), "")
                    var parts: [String] = [], from = 0
                    let ns = cells as NSString
                    for m in cellSplit.matches(in: cells, range: NSRange(location: 0, length: ns.length)) {
                        parts.append(ns.substring(with: NSRange(location: from, length: m.range.location - from)))
                        from = NSMaxRange(m.range)
                    }
                    parts.append(ns.substring(from: from))
                    return "<tr>" + parts.map {
                        "<\(tag) style=\"border:1px solid #bbb;padding:4px 10px;text-align:left\">\(inline(trim($0).replacingOccurrences(of: "\\|", with: "|")))</\(tag)>"
                    }.joined() + "</tr>"
                }
                var rows = [row(l, "th")]
                i += 2
                while i < lines.count && lines[i].contains("|") { rows.append(row(lines[i], "td")); i += 1 }
                out.append("<table style=\"border-collapse:collapse\">\(rows.joined())</table>")
                continue
            }
            var para: [String] = []
            while i < lines.count && !trim(lines[i]).isEmpty && !test(block, lines[i]) && !(!para.isEmpty && isTable(i)) {
                para.append(lines[i])
                i += 1
            }
            if para.isEmpty { para.append(l); i += 1 }  // a line that looks like a block but is none (the web editor stops here)
            // a new line stays a new line ("Thanks," and your name). Not in a text with a fixed line length, such as a README
            let fixed = para.count > 2 && para.dropLast().allSatisfy { len($0) > 60 && len($0) < 140 }
            out.append("<p>\(inline(para.joined(separator: "\n")).replacingOccurrences(of: "\n", with: fixed ? " " : "<br>"))</p>")
        }
        return out.joined(separator: "\n")
    }

    private static let onePara = re(#"^<p>((?:(?!<p>)[\s\S])*)</p>$"#)
    private static let plainPara = re(#"^<p>[^<]*</p>$"#)

    /// The HTML for a copy: none for words with no formatting, so that they get the style of the other text.
    static func clean(_ text: String) -> String {
        let h = html(text)
        if !text.contains("\n") && test(plainPara, h) { return "" }
        return sub(onePara, h, "$1")
    }
}

/// HTML to Markdown, as htmlToMarkdown in the web editor: a paste from Word, Outlook, Google Docs or a web page keeps its
/// headings, lists, tables, links, bold and italic as Markdown.
extension Markdown {
    static let rich = try! NSRegularExpression(pattern: #"<(b|strong|i|em|a|h[1-6]|li|blockquote|table)\b|mso-list|font-weight:\s*(bold|[6-9]00)|font-style:\s*italic"#,
                                               options: .caseInsensitive)
    static let ours = try! NSRegularExpression(pattern: #"class="?tc\b|<mark\b"#, options: .caseInsensitive)

    /// The Markdown of rich HTML from another app; nil when plain text is right.
    static func fromPaste(_ html: String?) -> String? {
        guard let html, test(rich, html), !test(ours, html) else { return nil }
        return fromHTML(html)
    }

    private static let indentStep = "\u{1}"  // one step of indent, until the spaces are clean
    private static let space = re(#"[\s\u00a0\ufeff]+"#)
    private static let msoList = try! NSRegularExpression(pattern: #"mso-list:\s*\w+ level(\d+)"#, options: .caseInsensitive)
    private static let msoIgnore = try! NSRegularExpression(pattern: #"mso-list:\s*Ignore"#, options: .caseInsensitive)

    /// The bold and italic of the elements around: a bold element in bold text adds no marks.
    private struct Around { var bold = false, italic = false }

    static func fromHTML(_ html: String) -> String? {
        guard let doc = try? XMLDocument(xmlString: html, options: [.documentTidyHTML]), let root = doc.rootElement() else { return nil }
        for tag in ["style", "script", "head", "meta", "title", "img"] {
            for e in (try? root.nodes(forXPath: "//*[local-name()='\(tag)']")) ?? [] { e.detach() }
        }
        let body = ((try? root.nodes(forXPath: "//*[local-name()='body']"))?.first) ?? root
        // Outlook: empty paragraphs make the space, so each paragraph is one line
        let airy = ((try? root.nodes(forXPath: "//*[local-name()='p']")) ?? []).contains { trim($0.stringValue ?? "").isEmpty }
        var out = walk(body, Around(), airy)
        out = sub(re(#"[ \t\u00a0]+\n"#), out, "\n")
        out = sub(re(#"\n[ \t]+"#), out, "\n")
        out = sub(re(#"\n{3,}"#), out, "\n\n")
        return trim(out.replacingOccurrences(of: indentStep, with: "    "))
    }

    private static func name(_ n: XMLNode) -> String { (n.name ?? "").lowercased() }
    private static func elements(_ n: XMLNode) -> [XMLElement] { (n.children ?? []).compactMap { $0 as? XMLElement } }

    /// The value of a property in a style attribute, as the browser reads it: the last one wins; margin also sets margin-bottom.
    private static func style(_ e: XMLElement, _ prop: String) -> String {
        var value = ""
        for part in (e.attribute(forName: "style")?.stringValue ?? "").components(separatedBy: ";") {
            guard let c = part.firstIndex(of: ":") else { continue }
            let k = trim(String(part[..<c])).lowercased()
            let v = trim(String(part[part.index(after: c)...]).replacingOccurrences(of: "!important", with: ""))
            if k == prop { value = v }
            else if prop == "margin-bottom", k == "margin" {
                let p = v.split(separator: " ").map(String.init)
                value = p.count >= 3 ? p[2] : p.first ?? ""
            }
        }
        return value
    }

    private static func styled(_ e: XMLElement, _ prop: String, _ tags: Set<String>, _ on: String) -> Bool {
        let v = style(e, prop)
        return v.isEmpty ? tags.contains(name(e)) : v.range(of: on, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// parseFloat of JavaScript: the number at the start, or nil.
    private static func float(_ s: String) -> Double? {
        s.range(of: #"^[+-]?(\d+\.?\d*|\.\d+)"#, options: .regularExpression).flatMap { Double(s[$0]) }
    }

    private static func wrap(_ s: String, _ m: String) -> String {
        guard let t = match(re(#"^(\s*)([\s\S]*?)(\s*)$"#), s), let mid = t[2], !mid.isEmpty else { return s }
        return t[1]! + m + mid + m + t[3]!
    }

    private static func walk(_ node: XMLNode, _ around: Around, _ airy: Bool) -> String {
        var out = ""
        for n in node.children ?? [] {
            if n.kind == .text { out += sub(space, n.stringValue ?? "", " "); continue }
            guard let e = n as? XMLElement else { continue }
            let tag = name(e), st = e.attribute(forName: "style")?.stringValue ?? ""
            var inside = around
            if tag.range(of: "^(h[1-6]|th)$", options: .regularExpression) != nil { inside.bold = true }  // no bold marks in a heading
            func inner() -> String { walk(e, inside, airy) }
            if let level = match(msoList, st) {  // a list item of Word: a paragraph with its own bullet or number
                let spans = ((try? e.nodes(forXPath: ".//*[local-name()='span']")) ?? []).compactMap { $0 as? XMLElement }
                let b = spans.first { test(msoIgnore, $0.attribute(forName: "style")?.stringValue ?? "") }
                let mark = trim(b?.stringValue ?? "")
                b?.detach()
                let m = test(re("^[0-9]+[.)]"), mark) ? "\(Int(mark.prefix { $0.isASCII && $0.isNumber }) ?? 0)." : test(re("^[A-Za-z0-9_]+[.)]"), mark) ? mark : "-"
                out += "\n" + String(repeating: indentStep, count: max(0, (Int(level[1]!) ?? 1) - 1)) + m + " " + trim(inner())
            } else if tag.range(of: "^h[1-6]$", options: .regularExpression) != nil {
                out += "\n\n" + String(repeating: "#", count: Int(tag.dropFirst())!) + " " + trim(inner()) + "\n\n"
            } else if tag == "div" || tag == "tr" || tag == "p" && (airy || float(style(e, "margin-bottom")) == 0) {  // one line, with no space after it
                let t = inner()
                out += (out.isEmpty || test(re(#"\n[ \t]*$"#), out) ? "" : "\n") + t + (t.isEmpty || t.hasSuffix("\n") ? "" : "\n")
            } else if tag == "p" {
                out += "\n\n" + trim(inner()) + "\n\n"
            } else if tag == "br" {
                out += "\n"
            } else if tag == "hr" {
                out += "\n\n---\n\n"
            } else if tag == "ul" || tag == "ol" {
                var i = (Int(e.attribute(forName: "start")?.stringValue ?? "1") ?? 1) - 1
                let rows: [String] = elements(e).compactMap { c in
                    let cn = name(c)
                    // Google Docs puts a list in a list next to its item; the macOS parser puts that list in an item of its own
                    let wrapped = cn == "li" && style(c, "list-style").hasPrefix("none")
                        && (c.children ?? []).allSatisfy { $0.kind == .element ? ["ul", "ol"].contains(name($0)) : trim($0.stringValue ?? "").isEmpty }
                        && elements(c).count == 1
                    if cn == "ul" || cn == "ol" || wrapped {
                        let wrapper = XMLElement(name: "x")
                        let copy = (wrapped ? elements(c)[0] : c).copy() as! XMLElement
                        wrapper.addChild(copy)
                        return sub(re("(?m)^"), trim(walk(wrapper, inside, airy)), indentStep)
                    }
                    guard cn == "li" else { return nil }
                    let mark = tag == "ol" ? { i += 1; return "\(i)." }() : "-"
                    var t = trim(walk(c, inside, airy))
                    t = sub(re(#"\n+(?=\u0001*(?:-|[0-9]+\.) )"#), t, "\n" + indentStep)
                    t = sub(re(#"\n{2,}"#), t, "\n")
                    return mark + " " + t
                }.filter { !$0.isEmpty }
                out += "\n\n" + rows.joined(separator: "\n") + "\n\n"
            } else if tag == "table", ((try? e.nodes(forXPath: ".//*[local-name()='table']")) ?? []).isEmpty,
                      case let trs = ((try? e.nodes(forXPath: ".//*[local-name()='tr']")) ?? []).compactMap({ $0 as? XMLElement }),
                      trs.count > 1, trs.map({ row in elements(row).filter { ["td", "th"].contains(name($0)) }.count }).max() ?? 0 > 1 {
                var rows = trs.map { r in
                    "| " + elements(r).filter { ["td", "th"].contains(name($0)) }.map { c in
                        var cell = inside
                        if name(c) == "th" { cell.bold = true }
                        return sub(space, trim(walk(c, cell, airy)), " ").replacingOccurrences(of: "|", with: "\\|")
                    }.joined(separator: " | ") + " |"
                }
                let first = elements(trs[0]).filter { ["td", "th"].contains(name($0)) }.count
                rows.insert("|" + String(repeating: " --- |", count: first), at: 1)
                out += "\n\n" + rows.joined(separator: "\n") + "\n\n"
            } else if tag == "blockquote" {
                out += "\n\n" + trim(inner()).components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n") + "\n\n"
            } else if tag == "pre" {
                var t = e.stringValue ?? ""
                if t.hasSuffix("\n") { t.removeLast() }
                out += "\n\n```\n" + t + "\n```\n\n"
            } else if tag == "code" {
                out += "`" + (e.stringValue ?? "") + "`"
            } else if tag == "a", let href = e.attribute(forName: "href")?.stringValue, href.range(of: "^(https?:|mailto:)", options: .regularExpression) != nil {
                out += "[" + trim(inner()) + "](" + href + ")"
            } else if tag == "td" || tag == "th" {
                let next = e.nextSibling.map { sibling -> Bool in
                    var s: XMLNode? = sibling
                    while let x = s, x.kind != .element { s = x.nextSibling }
                    return s != nil
                } ?? false
                out += trim(inner()) + (next ? " | " : "")
            } else {
                let b = styled(e, "font-weight", ["b", "strong"], "bold|[6-9]00") && !around.bold
                let i = styled(e, "font-style", ["i", "em"], "italic") && !around.italic
                if b { inside.bold = true }
                if i { inside.italic = true }
                var t = inner()
                if i { t = wrap(t, "_") }
                if b { t = wrap(t, "**") }
                out += t
            }
        }
        return out
    }
}
