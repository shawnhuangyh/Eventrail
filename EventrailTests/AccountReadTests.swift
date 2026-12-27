import Foundation
import Testing
@testable import Eventrail

/// What a read of the linked account brings into the library: one the reader
/// asked for puts back what they took out, and one the app makes by itself
/// only adds — see ``EventStore/adopt(_:restoring:)``.
@MainActor
struct AccountReadTests {
    func store() -> EventStore {
        EventStore(database: LibraryDatabase(at: .memory, syncing: false), libraryFile: nil,
                   calendar: nil, venues: nil, pageReads: nil, editHistories: nil)
    }

    /// A store holding one event the reader added and then took out.
    func storeWithRemoval(of event: Event) -> EventStore {
        let store = store()
        store.toggleLibraryMembership(event)
        store.remove([event])
        return store
    }

    @Test func aReadByItselfLeavesOutAnEventTakenOutAndAddsANewOne() {
        let removed = Fixtures.event(id: "1", title: "Taken out")
        let marked = Fixtures.event(id: "2", title: "Marked since")
        let store = storeWithRemoval(of: removed)

        let added = store.adopt([removed, marked], restoring: false)

        #expect(added.map(\.id) == ["2"])
        #expect(!store.isInLibrary(removed))
        #expect(store.isInLibrary(marked))
    }

    @Test func aReadAskedForBringsBackAnEventTakenOut() {
        let removed = Fixtures.event(id: "1", title: "Taken out")
        let store = storeWithRemoval(of: removed)

        let added = store.adopt([removed], restoring: true)

        #expect(added.map(\.id) == ["1"])
        #expect(store.isInLibrary(removed))
    }

    /// The library holds what a read brought in as soon as it is taken in: a
    /// Refresh goes on to read its pages before anything is saved.
    @Test func whatAReadBringsIsInTheLibraryBeforeASave() {
        let store = store()
        store.toggleLibraryMembership(Fixtures.event(id: "1"))
        #expect(store.library.map(\.id) == ["1"])

        store.adopt([Fixtures.event(id: "2")], restoring: true)

        #expect(store.library.map(\.id) == ["1", "2"])
    }

    /// An event whose own page was never read goes by the account's list, so
    /// a later read of the list is what it says now.
    @Test func aLaterListingStandsOverAnEarlierOne() {
        let store = store()
        store.adopt([Fixtures.event(id: "1", title: "Old", venue: "Old Hall", date: Fixtures.day(fromToday: 30))],
                    restoring: true)
        let moved = Fixtures.event(id: "1", title: "New", venue: "New Hall", date: Fixtures.day(fromToday: 37))

        store.adopt([moved], restoring: true)

        let held = store.event(id: "1")
        #expect(held?.title == "New")
        #expect(held?.venue == "New Hall")
        #expect(held?.date == moved.date)
    }

    /// An event already kept is not counted as arriving again.
    @Test func anEventAlreadyKeptIsNotAddedAgain() {
        let store = store()
        let kept = Fixtures.event(id: "1")
        store.toggleLibraryMembership(kept)

        #expect(store.adopt([kept], restoring: false).isEmpty)
        #expect(store.isInLibrary(kept))
    }

    @Test func aReadByItselfLeavesSomebodyUnfollowedUnfollowed() {
        let store = store()
        let dropped = PerformerProfile(id: 1, name: "A", reading: nil, fanCount: nil, slug: "a")
        let favourited = PerformerProfile(id: 2, name: "B", reading: nil, fanCount: nil, slug: "b")
        store.toggleFollow(dropped)
        store.toggleFollow(dropped)

        let read = store.adoptFollows([dropped, favourited], restoring: false)

        #expect(read.added == 1)
        #expect(!store.isFollowing(dropped))
        #expect(store.isFollowing(favourited))
    }

    @Test func aReadAskedForFollowsSomebodyUnfollowedAgain() {
        let store = store()
        let dropped = PerformerProfile(id: 1, name: "A", reading: nil, fanCount: nil, slug: "a")
        store.toggleFollow(dropped)
        store.toggleFollow(dropped)

        #expect(store.adoptFollows([dropped], restoring: true).added == 1)
        #expect(store.isFollowing(dropped))
    }

    // MARK: - When the app reads the account by itself

    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test func anAccountNeverReadIsOwedARead() {
        #expect(EventStore.owesAccountRead(lastImported: nil, lastTried: nil, waitsOnCloud: false, at: now))
    }

    @Test func anAccountReadWithinTheWindowIsNotReadAgain() {
        let read = now.addingTimeInterval(-(Freshness.window - 60))
        #expect(!EventStore.owesAccountRead(lastImported: read, lastTried: nil, waitsOnCloud: false, at: now))
    }

    @Test func anAccountReadLongerAgoThanTheWindowIsReadAgain() {
        let read = now.addingTimeInterval(-(Freshness.window + 60))
        #expect(EventStore.owesAccountRead(lastImported: read, lastTried: nil, waitsOnCloud: false, at: now))
    }

    /// The date syncs, and one device's clock running ahead held off every
    /// device's reads until its time had come.
    @Test func anAccountReadAtATimeStillToComeIsReadAgain() {
        let read = now.addingTimeInterval(24 * 60 * 60)
        #expect(EventStore.owesAccountRead(lastImported: read, lastTried: nil, waitsOnCloud: false, at: now))
        // The date can outlive that read, so the read itself starts the window.
        let tried = now.addingTimeInterval(-(EventStore.accountRetryPatience + 60))
        #expect(!EventStore.owesAccountRead(lastImported: read, lastTried: tried, waitsOnCloud: false, at: now))
        let longAgo = now.addingTimeInterval(-(Freshness.window + 60))
        #expect(EventStore.owesAccountRead(lastImported: read, lastTried: longAgo, waitsOnCloud: false, at: now))
        #expect(EventStore.owesAccountRead(lastImported: nil, lastTried: read, waitsOnCloud: false, at: now))
        #expect(!Freshness.holds(read, at: now))
        #expect(Freshness.holds(now, at: now))
        #expect(!Freshness.holds(now.addingTimeInterval(-Freshness.window), at: now))
    }

    /// A read that did not get through is not tried again at once, so a phone
    /// offline is not told so on every return to the app.
    @Test func aReadTriedJustNowIsNotTriedAgainUntilThePatienceIsOut() {
        let tried = now.addingTimeInterval(-60)
        #expect(!EventStore.owesAccountRead(lastImported: nil, lastTried: tried, waitsOnCloud: false, at: now))
        let longAgo = now.addingTimeInterval(-(EventStore.accountRetryPatience + 60))
        #expect(EventStore.owesAccountRead(lastImported: nil, lastTried: longAgo, waitsOnCloud: false, at: now))
    }

    /// A device that syncs and has not yet heard from iCloud does not know
    /// what the reader took out on their others.
    @Test func aDeviceYetToHearFromICloudWaits() {
        #expect(!EventStore.owesAccountRead(lastImported: nil, lastTried: nil, waitsOnCloud: true, at: now))
    }

    /// Syncing, or about to — the account not yet checked — and nothing
    /// fetched: an import may still bring the reader's removals.
    @Test func aDeviceStillToHearFromICloudWaitsOnIt() {
        #expect(EventStore.awaitsFirstFetch(syncing: true, fetched: nil, status: nil))
        #expect(EventStore.awaitsFirstFetch(syncing: true, fetched: nil, status: .synced))
        #expect(EventStore.awaitsFirstFetch(syncing: true, fetched: nil, status: .offline))
        #expect(!EventStore.awaitsFirstFetch(syncing: true, fetched: now, status: nil))
        #expect(!EventStore.awaitsFirstFetch(syncing: false, fetched: nil, status: nil))
    }

    /// Where iCloud has said nothing will come — as on a simulator signed out
    /// of it, its switch on — waiting would be waiting for good.
    @Test func aDeviceICloudWillSendNothingDoesNotWaitOnIt() {
        #expect(!EventStore.awaitsFirstFetch(syncing: true, fetched: nil, status: .signedOut))
        #expect(!EventStore.awaitsFirstFetch(syncing: true, fetched: nil, status: .notConfigured))
        #expect(!EventStore.awaitsFirstFetch(syncing: true, fetched: nil, status: .accountChanged))
        #expect(!EventStore.awaitsFirstFetch(syncing: true, fetched: nil, status: .cloudDataDeleted))
        #expect(!EventStore.awaitsFirstFetch(syncing: true, fetched: nil, status: .failed("Refused")))
    }

    /// How long a device last fetched an hour ago still waits, so long after
    /// the app opened.
    func wait(_ seconds: TimeInterval, syncing: Bool = true, fetched: TimeInterval = -3600,
              status: LibraryDatabase.SyncStatus? = .synced) -> TimeInterval? {
        EventStore.importWait(syncing: syncing, fetched: now.addingTimeInterval(fetched), status: status,
                              opened: now, at: now.addingTimeInterval(seconds))
    }

    /// What another device wrote while the app was away is let in before the
    /// account's events are written over it, but not waited on for good.
    @Test func aReadByItselfGivesICloudAMomentEachTimeTheAppOpens() {
        let patience = EventStore.importPatience
        #expect(wait(0) == patience)
        #expect(wait(5, status: nil) == patience - 5)
        #expect(wait(5, status: .offline) == patience - 5)
        #expect(wait(patience) == nil)
        // An import since.
        #expect(wait(5, fetched: 3) == nil)
        // The clock set back.
        #expect(wait(-60) == nil)
    }

    @Test func aReadByItselfWaitsForNothingWhereNoImportWillCome() {
        #expect(wait(0, syncing: false) == nil)
        #expect(wait(0, status: .signedOut) == nil)
        #expect(wait(0, status: .failed("Refused")) == nil)
    }
}
