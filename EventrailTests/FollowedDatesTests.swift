import Foundation
import Testing
@testable import Eventrail

@MainActor
struct FollowedDatesTests {
    private let performer = PerformerProfile(id: 1, name: "A", reading: nil, fanCount: nil, slug: "a")

    /// Every hall in Japan unless a test says otherwise.
    private func dates(
        _ events: [Event], zone: @escaping (Event) -> TimeZone? = { _ in Event.publishedZone }
    ) -> FollowedDates {
        let followed = FollowedDates(dates: [performer.id: events])
        followed.hallZone = zone
        return followed
    }

    @Test func aHallNotKnownToBeInJapanStaysUntilItsDayIsOut() {
        let now = Date.now
        let abroad = Fixtures.event(id: "abroad", date: now, startsAt: now.addingTimeInterval(-3 * 3600),
                                    endsAt: now.addingTimeInterval(-60))
        let followed = dates([abroad], zone: { _ in nil })
        #expect(followed.events(for: [performer]).map(\.id) == ["abroad"])
        followed.dropFinished()
        #expect(followed.dates[performer.id]?.map(\.id) == ["abroad"])
    }

    /// Nothing else changes as an event ends, so the list has to be told to
    /// redraw then, or it sits on screen until something unrelated moves.
    @Test func aScreenReadingTheDatesRedrawsAsTheSoonestEnds() async throws {
        let now = Date.now
        let ending = Fixtures.event(id: "ending", date: now, startsAt: now.addingTimeInterval(-3600),
                                    endsAt: now.addingTimeInterval(0.5))
        let followed = dates([ending])
        let redrawn = AsyncStream<Void>.makeStream()
        withObservationTracking {
            #expect(followed.events(for: [performer]).map(\.id) == ["ending"])
        } onChange: {
            redrawn.continuation.yield()
        }
        let timeout = Task {
            try? await Task.sleep(for: .seconds(5))
            redrawn.continuation.finish()
        }
        var iterator = redrawn.stream.makeAsyncIterator()
        try #require(await iterator.next() != nil)
        timeout.cancel()
        #expect(followed.events(for: [performer]).isEmpty)
    }

    @Test func aHallAbroadIsJudgedAndShownOnItsOwnClock() throws {
        let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let now = Date.now
        // Read on Tokyo time, a finish an hour from now in Los Angeles looks
        // sixteen hours gone.
        let listed = Fixtures.event(id: "la", date: now.addingTimeInterval(-86400 / 2),
                                    startsAt: now.addingTimeInterval(-20 * 3600),
                                    endsAt: now.addingTimeInterval(-15 * 3600))
        let followed = dates([listed], zone: { _ in losAngeles })
        let shown = try #require(followed.events(for: [performer]).first)
        #expect(shown.timeZone == losAngeles)
        #expect(shown.endsAt == listed.published(in: losAngeles).endsAt)
        #expect(shown.endsAt! > now)
    }

    @Test func anAllNightShowIsNotOverBeforeItsDoorsOpen() {
        let now = Date.now
        // 開場 23:30 開演 00:30 終演 05:00, read before times were put in order:
        // start and end both on the morning of the day, doors that night.
        let allNight = Fixtures.event(id: "night", date: now,
                                      doorsOpen: now.addingTimeInterval(4 * 3600),
                                      startsAt: now.addingTimeInterval(-19 * 3600),
                                      endsAt: now.addingTimeInterval(-14 * 3600))
        #expect(dates([allNight]).events(for: [performer]).map(\.id) == ["night"])
    }

    @Test func anEndPastMidnightIsTheNextMorning() {
        let now = Date.now
        // Started an hour ago; its "00:30" end was read onto the same day,
        // before the start.
        let late = Fixtures.event(id: "late", date: now, startsAt: now.addingTimeInterval(-3600),
                                  endsAt: now.addingTimeInterval(-7200))
        #expect(dates([late]).events(for: [performer]).map(\.id) == ["late"])
    }

    @Test func anEventWhoseEndHasPassedIsGoneThoughItsDayIsNot() {
        let now = Date.now
        let over = Fixtures.event(id: "over", date: now, startsAt: now.addingTimeInterval(-3 * 3600),
                                  endsAt: now.addingTimeInterval(-60))
        let on = Fixtures.event(id: "on", date: now, startsAt: now.addingTimeInterval(-3600),
                                endsAt: now.addingTimeInterval(3600))
        // No end published: nothing says it is over before the day is.
        let open = Fixtures.event(id: "open", date: now, startsAt: now.addingTimeInterval(-3 * 3600))
        let followed = dates([over, on, open])
        #expect(followed.events(for: [performer]).map(\.id).sorted() == ["on", "open"])
        #expect(followed.count(for: performer) == 2)
    }
}

extension FollowedDatesTests {
    @Test func finishedEventsLeaveTheCacheItself() {
        let now = Date.now
        let over = Fixtures.event(id: "over", date: now, startsAt: now.addingTimeInterval(-3 * 3600),
                                  endsAt: now.addingTimeInterval(-60))
        let on = Fixtures.event(id: "on", date: now.addingTimeInterval(86400))
        let followed = dates([over, on])
        followed.dropFinished()
        #expect(followed.dates[performer.id]?.map(\.id) == ["on"])
    }
}

extension FollowedDatesTests {
    /// The filter sheet's counts: each performer's dates among what a search
    /// and a filter left of everyone's — what narrowing their listing alone
    /// would leave — and nothing yet for someone not read.
    @Test func aPerformerIsCountedAmongWhatTheFilterLeftOfEveryone() {
        let ahead = Date.now.addingTimeInterval(7 * 86400)
        let other = PerformerProfile(id: 2, name: "B", reading: nil, fanCount: nil, slug: "b")
        let unread = PerformerProfile(id: 3, name: "C", reading: nil, fanCount: nil, slug: "c")
        let tokyo = Fixtures.event(id: "tokyo", venue: "Tokyo Hall", date: ahead)
        let osaka = Fixtures.event(id: "osaka", venue: "Osaka Hall", date: ahead.addingTimeInterval(86400))
        let shared = Fixtures.event(id: "shared", venue: "Tokyo Dome", date: ahead.addingTimeInterval(2 * 86400))
        let followed = FollowedDates(dates: [performer.id: [tokyo, osaka, shared], other.id: [shared]])
        followed.hallZone = { _ in Event.publishedZone }

        let held = { (event: Event) in event.venue.hasPrefix("Tokyo") }
        let left = Set(followed.events(for: [performer, other]).filter(held).map(\.id))
        #expect(left == ["tokyo", "shared"])
        for followee in [performer, other] {
            let narrowed = followed.events(for: [followee]).count(where: held)
            #expect(followed.count(for: followee, among: left) == narrowed)
        }
        #expect(followed.count(for: unread, among: left) == nil)
    }

    /// What the pills at the head of Following say: each performer's dates
    /// among those left, the soonest of them, a date shared by two counted
    /// for both — none of them and not read yet told apart.
    @Test func eachPerformersPillSaysWhatTheyHaveAhead() {
        let ahead = Date.now.addingTimeInterval(7 * 86400)
        let other = PerformerProfile(id: 2, name: "B", reading: nil, fanCount: nil, slug: "b")
        let nothing = PerformerProfile(id: 3, name: "C", reading: nil, fanCount: nil, slug: "c")
        let unread = PerformerProfile(id: 4, name: "D", reading: nil, fanCount: nil, slug: "d")
        let first = Fixtures.event(id: "first", date: ahead)
        let shared = Fixtures.event(id: "shared", date: ahead.addingTimeInterval(86400))
        let last = Fixtures.event(id: "last", date: ahead.addingTimeInterval(2 * 86400))
        let followed = FollowedDates(dates: [performer.id: [first, shared, last], other.id: [shared], nothing.id: []])
        followed.hallZone = { _ in Event.publishedZone }
        let everyone = followed.events(for: [performer, other, nothing, unread])

        let all = followed.ahead(in: everyone) { $0.id == "last" }
        #expect(all[performer.id]?.count == 3)
        #expect(all[performer.id]?.next?.id == "first")
        #expect(all[performer.id]?.hasUnread == true)
        #expect(all[other.id]?.count == 1)
        #expect(all[other.id]?.next?.id == "shared")
        #expect(all[other.id]?.hasUnread == false)
        #expect(all[nothing.id]?.count == 0)
        #expect(all[nothing.id]?.next == nil)
        #expect(all[unread.id] == nil)

        let left = followed.ahead(in: everyone.filter { $0.id == "last" }) { _ in false }
        #expect(left[performer.id]?.next?.id == "last")
        #expect(left[other.id]?.count == 0)
    }
}

extension FollowedDatesTests {
    /// What is merged for the tab is kept between asks, and read again on a
    /// hall's clock as soon as that clock comes to be known.
    @Test func theDatesAreReadAgainOnceAHallsClockIsKnown() throws {
        let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let ahead = Date.now.addingTimeInterval(7 * 86400)
        let listed = Fixtures.event(id: "la", date: ahead, startsAt: ahead.addingTimeInterval(3600))
        var zone: TimeZone? = Event.publishedZone
        let followed = FollowedDates(dates: [performer.id: [listed]])
        followed.hallZone = { _ in zone }
        #expect(followed.events(for: [performer]).first?.timeZone == Event.publishedZone)
        #expect(followed.events(for: [performer]).first?.timeZone == Event.publishedZone)
        zone = losAngeles
        #expect(followed.events(for: [performer]).first?.timeZone == losAngeles)
    }

    /// Lists of performers asked for by turns — everyone for the tab's badge,
    /// everyone in another order for the tab, whoever is picked — are each
    /// merged as their own, and each read again on a hall's clock once known.
    @Test func listsAskedForByTurnsAreEachMergedAsTheirOwn() throws {
        let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let other = PerformerProfile(id: 2, name: "B", reading: nil, fanCount: nil, slug: "b")
        let ahead = Date.now.addingTimeInterval(7 * 86400)
        let mine = Fixtures.event(id: "mine", date: ahead, startsAt: ahead.addingTimeInterval(3600))
        let theirs = Fixtures.event(id: "theirs", date: ahead.addingTimeInterval(86400))
        let shared = Fixtures.event(id: "shared", date: ahead.addingTimeInterval(2 * 86400))
        var zone: TimeZone? = Event.publishedZone
        let followed = FollowedDates(dates: [performer.id: [mine, shared], other.id: [theirs, shared]])
        followed.hallZone = { $0.id == "mine" ? zone : Event.publishedZone }
        for _ in 0 ..< 2 {
            #expect(followed.events(for: [performer, other]).map(\.id) == ["mine", "theirs", "shared"])
            #expect(followed.events(for: [other, performer]).map(\.id) == ["mine", "theirs", "shared"])
            #expect(followed.events(for: [performer]).map(\.id) == ["mine", "shared"])
            #expect(followed.events(for: [other]).map(\.id) == ["theirs", "shared"])
        }
        zone = losAngeles
        #expect(followed.events(for: [other]).map(\.id) == ["theirs", "shared"])
        #expect(followed.events(for: [performer]).first?.timeZone == losAngeles)
        #expect(followed.events(for: [other, performer]).first?.timeZone == losAngeles)
    }

    /// Who is billed on a date follows the listings as they change.
    @Test func whoIsBilledFollowsTheListings() {
        let now = Date.now
        let other = PerformerProfile(id: 2, name: "B", reading: nil, fanCount: nil, slug: "b")
        let over = Fixtures.event(id: "over", date: now, startsAt: now.addingTimeInterval(-3 * 3600),
                                  endsAt: now.addingTimeInterval(-60))
        let on = Fixtures.event(id: "on", date: now.addingTimeInterval(86400))
        let followed = FollowedDates(dates: [performer.id: [over, on], other.id: [on]])
        followed.hallZone = { _ in Event.publishedZone }
        #expect(followed.billed(on: over, among: [performer, other]).map(\.id) == [performer.id])
        #expect(followed.billed(on: on, among: [performer, other]).map(\.id) == [performer.id, other.id])
        #expect(followed.billed(on: on, among: [other]).map(\.id) == [other.id])
        followed.dropFinished()
        #expect(followed.billed(on: over, among: [performer, other]).isEmpty)
        #expect(followed.events(for: [performer, other]).map(\.id) == ["on"])
    }

    /// A group stands for its members billed beside it, first, followed or
    /// not; billed without it, they are named themselves.
    @Test func aGroupIsNamedForItsMembersBilledBesideIt() {
        func profile(_ id: Int, _ name: String) -> PerformerProfile {
            PerformerProfile(id: id, name: name, reading: nil, fanCount: nil, slug: "\(id)")
        }
        let guest = profile(1, "A Guest"), rana = profile(2, "青木陽菜"), tomori = profile(3, "羊宮妃那")
        let mygo = profile(4, "MyGO!!!!!")
        let groups = PerformerGroups([PerformerGroupsTests.mygo])
        let ahead = Date.now.addingTimeInterval(7 * 86400)
        let live = Fixtures.event(id: "live", date: ahead, performers: ["MyGO!!!!!", "羊宮妃那", "青木陽菜"])
        let shared = Fixtures.event(id: "shared", date: ahead, performers: ["A Guest", "MyGO!!!!!", "羊宮妃那"])
        let solo = Fixtures.event(id: "solo", date: ahead, performers: ["羊宮妃那", "青木陽菜"])
        let followed = FollowedDates(dates: [guest.id: [shared], rana.id: [live, solo],
                                             tomori.id: [live, shared, solo], mygo.id: [live, shared]])
        let everyone = [guest, mygo, rana, tomori]
        #expect(followed.credited(on: live, among: everyone, groups: groups) == [.profile(mygo)])
        #expect(followed.credited(on: shared, among: everyone, groups: groups) == [.profile(mygo), .profile(guest)])
        #expect(followed.credited(on: solo, among: everyone, groups: groups) == [.profile(rana), .profile(tomori)])
        // The group not followed: named as billed, for whoever of it is.
        #expect(followed.credited(on: live, among: [rana, tomori], groups: groups) == [.billed(name: "MyGO!!!!!")])
        // Starred, before the groups, which keep their order among themselves.
        func order(_ profiles: [PerformerProfile], starred: Set<Int> = [], isArranged: Bool = false) -> FollowOrder {
            FollowOrder(profiles, starred: starred, isArranged: isArranged, groups: groups)
        }
        #expect(followed.credited(on: shared, among: everyone, groups: groups, order: order(everyone, starred: [1]))
            == [.profile(guest), .profile(mygo)])
        #expect(followed.credited(on: shared, among: everyone, groups: groups, order: order(everyone, starred: [1, 4]))
            == [.profile(mygo), .profile(guest)])
        // Arranged by hand, as arranged: the group with the first of its own.
        #expect(followed.credited(on: shared, among: everyone, groups: groups, order: order(everyone, isArranged: true))
            == [.profile(guest), .profile(mygo)])
        #expect(followed.credited(on: shared, among: everyone, groups: groups,
                                  order: order([tomori, guest, mygo, rana], isArranged: true))
            == [.profile(mygo), .profile(guest)])
        // Nobody said to be in a group: everyone by their own name.
        #expect(followed.credited(on: live, among: everyone, groups: .none).map(\.name)
            == ["MyGO!!!!!", "青木陽菜", "羊宮妃那"])
    }

    /// Not arranged, the pills stand starred first, then by next date, and
    /// whoever has none last.
    @Test func thePillsStandStarredFirstThenByNextDate() {
        func profile(_ id: Int) -> PerformerProfile {
            PerformerProfile(id: id, name: "\(id)", reading: nil, fanCount: nil, slug: "\(id)")
        }
        let soon = Fixtures.event(id: "soon", date: Date.now.addingTimeInterval(7 * 86400))
        let late = Fixtures.event(id: "late", date: Date.now.addingTimeInterval(30 * 86400))
        let followed = FollowedDates(dates: [1: [], 2: [late], 3: [soon], 4: [late]])
        followed.hallZone = { _ in Event.publishedZone }
        let performers = [1, 2, 3, 4].map(profile)
        let ahead = followed.ahead(in: followed.events(for: performers)) { _ in false }
        #expect(followed.pillOrder(of: performers, starred: [], ahead: ahead).map(\.id) == [3, 2, 4, 1])
        #expect(followed.pillOrder(of: performers, starred: [1, 4], ahead: ahead).map(\.id) == [4, 1, 3, 2])
    }
}

extension FollowedDatesTests {
    /// Where something counts what moves a clock, the rows are asked theirs
    /// again only as it counts on.
    @Test func noRowIsAskedItsClockAgainUntilOneMayHaveMoved() throws {
        let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let ahead = Date.now.addingTimeInterval(7 * 86400)
        let listed = Fixtures.event(id: "la", date: ahead, startsAt: ahead.addingTimeInterval(3600))
        var zone: TimeZone? = Event.publishedZone
        var revision = 0
        var asked = 0
        let followed = FollowedDates(dates: [performer.id: [listed]])
        followed.hallZone = { _ in asked += 1; return zone }
        followed.clocksRevision = { revision }
        #expect(followed.events(for: [performer]).first?.timeZone == Event.publishedZone)
        let once = asked
        _ = followed.events(for: [performer])
        _ = followed.events(for: [performer])
        #expect(asked == once)

        // Counted on for a hall elsewhere: asked again, once.
        revision += 1
        _ = followed.events(for: [performer])
        #expect(asked > once)
        let again = asked
        _ = followed.events(for: [performer])
        #expect(asked == again)

        zone = losAngeles
        revision += 1
        #expect(followed.events(for: [performer]).first?.timeZone == losAngeles)
    }

    /// The unread are kept with the dates, until a mark or a listing moves.
    @Test func theUnreadFollowTheMarksAndTheListings() {
        let store = EventStore(database: LibraryDatabase(at: .memory, syncing: false), libraryFile: nil,
                               calendar: nil, venues: nil, pageReads: nil, editHistories: nil, readCopies: nil)
        let ahead = Date.now.addingTimeInterval(7 * 86400)
        let one = Fixtures.event(id: "one", date: ahead)
        let two = Fixtures.event(id: "two", date: ahead)
        let followed = dates([one, two])
        func unread() -> Set<Event.ID> { followed.unread(for: [performer], in: store) }
        #expect(unread() == ["one", "two"])
        store.markRead([one], read: true)
        #expect(unread() == ["two"])
        // A write that is not a mark's leaves them as they are.
        store.setTracking(Tracking(seat: "A1"), for: two)
        #expect(unread() == ["two"])
        store.markRead([one], read: false)
        #expect(unread() == ["one", "two"])
        for event in followed.events(for: [performer]) {
            #expect(unread().contains(event.id) == store.isUnread(event))
        }
    }
}

extension FollowedDatesTests {
    @Test func whatWasKeptIsThereOnceItsReadIsWaitedFor() throws {
        let url = URL.temporaryDirectory.appending(path: "followed-\(UUID().uuidString).json")
        let coming = Fixtures.event(id: "coming", date: .now.addingTimeInterval(7 * 86400))
        let over = Fixtures.event(id: "over", date: .now.addingTimeInterval(-7 * 86400))
        let read = Date(timeIntervalSince1970: 1_800_000_000)
        try JSONEncoder().encode(FollowedDates.Cache(dates: [1: [over, coming], 2: []], readAt: [1: read]))
            .write(to: url)
        let kept = FollowedDates.KeptRead(at: url).finished()
        #expect(kept.dates[1] == [coming])
        #expect(kept.dates[2] == [])
        #expect(kept.readAt == [1: read])
    }

    @Test func aFileThatIsNotThereOrCannotBeReadIsNothingKept() throws {
        let url = URL.temporaryDirectory.appending(path: "followed-\(UUID().uuidString).json")
        #expect(FollowedDates.KeptRead(at: url).finished().dates.isEmpty)
        try Data("{\"dates\":".utf8).write(to: url)
        #expect(FollowedDates.KeptRead(at: url).finished().dates.isEmpty)
    }
}

extension FollowedDatesTests {
    /// A star or a drag puts the same performers in another order, and reads
    /// no listing again.
    @Test func onlyWhoIsFollowedReadsTheListingsAgain() {
        let other = PerformerProfile(id: 2, name: "B", reading: nil, fanCount: nil, slug: "b")
        let followed = dates([])
        #expect(followed.loadKey(for: [performer, other]) == followed.loadKey(for: [other, performer]))
        #expect(followed.loadKey(for: [performer]) != followed.loadKey(for: [performer, other]))
    }
}
