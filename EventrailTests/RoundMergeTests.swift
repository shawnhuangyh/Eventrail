import Foundation
import Testing
@testable import Eventrail

/// A round changed on its page while something else came in for it
/// (``LotteryEntry/applying(changesFrom:to:)``): both are kept, answer by
/// answer.
struct RoundMergeTests {
    /// A round of event 1 alone, for one S席.
    private func single() -> LotteryEntry {
        var round = LotteryEntry(round: LotteryRound.earliest.rawValue, applications: 2,
                                 choices: [LotteryChoice(seatClass: "S席")])
        round.readOn = "1"
        return round
    }

    /// The same round for events 1 and 2, drawn apart.
    private func both() -> LotteryEntry {
        var round = single()
        round.setShows(["1", "2"])
        return round
    }

    private func merged(_ opened: LotteryEntry, now: (inout LotteryEntry) -> Void,
                        page: (inout LotteryEntry) -> Void) -> LotteryEntry {
        var held = opened, edited = opened
        now(&held)
        page(&edited)
        return held.applying(changesFrom: opened, to: edited)
    }

    // MARK: One group

    @Test func aResultThatCameInStaysAsTheCountIsChanged() {
        let payment = TicketMoment(day: CalendarDay(year: 2026, month: 11, day: 20))
        let opened = single()
        let round = merged(opened) {
            $0.result = .won(opened.choices[0].id)
            $0.payment = payment
        } page: {
            $0.applications = 5
            $0.day = CalendarDay(year: 2026, month: 11, day: 14)
        }
        #expect(round.result == .won(opened.choices[0].id))
        #expect(round.payment == payment)
        #expect(round.applications == 5)
        #expect(round.day == CalendarDay(year: 2026, month: 11, day: 14))
    }

    /// Through the record, as a page's checkmark and ``EventStore`` lay it.
    @Test func theRecordKeepsItToo() {
        let opened = Tracking(lotteries: [single()])
        var edited = opened, now = opened
        edited.lotteries[0].applications = 5
        now.lotteries[0].result = .lost
        let saved = now.applying(changesFrom: opened, to: edited)
        #expect(saved.lotteries.map(\.result) == [.lost])
        #expect(saved.lotteries.map(\.applications) == [5])
    }

    @Test func ofTwoAnswersThePagesIsTaken() {
        let round = merged(single()) { $0.result = .lost } page: { $0.result = .won(nil) }
        #expect(round.result == .won(nil))
    }

    /// Nothing came in, or nothing was changed: the one that moved, whole.
    @Test func oneSideAloneIsTakenAsItIs() {
        let opened = both()
        var moved = opened
        moved.groups[1].result = .lost
        moved.applications = 7
        #expect(opened.applying(changesFrom: opened, to: moved) == moved)
        #expect(moved.applying(changesFrom: opened, to: opened) == moved)
    }

    @Test func aWinKeepsTheChoiceItWasGivenFor() {
        let opened = single()
        let won = opened.choices[0].id
        let round = merged(opened) { $0.result = .won(won) } page: {
            $0.removeChoice(won)
            $0.choices.append(LotteryChoice(seatClass: "A席"))
        }
        #expect(round.wonChoice?.seatClass == "S席")
        #expect(round.choices.map(\.seatClass) == ["A席", "S席"])
    }

    /// The other way about: given on the page, with its choice taken off
    /// elsewhere meanwhile.
    @Test func aWinGivenOnThePageBringsItsChoiceBack() {
        let opened = single()
        let won = opened.choices[0].id
        let round = merged(opened) {
            $0.removeChoice(won)
            $0.choices.append(LotteryChoice(seatClass: "A席"))
        } page: { $0.result = .won(won) }
        #expect(round.wonChoice?.seatClass == "S席")
        #expect(round.choices.map(\.seatClass) == ["A席", "S席"])
    }

    // MARK: Several

    /// Its show's group taken out elsewhere, with another show's left: the win
    /// is still its show's.
    @Test func aWinIsNotPutDownToTheShowLeft() {
        let opened = single()
        let round = merged(opened) {
            $0.addShow("2", besides: "1")
            $0.removeGroup("1")
        } page: { $0.result = .won(opened.choices[0].id) }
        #expect(round.draw(for: "1")?.wonChoice?.seatClass == "S席")
        #expect(round.draw(for: "2")?.result == .pending)
    }

    @Test func eachGroupKeepsItsOwn() {
        let round = merged(both()) { $0.groups[1].result = .lost } page: {
            $0.groups[0].result = .won(nil)
            $0.groups[1].choices.append(LotteryChoice(seatClass: "A席"))
        }
        #expect(round.groups.map(\.result) == [.won(nil), .lost])
        #expect(round.groups[1].choices.map(\.seatClass) == ["S席", "A席"])
    }

    /// A show added on the page has the round drawn apart: what came in for
    /// the round of one is its first show's.
    @Test func aResultGoesToItsShowAsAnotherIsAdded() {
        let round = merged(single()) { $0.result = .lost } page: { $0.addShow("2", besides: "1") }
        #expect(round.shows == ["1", "2"])
        #expect(round.draw(for: "1")?.result == .lost)
        #expect(round.draw(for: "2")?.result == .pending)
        #expect(round.result == .pending && round.choices.isEmpty)
    }

    /// With the show added sorting ahead of the one it was written on.
    @Test func aResultGoesToItsShowWhicheverComesFirst() {
        let round = merged(single()) { $0.result = .lost } page: {
            $0.addShow("0", besides: "1")
            $0.orderGroups(by: ["0", "1"])
        }
        #expect(round.groups.map(\.show) == ["0", "1"])
        #expect(round.groups.map(\.result) == [.pending, .lost])
    }

    /// And the other way about: added elsewhere, answered on the page.
    @Test func anAnswerGoesToItsShowWhereAnotherWasAddedMeanwhile() {
        let round = merged(single()) { $0.addShow("2", besides: "1") } page: { $0.result = .lost }
        #expect(round.shows == ["1", "2"])
        #expect(round.groups.map(\.result) == [.lost, .pending])
    }

    @Test func aShowTakenOffLeavesTheOthersResult() {
        let round = merged(both()) { $0.groups[0].result = .lost } page: { $0.setShows(["1"]) }
        #expect(round.shows.isEmpty && round.groups.isEmpty)
        #expect(round.result == .lost)
        #expect(round.choices.map(\.seatClass) == ["S席"])
    }

    @Test func showsAddedInBothPlacesAreBothThere() {
        let round = merged(both()) { $0.addShow("3", besides: "1") } page: { $0.addShow("4", besides: "1") }
        #expect(round.shows == ["1", "2", "4", "3"])
        #expect(Set(round.groups.map(\.show)) == ["1", "2", "3", "4"])
    }

    /// Of one show's groups one is won, wherever the two wins were given.
    @Test func oneShowIsWonOnce() {
        var opened = both()
        let other = opened.addGroup(for: "1", on: "1")
        let round = merged(opened) { $0.groups[0].result = .won(nil) } page: { page in
            guard let at = page.groups.firstIndex(where: { $0.id == other }) else { return }
            page.groups[at].result = .won(nil)
        }
        #expect(round.groups.filter(\.isWon).map(\.id) == [other])
    }

    // MARK: Codes

    @Test func codesEnteredAndAddedMeetInOneList() {
        var opened = both()
        opened.addCodes(["AAAA-1111"], for: ["1", "2"])
        let round = merged(opened) {
            $0.codes[0].entered = ["1"]
            $0.addCodes(["BBBB-2222"], for: ["1", "2"])
        } page: {
            $0.addShow("3", besides: "1")
            $0.addCodes(["bbbb2222", "CCCC-3333"], for: ["1", "2", "3"])
        }
        // The slip read on both is one code, and each goes in for the show added.
        #expect(round.codes.map(\.code) == ["AAAA-1111", "CCCC-3333", "BBBB-2222"])
        #expect(round.codes.map(\.groups) == [["1", "2", "3"], ["1", "2", "3"], ["1", "2", "3"]])
        #expect(round.codes[0].entered == ["1"])
        #expect(round.applications == 3)
    }
}
