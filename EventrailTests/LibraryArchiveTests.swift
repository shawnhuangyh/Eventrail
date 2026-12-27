import Foundation
import Testing
@testable import Eventrail

struct LibraryArchiveTests {
    /// Recent enough that nothing here is pruned as a settled tombstone.
    let earlier = Date.now.addingTimeInterval(-3600)
    let later = Date.now.addingTimeInterval(-60)

    func archive(with events: [Event], at date: Date) -> LibraryArchive {
        var archive = LibraryArchive()
        for event in events {
            archive.events[event.id] = event
            archive.membership[event.id] = Stamped(true, at: date)
        }
        return archive
    }

    // MARK: - Two copies of one event

    /// The copy read from the event's page stands over one off a listing,
    /// whichever side holds it: a backup's older listing took a moved event
    /// back to its old day and hall.
    @Test func theCopyReadFromThePageStands() {
        let read = Fixtures.event(id: "1", title: "Current", venue: "New Hall", date: Fixtures.date(2027, 5, 16),
                                  isDetailed: true, detailFormat: Event.currentDetailFormat)
        let listed = Fixtures.event(id: "1", title: "Stale", venue: "Old Hall", date: Fixtures.date(2027, 5, 9))
        for settled in [LibraryArchive.settle(read, listed), LibraryArchive.settle(listed, read)] {
            #expect(settled.title == "Current")
            #expect(settled.venue == "New Hall")
            #expect(settled.date == read.date)
        }
    }

    // MARK: - Merging another device

    @Test func aNewerRemovalTravels() {
        let event = Fixtures.event(id: "1")
        let phone = archive(with: [event], at: earlier)
        var iPad = phone
        iPad.membership["1"] = Stamped(false, at: later)

        let merged = phone.merging(iPad)
        #expect(!merged.isInLibrary("1"))
        #expect(merged.libraryEvents.isEmpty)
        // The tombstone is kept so the next merge cannot bring it back.
        #expect(merged.membership["1"]?.value == false)
        #expect(iPad.merging(phone).membership == merged.membership)
    }

    @Test func anOlderRemovalLosesToALaterAdd() {
        var phone = archive(with: [Fixtures.event(id: "1")], at: later)
        phone.membership["1"] = Stamped(true, at: later)
        var iPad = LibraryArchive()
        iPad.membership["1"] = Stamped(false, at: earlier)
        #expect(phone.merging(iPad).isInLibrary("1"))
    }

    @Test func eventsFromBothSidesArrive() {
        let merged = archive(with: [Fixtures.event(id: "1")], at: earlier)
            .merging(archive(with: [Fixtures.event(id: "2")], at: later))
        #expect(Set(merged.libraryEvents.map(\.id)) == ["1", "2"])
    }

    @Test func theMoreDetailedImportWins() {
        let row = Fixtures.event(id: "1", title: "Row")
        let page = Fixtures.event(id: "1", title: "Page", venueAddress: "東京都千代田区", isDetailed: true)
        let mine = archive(with: [row], at: earlier)
        let theirs = archive(with: [page], at: earlier)

        #expect(mine.merging(theirs).events["1"]?.venueAddress == "東京都千代田区")
        #expect(theirs.merging(mine).events["1"]?.venueAddress == "東京都千代田区")
    }

    /// The iPad has just read a start time the phone's older copy predates.
    /// Whichever side runs the merge, the later read's time stands.
    @Test func theLaterReadOfAPageWinsEitherWay() {
        var phone = Fixtures.event(id: "1", startsAt: Fixtures.date(2027, 5, 9, 18, 0),
                                   summary: "S席 9,000円", isDetailed: true, detailFormat: 1)
        phone.readAt = earlier
        var iPad = Fixtures.event(id: "1", startsAt: Fixtures.date(2027, 5, 9, 18, 30),
                                  isDetailed: true, detailFormat: 1)
        iPad.readAt = later

        let onPhone = archive(with: [phone], at: earlier).merging(archive(with: [iPad], at: earlier))
        let onIPad = archive(with: [iPad], at: earlier).merging(archive(with: [phone], at: earlier))
        for merged in [onPhone, onIPad] {
            let event = merged.events["1"]
            #expect(event?.startsAt == Fixtures.date(2027, 5, 9, 18, 30))
            #expect(event?.readAt == later)
            // The later read found no 概要 on the page: it was taken off.
            #expect(event?.summary == nil)
        }
    }

    /// A later read by an older build did not look for what the newer one read,
    /// so what it left empty is filled from the earlier copy rather than cleared.
    @Test func aLaterReadOfFewerFieldsOnlyFillsGaps() {
        var phone = Fixtures.event(id: "1", startsAt: Fixtures.date(2027, 5, 9, 18, 0),
                                   summary: "S席 9,000円", isDetailed: true, detailFormat: 1)
        phone.readAt = earlier
        var iPad = Fixtures.event(id: "1", startsAt: Fixtures.date(2027, 5, 9, 18, 30), isDetailed: true)
        iPad.readAt = later

        for merged in [archive(with: [phone], at: earlier).merging(archive(with: [iPad], at: earlier)),
                       archive(with: [iPad], at: earlier).merging(archive(with: [phone], at: earlier))] {
            #expect(merged.events["1"]?.startsAt == Fixtures.date(2027, 5, 9, 18, 30))
            #expect(merged.events["1"]?.summary == "S席 9,000円")
        }
    }

    @Test func anUndatedCopyCountsAsTheEarlierRead() {
        let old = Fixtures.event(id: "1", startsAt: Fixtures.date(2027, 5, 9, 18, 0), isDetailed: true)
        var fresh = Fixtures.event(id: "1", startsAt: Fixtures.date(2027, 5, 9, 18, 30), isDetailed: true)
        fresh.readAt = later

        let merged = archive(with: [fresh], at: earlier).merging(archive(with: [old], at: earlier))
        #expect(merged.events["1"]?.startsAt == Fixtures.date(2027, 5, 9, 18, 30))
    }

    @Test func notesTypedOnEachDeviceBothSurvive() {
        let base = Stamped(Tracking(cost: 1000, note: "a"), at: earlier)
        var phone = archive(with: [Fixtures.event(id: "1")], at: earlier)
        var iPad = phone
        phone.tracking["1"] = base.edited(to: Tracking(cost: 1000, note: "phone"), at: later)
        iPad.tracking["1"] = base.edited(to: Tracking(cost: 3000, note: "a"),
                                         at: later.addingTimeInterval(1))

        let merged = phone.merging(iPad).tracking["1"]?.value
        #expect(merged?.note == "phone")
        #expect(merged?.cost == 3000)
    }

    @Test func theProfileFollowsTheWinningLink() {
        var phone = LibraryArchive()
        phone.eventernoteAccount = Stamped("old", at: earlier)
        phone.eventernoteProfile = LinkedProfile(name: "Old", avatarURL: nil)
        var iPad = LibraryArchive()
        iPad.eventernoteAccount = Stamped("new", at: later)
        iPad.eventernoteProfile = LinkedProfile(name: "New", avatarURL: nil)
        // Read of the account let go of, which is no read of the new one.
        phone.lastImported = later

        let merged = phone.merging(iPad)
        #expect(merged.eventernoteAccount?.value == "new")
        #expect(merged.eventernoteProfile?.name == "New")
        #expect(merged.lastImported == nil)
    }

    // MARK: - Pruning

    @Test func pruningDropsOrphanedEventsAndKeepsEveryTombstone() {
        let longAgo = Date.now.addingTimeInterval(-400 * 24 * 60 * 60)
        var archive = self.archive(with: [Fixtures.event(id: "kept")], at: earlier)
        archive.events["gone"] = Fixtures.event(id: "gone")
        archive.membership["gone"] = Stamped(false, at: longAgo)
        archive.events["favorite"] = Fixtures.event(id: "favorite")
        archive.favorites["favorite"] = Stamped(true, at: earlier)
        archive.favorites["unfavorited"] = Stamped(false, at: longAgo)
        archive.follows = ["7": Stamped(false, at: longAgo)]

        let pruned = archive.pruned()
        #expect(pruned.events["gone"] == nil)
        #expect(pruned.events["kept"] != nil)
        // Not in the library, but favorited: still worth keeping.
        #expect(pruned.events["favorite"] != nil)
        // However old, a removal is still a removal.
        #expect(pruned.membership["gone"]?.value == false)
        #expect(pruned.favorites["unfavorited"]?.value == false)
        #expect(pruned.follows?["7"]?.value == false)
    }

    /// A device asleep for longer than tombstones used to last comes back
    /// holding the old yes. The removal it slept through still wins.
    @Test func aDeviceAsleepForMonthsDoesNotUndoARemoval() {
        let longAgo = Date.now.addingTimeInterval(-400 * 24 * 60 * 60)
        let asleep = archive(with: [Fixtures.event(id: "1")], at: longAgo)
        var awake = asleep
        awake.membership["1"] = Stamped(false, at: Date.now.addingTimeInterval(-300 * 24 * 60 * 60))
        awake.favorites["1"] = Stamped(false, at: Date.now.addingTimeInterval(-300 * 24 * 60 * 60))
        awake = awake.pruned()

        #expect(!awake.merging(asleep).isInLibrary("1"))
        #expect(!asleep.merging(awake).isInLibrary("1"))
    }

    @Test func aClearedRecordOutlivesItsEvent() {
        var archive = self.archive(with: [Fixtures.event(id: "1")], at: earlier)
        archive.tracking["1"] = Stamped(Tracking(note: "keep me"), at: .distantPast)
        archive.tracking["2"] = Stamped(Tracking(), at: .distantPast)
        archive.membership["1"] = Stamped(false, at: later)

        let pruned = archive.pruned()
        #expect(pruned.tracking["1"]?.value.note == "keep me")
        // Cleared on purpose: the empty record is what says so.
        #expect(pruned.tracking["2"]?.value.isEmpty == true)
    }

    // MARK: - Restoring a backup

    @Test func aRestoreOverrulesARemoval() {
        let backup = archive(with: [Fixtures.event(id: "1")], at: earlier)
        var device = LibraryArchive()
        device.membership["1"] = Stamped(false, at: later)

        // A plain merge answers with the newer removal…
        #expect(!device.merging(backup).isInLibrary("1"))
        // …and asking for the backup back is newer still.
        #expect(device.restoring(backup).isInLibrary("1"))
    }

    @Test func aRestoreNeverErases() {
        let device = archive(with: [Fixtures.event(id: "mine")], at: later)
        let backup = archive(with: [Fixtures.event(id: "theirs")], at: earlier)

        let restored = device.restoring(backup)
        #expect(restored.isInLibrary("mine"))
        #expect(restored.isInLibrary("theirs"))
    }

    @Test func aRestoreKeepsTheLaterNote() {
        var device = archive(with: [Fixtures.event(id: "1")], at: later)
        device.tracking["1"] = Stamped(Tracking(note: "newer"), at: later)
        var backup = archive(with: [Fixtures.event(id: "1")], at: earlier)
        backup.tracking["1"] = Stamped(Tracking(note: "older"), at: earlier)

        #expect(device.restoring(backup).tracking["1"]?.value.note == "newer")
    }

    @Test func aRestoreBringsBackANoteDeleteAllCleared() {
        var device = LibraryArchive()
        device.tracking["1"] = Stamped(Tracking(), at: later)
        var backup = archive(with: [Fixtures.event(id: "1")], at: earlier)
        backup.tracking["1"] = Stamped(Tracking(note: "restored"), at: earlier)

        #expect(device.restoring(backup).tracking["1"]?.value.note == "restored")
    }

    /// What is written on this device since does not cost what is blank on
    /// it: a price comes back beside a later note.
    @Test func aRestoreFillsWhatIsBlankBesideALaterNote() throws {
        var backed = Tracking(seat: "1階 5列", note: "older")
        backed.price = Money(amount: 9900, currency: "JPY")
        var device = LibraryArchive(), backup = LibraryArchive()
        device.tracking["1"] = Stamped(Tracking(note: "newer"), at: later)
        backup.tracking["1"] = Stamped(backed, at: earlier)
        let restored = try #require(device.restoring(backup).tracking["1"]?.value)
        #expect(restored.note == "newer")
        #expect(restored.seat == "1階 5列")
        #expect(restored.price == Money(amount: 9900, currency: "JPY"))
    }

    private func rounds(_ mine: [LotteryEntry], at date: Date, restoring theirs: [LotteryEntry]) -> [LotteryEntry]? {
        var device = LibraryArchive(), backup = LibraryArchive()
        device.tracking["1"] = Stamped(Tracking(lotteries: mine), at: date)
        backup.tracking["1"] = Stamped(Tracking(lotteries: theirs), at: later.addingTimeInterval(-600))
        return device.restoring(backup).tracking["1"]?.value.lotteries
    }

    /// A ticket held with nothing said of how, recorded here since, gives way
    /// to the round in the backup that won it (Shawn) — and stands beside
    /// rounds that didn't.
    @Test func aRestoreBringsBackTheRoundsBehindATicketHeld() {
        let won = LotteryEntry(round: "最速先行抽選", applications: 3, result: .won(nil))
        let lost = LotteryEntry(round: "プレイガイド先行", result: .lost)
        #expect(rounds([.ticketHeld], at: later, restoring: [lost, won]) == [lost, won])
        #expect(rounds([.ticketHeld], at: later, restoring: [lost]) == [.ticketHeld, lost])
        #expect(rounds([.ticketHeld], at: later, restoring: [.ticketHeld]) == [.ticketHeld])
        // The rounds here say how it went.
        #expect(rounds([lost], at: later, restoring: [.ticketHeld]) == [lost])
        #expect(rounds([won], at: later, restoring: [.ticketHeld]) == [won])
    }

    /// Round by round: one only the backup holds is added, one on both is as
    /// written later, and one only here stays whichever list is later.
    @Test func aRestoreTakesTheRoundsOneByOne() {
        let shared = LotteryEntry(round: "最速先行抽選", applications: 1)
        var sharedInBackup = shared
        sharedInBackup.applications = 4
        let here = LotteryEntry(round: "一般発売"), there = LotteryEntry(round: "プレイガイド先行")
        #expect(rounds([shared, here], at: later, restoring: [there, sharedInBackup]) == [shared, here, there])
        #expect(rounds([shared, here], at: earlier, restoring: [there, sharedInBackup])
                == [sharedInBackup, here, there])
        #expect(rounds([shared, here], at: earlier, restoring: [shared]) == [shared, here])
    }

    @Test func aRestoreRefollowsAnUnfollowedPerformer() {
        let profile = PerformerProfile(id: 10, name: "A", reading: nil, fanCount: nil, slug: "a")
        var device = LibraryArchive()
        device.follows = ["10": Stamped(false, at: later)]
        var backup = LibraryArchive()
        backup.follows = ["10": Stamped(true, at: earlier)]
        backup.followedPerformers = ["10": profile]

        let restored = device.restoring(backup)
        #expect(restored.isFollowing(10))
        #expect(restored.followedProfiles == [profile])
    }

    /// A star taken off since is put back with the follow; one given since
    /// stays.
    @Test func aRestoreStarsAPerformerAgain() {
        var device = LibraryArchive()
        device.follows = ["10": Stamped(true, at: earlier), "20": Stamped(true, at: earlier)]
        device.stars = ["10": Stamped(false, at: later), "20": Stamped(true, at: later)]
        var backup = LibraryArchive()
        backup.follows = device.follows
        backup.stars = ["10": Stamped(true, at: earlier), "20": Stamped(false, at: earlier)]

        #expect(device.restoring(backup).stars?.mapValues(\.value) == ["10": true, "20": true])
        #expect(backup.merging(device).stars?.mapValues(\.value) == ["10": false, "20": true])
    }

    /// A star left on a performer unfollowed since, as folding two rows can
    /// leave one, does not come back with the follow unless the backup has it.
    @Test func aRestoredFollowHasOnlyTheBackupsStar() {
        var device = LibraryArchive()
        device.follows = ["10": Stamped(false, at: later), "20": Stamped(false, at: later)]
        device.stars = ["10": Stamped(true, at: later), "20": Stamped(true, at: later)]
        var backup = LibraryArchive()
        backup.follows = ["10": Stamped(true, at: earlier), "20": Stamped(true, at: earlier)]
        backup.stars = ["20": Stamped(true, at: earlier)]
        #expect(device.restoring(backup).stars?.mapValues(\.value) == ["10": false, "20": true])
    }

    /// The order given up since is put back; one made since stays.
    @Test func aRestorePutsThePerformersBackInOrder() {
        var backup = LibraryArchive()
        backup.followOrder = Stamped([20, 10], at: earlier)
        var device = LibraryArchive()
        device.followOrder = Stamped([], at: later)
        #expect(device.restoring(backup).followOrder?.value == [20, 10])
        device.followOrder = Stamped([10, 20], at: later)
        #expect(device.restoring(backup).followOrder?.value == [10, 20])
    }

    /// The reader's rounds are one list under one date: what only the backup
    /// names comes back beside this device's, whichever was written later.
    @Test func aRestoreAddsTheRoundsOnlyTheBackupNames() throws {
        let fanClub = SaleRound(name: "FC先行", isFirstCome: false)
        let onTheDay = SaleRound(name: "当日券", isFirstCome: true)
        let official = SaleRound(name: "オフィシャル先行", isFirstCome: false)
        for (mine, theirs) in [(later, earlier), (earlier, later)] {
            var device = LibraryArchive()
            device.saleRounds = Stamped([fanClub, onTheDay], at: mine)
            var backup = LibraryArchive()
            backup.saleRounds = Stamped([SaleRound(name: "当日券", isFirstCome: false), official], at: theirs)
            let restored = try #require(device.restoring(backup).saleRounds)
            #expect(restored.value == [fanClub, onTheDay, official])
            // Later than either, or the store would keep its own.
            #expect(restored.modified > later)
        }
    }

    /// A group both name keeps this device's members; one deleted here, which
    /// is kept with nobody in it, comes back.
    @Test func aRestoreAddsTheGroupsOnlyTheBackupNames() {
        func group(_ name: String, _ members: String...) -> PerformerGroup { PerformerGroup(name: name, members: members) }
        var device = LibraryArchive()
        device.performerGroups = Stamped([group("A", "a1"), group("B")], at: earlier)
        var backup = LibraryArchive()
        backup.performerGroups = Stamped([group("C", "c1"), group("B", "b1"), group("A", "a2")], at: later)
        #expect(device.restoring(backup).performerGroups?.value == [group("A", "a1"), group("B", "b1"), group("C", "c1")])
    }

    /// Nothing new in the backup leaves this device's list as it was, its date
    /// too; and with none here the backup's comes with its own date, so a
    /// later one still to come from iCloud goes over it.
    @Test func aRestoredListIsDatedOnlyWhereItChanged() {
        let list = [SaleRound(name: "FC先行", isFirstCome: false)]
        var device = LibraryArchive()
        device.saleRounds = Stamped(list, at: earlier)
        var backup = LibraryArchive()
        backup.saleRounds = Stamped(list, at: later)
        #expect(device.restoring(backup).saleRounds?.modified == earlier)
        #expect(LibraryArchive().restoring(backup).saleRounds?.modified == later)
        #expect(device.restoring(LibraryArchive()).saleRounds?.value == list)
    }

    // MARK: - What the archive holds

    @Test func aFreshArchiveHoldsNothing() {
        #expect(LibraryArchive().holdsNothing)
    }

    @Test func aTombstoneIsSomething() {
        var archive = LibraryArchive()
        archive.membership["1"] = Stamped(false, at: later)
        #expect(!archive.holdsNothing)
    }

    @Test func aFollowWithNoProfileIsNotListed() {
        var archive = LibraryArchive()
        archive.follows = ["10": Stamped(true), "20": Stamped(true)]
        archive.followedPerformers = [
            "20": PerformerProfile(id: 20, name: "B", reading: nil, fanCount: nil, slug: "b"),
        ]
        #expect(archive.followedProfiles.map(\.id) == [20])
    }

    @Test func decodesAnArchiveWrittenBeforeFollowsExisted() throws {
        let json = #"{"events":{},"membership":{},"tracking":{},"favorites":{},"recentSearches":{"value":[],"modified":0}}"#
        let archive = try JSONDecoder().decode(LibraryArchive.self, from: Data(json.utf8))
        #expect(archive.follows == nil)
        #expect(archive.eventernoteAccount == nil)
        #expect(archive.holdsNothing)
    }
}
