import AppKit

/// Focus: all text but the current sentence or paragraph is dim, and the line of the caret stays in the middle of the window
/// (iA Writer, Ulysses, Bear). The dim text is drawn with less alpha (PageLayoutManager): the text does not change.
enum FocusMode: String, CaseIterable {
    case off = "", sentence, paragraph

    var next: FocusMode { self == .off ? .sentence : self == .sentence ? .paragraph : .off }
}

enum Focus {
    /// Words with a full stop that do not end a sentence.
    private static let noEnd = try! NSRegularExpression(pattern: #"(?:^|[\s(])(?:Mr|Mrs|Ms|Dr|Prof|St|vs|cf|e\.g|i\.e)\.\s*$"#,
                                                        options: [.caseInsensitive])

    /// The text that is at full strength: the paragraph of the caret, or the sentence of the caret in it.
    /// Deleted text and ✱ are not part of the sentences, as in the web editor (they are not in its text map).
    static func range(in s: NSAttributedString, caret: Int, mode: FocusMode) -> NSRange? {
        guard mode != .off, s.length > 0 else { return nil }
        let ns = s.string as NSString
        let c = min(max(caret, 0), ns.length)
        var para = ns.paragraphRange(for: NSRange(location: c == ns.length && c > 0 && ns.character(at: c - 1) != 10 ? c - 1 : c, length: 0))
        if c == ns.length, c > 0, ns.character(at: c - 1) == 10 { para = NSRange(location: c, length: 0) }  // a new empty line at the end
        var end = NSMaxRange(para)
        while end > para.location, [10, 13, 0x2029].contains(ns.character(at: end - 1)) { end -= 1 }
        para.length = end - para.location
        guard mode == .sentence, para.length > 0 else { return para }

        // the visible text of the paragraph, and where each of its characters is in the storage
        var visible = "", map: [Int] = []
        s.enumerateAttributes(in: para) { a, r, _ in
            guard a[.pin] == nil, a[.change] as? String != "del" else { return }
            visible += ns.substring(with: r)
            map += Array(r.location..<NSMaxRange(r))
        }
        let vs = visible as NSString
        guard vs.length > 0 else { return para }
        let at = map.firstIndex { $0 >= c } ?? vs.length  // the caret in the visible text
        let links = EditorView.links(in: vs)
        var start = 0, found: (Int, Int)?
        vs.enumerateSubstrings(in: NSRange(location: 0, length: vs.length), options: [.bySentences, .substringNotRequired]) { _, _, enclosing, stop in
            let b = NSMaxRange(enclosing)
            if b < vs.length, EditorView.insideLink(b, links) { return }
            let part = vs.substring(with: NSRange(location: start, length: b - start))
            if b < vs.length, noEnd.firstMatch(in: part, range: NSRange(location: 0, length: (part as NSString).length)) != nil { return }
            if b > at || b >= vs.length { found = (start, b); stop.pointee = true; return }
            start = b
        }
        let (a, b) = found ?? (start, vs.length)
        let from = a < map.count ? map[a] : para.location
        let to = b < map.count ? map[b] : NSMaxRange(para)
        return NSRange(location: from, length: max(0, to - from))
    }
}

/// Moves the scroll view to a place with a short, soft animation. A new place during the animation changes its end,
/// so that fast typing gives one smooth movement and not a jump for each line. A scroll by hand stops it.
final class SmoothScroll: NSObject {
    private weak var scroll: NSScrollView?
    private var target: CGFloat = 0
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0

    init(_ scroll: NSScrollView) { self.scroll = scroll }

    var isMoving: Bool { link != nil }

    func go(to y: CGFloat, animated: Bool = true) {
        guard let scroll, let doc = scroll.documentView else { return }
        let clip = scroll.contentView
        let top = -scroll.contentInsets.top
        let bottom = max(top, doc.frame.height - clip.bounds.height + scroll.contentInsets.bottom)
        target = min(max(y, top), bottom)
        guard animated, abs(target - clip.bounds.origin.y) > 1 else {
            stop()
            set(target)
            return
        }
        if link == nil {
            link = scroll.displayLink(target: self, selector: #selector(frame(_:)))
            link?.add(to: .main, forMode: .common)
            last = 0
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func frame(_ l: CADisplayLink) {
        guard let scroll else { return stop() }
        let y = scroll.contentView.bounds.origin.y
        let dt = last == 0 ? 1.0 / 60 : min(l.timestamp - last, 0.05)
        last = l.timestamp
        let step = 1 - exp(-dt / 0.075)  // about 90% of the way in 0.17 s
        var next = y + (target - y) * step
        if abs(target - next) < 0.75 { next = target; stop() }
        set(next)
    }

    private func set(_ y: CGFloat) {
        guard let scroll else { return }
        let clip = scroll.contentView
        let scale = scroll.window?.backingScaleFactor ?? 2
        clip.setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: (y * scale).rounded() / scale))
        scroll.reflectScrolledClipView(clip)
    }
}

/// The scroll view of the page: a scroll by hand (trackpad or mouse wheel) stops the soft movement.
final class PageScrollView: NSScrollView {
    var userScrolled: () -> Void = {}
    override func scrollWheel(with event: NSEvent) {
        userScrolled()
        super.scrollWheel(with: event)
    }
}
