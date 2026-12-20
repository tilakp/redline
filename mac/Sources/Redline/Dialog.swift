import AppKit

/// A sheet on the window: a title, a note, its own views, and buttons at the end. Return presses the main button, Esc cancels.
class Dialog: NSObject, NSWindowDelegate {
    let panel: NSPanel
    let stack = NSStackView()
    private weak var parent: NSWindow?
    private var keep: Dialog?  // the dialog lives while it is open
    private var kept: [AnyObject] = []
    var onCancel: () -> Void = {}

    init(title: String, note: String? = nil, width: CGFloat = 460) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 16, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView!.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: panel.contentView!.topAnchor),
            stack.leadingAnchor.constraint(equalTo: panel.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: panel.contentView!.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: panel.contentView!.bottomAnchor),
            stack.widthAnchor.constraint(equalToConstant: width),
        ])
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 13, weight: .semibold)
        add(t)
        if let note { add(Self.note(note)) }
    }

    static func note(_ text: String) -> NSTextField {
        let n = NSTextField(wrappingLabelWithString: text)
        n.font = .systemFont(ofSize: 12)
        n.textColor = .secondaryLabelColor
        n.setContentCompressionResistancePriority(.init(100), for: .horizontal)
        return n
    }

    func add(_ v: NSView, full: Bool = true) {
        stack.addArrangedSubview(v)
        if full { v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true }
    }

    /// Keeps an object (the target of a button) while the dialog is open.
    func keep(_ o: AnyObject) { kept.append(o) }

    /// The buttons, the main one last.
    @discardableResult
    func buttons(cancel: String = "Cancel", main: String, _ act: @escaping () -> Void) -> NSButton {
        let c = NSButton(title: cancel, target: self, action: #selector(cancelClicked))
        c.keyEquivalent = "\u{1b}"
        let m = NSButton(title: main, target: self, action: #selector(mainClicked))
        m.keyEquivalent = "\r"
        mainAct = act
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [spacer, c, m])
        add(row)
        return m
    }
    private var mainAct: () -> Void = {}

    @objc private func cancelClicked() { close(); onCancel() }
    @objc private func mainClicked() { close(); mainAct() }

    func open(in window: NSWindow) {
        parent = window
        keep = self
        fit()
        window.beginSheet(panel)
    }

    /// The size of the dialog after a view shows or hides.
    func fit() {
        panel.layoutIfNeeded()
        panel.setContentSize(stack.fittingSize)
    }

    func close() {
        parent?.endSheet(panel)
        panel.orderOut(nil)
        keep = nil
        kept = []
    }
}

/// A list to pick from: writing styles, drafts, past versions, headings. A click or Return on a row does its action.
final class Picker: Dialog, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    struct Row {
        var title: String
        var info = ""
        var text = ""                               // the words that the search looks in (the title too)
        var show: ((String) -> String)? = nil       // the info line for a search word
        var act: () -> Void
    }
    private let table = PickTable()
    private let find = NSSearchField()
    private var rows: [Row]
    private(set) var shown: [Row]
    private var word = ""
    /// The first word of the search (an action can use it after the picker closed).
    var searchWord: String { word }

    init(title: String, note: String, rows: [Row], search: String? = nil) {
        self.rows = rows
        shown = rows
        super.init(title: title, note: note.isEmpty ? nil : note, width: 480)
        if let search {
            find.placeholderString = search
            find.delegate = self
            add(find)
        }
        let col = NSTableColumn(identifier: .init("row"))
        table.addTableColumn(col)
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.onReturn = { [weak self] in self.map { $0.pick($0.table.selectedRow) } }
        let sv = NSScrollView()
        sv.documentView = table
        sv.hasVerticalScroller = true
        sv.drawsBackground = false
        sv.heightAnchor.constraint(equalToConstant: min(CGFloat(max(rows.count, 1)) * 46, 380)).isActive = true
        add(sv)
        let c = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        c.keyEquivalent = "\u{1b}"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        add(NSStackView(views: [spacer, c]))
    }

    override func open(in window: NSWindow) {
        super.open(in: window)
        panel.makeFirstResponder(find.superview != nil ? find : table)
        if !shown.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false) }
    }

    @objc private func cancel() { close(); onCancel() }
    @objc private func clicked() { pick(table.clickedRow) }

    /// Does the action of a row (the hook of the tests uses it too).
    func pick(_ i: Int) {
        guard i >= 0, i < shown.count else { return }
        let act = shown[i].act
        close()
        act()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { info(row).isEmpty ? 26 : 44 }

    private func info(_ i: Int) -> String { word.isEmpty ? shown[i].info : shown[i].show?(word) ?? shown[i].info }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let t = NSTextField(labelWithString: shown[row].title)
        t.font = .systemFont(ofSize: 13)
        t.lineBreakMode = .byTruncatingTail
        let i = NSTextField(labelWithString: info(row))
        i.font = .systemFont(ofSize: 11)
        i.textColor = .secondaryLabelColor
        i.lineBreakMode = .byTruncatingTail
        i.isHidden = i.stringValue.isEmpty
        let s = NSStackView(views: [t, i])
        s.orientation = .vertical
        s.alignment = .leading
        s.spacing = 1
        s.edgeInsets = NSEdgeInsets(top: 4, left: 6, bottom: 4, right: 6)
        for v in [t, i] { v.setContentCompressionResistancePriority(.init(100), for: .horizontal) }
        return s
    }

    // the search: a row shows if it has all of the words. ↑ and ↓ move in the list, Return picks
    func updateRows(_ new: [Row]) {
        rows = new
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }

    func controlTextDidChange(_ note: Notification) {
        let words = find.stringValue.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        word = words.first ?? ""
        shown = words.isEmpty ? rows : rows.filter { r in let t = (r.title + " " + r.text).lowercased(); return words.allSatisfy(t.contains) }
        table.reloadData()
        if !shown.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        let row = table.selectedRow
        switch sel {
        case #selector(NSResponder.moveDown(_:)): move(to: row + 1)
        case #selector(NSResponder.moveUp(_:)): move(to: row - 1)
        case #selector(NSResponder.insertNewline(_:)): pick(row)
        case #selector(NSResponder.cancelOperation(_:)): cancel()
        default: return false
        }
        return true
    }

    private func move(to i: Int) {
        guard !shown.isEmpty else { return }
        let r = min(max(i, 0), shown.count - 1)
        table.selectRowIndexes([r], byExtendingSelection: false)
        table.scrollRowToVisible(r)
    }

}

/// The list of a picker: Return picks the row.
final class PickTable: NSTableView {
    var onReturn: () -> Void = {}
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { onReturn() } else { super.keyDown(with: event) }
    }
}
