import Foundation
import Testing
@testable import Redline

/// The caret places of the files that you opened: only the last 200 stay.
@Suite struct PlacesTests {
    @Test func onlyTheFilesThatYouWereInLastKeepTheirPlace() {
        var all: [String: [Double]] = [:]
        for i in 0..<205 { all["/f\(i).md"] = [Double(i), Double(1000 + i)] }  // place, time
        let kept = Places.newest(all)
        #expect(kept.count == 200)
        #expect(kept["/f4.md"] == nil)  // one of the 5 oldest
        #expect(kept["/f5.md"] == [5, 1005])
        #expect(kept["/f204.md"] == [204, 1204])
        #expect(Places.newest(["/a.md": [1, 2]]) == ["/a.md": [1, 2]])
    }

    @Test func thePlacesOfTheOldKeysGoIntoTheList() {
        let all = Places.merged(["place:/a.md": 42, "place:/b.md": 7], into: ["/b.md": [9, 500]])
        #expect(all["/a.md"] == [42, 0])  // the oldest
        #expect(all["/b.md"] == [9, 500])  // a newer place stays
    }
}
