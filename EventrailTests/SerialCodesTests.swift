import Foundation
import Testing
@testable import Eventrail

/// The codes a round is applied for with (``LotteryEntry/codes``): what is
/// put in next, how a mark is made and taken back, and what the counts of the
/// round's groups and its shows have to do with them.
struct SerialCodesTests {
    static func round(shows: [String] = ["1", "2"], codes: [String] = ["AAAA-1111", "BBBB-2222"]) -> LotteryEntry {
        var entry = LotteryEntry(round: LotteryRound.earliest.rawValue)
        entry.setShows(shows)
        entry.addCodes(codes, for: shows)
        return entry
    }

    /// The number and the group of what comes next, "2/1".
    static func next(_ entry: LotteryEntry) -> String? {
        entry.nextCodeEntry.map { "\($0.number)/\($0.group)" }
    }

    /// Marks what comes next, as coming back from the page does.
    static func enterNext(_ entry: inout LotteryEntry) throws {
        let next = try #require(entry.nextCodeEntry)
        entry.setEntered(true, code: next.codeID, for: next.group)
    }

    // MARK: - Kept

    /// Left out where there are none, so a round from before them is the same
    /// text; read back as they went in, marks included.
    @Test func theyRideInTheRoundsTextOnlyWhereWritten() throws {
        #expect(!LotteryEntry.rowText(of: LotteryEntry(round: "最速先行抽選")).contains("codes"))
        var entry = Self.round()
        #expect(!LotteryEntry.rowText(of: entry).contains("entered"))
        try Self.enterNext(&entry)
        let read = try #require(LotteryEntry.entry(inRow: LotteryEntry.rowText(of: entry)))
        #expect(read == entry)
        #expect(read.codes[0].entered == ["1"])
    }

    /// Codes this build cannot read cost the codes, not the round.
    @Test func codesItCannotReadCostOnlyTheCodes() throws {
        let text = #"{"applications":2,"codes":[{"code":7}],"id":"5A0B8C1E-7C11-4B7B-9D51-2F0E3C8A1B22","result":"pending","round":"最速先行抽選"}"#
        let entry = try #require(LotteryEntry.entry(inRow: text))
        #expect(entry.codes.isEmpty)
        #expect(entry.applications == 2)
    }

    // MARK: - One at a time

    /// A code goes in for each of its shows before the next code does.
    @Test func eachCodeGoesInForEveryShowInTurn() throws {
        var entry = Self.round()
        var order: [String] = []
        while let next = Self.next(entry) {
            order.append(next)
            try Self.enterNext(&entry)
        }
        #expect(order == ["1/1", "1/2", "2/1", "2/2"])
        #expect(entry.codes.map(\.isFinished) == [true, true])
        #expect(entry.codeEntries.count { $0.isEntered } == 4)
    }

    /// What follows is told before the one asked about is marked, and is
    /// nothing after the last.
    @Test func whatFollowsIsToldBeforeTheMark() throws {
        var entry = Self.round(codes: ["AAAA-1111"])
        let first = try #require(entry.nextCodeEntry)
        let second = try #require(entry.nextCodeEntry(besides: first))
        #expect(second.group == "2")
        try Self.enterNext(&entry)
        #expect(entry.nextCodeEntry(besides: second) == nil)
    }

    /// Marked out of order, the first left out is still the next; a mark
    /// taken back is next again.
    @Test func marksAreMadeAndTakenBackInAnyOrder() {
        var entry = Self.round()
        entry.setEntered(true, code: entry.codes[0].id, for: "2")
        #expect(Self.next(entry) == "1/1")
        entry.setEntered(true, code: entry.codes[0].id, for: "1")
        #expect(entry.codes[0].entered == ["1", "2"])
        #expect(Self.next(entry) == "2/1")
        entry.setEntered(false, code: entry.codes[0].id, for: "1")
        #expect(Self.next(entry) == "1/1")
        #expect(entry.codes[0].entered == ["2"])
        // A show the code is not for is no mark.
        entry.setEntered(true, code: entry.codes[0].id, for: "3")
        #expect(entry.codes[0].entered == ["2"])
    }

    // MARK: - The round's count

    /// The round was applied for once for every code, the same for each of its
    /// groups whichever it goes in for (Shawn); taking the last code out
    /// leaves the count as it was.
    @Test func theCountFollowsTheCodes() {
        func counts(_ entry: LotteryEntry) -> [Int] { entry.everyDraw.map(\.applications) }
        var entry = Self.round()
        #expect(counts(entry) == [2, 2])
        entry.setCodeGroups(["2"], of: entry.codes[0].id)
        #expect(counts(entry) == [2, 2])
        // Never for none.
        entry.setCodeGroups([], of: entry.codes[0].id)
        #expect(entry.codes[0].groups == ["2"])
        entry.addPass()
        #expect(counts(entry) == [2, 2, 2])
        entry.removeGroups(for: LotteryGroup.pass)
        #expect(entry.codes[0].groups == ["2"])
        entry.removeCode(entry.codes[1].id)
        #expect(counts(entry) == [1, 1])
        entry.removeCode(entry.codes[0].id)
        #expect(entry.codes.isEmpty)
        #expect(counts(entry) == [1, 1])
        // A round without codes keeps the count the reader gave.
        var plain = LotteryEntry(applications: 5)
        plain.setShows(["1", "2"])
        #expect(counts(plain) == [5, 5])
        plain.addGroup(on: "1")
        #expect(counts(plain) == [5, 5, 5])
        var single = LotteryEntry()
        single.addCodes(["AAAA-1111", "BBBB-2222"], for: ["1"])
        #expect(single.applications == 2)
    }

    /// A code deleted by a slip of the finger goes back where it stood, as it
    /// was marked, and is counted again — once.
    @Test func aCodeDeletedIsPutBackAsItWas() {
        var entry = LotteryEntry()
        entry.addCodes(["AAAA-1111", "BBBB-2222", "CCCC-3333"], for: ["1"])
        entry.setEntered(true, code: entry.codes[1].id, for: "1")
        let whole = entry
        let gone = entry.codes[1]
        entry.removeCode(gone.id)
        #expect(entry.applications == 2)
        entry.putBack(gone, at: 1)
        #expect(entry == whole)
        entry.putBack(gone, at: 1)
        #expect(entry == whole)
        // Typed in again meanwhile, it is there already.
        entry.removeCode(gone.id)
        entry.addCodes(["BBBB-2222"], for: ["1"])
        entry.putBack(gone, at: 1)
        #expect(entry.codes.map(\.code) == ["AAAA-1111", "CCCC-3333", "BBBB-2222"])
    }

    /// Groups that were each written with a count of their own read as the
    /// most of them, and each is written with the round's, for a build that
    /// still asks it of every group. One show's groups are counted once.
    @Test func groupsWithCountsOfTheirOwnHaveTheRounds() throws {
        let text = #"""
        {"applications":7,"draws":[{"applications":2,"choices":[{"quantity":1,"seatClass":"S席"}],"result":"pending","show":"1"},\
        {"applications":5,"choices":[{"quantity":1,"seatClass":"A席"}],"id":"a","result":"pending","show":"1"}],\
        "id":"5A0B8C1E-7C11-4B7B-9D51-2F0E3C8A1B22","result":"pending","round":"最速先行抽選"}
        """#.replacingOccurrences(of: "\\\n", with: "")
        let entry = try #require(LotteryEntry.entry(inRow: text))
        #expect(entry.applications == 5)
        #expect(entry.everyDraw.map(\.applications) == [5, 5])
        #expect(Tracking(lotteries: [entry]).lotteryApplications == 5)
        let written = LotteryEntry.rowText(of: entry)
        #expect(written.components(separatedBy: #""applications":5"#).count == 4)
        #expect(LotteryEntry.entry(inRow: written) == entry)
    }

    /// A code already on the round is not added twice, however a photo of it
    /// is read, and keeps its marks.
    @Test func aCodeIsAddedOnce() throws {
        var entry = Self.round(codes: ["A0AA-1111"])
        try Self.enterNext(&entry)
        entry.addCodes(["AOAA-1111", "CCCC-3333", "cccc-3333"], for: ["1"])
        #expect(entry.codes.map(\.code) == ["A0AA-1111", "CCCC-3333"])
        #expect(entry.codes[0].entered == ["1"])
        #expect(entry.everyDraw.map(\.applications) == [2, 2])
    }

    // MARK: - The round's shows

    /// A show taken off the round is no code's, nor its mark; a code left
    /// with none is for those that stay.
    @Test func aShowTakenOffTheRoundIsNoCodes() {
        var entry = Self.round(shows: ["1", "2", "3"])
        entry.setCodeGroups(["3"], of: entry.codes[1].id)
        entry.setEntered(true, code: entry.codes[0].id, for: "3")
        entry.setEntered(true, code: entry.codes[1].id, for: "3")
        entry.setShows(["1", "2"])
        #expect(entry.codes.map(\.groups) == [["1", "2"], ["1", "2"]])
        #expect(entry.codes.map(\.entered) == [[], []])
        #expect(entry.everyDraw.map(\.applications) == [2, 2])
        // One left: the round spans none, and its codes are for that one.
        entry.setShows(["1"])
        #expect(entry.shows.isEmpty)
        #expect(entry.codes.map(\.groups) == [["1"], ["1"]])
        #expect(entry.applications == 2)
    }

    /// Add Codes works on a copy of the round: what came in for the round while
    /// it was open stays, and only the codes are taken from the copy.
    @Test func codesTakenFromACopyLeaveWhatCameInMeanwhile() {
        let opened = Self.round(shows: ["1"])
        var edited = opened
        edited.addCodes(["CCCC-3333"], for: ["1"])

        // Nothing came in: the round is the copy.
        var untouched = opened
        untouched = untouched.applying(changesFrom: opened, to: edited)
        #expect(untouched == edited)

        var now = opened
        now.result = .won(nil)
        now.codes[0].entered = ["1"]
        now = now.applying(changesFrom: opened, to: edited)
        #expect(now.result == .won(nil))
        #expect(now.codes.map(\.code) == ["AAAA-1111", "BBBB-2222", "CCCC-3333"])
        #expect(now.codes[0].entered == ["1"])
        #expect(now.applications == 3)
    }

    /// With the shows added there, and left out of the groups they were there.
    @Test func codesTakenFromACopyBringItsShows() {
        let opened = Self.round()
        var edited = opened
        edited.addShow("3", besides: "1")
        edited.addCodes(["CCCC-3333"], for: ["1", "3"])

        var now = opened
        now.groups[1].result = .lost
        now = now.applying(changesFrom: opened, to: edited)
        #expect(now.shows == ["1", "2", "3"])
        #expect(now.groups.map(\.result) == [.pending, .lost, .pending])
        #expect(now.codes.last?.code == "CCCC-3333")
        #expect(now.codes.last?.groups == ["1", "3"])
    }

    /// A show added after the codes is every code's too, whatever they have
    /// gone in for already: what is left is the new day's.
    @Test func aShowAddedIsEveryCodes() throws {
        var entry = LotteryEntry()
        entry.addCodes(["AAAA-1111", "BBBB-2222"], for: ["1"])
        try Self.enterNext(&entry)
        entry.addShow("2", besides: "1")
        #expect(entry.codes.map(\.groups) == [["1", "2"], ["1", "2"]])
        #expect(entry.codes.map(\.entered) == [["1"], []])
        #expect(Self.next(entry) == "1/2")
        #expect(entry.everyDraw.map(\.applications) == [2, 2])
        // The pass too, once it is applied for, and after the shows.
        entry.addPass()
        entry.addShow("3", besides: "1")
        #expect(entry.codes[0].groups == ["1", "2", "3", LotteryGroup.pass])
        // One code said to go in for the pass is that code's alone.
        var one = Self.round()
        one.setCodeGroups(["1", LotteryGroup.pass], of: one.codes[0].id)
        #expect(one.codes.map(\.groups) == [["1", LotteryGroup.pass], ["1", "2"]])
    }

    /// A day put on every code at once, and taken off those it can be: not
    /// one already in for it, nor one with nothing else.
    @Test func aShowIsPutOnEveryCodeAndTakenOff() {
        var entry = Self.round(codes: ["AAAA-1111", "BBBB-2222", "CCCC-3333"])
        for code in entry.codes { entry.setCodeGroups(["1"], of: code.id) }
        entry.putCodes(in: "2")
        #expect(entry.codes.map(\.groups) == [["1", "2"], ["1", "2"], ["1", "2"]])
        entry.setEntered(true, code: entry.codes[0].id, for: "2")
        entry.setCodeGroups(["2"], of: entry.codes[1].id)
        entry.leaveCodesOut(of: "2")
        #expect(entry.codes.map(\.groups) == [["1", "2"], ["2"], ["1"]])
        #expect(entry.codes[0].entered == ["2"])
        #expect(entry.everyDraw.map(\.applications) == [3, 3])
    }

    /// DAY1 S席 and DAY1 一般席 are put in for apart (Shawn): each group is
    /// one entry more of every code, and one taken out is no code's.
    @Test func eachGroupIsAnEntryOfEveryCode() throws {
        var entry = LotteryEntry(choices: [LotteryChoice(seatClass: "S席")])
        entry.addCodes(["AAAA-1111", "BBBB-2222"], for: ["1"])
        let general = entry.addGroup(on: "1")
        #expect(entry.codes.map(\.groups) == [["1", general], ["1", general]])
        #expect(entry.codeEntries.count == 4)
        try Self.enterNext(&entry)
        #expect(Self.next(entry) == "1/\(general)")
        entry.leaveCodesOut(of: general)
        #expect(entry.codeEntries.count == 2)

        entry.putCodes(in: general)
        entry.setEntered(true, code: entry.codes[1].id, for: general)
        // The first taken out, what is left is the round itself again, and
        // its codes keep what they went in for.
        entry.removeGroup("1")
        #expect(entry.groups.isEmpty)
        #expect(entry.codes.map(\.groups) == [["1"], ["1"]])
        #expect(entry.codes.map(\.entered) == [[], ["1"]])
        #expect(entry.applications == 2)
    }

    /// The codes and marks of the builds that called a group by its show.
    @Test func codesWrittenByShowAreTheFirstGroups() throws {
        let id = UUID()
        let text = #"{"id":"\#(id)","code":"AAAA-1111","shows":["1","pass"],"entered":["1"]}"#
        let code = try JSONDecoder().decode(SerialCode.self, from: Data(text.utf8))
        #expect(code == SerialCode(id: id, code: "AAAA-1111", groups: ["1", LotteryGroup.pass], entered: ["1"]))
    }

    /// Written from DAY2 and given DAY1, all of it goes by date.
    @Test func theGroupsAndTheCodesGoByDate() {
        var entry = LotteryEntry(choices: [LotteryChoice(seatClass: "S席")])
        entry.addCodes(["AAAA-1111"], for: ["2"])
        entry.addShow("1", besides: "2")
        entry.addPass()
        entry.orderGroups(by: ["1", "2", LotteryGroup.pass])
        #expect(entry.groups.map(\.show) == ["1", "2", LotteryGroup.pass])
        #expect(entry.everyDraw.map(\.choices.count) == [1, 1, 1])
        #expect(entry.codes[0].groups == ["1", "2", LotteryGroup.pass])
    }

    // MARK: - Written down

    /// A round is written in its place, or at the end where it is new, with
    /// one try at least; a first-come round keeps the count it has.
    @Test func aRoundIsPutInItsPlace() {
        var tracking = Tracking()
        var entry = LotteryEntry(round: "最速先行抽選", applications: 0)
        #expect(tracking.put(entry, on: "1").applications == 1)
        tracking.put(LotteryEntry(round: "プレイガイド先行"), on: "1")
        entry.addCodes(["AAAA-1111", "BBBB-2222"], for: ["1"])
        let written = tracking.put(entry, on: "1")
        #expect(tracking.lotteries.map(\.round) == ["最速先行抽選", "プレイガイド先行"])
        #expect(tracking.lotteries[0] == written)
        #expect(written.applications == 2)
        #expect(written.readOn == "1")
    }

    // MARK: - Filling them in

    /// Fill In is offered while the round takes applications and a code is
    /// still to go in: not once it has closed or been answered, nor for an
    /// event that is over.
    @MainActor @Test func codesAreFilledInWhileTheRoundIsOpen() {
        let now = Fixtures.date(2026, 11, 11, 12, 0)
        let event = Fixtures.event(id: "1", date: Fixtures.date(2026, 11, 28))
        var entry = LotteryEntry(round: LotteryRound.earliest.rawValue)
        func offers(_ entry: LotteryEntry, for event: Event) -> Bool {
            TicketRound(event: event, entry: entry, cost: nil, at: now).hasCodesToFillIn
        }
        #expect(!offers(entry, for: event))
        entry.addCodes(["AAAA-1111", "BBBB-2222"], for: ["1"])
        entry.deadline = LotteryDeadline(day: CalendarDay(year: 2026, month: 11, day: 12))
        #expect(offers(entry, for: event))
        #expect(!offers(entry, for: Fixtures.event(id: "1", date: Fixtures.date(2026, 11, 1))))

        var closed = entry
        closed.deadline = LotteryDeadline(day: CalendarDay(year: 2026, month: 11, day: 10))
        #expect(!offers(closed, for: event))
        var lost = entry
        lost.result = .lost
        #expect(!offers(lost, for: event))
        for code in entry.codes { entry.setEntered(true, code: code.id, for: "1") }
        #expect(!offers(entry, for: event))
    }
}
