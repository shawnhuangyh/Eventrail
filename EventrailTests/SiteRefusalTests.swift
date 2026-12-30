import Foundation
import Synchronization
import Testing
@testable import Eventrail

/// A read of the linked account stops where the site says it is asked too
/// often (429, 503), and only there. Nothing here reaches the network: every
/// request is answered by ``SiteStub``.
@MainActor
@Suite(.serialized)
struct SiteRefusalTests {
    nonisolated static let profile = #"<div class="profile_box"><h1 class="top">Reader</h1></div>"#

    /// A page of the account's history, of `total` events in all.
    nonisolated static func history(_ ids: [String], total: Int) -> String {
        let rows = ids.map { id in
            """
            <li class="clearfix"><a href="/events/\(id)">
              <div class="event"><p>Event \(id)</p></div>
              <div class="date"><p>2027-05-09(日)</p></div>
              <div class="place">Kアリーナ横浜</div>
            </a></li>
            """
        }
        return """
            <h2 class="gb_subtitle">参加イベント一覧(\(total))</h2>
            <div class="gb_listevent"><ul>\(rows.joined())</ul></div>
            """
    }

    /// A store linked to an account, reading through the stub. `places` where
    /// the events a read brings in are to have their pages read: none of them
    /// has an address, so Maps is asked nothing.
    func store(places: Bool = false) -> EventStore {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SiteStub.self]
        let store = EventStore(database: LibraryDatabase(at: .memory, syncing: false), libraryFile: nil,
                               calendar: nil, venues: places ? .shared : nil, pageReads: nil, editHistories: nil,
                               accountEvents: nil, readCopies: nil,
                               client: EventernoteClient(session: URLSession(configuration: configuration)))
        store.link(EventernoteProfile(handle: "reader", name: "Reader", bio: nil, eventCount: nil,
                                      favoritePerformers: [], avatarURL: nil))
        return store
    }

    @Test(arguments: [429, 503])
    func anAccountPageRefusedEndsTheRefresh(status: Int) async {
        let store = store()
        store.toggleLibraryMembership(Fixtures.event(id: "1"))
        SiteStub.answer { _ in (status, "") }

        await store.refresh()

        #expect(SiteStub.asked == ["/users/reader"])
        #expect(store.refreshFailure == EventernoteClient.Failure.http(status).localizedDescription)
    }

    @Test func aHistoryRefusedPartwayKeepsWhatArrivedAndReadsNoEventsPage() async {
        let store = store()
        SiteStub.answer { url in
            switch (url.path, url.query()?.contains("page=2")) {
            case ("/users/reader", _): (200, Self.profile)
            case ("/users/reader/events", false): (200, Self.history(["1", "2"], total: 879))
            default: (429, "")
            }
        }

        await store.refresh()

        #expect(SiteStub.asked == ["/users/reader", "/users/reader/events", "/users/reader/events"])
        #expect(Set(store.library.map(\.id)) == ["1", "2"])
        #expect(store.refreshFailure != nil)
    }

    /// Any other failure leaves the rest of the refresh worth making.
    @Test func aHistoryThatFailedStillReadsTheEventsPages() async {
        let store = store()
        store.toggleLibraryMembership(Fixtures.event(id: "1"))
        SiteStub.answer { $0.path == "/users/reader" ? (200, Self.profile) : (500, "") }

        await store.refresh()

        #expect(SiteStub.asked == ["/users/reader", "/users/reader/events", "/events/1"])
    }

    @Test func anArrivalsPageRefusedIsTheLastAsked() async {
        let store = store(places: true)
        SiteStub.answer { url in
            switch url.path {
            case "/users/reader": (200, Self.profile)
            case "/users/reader/events": (200, Self.history(["1", "2", "3"], total: 3))
            default: (429, "")
            }
        }

        await store.readAccountNow()
        await store.arrivalPlacement?.value

        #expect(store.library.count == 3)
        #expect(SiteStub.asked.count { $0.hasPrefix("/events/") } == 1)
    }

    /// One page that will not load is no reason to leave the others.
    @Test func anArrivalsPageThatFailedIsNotTheLastAsked() async {
        let store = store(places: true)
        SiteStub.answer { url in
            switch url.path {
            case "/users/reader": (200, Self.profile)
            case "/users/reader/events": (200, Self.history(["1", "2"], total: 2))
            default: (500, "")
            }
        }

        await store.readAccountNow()
        await store.arrivalPlacement?.value

        #expect(SiteStub.asked.count { $0.hasPrefix("/events/") } == 2)
    }

    /// An arrival's page, and the sheet opened on it while that is read.
    @Test func aPageAskedForTwiceAtOnceIsReadOnce() async {
        let store = store()
        let event = Fixtures.event(id: "1")
        store.toggleLibraryMembership(event)
        SiteStub.answer { _ in (500, "") }

        let arrival = Task { try? await store.loadDetail(for: event) }
        let sheet = Task { await store.reloadDetail(for: event) }
        _ = await (arrival.value, sheet.value)
        #expect(SiteStub.asked == ["/events/1"])

        // That one over, the next asks again.
        _ = await store.reloadDetail(for: event)
        #expect(SiteStub.asked == ["/events/1", "/events/1"])
    }
}

/// Stands in for the site: answers every request itself, and keeps the path of
/// each in the order they were made.
nonisolated final class SiteStub: URLProtocol, @unchecked Sendable {
    typealias Answer = @Sendable (URL) -> (status: Int, page: String)

    private static let state = Mutex<(asked: [String], answer: Answer)>(([], { _ in (404, "") }))

    static var asked: [String] { state.withLock { $0.asked } }

    /// Answers with `answer` from now on, nothing asked yet.
    static func answer(with answer: @escaping Answer) { state.withLock { $0 = ([], answer) } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let (status, page) = Self.state.withLock { state in
            state.asked.append(url.path)
            return state.answer(url)
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(page.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
