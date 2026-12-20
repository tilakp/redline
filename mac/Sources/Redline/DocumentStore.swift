import Foundation

extension Store {
    enum FileChanged: Error { case onDisk }

    /// Coordinate with other file presenters. Check even when accepting the entire revision.
    static func replace(_ url: URL, expecting: String?, with text: String) throws {
        var error: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &error) { file in
            result = Result {
                let disk = try String(contentsOf: file, encoding: .utf8)
                guard disk == expecting else { throw FileChanged.onDisk }
                if disk != text { try write(text, to: file) }
            }
        }
        if let error { throw error }
        try result?.get()
    }

    /// The new text takes the place of the old file in one step, and the Finder tags, the creation date and the permissions stay.
    static func write(_ text: String, to file: URL) throws {
        let data = Data(text.utf8), files = FileManager.default
        do {
            let dir = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
            defer { try? files.removeItem(at: dir) }
            let new = dir.appendingPathComponent(file.lastPathComponent)
            try data.write(to: new)
            _ = try files.replaceItemAt(file.resolvingSymlinksInPath(), withItemAt: new)  // a link stays a link
        } catch { try data.write(to: file, options: .atomic) }  // a new file, or a disk that cannot do this
    }
}

/// One instance per open. A delayed operation must still refer to the same session and revision.
final class DocumentSession {
    let url: URL?
    var revision = 0
    var comparing = false
    var storageError: String?
    var startWords: Int?
    var editAuthor: String?
    var baseline: String?           // the text that you last saw: another text in the file is a change to review
    var pendingReply: (String, String)?
    var lastText: String?   // the file text, as this app last read or wrote it
    var lastDate: Date?
    var savedText: String?  // the same text in this app's own form (serialize): what you typed is what differs from it
    var missing = false

    init(url: URL? = nil) { self.url = url }
}
