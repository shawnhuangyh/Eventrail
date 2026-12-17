import Foundation
import Testing
@testable import Eventrail

struct EventernoteClientTests {
    /// A `+` left as it is in a query is read by the site as a space, so a
    /// name carrying one — +α/あるふぁきゅん。 — was searched for as another.
    @Test func aPlusInAQueryIsSentAsAPlus() throws {
        let url = try #require(EventernoteClient.url(at: "/actors/search", query: ["keyword": "+α/あるふぁきゅん。 A&B"]))
        let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery)
        #expect(query.hasPrefix("keyword=%2B"))
        #expect(!query.contains("+"))
        #expect(query.contains("A%26B"))
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
            == "+α/あるふぁきゅん。 A&B")
    }

    // MARK: - A hall's page across an import

    /// Counts the reads of a hall's page, failing the first `failures`.
    private actor Site {
        private(set) var reads = 0
        let failures: Int

        init(failing failures: Int) { self.failures = failures }

        func answer() throws {
            reads += 1
            if reads <= failures { throw URLError(.networkConnectionLost) }
        }
    }

    /// One dropped connection cost every event at the hall its address for
    /// the whole import; a hall that never answers is not asked for each.
    @Test(arguments: [(0, 1, 5), (1, 2, 4), (9, 2, 0)])
    func aHallsPageIsAskedForOnceMoreAfterAFailure(failures: Int, reads: Int, answered: Int) async {
        let site = Site(failing: failures)
        let pages = EventernoteClient.HallPages()
        var found = 0
        for _ in 0..<5 {
            let page = try? await pages.page(1) {
                try await site.answer()
                return EventernoteClient.HallPage(detail: "detail", address: "address")
            }
            if page != nil { found += 1 }
        }
        #expect(await site.reads == reads)
        #expect(found == answered)
    }
}
