import Foundation
import Testing
@testable import Redline

/// The check before you send. The expected places come from HOLES of the web editor in Node.
struct SendTests {
    @Test func emptyPlaces() {
        let text = "Dear [Name],\n\nThe meeting is on [date] at TBD. See [the plan](http://x) and [x] done, [ ] open, [^1], [sic], [1], [link][ref].\n"
            + "TODO: call. XXX marks. Sign here: ____ and ???.\n\n___\n\nLorem ipsum dolor. Write 3 [items here] please?? Not ??? \nTBDs and xTODO stay. [ref]: http://y\n"
        let found = AppController.holes.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
            .map { "\($0.range.location) " + (text as NSString).substring(with: $0.range) }
        #expect(found == ["5 [Name]", "32 [date]", "42 TBD", "127 TODO", "139 XXX", "161 ____", "170 ???", "181 Lorem ipsum", "208 [items here]", "234 ???"])
    }
}
