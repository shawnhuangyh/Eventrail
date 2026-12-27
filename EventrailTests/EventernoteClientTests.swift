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

    // MARK: - An exact name in a search

    /// Pages of a search as the site prints them, `size` rows to a page, and
    /// how many of them were read.
    private func search(_ rows: [String], size: Int = 2,
                        for name: String) async throws -> (found: String?, pages: Int) {
        var pages = 0
        let found = try await EventernoteClient.firstMatch(pace: .zero) { page in
            pages += 1
            let items = Array(rows.dropFirst((page - 1) * size).prefix(size))
            return EventernotePage(items: items, total: rows.count, page: page, pageSize: size)
        } where: { $0 == name }
        return (found, pages)
    }

    /// The site matches on part of a name, so the exact one can stand on a
    /// later page.
    @Test func anExactNameIsLookedForPastTheFirstPage() async throws {
        let rows = ["Hall A", "Hall B", "Hall C", "Hall", "Hall D"]
        #expect(try await search(rows, for: "Hall A") == ("Hall A", 1))
        #expect(try await search(rows, for: "Hall") == ("Hall", 2))
        #expect(try await search(rows, for: "Hal") == (nil, 3))
        #expect(try await search([], for: "Hall") == (nil, 1))
        // A search that runs on for ever is given up.
        let long = (0..<100).map { "Hall \($0)" }
        #expect(try await search(long, for: "Hall") == (nil, EventernoteClient.matchPageLimit))
    }
}
