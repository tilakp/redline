import AppKit

/// The colors, fonts and spacing of the page. They are the same as in the web editor (the :root styles in index.html).
enum Look {
    static func color(_ light: UInt32, _ dark: UInt32) -> NSColor {
        func rgb(_ v: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        }
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark) : rgb(light) }
    }
    static let background = color(0xf7f7f5, 0x1b1b1b)
    static let text = color(0x262626, 0xd6d6d2)
    static let dim = color(0x9a9a96, 0x6c6c68)
    static let line = color(0xe4e4e0, 0x2e2e2c)
    static let accent = color(0x1ba0f2, 0x1ba0f2)
    static let highlight = color(0xfff1a8, 0x5a4d12)
    static let inserted = color(0x1f8f4e, 0x6fd39a)
    static let deleted = color(0xc0392b, 0xf08b80)
    static let insertedBack = color(0xdff3e6, 0x183626)
    static let deletedBack = color(0xfbe3e0, 0x3d1f1c)
    /// The shade of a long sentence (style check): 8% of the text color.
    static let shade = faint(text, 0.08)
    /// The sentence that Read aloud reads: 22% of the accent color.
    static let speak = faint(accent, 0.22)
    /// The color of boxes: a new comment, a reply, a message in the chat.
    static let note = color(0xffffff, 0x242422)
    /// The heading text: the accent color mixed with the text color, 55 to 45.
    static let heading = NSColor(name: nil) { a in
        let dark = a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let t = dark ? (0xd6, 0xd6, 0xd2) : (0x26, 0x26, 0x26)
        func mix(_ c: Int, _ f: Int) -> CGFloat { (CGFloat(c) * 0.55 + CGFloat(f) * 0.45) / 255 }
        return NSColor(srgbRed: mix(0x1b, t.0), green: mix(0xa0, t.1), blue: mix(0xf2, t.2), alpha: 1)
    }

    static let sizes: [CGFloat] = [14, 16, 18, 20, 22, 25, 28, 32]
    static let defaultSize: CGFloat = 18

    static func font(_ name: String, size: CGFloat) -> NSFont {
        switch name {
        case "serif":
            return ["Charter-Roman", "IowanOldStyle-Roman", "Georgia"].lazy.compactMap { NSFont(name: $0, size: size) }.first
                ?? .systemFont(ofSize: size)
        case "sans": return .systemFont(ofSize: size)
        default:
            return ["iAWriterDuoS-Regular", "iAWriterDuoV-Regular", "iAWriterDuo-Regular"].lazy.compactMap { NSFont(name: $0, size: size) }.first
                ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        }
    }

    /// The words in the side bar (comments and the chat) have the font of the text, a little smaller.
    static func sideFont(_ name: String, size: CGFloat) -> NSFont { font(name, size: min(max(13, (size * 0.78).rounded()), 20)) }

    /// A color with less alpha, for the background of a mark.
    static func faint(_ c: NSColor, _ alpha: CGFloat) -> NSColor { NSColor(name: nil) { a in
        var out = c
        a.performAsCurrentDrawingAppearance { out = (c.usingColorSpace(.sRGB) ?? c).withAlphaComponent(alpha) }
        return out
    } }

    /// The text attributes that every character has: the font, the line height (1.7) and the color.
    static func base(font: NSFont) -> [NSAttributedString.Key: Any] {
        let line = (font.pointSize * 1.7).rounded()
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = line
        p.maximumLineHeight = line
        let natural = font.ascender - font.descender
        return [.font: font, .paragraphStyle: p, .foregroundColor: text, .baselineOffset: ((line - natural) / 2).rounded()]
    }

    /// The width of the text column: 37.8 times the text size, as in the web editor.
    static func columnWidth(_ size: CGFloat) -> CGFloat { (size * 37.8).rounded() }

    // The look of Markdown: the marks and link addresses are dim, so that the words stand out. The same as MD in index.html.
    private static let markdown = try! NSRegularExpression(pattern:
        #"^(#{1,6}[ \t]+)(.*\S)|^(?:>[ \t]?)+|\[(?=[^\]\n]+\]\([^)\s]+\))|\]\([^)\s]+\)|(\*\*|__|(?<![A-Za-z0-9_*])\*(?!\*)|(?<![A-Za-z0-9_])_(?!_))(?=\S)([^\n]*?[^\s*_])(\*\*|__|\*|_(?![A-Za-z0-9_]))"#,
        options: [.anchorsMatchLines])

    private static let painted: [NSAttributedString.Key] = [.foregroundColor, .backgroundColor, .underlineStyle, .underlineColor,
                                                            .strikethroughStyle, .strikethroughColor]

    /// Colors the text on screen. The colors are temporary attributes of the layout manager: the text does not change.
    /// Words with the look of the text: Markdown marks dim, headings in their color (for the chat).
    static func markdown(_ text: String, font: NSFont, color: NSColor = text) -> NSAttributedString {
        let s = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let all = NSRange(location: 0, length: s.length), ns = text as NSString
        for m in markdown.matches(in: text, range: all) {
            if m.range(at: 1).location != NSNotFound {
                s.addAttribute(.foregroundColor, value: dim, range: m.range(at: 1))
                s.addAttribute(.foregroundColor, value: heading, range: m.range(at: 2))
            } else if m.range(at: 3).location == NSNotFound {
                s.addAttribute(.foregroundColor, value: dim, range: m.range)
            } else if ns.substring(with: m.range(at: 3)) == ns.substring(with: m.range(at: 5)) {
                s.addAttribute(.foregroundColor, value: dim, range: m.range(at: 3))
                s.addAttribute(.foregroundColor, value: dim, range: m.range(at: 5))
            }
        }
        return s
    }

    /// changes: false in Preview final, where new text has no color (and deleted text is hidden).
    static func paint(_ lm: NSLayoutManager, _ s: NSAttributedString, comments: Bool = true, changes: Bool = true) {
        let all = NSRange(location: 0, length: s.length)
        for k in painted { lm.removeTemporaryAttribute(k, forCharacterRange: all) }
        let ns = s.string as NSString
        for m in markdown.matches(in: s.string, range: all) {
            if m.range(at: 1).location != NSNotFound {
                lm.addTemporaryAttribute(.foregroundColor, value: dim, forCharacterRange: m.range(at: 1))
                lm.addTemporaryAttribute(.foregroundColor, value: heading, forCharacterRange: m.range(at: 2))
            } else if m.range(at: 3).location == NSNotFound {
                lm.addTemporaryAttribute(.foregroundColor, value: dim, forCharacterRange: m.range)
            } else if ns.substring(with: m.range(at: 3)) == ns.substring(with: m.range(at: 5)) {
                lm.addTemporaryAttribute(.foregroundColor, value: dim, forCharacterRange: m.range(at: 3))
                lm.addTemporaryAttribute(.foregroundColor, value: dim, forCharacterRange: m.range(at: 5))
            }
        }
        s.enumerateAttributes(in: all) { a, r, _ in
            if a[.thread] != nil, comments { lm.addTemporaryAttribute(.backgroundColor, value: highlight, forCharacterRange: r) }
            if a[.pin] != nil { lm.addTemporaryAttribute(.foregroundColor, value: comments ? accent : dim, forCharacterRange: r) }
            if a[.reviewHL] != nil { lm.addTemporaryAttribute(.backgroundColor, value: highlight, forCharacterRange: r) }
            if a[.reviewPin] != nil { lm.addTemporaryAttribute(.foregroundColor, value: accent, forCharacterRange: r) }
            if a[.outside] != nil { lm.addTemporaryAttribute(.foregroundColor, value: dim, forCharacterRange: r) }
            switch changes ? a[.change] as? String : nil {  // a change keeps its own color
            case "ins":
                lm.addTemporaryAttributes([.foregroundColor: inserted, .underlineStyle: NSUnderlineStyle.single.rawValue,
                                           .underlineColor: inserted], forCharacterRange: r)
            case "del":
                lm.addTemporaryAttributes([.foregroundColor: deleted, .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                           .strikethroughColor: deleted], forCharacterRange: r)
            default: break
            }
            // a change of a review: the old words in red and struck through, the new words in green
            switch (a[.reviewSide] as? String, a[.reviewDecided] != nil) {
            case ("del", false):
                lm.addTemporaryAttributes([.foregroundColor: deleted, .backgroundColor: deletedBack,
                                           .strikethroughStyle: NSUnderlineStyle.single.rawValue, .strikethroughColor: deleted], forCharacterRange: r)
            case ("ins", false):
                lm.addTemporaryAttributes([.foregroundColor: inserted, .backgroundColor: insertedBack], forCharacterRange: r)
            case (_?, true):
                lm.addTemporaryAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: dim], forCharacterRange: r)
            default: break
            }
        }
    }
}
