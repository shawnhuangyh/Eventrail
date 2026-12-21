import Foundation
import SwiftData
import Testing
@testable import Eventrail

/// What the reader decides about an event goes into its entry, and the events
/// the screens list must never be kept past a write to them.
@MainActor
struct EventStoreEventsTests {
    func store() -> EventStore {
        EventStore(database: LibraryDatabase(at: .memory, syncing: false), libraryFile: nil,
                   calendar: nil, venues: nil, pageReads: nil, editHistories: nil, readCopies: nil)
    }

    func entries(in store: EventStore) throws -> [LibraryEntry] {
        try store.database.context.fetch(FetchDescriptor<LibraryEntry>())
    }

    /// What a preview is handed is listed from the start: the lists are made
    /// as the empty store is read, before any of it is written.
    @Test func aStoreHandedALibraryListsIt() {
        let store = EventStore.preview
        #expect(Set(store.library.map(\.id)) == Set(PreviewData.events.map(\.id)))
        #expect(Set(store.followedProfiles.map(\.id)) == Set(PreviewData.performers.map(\.id)))
        for event in PreviewData.events {
            #expect(store.tracking(for: event).note == PreviewData.tracking[event.id]?.note ?? "")
        }
    }

    @Test func aWriteToAnEventIsReadOnTheNextAsk() {
        let store = store()
        // Read from its own page, so a later copy's answers are taken over it.
        store.toggleLibraryMembership(Fixtures.event(id: "1", title: "Before", isDetailed: true))
        store.toggleLibraryMembership(Fixtures.event(id: "2", title: "Beside"))
        #expect(store.library.map(\.title) == ["Before", "Beside"])

        store.setTracking(Tracking(note: "front row"), for: Fixtures.event(id: "1", title: "After", isDetailed: true))
        #expect(store.event(id: "1")?.title == "After")
        #expect(store.library.map(\.title) == ["After", "Beside"])
    }

    /// A ticket saved from a sheet holding an older read of the page leaves
    /// the newer read standing: the sheet's copy is folded under the row, not
    /// over it.
    @Test func anOlderReadHandedInDoesNotPutTheOlderTimesBack() {
        let store = store()
        var newer = Fixtures.event(id: "1", startsAt: Fixtures.date(2027, 5, 9, 19), isDetailed: true, detailFormat: 3)
        newer.readAt = Fixtures.date(2027, 5, 2)
        var older = Fixtures.event(id: "1", startsAt: Fixtures.date(2027, 5, 9, 18), isDetailed: true, detailFormat: 3)
        older.readAt = Fixtures.date(2027, 5, 1)
        store.toggleLibraryMembership(newer)

        store.setTracking(Tracking(note: "front row"), for: older)
        #expect(store.event(id: "1")?.startsAt == Fixtures.date(2027, 5, 9, 19))
        #expect(store.event(id: "1")?.readAt == Fixtures.date(2027, 5, 2))
        #expect(store.tracking(for: newer).note == "front row")
    }

    /// The library the calendar, the watch and the reminders read is the same
    /// kept copies a screen's list is, and follows a write at once.
    @Test func theUpcomingFollowAWriteAtOnce() {
        let store = store()
        let event = Fixtures.event(id: "1", title: "Before", date: Fixtures.day(fromToday: 10), isDetailed: true)
        store.toggleLibraryMembership(event)
        #expect(store.upcoming.map(\.title) == ["Before"])
        store.setTracking(Tracking(note: "front row"),
                          for: Fixtures.event(id: "1", title: "After", date: Fixtures.day(fromToday: 10), isDetailed: true))
        #expect(store.upcoming.map(\.title) == ["After"])
        store.remove([event])
        #expect(store.upcoming.isEmpty)
    }

    /// The calendar mirror takes out the entries of what the reader took out
    /// of the library, here or on another device, and nothing else: not an
    /// event only hearted, not one still kept, and not one this device never
    /// held — see ``CalendarSync/goes(_:library:departed:)``.
    @Test func onlyAnEventTakenOutHasDeparted() {
        let store = store()
        let removed = Fixtures.event(id: "1")
        let kept = Fixtures.event(id: "2")
        let hearted = Fixtures.event(id: "3")
        store.toggleLibraryMembership(removed)
        store.toggleLibraryMembership(kept)
        store.remove([removed])
        store.toggleFavorite(hearted)
        #expect(store.departedEvents == ["1"])

        // Delete All answers every part of every entry, the heart's too.
        store.removeAllEvents()
        #expect(store.departedEvents == ["1", "2", "3"])
    }

    /// A page read again for an event taken out of the library is held beside
    /// the copy its entry still carries, and is the one to draw.
    @Test func anEventTakenOutIsDrawnAsLastRead() throws {
        let store = store()
        let entry = LibraryEntry(eventID: "7")
        store.database.context.insert(entry)
        entry.inLibrary = false
        entry.modified = .now
        entry.kept = Fixtures.event(id: "7", title: "As it was")
        try store.database.context.save()
        store.database.onRemoteChanges?()
        #expect(store.event(id: "7")?.title == "As it was")

        store.apply(Fixtures.event(id: "7", title: "As its page says", isDetailed: true), asked: .now)
        #expect(store.event(id: "7")?.title == "As its page says")
        #expect(store.library.isEmpty)
    }

    @Test func anEventTakenOutIsNotListed() {
        let store = store()
        let event = Fixtures.event(id: "1")
        store.toggleLibraryMembership(event)
        #expect(store.library.map(\.id) == ["1"])

        store.toggleLibraryMembership(event)
        #expect(store.library.isEmpty)
    }

    /// CloudKit sends an entry and the facts beside it as two records, in
    /// whichever order it likes. An entry whose facts have not arrived was
    /// left off My Events while every other screen said it was kept.
    @Test func anEntryWhoseFactsHaveNotArrivedIsStillListed() throws {
        let store = store()
        let entry = LibraryEntry(eventID: "7")
        store.database.context.insert(entry)
        entry.inLibrary = true
        entry.modified = .now
        entry.kept = Fixtures.event(id: "7", title: "Arrived first")
        try store.database.context.save()

        // What an import from iCloud landing tells the store.
        store.database.onRemoteChanges?()

        #expect(store.library.map(\.title) == ["Arrived first"])
    }

    /// A page read while the facts are still on their way is the event's facts
    /// from then on: held as a search result is, it stood behind the entry's
    /// own copy, never shown and never saved.
    @Test func aPageReadForAnEntryWithoutFactsIsShownAndKept() throws {
        let store = store()
        let entry = LibraryEntry(eventID: "7")
        store.database.context.insert(entry)
        entry.inLibrary = true
        entry.modified = .now
        entry.kept = Fixtures.event(id: "7", title: "Arrived first")
        try store.database.context.save()
        store.database.onRemoteChanges?()

        var read = Fixtures.event(id: "7", title: "Arrived first", startsAt: Fixtures.date(2027, 5, 9, 18),
                                  summary: "概要", isDetailed: true)
        read.readAt = .now
        store.apply(read, asked: .now)
        #expect(store.event(id: "7")?.summary == "概要")
        // Listed so from the next write on, which every reader of a page makes.
        store.toggleLibraryMembership(Fixtures.event(id: "8"))
        #expect(store.library.first { $0.id == "7" }?.startsAt == Fixtures.date(2027, 5, 9, 18))
        let rows = try store.database.context.fetch(FetchDescriptor<LibraryEvent>())
        #expect(rows.first { $0.eventID == "7" }?.facts?.summary == "概要")
    }

    /// A listing hands in every row it has read each time a page arrives: one
    /// already opened keeps what its page said.
    @Test func aListingsRowLeavesAPageAlreadyReadStanding() {
        let store = store()
        let row = Fixtures.event(id: "7", title: "Found in Search")
        store.remember([row])
        store.apply(Fixtures.event(id: "7", title: "Found in Search", startsAt: Fixtures.date(2027, 5, 9, 18),
                                   summary: "概要", isDetailed: true), asked: .now)

        store.remember([row, Fixtures.event(id: "8", title: "The next page's")])
        #expect(store.event(id: "7")?.summary == "概要")
        #expect(store.event(id: "7")?.startsAt == Fixtures.date(2027, 5, 9, 18))
        #expect(store.event(id: "8")?.title == "The next page's")
        #expect(store.library.isEmpty)

        // Moved to another day since, the page's times are that day's no more.
        let moved = Fixtures.event(id: "7", title: "Found in Search", date: Fixtures.date(2027, 6, 1))
        store.remember([moved])
        #expect(store.event(id: "7") == moved)
    }

    /// Between an import and its fold, two entries for one event list it once,
    /// as the one written last says.
    @Test func twoEntriesForOneEventAnswerAsTheNewerSays() throws {
        let store = store()
        let context = store.database.context
        for (inLibrary, ago) in [(true, 60.0), (false, 1.0)] {
            let entry = LibraryEntry(eventID: "1")
            context.insert(entry)
            entry.inLibrary = inLibrary
            entry.modified = .now.addingTimeInterval(-ago)
            entry.kept = Fixtures.event(id: "1")
        }
        try context.save()
        // What an import from iCloud landing tells the store.
        store.database.onRemoteChanges?()

        #expect(store.library.isEmpty)
        #expect(!store.isInLibrary(Fixtures.event(id: "1")))

        // And the fold after it keeps that one.
        try LibraryDatabase.deduplicate(in: context)
        #expect(try entries(in: store).map(\.inLibrary) == [false])
    }

    /// An event added on a device the entry holding its note had not reached
    /// yet: once that entry lands and the two are folded, the note, the ticket
    /// and the heart are all still there.
    @Test func anEventAddedBeforeItsNoteArrivedKeepsTheNote() throws {
        let store = store()
        let event = Fixtures.event(id: "1")
        store.toggleLibraryMembership(event)
        store.saveNow()
        let context = store.database.context
        // From a build that dated only the whole entry, written an hour ago.
        let arrived = LibraryEntry(eventID: "1")
        context.insert(arrived)
        arrived.give(LibraryEntry.Answers(inLibrary: true, isFavorite: true,
                                          tracking: Tracking(note: "front row")),
                     dated: [:])
        arrived.ticket = TicketStatus.purchased.rawValue
        arrived.modified = Date.now.addingTimeInterval(-3600).toTheMillisecond
        try context.save()

        // What an import from iCloud landing does.
        try LibraryDatabase.settle(in: context)
        store.database.onRemoteChanges?()

        #expect(try entries(in: store).count == 1)
        #expect(store.isInLibrary(event))
        #expect(store.isFavorite(event))
        #expect(store.tracking(for: event).note == "front row")
        // Marked bought by that build, the ticket reads as a won entry.
        #expect(store.tracking(for: event).hasTicket)
    }

    /// A change to the lotteries alone goes to their rows and leaves the
    /// entry as it was, so it cannot carry an older note back over another
    /// device's.
    @Test func aLotteryChangeAloneLeavesTheEntryAlone() throws {
        let store = store()
        let event = Fixtures.event(id: "1")
        store.toggleLibraryMembership(event)
        var record = store.tracking(for: event)
        record.note = "front row"
        store.setTracking(record, for: event)
        store.saveNow()
        let entry = try #require(try entries(in: store).first)
        let written = entry.modified

        record = store.tracking(for: event)
        record.lotteries.append(LotteryEntry(round: "最速先行抽選", applications: 2))
        store.setTracking(record, for: event)
        store.saveNow()
        #expect(entry.modified == written)
        #expect(store.tracking(for: event).lotteries.map(\.applications) == [2])
        #expect(store.tracking(for: event).note == "front row")
        #expect(try store.database.context.fetch(FetchDescriptor<LibraryLottery>()).count == 1)
    }

    /// A removal takes the rounds out with everything else written on the
    /// event, as rows that say so.
    @Test func aRemovalTakesTheRoundsOut() throws {
        let store = store()
        let event = Fixtures.event(id: "1")
        store.toggleLibraryMembership(event)
        var record = store.tracking(for: event)
        record.lotteries = [LotteryEntry(round: "最速先行抽選", applications: 2)]
        store.setTracking(record, for: event)

        store.remove(CollectionOfOne(event))
        #expect(store.tracking(for: event).lotteries.isEmpty)
        let rows = try store.database.context.fetch(FetchDescriptor<LibraryLottery>())
        #expect(rows.count == 1)
        let removed = rows.allSatisfy { $0.isRemoved }
        #expect(removed)
    }

    /// Only the part given is dated: adding an event says nothing about its
    /// heart or its note.
    @Test func aWriteDatesOnlyThePartItGives() throws {
        let store = store()
        let event = Fixtures.event(id: "1")
        store.toggleLibraryMembership(event)
        let entry = try #require(try entries(in: store).first)
        #expect(entry.changed(.inLibrary) > .distantPast)
        #expect(entry.changed(.favorite) == .distantPast)
        #expect(entry.changed(.tracking) == .distantPast)
    }

    /// An entry is only sent with an answer somebody gave: the same answer
    /// again is not a write.
    @Test func theSameAnswerAgainWritesNothing() throws {
        let store = store()
        let event = Fixtures.event(id: "1")
        store.setTracking(Tracking(note: "front row"), for: event)
        store.saveNow()
        let entry = try #require(try entries(in: store).first)
        let written = entry.modified

        store.setTracking(Tracking(note: "front row"), for: event)
        #expect(!entry.hasChanges)
        #expect(entry.modified == written)
        // And an event nobody said anything about has no entry at all.
        store.setTracking(Tracking(), for: Fixtures.event(id: "2"))
        #expect(try entries(in: store).map(\.eventID) == ["1"])
    }

    /// A read is a record apart from the event: marking one writes neither
    /// the reader's entry nor the event's facts.
    @Test func markingADateReadWritesOnlyTheMark() throws {
        let store = store()
        let event = Fixtures.event(id: "1", date: Date.now.addingTimeInterval(7 * 24 * 60 * 60))
        store.toggleLibraryMembership(event)
        store.saveNow()
        let context = store.database.context
        let entry = try #require(try entries(in: store).first)
        let row = try #require(try context.fetch(FetchDescriptor<LibraryEvent>()).first)

        store.markRead([event], read: true)
        #expect(!store.isUnread(event))
        #expect(!entry.hasChanges)
        #expect(!row.hasChanges)
        #expect(context.insertedModelsArray.contains { $0 is FollowingReadMark })
        store.saveNow()
        #expect(try context.fetchCount(FetchDescriptor<FollowingReadMark>()) == 1)
    }

    /// What a row says of itself is kept between asks, and follows its mark
    /// and its copy as either moves.
    @Test func aRowsUnreadStateFollowsItsMarkAndItsCopy() {
        let store = store()
        let event = Fixtures.event(id: "1", date: Fixtures.day(fromToday: 7))
        #expect(store.unread(event) == .new)
        #expect(store.unread(event) == .new)
        store.markRead([event], read: true)
        #expect(store.unread(event) == nil)
        let renamed = Fixtures.event(id: "1", title: "Renamed", date: Fixtures.day(fromToday: 7))
        #expect(store.unread(renamed) == .updated(nil))
        #expect(store.unread(event) == nil)
        store.markRead([event], read: false)
        #expect(store.unread(event) == .new)
    }

    /// The events kept on one event's day, from the library as it stands
    /// after each write.
    @Test func theSameDayIsReadFromTheLibraryAsItStands() {
        let store = store()
        let one = Fixtures.event(id: "1", date: Fixtures.day(fromToday: 7))
        let other = Fixtures.event(id: "2", date: Fixtures.day(fromToday: 7))
        let later = Fixtures.event(id: "3", date: Fixtures.day(fromToday: 8))
        for event in [one, other, later] { store.toggleLibraryMembership(event) }
        #expect(Set(store.upcoming(onDayOf: one).map(\.id)) == ["1", "2"])
        store.remove([other])
        #expect(store.upcoming(onDayOf: one).map(\.id) == ["1"])
    }

    /// Taken out, an event keeps its facts: a row emptied on one device lands
    /// empty on every other, and an entry arriving there has nothing to show.
    @Test func anEventTakenOutKeepsItsFacts() throws {
        let store = store()
        let event = Fixtures.event(id: "1")
        store.toggleLibraryMembership(event)
        store.toggleLibraryMembership(event)
        store.saveNow()
        let context = store.database.context
        #expect(try context.fetch(FetchDescriptor<LibraryEvent>()).map(\.facts?.id) == ["1"])
        let entry = try #require(try entries(in: store).first)
        #expect(entry.inLibrary == false)
        #expect(entry.modified > .distantPast)
    }

    /// Taken out, an event takes what was written on it along — its
    /// lotteries, its ticket and its note — so adding it back starts clean.
    @Test func aRemovalEmptiesTheRecord() throws {
        let store = store()
        let event = Fixtures.event(id: "1")
        store.toggleLibraryMembership(event)
        store.toggleFavorite(event)
        store.setTracking(Tracking(seat: "A1", cost: 9900, lotteries: [LotteryEntry(result: .won(nil))],
                                   note: "front row"), for: event)
        store.remove([event])
        #expect(!store.isInLibrary(event))
        #expect(store.tracking(for: event).isEmpty)
        // The heart is a separate answer.
        #expect(store.isFavorite(event))
    }

    /// The sheet's own button is a removal like the trash.
    @Test func theToggleEmptiesTheRecordToo() throws {
        let store = store()
        let event = Fixtures.event(id: "1")
        store.toggleLibraryMembership(event)
        store.setTracking(Tracking(note: "front row"), for: event)
        store.toggleLibraryMembership(event)
        #expect(!store.isInLibrary(event))
        #expect(store.tracking(for: event).isEmpty)
    }

    /// Only a ticket says the reader went: a kept event whose day is over
    /// is not attended until a round won or got is written on it.
    @Test func attendedIsATicketAndTheDayOver() {
        let store = store()
        let past = Fixtures.event(id: "1", date: Fixtures.date(2025, 6, 1))
        let ahead = Fixtures.event(id: "2", date: Fixtures.date(2099, 6, 1))
        store.toggleLibraryMembership(past)
        store.toggleLibraryMembership(ahead)
        #expect(!store.hasAttended(past))
        #expect(store.status(for: past) == .unticketed)
        #expect(store.status(for: ahead) == .planned)

        let won = Tracking(lotteries: [LotteryEntry(applications: 2, result: .won(nil))])
        store.setTracking(won, for: past)
        store.setTracking(won, for: ahead)
        #expect(store.hasAttended(past))
        #expect(store.status(for: past) == .attended)
        #expect(!store.hasAttended(ahead))
        #expect(store.status(for: ahead) == .ticketed)

        // A lottery lost is no ticket, past or not.
        store.setTracking(Tracking(lotteries: [LotteryEntry(result: .lost)]), for: past)
        #expect(!store.hasAttended(past))
        #expect(store.status(for: past) == .unticketed)
    }

    /// Its songs are counted from a playlist in Apple Music alone, and only
    /// where the reader went: a page kept as its set list leaves it lacking.
    @Test func anEventAttendedLacksAPlaylistUntilOneIsKept() {
        let store = store()
        let went = Fixtures.event(id: "1", date: Fixtures.date(2025, 6, 1))
        let missed = Fixtures.event(id: "2", date: Fixtures.date(2025, 6, 2))
        let ahead = Fixtures.event(id: "3", date: Fixtures.date(2099, 6, 1))
        for event in [went, missed, ahead] { store.toggleLibraryMembership(event) }
        let won = Tracking(lotteries: [LotteryEntry(applications: 2, result: .won(nil))])
        store.setTracking(won, for: went)
        store.setTracking(won, for: ahead)
        #expect(store.lacksPlaylist(went))
        #expect(!store.lacksPlaylist(missed))
        #expect(!store.lacksPlaylist(ahead))

        var kept = won
        kept.setLists = [SetList(link: URL(string: "https://example.com/setlist")!, added: .now)]
        store.setTracking(kept, for: went)
        #expect(!store.keepsPlaylist(for: went))
        #expect(store.lacksPlaylist(went))

        kept.setLists.append(SetList(link: URL(string: "https://music.apple.com/jp/playlist/live/pl.u-8aAVZ3ACv3dkQX")!,
                                     added: .now))
        store.setTracking(kept, for: went)
        #expect(store.keepsPlaylist(for: went))
        #expect(!store.lacksPlaylist(went))
    }

    /// Nobody kept it and nobody holds a ticket: nothing to say, however its
    /// date reads.
    @Test func aPastEventNobodyKeptIsUntracked() {
        let store = store()
        #expect(store.status(for: Fixtures.event(id: "1", date: Fixtures.date(2025, 6, 1))) == .untracked)
    }

    /// A run of past events marked at once: each without a ticket gains one,
    /// and one already won keeps its own record as it was.
    @Test func recordingTicketsLeavesOnesAlreadyHeld() {
        let store = store()
        let first = Fixtures.event(id: "1", date: Fixtures.date(2025, 6, 1))
        let second = Fixtures.event(id: "2", date: Fixtures.date(2025, 7, 1))
        store.toggleLibraryMembership(first)
        store.toggleLibraryMembership(second)
        let won = Tracking(lotteries: [LotteryEntry(round: "最速先行抽選", applications: 2, result: .won(nil))])
        store.setTracking(won, for: second)

        store.recordTickets(for: [first, second])
        #expect(store.hasAttended(first))
        #expect(store.tracking(for: first).lotteries == [LotteryEntry.ticketHeld])
        #expect(store.tracking(for: second).lotteries == won.lotteries)
    }

    /// What My Events offers to go through: past, kept, no ticket, and
    /// arrived since the last pass — not before it, and not once ticketed.
    @Test func eventsAwaitTicketsOnlySinceTheLastPass() {
        let store = store()
        let past = Fixtures.event(id: "1", date: Fixtures.date(2025, 6, 1))
        let ahead = Fixtures.event(id: "2", date: Fixtures.date(2099, 6, 1))
        let before = Date.now.addingTimeInterval(-60)
        store.toggleLibraryMembership(past)
        store.toggleLibraryMembership(ahead)

        #expect(store.awaitingTickets([past, ahead], since: before).map(\.id) == ["1"])
        #expect(store.awaitingTickets([past, ahead], since: .now.addingTimeInterval(60)).isEmpty)

        store.recordTickets(for: [past])
        #expect(store.awaitingTickets([past, ahead], since: before).isEmpty)
    }

    /// An event taken out and kept again has arrived again, and is offered
    /// from then.
    @Test func anEventKeptAgainAwaitsATicketFromThen() async throws {
        let store = store()
        let past = Fixtures.event(id: "1", date: Fixtures.date(2025, 6, 1))
        store.toggleLibraryMembership(past)
        try await Task.sleep(for: .milliseconds(20))
        let between = Date.now
        #expect(store.awaitingTickets([past], since: between).isEmpty)
        try await Task.sleep(for: .milliseconds(20))
        store.toggleLibraryMembership(past)
        store.toggleLibraryMembership(past)
        #expect(store.awaitingTickets([past], since: between).map(\.id) == ["1"])
    }

    /// The library and the performers followed, as the root and Spotlight
    /// read them, follow a write at once.
    @Test func theLibraryAndTheFollowedFollowAWriteAtOnce() {
        let store = store()
        let performer = PerformerProfile(id: 1, name: "A", reading: nil, fanCount: nil, slug: "a")
        #expect(store.library.isEmpty)
        #expect(store.followedProfiles.isEmpty)
        store.toggleLibraryMembership(Fixtures.event(id: "1"))
        store.toggleFollow(performer)
        #expect(store.library.map(\.id) == ["1"])
        #expect(store.followedProfiles.map(\.id) == [1])
        store.remove([Fixtures.event(id: "1")])
        store.toggleFollow(performer)
        #expect(store.library.isEmpty)
        #expect(store.followedProfiles.isEmpty)
    }

    /// A starred performer is listed first, and the rest by name; the star
    /// goes with the follow, and nobody unfollowed takes one.
    @Test func aStarredPerformerIsListedFirst() {
        let store = store()
        let performers = [(1, "A"), (2, "B"), (3, "C")].map {
            PerformerProfile(id: $0.0, name: $0.1, reading: nil, fanCount: nil, slug: $0.1)
        }
        store.toggleStar(performers[1])
        #expect(!store.isStarred(performers[1]))
        for performer in performers { store.toggleFollow(performer) }
        #expect(store.followedProfiles.map(\.id) == [1, 2, 3])

        store.toggleStar(performers[2])
        #expect(store.isStarred(performers[2]))
        #expect(store.followedProfiles.map(\.id) == [3, 1, 2])
        store.toggleStar(performers[1])
        #expect(store.followedProfiles.map(\.id) == [2, 3, 1])
        // A group stands for its members on a row, so it comes first with them.
        store.setMembers(["B"], of: "Band")
        #expect(store.followOrder.starred == ["B", "C", "Band"])

        store.toggleStar(performers[1])
        #expect(store.followedProfiles.map(\.id) == [3, 1, 2])
        store.toggleFollow(performers[2])
        store.toggleFollow(performers[2])
        #expect(!store.isStarred(performers[2]))
        #expect(store.followedProfiles.map(\.id) == [1, 2, 3])
    }

    /// The reader's order holds in each half, and the starred come first
    /// whatever it says; a star moves a performer between them, and somebody
    /// followed since stands last.
    @Test func theFollowedStandAsArrangedBehindTheStarred() {
        let store = store()
        let performers = [(1, "A"), (2, "B"), (3, "C"), (4, "D"), (5, "E")].map {
            PerformerProfile(id: $0.0, name: $0.1, reading: nil, fanCount: nil, slug: $0.1)
        }
        for performer in performers.dropLast() { store.toggleFollow(performer) }
        store.toggleStar(performers[3])
        #expect(!store.isFollowedArranged)
        #expect(store.followOrder.places == nil)

        store.arrangeFollowed([4, 3, 1, 2])
        #expect(store.isFollowedArranged)
        #expect(store.followedProfiles.map(\.id) == [4, 3, 1, 2])
        store.toggleFollow(performers[4])
        #expect(store.followedProfiles.map(\.id) == [4, 3, 1, 2, 5])
        store.toggleStar(performers[1])
        #expect(store.followedProfiles.map(\.id) == [4, 2, 3, 1, 5])
        store.toggleStar(performers[3])
        #expect(store.followedProfiles.map(\.id) == [2, 4, 3, 1, 5])
        // A group stands with the first of its members, whichever half.
        store.setMembers(["A", "C"], of: "Band")
        #expect(store.followOrder.places == ["B": 0, "D": 1, "C": 2, "Band": 2, "A": 3, "E": 4])

        store.arrangeFollowed([])
        #expect(!store.isFollowedArranged)
        #expect(store.followedProfiles.map(\.id) == [2, 1, 3, 4, 5])
    }

    /// The order is a record of its own: a search sends none of it along.
    /// Delete All gives it up.
    @Test func arrangingThePerformersWritesOnlyTheOrder() throws {
        let store = store()
        for (id, name) in [(1, "A"), (2, "B")] {
            store.toggleFollow(PerformerProfile(id: id, name: name, reading: nil, fanCount: nil, slug: name))
        }
        store.remember(search: "MyGO")
        store.saveNow()
        let context = store.database.context
        let recents = try #require(try context.fetch(FetchDescriptor<LibraryRecents>()).first)

        store.arrangeFollowed([2, 1])
        #expect(!recents.hasChanges)
        store.saveNow()
        let order = try #require(try context.fetch(FetchDescriptor<FollowArrangement>()).first)
        #expect(order.actorIDs == [2, 1])

        store.remember(search: "Roselia")
        #expect(recents.hasChanges)
        #expect(!order.hasChanges)

        store.removeAllEvents()
        store.saveNow()
        #expect(!store.isFollowedArranged)
        #expect(try context.fetch(FetchDescriptor<FollowArrangement>()).map(\.order?.value) == [[]])
    }

    /// A search writes none of the settings, which hold the groups another
    /// device may have just changed; what an older build remembered there is
    /// still listed, until it is cleared.
    @Test func aSearchWritesNoSettings() throws {
        let store = store()
        store.setMembers(["A"], of: "Band")
        store.saveNow()
        let context = store.database.context
        let settings = try #require(try context.fetch(FetchDescriptor<LibrarySettings>()).first)
        settings.searches = Stamped(["古い", "MyGO"], at: Date.now.addingTimeInterval(-60))
        store.saveNow()

        store.remember(search: "mygo")
        #expect(store.recentSearches == ["mygo", "古い"])
        store.clearRecentSearches()
        #expect(store.recentSearches.isEmpty)
        #expect(!settings.hasChanges)

        // Remembered by a clock that ran ahead.
        settings.searches = Stamped(["古い"], at: Date.now.addingTimeInterval(3600))
        store.saveNow()
        #expect(store.recentSearches == ["古い"])
        store.remember(search: "MyGO")
        #expect(store.recentSearches == ["MyGO", "古い"])
        store.clearRecentSearches()
        #expect(store.recentSearches.isEmpty)
    }

    /// Another account linked is owed a read, whenever the last one was read —
    /// an older build's date for it included.
    @Test func linkingAnotherAccountForgetsTheLastRead() throws {
        let store = store()
        func link(_ handle: String) {
            store.link(EventernoteProfile(handle: handle, name: handle, bio: nil, eventCount: nil, favoritePerformers: [],
                                          avatarURL: nil))
        }
        link("one")
        store.saveNow()
        let context = store.database.context
        let settings = try #require(try context.fetch(FetchDescriptor<LibrarySettings>()).first)
        let recents = try #require(try context.fetch(FetchDescriptor<LibraryRecents>()).first)
        func read(_ handle: String) {
            recents.account = handle
            recents.profile = LinkedProfile(name: "\(handle), renamed")
            recents.lastImported = .now
            recents.lastRefreshed = .now
            store.saveNow()
            store.database.onRemoteChanges?()
        }
        settings.lastImported = .now
        settings.lastRefreshed = .now
        read("one")
        #expect(store.accountLastRead != nil)
        #expect(store.eventernoteProfile?.name == "one, renamed")

        link("two")
        #expect(store.accountLastRead == nil)
        #expect(store.eventernoteProfile?.name == "two")

        // Another device, yet to hear of it, reads the one before.
        read("one")
        #expect(store.accountLastRead == nil)
        #expect(store.eventernoteProfile?.name == "two")

        read("two")
        #expect(store.accountLastRead != nil)
        store.unlinkAccount()
        #expect(store.accountLastRead == nil)
        #expect(store.eventernoteProfile == nil)
    }

    /// A lottery written down, lost or not, already says how the event went:
    /// only an event with nothing on its Ticket Details is offered.
    @Test func anEventWithALostLotteryDoesNotAwaitATicket() {
        let store = store()
        let lost = Fixtures.event(id: "1", date: Fixtures.date(2025, 6, 1))
        let noted = Fixtures.event(id: "2", date: Fixtures.date(2025, 6, 2))
        let blank = Fixtures.event(id: "3", date: Fixtures.date(2025, 6, 3))
        let before = Date.now.addingTimeInterval(-60)
        for event in [lost, noted, blank] { store.toggleLibraryMembership(event) }
        store.setTracking(Tracking(lotteries: [LotteryEntry(round: "最速先行抽選", applications: 1, result: .lost)]),
                          for: lost)
        store.setTracking(Tracking(note: "Couldn't make it"), for: noted)

        #expect(!store.tracking(for: lost).hasTicket)
        #expect(store.awaitingTickets([lost, noted, blank], since: before).map(\.id) == ["3"])
        #expect(!store.awaitsTicket(lost))
        #expect(store.awaitsTicket(blank))
    }

    /// A past event whose win was never marked paid is no ticket and was
    /// asked about by nothing: it is offered on a pass of its own, every
    /// such event already over included, until the reader goes through it.
    /// Picked, its win is marked paid and the event attended.
    @Test func aPastWinNeverMarkedPaidIsAskedAboutOnItsOwnPass() {
        let store = store()
        let unpaid = Fixtures.event(id: "1", date: Fixtures.date(2025, 6, 1))
        let paid = Fixtures.event(id: "2", date: Fixtures.date(2025, 6, 2))
        for event in [unpaid, paid] { store.toggleLibraryMembership(event) }
        var win = LotteryEntry(round: "プレイガイド先行", result: .won(nil))
        win.payment = TicketMoment(day: CalendarDay(year: 2025, month: 5, day: 10))
        store.setTracking(Tracking(lotteries: [win]), for: unpaid)
        win.payment?.done = Fixtures.date(2025, 5, 9)
        store.setTracking(Tracking(lotteries: [win]), for: paid)
        let later = Date.now.addingTimeInterval(60)

        #expect(store.tracking(for: unpaid).winAwaitsPayment)
        #expect(!store.tracking(for: paid).winAwaitsPayment)
        #expect(store.awaitsTicket(unpaid))
        #expect(!store.awaitsTicket(paid))
        // Gone through for blank events, not yet for unpaid wins.
        #expect(store.awaitingTickets([unpaid, paid], since: later, unpaidSince: .distantPast).map(\.id) == ["1"])
        #expect(store.awaitingTickets([unpaid, paid], since: .distantPast, unpaidSince: later).isEmpty)

        store.recordTickets(for: [unpaid])
        #expect(store.hasAttended(unpaid))
        #expect(store.tracking(for: unpaid).lotteries.first?.payment?.done != nil)
        #expect(!store.awaitsTicket(unpaid))
    }

    /// A win given up (Didn't Pay in Time) was answered: nothing to ask.
    @Test func aWinGivenUpIsNotAskedAbout() {
        let store = store()
        let event = Fixtures.event(id: "1", date: Fixtures.date(2025, 6, 1))
        store.toggleLibraryMembership(event)
        var win = LotteryEntry(round: "プレイガイド先行", result: .won(nil))
        win.payment = TicketMoment(day: CalendarDay(year: 2025, month: 5, day: 10))
        win.payment?.done = Fixtures.date(2025, 5, 11)
        win.payment?.missed = true
        store.setTracking(Tracking(lotteries: [win]), for: event)
        #expect(!store.awaitsTicket(event))
        #expect(store.awaitingTickets([event], since: .distantPast).isEmpty)
    }

    /// The two lists are read apart, and each follows a write to the other's
    /// answer: an event hearted and taken out of the library is a favourite
    /// still. By id, so two a screen counts as equal keep their places.
    @Test func theLibraryAndTheFavoritesFollowTheirOwnAnswers() {
        let store = store()
        for id in ["3", "1", "2"] { store.toggleLibraryMembership(Fixtures.event(id: id)) }
        #expect(store.library.map(\.id) == ["1", "2", "3"])
        #expect(store.favorites.isEmpty)

        store.toggleFavorite(Fixtures.event(id: "2"))
        #expect(store.favorites.map(\.id) == ["2"])
        #expect(store.library.map(\.id) == ["1", "2", "3"])

        store.remove([Fixtures.event(id: "2")])
        #expect(store.library.map(\.id) == ["1", "3"])
        #expect(store.favorites.map(\.id) == ["2"])
    }

    /// Spotlight follows the writes that can move what it holds — public
    /// facts only — so a note, a lottery or a heart leaves the count alone,
    /// and an event added or a performer followed moves it.
    @Test func onlyAWriteToWhatAnyoneSeesMovesTheFactsRevision() {
        let store = store()
        let event = Fixtures.event(id: "1")
        var seen = store.factsRevision
        store.toggleLibraryMembership(event)
        #expect(store.factsRevision > seen)
        // As the pause after an edit does: what a save sees is what changed
        // since the last write to the store.
        store.saveNow()

        seen = store.factsRevision
        store.setTracking(Tracking(note: "front row"), for: event)
        store.saveNow()
        store.setTracking(Tracking(lotteries: [LotteryEntry(round: "最速先行抽選")], note: "front row"), for: event)
        store.saveNow()
        store.toggleFavorite(event)
        store.saveNow()
        #expect(store.factsRevision == seen)

        store.toggleFollow(PerformerProfile(id: 1, name: "Someone", reading: nil, fanCount: nil, slug: "someone"))
        #expect(store.factsRevision > seen)
    }

    /// A round a later build wrote, which this one cannot read, stays through
    /// a round added beside it, and goes with the rest of the record when the
    /// event is taken out — as it does with Delete All.
    @Test func aRoundThisBuildCannotReadGoesOnlyWithTheWholeRecord() throws {
        let database = LibraryDatabase(at: .memory, syncing: false)
        let context = database.context
        let entry = LibraryEntry(eventID: "1")
        context.insert(entry)
        entry.give(LibraryEntry.Answers(inLibrary: true), dated: [.inLibrary: .now])
        let row = LibraryLottery(eventID: "1", entryID: "5A0B8C1E-7C11-4B7B-9D51-2F0E3C8A1B22")
        context.insert(row)
        row.entry = #"{"applications":2,"day":"2026-10-12T09:00","id":"5A0B8C1E-7C11-4B7B-9D51-2F0E3C8A1B22","result":"pending","round":"最速先行抽選"}"#
        try context.save()
        let store = EventStore(database: database, libraryFile: nil, calendar: nil, venues: nil, pageReads: nil, editHistories: nil)
        let event = Fixtures.event(id: "1")

        store.setTracking(Tracking(lotteries: [LotteryEntry(round: "プレイガイド先行")]), for: event)
        store.setTracking(Tracking(), for: event)
        #expect(!row.isRemoved)

        store.remove([event])
        #expect(row.isRemoved)
    }

    /// The backup is read off the main actor, out of what the file holds, so
    /// what was written a moment ago has to be in the file by then.
    @Test func aBackupHoldsWhatWasWrittenAMomentAgo() async throws {
        let store = store()
        let event = Fixtures.event(id: "1", title: "Kept")
        store.toggleLibraryMembership(event)
        store.setTracking(Tracking(seat: "12列 34番", lotteries: [LotteryEntry(round: "プレイガイド先行")],
                                   note: "front row"), for: event)

        let archive = try await store.backup().archive
        #expect(archive.membership["1"]?.value == true)
        #expect(archive.events["1"]?.title == "Kept")
        #expect(archive.tracking["1"]?.value.note == "front row")
        #expect(archive.tracking["1"]?.value.seat == "12列 34番")
        #expect(archive.tracking["1"]?.value.lotteries.map(\.round) == ["プレイガイド先行"])
    }

    /// What another device changes on a row this one already holds — the
    /// searches, a heart, a follow, the order — is said to whatever reads it:
    /// the row is the same object, and no screen queries it any more.
    @Test func aRowChangedElsewhereIsSaidToWhateverReadsIt() throws {
        let store = store()
        let event = Fixtures.event(id: "1")
        let performer = PerformerProfile(id: 1, name: "Someone", reading: nil, fanCount: nil, slug: "someone")
        store.toggleLibraryMembership(event)
        store.toggleFollow(performer)
        store.remember(search: "先に")
        store.arrangeFollowed([1])
        store.saveNow()

        let told = Told()
        withObservationTracking { _ = store.recentSearches } onChange: { told.count += 1 }
        withObservationTracking { _ = store.isFavorite(event) } onChange: { told.count += 1 }
        withObservationTracking { _ = store.isInLibrary(event) } onChange: { told.count += 1 }
        withObservationTracking { _ = store.isFollowing(performer) } onChange: { told.count += 1 }
        withObservationTracking { _ = store.isFollowedArranged } onChange: { told.count += 1 }

        let elsewhere = ModelContext(store.database.container)
        try #require(try elsewhere.fetch(FetchDescriptor<LibraryRecents>()).first).searches = Stamped(["後で"], at: .now)
        try #require(try elsewhere.fetch(FetchDescriptor<LibraryEntry>()).first)
            .give(LibraryEntry.Answers(inLibrary: false, isFavorite: true), dated: [.inLibrary: .now, .favorite: .now])
        try #require(try elsewhere.fetch(FetchDescriptor<FollowedPerformer>()).first).follow = Stamped(false)
        try #require(try elsewhere.fetch(FetchDescriptor<FollowArrangement>()).first).order = Stamped([])
        try elsewhere.save()
        store.database.onRemoteChanges?()

        #expect(store.recentSearches == ["後で"])
        #expect(store.isFavorite(event))
        #expect(!store.isInLibrary(event))
        #expect(!store.isFollowing(performer))
        #expect(store.library.isEmpty)
        #expect(store.favorites.map(\.id) == ["1"])
        #expect(store.followedProfiles.isEmpty)
        #expect(!store.isFollowedArranged)
        #expect(told.count == 5)
    }

    private nonisolated final class Told: @unchecked Sendable { var count = 0 }
}

extension EventStoreEventsTests {
    /// Each thing that moves the clock ``EventStore/keptTimeZone(of:)``
    /// answers with is counted, since Following asks again only then.
    @Test func whatMovesAKeptClockIsCounted() throws {
        let store = store()
        var zone = store.keptTimeZone(of: "1")
        var counted = store.clocksRevision
        /// Whether the clock is `expected` now, and the move to it counted.
        func moved(to expected: TimeZone?) -> Bool {
            let (was, before) = (zone, counted)
            zone = store.keptTimeZone(of: "1")
            counted = store.clocksRevision
            return zone == expected && was != expected && counted > before
        }

        // Met in a search.
        store.remember([Fixtures.event(id: "1", timeZone: Fixtures.taipei)])
        #expect(moved(to: Fixtures.taipei))

        // Kept, and read from its page.
        let abroad = Fixtures.event(id: "2", timeZone: Fixtures.taipei)
        let before = store.clocksRevision
        #expect(store.keptTimeZone(of: "2") == nil)
        store.toggleLibraryMembership(abroad)
        #expect(store.keptTimeZone(of: "2") == Fixtures.taipei)
        #expect(store.clocksRevision > before)

        // An entry landed from elsewhere, ahead of its facts.
        let entry = LibraryEntry(eventID: "3")
        store.database.context.insert(entry)
        entry.inLibrary = true
        entry.modified = .now
        entry.kept = Fixtures.event(id: "3", timeZone: Fixtures.taipei)
        try store.database.context.save()
        let landing = store.clocksRevision
        store.database.onRemoteChanges?()
        #expect(store.keptTimeZone(of: "3") == Fixtures.taipei)
        #expect(store.clocksRevision > landing)

        // Its page read, as a refresh reads one after another: written down
        // by an edit made meanwhile, before the refresh comes to save.
        store.apply(Fixtures.event(id: "3", timeZone: Fixtures.taipei, isDetailed: true), asked: .now)
        try store.database.context.save()
        let reading = store.clocksRevision
        store.setTracking(Tracking(seat: "A1"), for: abroad)
        #expect(store.clocksRevision > reading)
    }

    /// A seat typed or a date read is no reason to ask every row again.
    @Test func aNoteAndAReadMoveNoClock() {
        let store = store()
        let event = Fixtures.event(id: "1")
        store.toggleLibraryMembership(event)
        let counted = store.clocksRevision
        store.setTracking(Tracking(seat: "A1"), for: event)
        store.markRead([event], read: true)
        #expect(store.clocksRevision == counted)
    }
}

extension EventStoreEventsTests {
    /// Two devices' rows folded into one can leave a star on a performer
    /// unfollowed since; it is not there once they are followed again.
    @Test func aFollowBeginsWithNoStar() throws {
        let store = store()
        let performer = PerformerProfile(id: 10, name: "A", reading: nil, fanCount: nil, slug: "a")
        let row = FollowedPerformer(actorID: 10)
        store.database.context.insert(row)
        row.follow = Stamped(false)
        row.star = Stamped(true)
        try store.database.context.save()
        store.database.onRemoteChanges?()

        store.toggleFollow(performer)
        #expect(store.isFollowing(performer))
        #expect(!store.isStarred(performer))
        store.toggleStar(performer)
        #expect(store.isStarred(performer))
    }
}
