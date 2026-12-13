import Foundation
import Testing
@testable import Eventrail

/// The page a round is applied for or bought on (``LotteryEntry/link``): how
/// it is kept, and when a card on Tickets offers it.
struct RoundPageTests {
    static let event = LotteryReminderTests.event
    static let page = URL(string: "https://eplus.jp/mygo-10th/?code=1")!

    static func lottery(link: URL? = page) -> LotteryEntry {
        var entry = LotteryEntry(round: LotteryRound.first.rawValue,
                                 opens: SaleOpeningTests.opening(inDays: 3, at: 600),
                                 deadline: LotteryDeadlineTests.deadline(inDays: 5))
        entry.link = link
        return entry
    }

    static func sale(link: URL? = page) -> LotteryEntry {
        var entry = SaleOpeningTests.sale(opening: SaleOpeningTests.opening(inDays: 3, at: 600))
        entry.link = link
        return entry
    }

    // MARK: - Kept

    /// Left out where nothing is written, so a round from before it is the
    /// same text; read back as it went in.
    @Test func itRidesInTheRoundsTextOnlyWhereWritten() throws {
        #expect(!LotteryEntry.rowText(of: Self.lottery(link: nil)).contains("link"))
        let entry = Self.lottery()
        #expect(try #require(LotteryEntry.entry(inRow: LotteryEntry.rowText(of: entry))) == entry)
        #expect(entry != Self.lottery(link: nil))
    }

    /// A page this build cannot read costs the page, not the round.
    @Test func aPageItCannotReadCostsOnlyThePage() throws {
        let text = #"{"applications":2,"id":"5A0B8C1E-7C11-4B7B-9D51-2F0E3C8A1B22","link":{"url":5},"result":"pending","round":"最速先行抽選"}"#
        let entry = try #require(LotteryEntry.entry(inRow: text))
        #expect(entry.link == nil)
        #expect(entry.applications == 2)
    }

    // MARK: - On the Tickets screen

    /// A lottery's is offered until it closes; with no deadline written,
    /// until its results are out.
    @MainActor
    @Test func aLotterysPageIsOfferedUntilItCloses() {
        let show = Fixtures.event(id: "show", date: Fixtures.date(2026, 12, 28))
        var entry = LotteryEntry(round: LotteryRound.first.rawValue, day: CalendarDay(year: 2026, month: 12, day: 10),
                                 deadline: LotteryDeadline(day: CalendarDay(year: 2026, month: 12, day: 5)))
        entry.link = Self.page
        func page(at now: Date) -> URL? { TicketRound(event: show, entry: entry, cost: nil, at: now).page }
        #expect(page(at: Fixtures.date(2026, 12, 5, 23)) == Self.page)
        #expect(page(at: Fixtures.date(2026, 12, 6)) == nil)

        entry.deadline = nil
        #expect(page(at: Fixtures.date(2026, 12, 6)) == Self.page)
        #expect(page(at: Fixtures.date(2026, 12, 11)) == nil)

        entry.result = .lost
        #expect(page(at: Fixtures.date(2026, 12, 6)) == nil)
    }

    /// A sale's is offered before it opens and while it is on, until the
    /// reader says how it went or the event is over.
    @MainActor
    @Test func aSalesPageIsOfferedUntilItIsAnswered() {
        let show = Fixtures.event(id: "show", date: Fixtures.date(2026, 12, 28))
        var entry = SaleOpeningTests.sale(opening: SaleOpening(day: CalendarDay(year: 2026, month: 12, day: 20),
                                                               minute: 600))
        entry.link = Self.page
        func page(at now: Date) -> URL? { TicketRound(event: show, entry: entry, cost: nil, at: now).page }
        #expect(page(at: Fixtures.date(2026, 12, 19)) == Self.page)
        #expect(page(at: Fixtures.date(2026, 12, 20, 10, 5)) == Self.page)
        #expect(page(at: Fixtures.date(2026, 12, 30)) == nil)

        entry.result = .won(nil)
        #expect(page(at: Fixtures.date(2026, 12, 20, 10, 5)) == nil)
    }
}
