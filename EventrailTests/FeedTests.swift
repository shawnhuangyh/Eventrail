import Foundation
import Synchronization
import Testing
@testable import Eventrail

@MainActor
struct FeedTests {
    private nonisolated struct Row: Identifiable, Sendable {
        let id: Int
    }

    private struct Unreachable: LocalizedError {
        var errorDescription: String? { "Unreachable" }
    }

    /// A three-page listing of two rows a page, whose second page fails while
    /// `failing` says so.
    private nonisolated final class Listing: @unchecked Sendable {
        var failing = true

        func page(_ number: Int) throws -> EventernotePage<Row> {
            if number == 2, failing { throw Unreachable() }
            let rows = (1 ... 2).map { Row(id: (number - 1) * 2 + $0) }
            return EventernotePage(items: rows, total: 6, page: number, pageSize: 2)
        }
    }

    @Test func aFailedPageKeepsTheListingOpenForATryAgain() async {
        let listing = Listing()
        let feed = Feed<Row>()
        await feed.load { try listing.page($0) }
        await feed.loadMore()

        #expect(feed.items.map(\.id) == [1, 2])
        #expect(feed.hasMore)
        #expect(feed.moreFailure == "Unreachable")
        #expect(feed.failure == nil)

        listing.failing = false
        // A row scrolled back into view is not somebody asking again.
        await feed.loadMore()
        #expect(feed.items.count == 2)

        await feed.retryMore()
        #expect(feed.items.map(\.id) == [1, 2, 3, 4])
        #expect(feed.moreFailure == nil)
        #expect(feed.hasMore)
    }

    /// The reader scrolled to the end, then searched again: the page still on
    /// its way for the search before is let go when it lands, not added to
    /// the new search's rows.
    @Test func aPageLandingForTheListingBeforeIsLetGo() async {
        let (released, release) = AsyncStream<Void>.makeStream()
        let feed = Feed<Row>()
        await feed.load { page in
            if page == 2 { for await _ in released { break } }
            return EventernotePage(items: [Row(id: 100 + page)], total: 4, page: page, pageSize: 1)
        }
        let late = Task { await feed.loadMore() }
        while !feed.isLoadingMore { await Task.yield() }

        await feed.load { page in EventernotePage(items: [Row(id: 200 + page)], total: 4, page: page, pageSize: 1) }
        release.yield()
        release.finish()
        await late.value

        #expect(feed.items.map(\.id) == [201])
        #expect(feed.page == 1)
    }

    /// And while it is still on its way, the new search's own next page is
    /// asked for: the one before's does not hold it back, nor end it as it
    /// lands.
    @Test func aPageOnItsWayForTheListingBeforeHoldsNothingBack() async {
        let (released, release) = AsyncStream<Void>.makeStream()
        let feed = Feed<Row>()
        await feed.load { page in
            if page == 2 { for await _ in released { break } }
            return EventernotePage(items: [Row(id: 100 + page)], total: 4, page: page, pageSize: 1)
        }
        let late = Task { await feed.loadMore() }
        while !feed.isLoadingMore { await Task.yield() }

        await feed.load { page in EventernotePage(items: [Row(id: 200 + page)], total: 4, page: page, pageSize: 1) }
        #expect(!feed.isLoadingMore)
        await feed.loadMore()
        #expect(feed.items.map(\.id) == [201, 202])

        release.finish()
        await late.value
        #expect(feed.items.map(\.id) == [201, 202])
        #expect(!feed.isLoadingMore)
    }

    /// Put away mid-read, a feed is not left saying it is still reading.
    @Test func aClearedFeedIsNotLoading() async {
        let (released, release) = AsyncStream<Void>.makeStream()
        let feed = Feed<Row>()
        let late = Task {
            await feed.load { page in
                for await _ in released { break }
                return EventernotePage(items: [Row(id: page)], total: 1, page: page, pageSize: 1)
            }
        }
        while !feed.isLoading { await Task.yield() }
        feed.clear()
        #expect(!feed.isLoading)
        release.finish()
        await late.value
        #expect(feed.items.isEmpty)
    }

    /// Past the pages in front of what a filter wants, and read on from there.
    @Test func skippingGoesOnFromThePageFound() async {
        let listing = Listing()
        let feed = Feed<Row>()
        await feed.load { try listing.page($0) }
        await feed.skip { 3 }
        #expect(feed.items.map(\.id) == [5, 6])
        #expect(feed.page == 3)
        #expect(!feed.hasMore)
    }

    /// What is on screen stays, and is read on from.
    @Test func aPageSkippedToThatWillNotComeCostsNothingRead() async {
        let listing = Listing()
        let feed = Feed<Row>()
        await feed.load { try listing.page($0) }
        await feed.skip { 2 }
        await feed.skip { throw Unreachable() }
        #expect(feed.items.map(\.id) == [1, 2])
        #expect(feed.page == 1 && feed.hasMore)
        #expect(feed.failure == nil && feed.moreFailure == nil)
    }

    /// Refused while it looked, or on the page itself, the site is asked
    /// nothing more until the reader says so.
    @Test(arguments: [true, false]) func aRefusalWhileSkippingStopsTheReading(whileLooking: Bool) async {
        let refusal = EventernoteClient.Failure.http(429)
        let asked = Mutex(0)
        let feed = Feed<Row>()
        await feed.load { page in
            asked.withLock { $0 += 1 }
            if page > 1 { throw refusal }
            return EventernotePage(items: [Row(id: 1)], total: 4, page: 1, pageSize: 1)
        }
        await feed.skip {
            if whileLooking { throw refusal }
            return 3
        }
        #expect(feed.items.map(\.id) == [1])
        #expect(feed.moreFailure == refusal.localizedDescription)
        let before = asked.withLock { $0 }
        await feed.loadMore()
        #expect(asked.withLock { $0 } == before)
    }

    @Test func aNewLoadForgetsTheFailedPage() async {
        let listing = Listing()
        let feed = Feed<Row>()
        await feed.load { try listing.page($0) }
        await feed.loadMore()
        #expect(feed.moreFailure != nil)

        await feed.load { try listing.page($0) }
        #expect(feed.moreFailure == nil)
    }
}
