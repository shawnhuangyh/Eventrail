import Foundation
import Testing
import UserNotifications
@testable import Eventrail

/// The page a round is applied for or bought on (``LotteryEntry/link``): how
/// it is kept, when a card on Tickets offers it, and the button that opens it
/// under the notifications ahead of the round's opening and its deadline
/// (``AlertPage``).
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

    // MARK: - Under the notifications

    /// Both alerts carry the page and the button that opens it, and neither
    /// has a button where no page is written.
    @Test func theAlertsOpenThePage() throws {
        let alerts: [(URL?) -> (any ScheduledAlert)?] = [
            { LotteryOpeningAlert(SaleOpeningTests.row(Self.lottery(link: $0)), lead: 30) },
            { LotteryOpeningAlert(SaleOpeningTests.row(Self.sale(link: $0)), lead: 30) },
            { LotteryDeadlineAlert(LotteryDeadlineTests.row(Self.lottery(link: $0)), lead: 24 * 60) },
        ]
        for alert in alerts {
            let linked = try #require(alert(Self.page)).request
            #expect(linked.content.categoryIdentifier == AlertPage.roundCategory.identifier)
            #expect(AlertPage.link(in: linked.content.userInfo) == Self.page)
            // The round is still named, so a tap opens its own page.
            #expect(linked.content.userInfo[LotteryReminder.eventKey] as? String == Self.event.id)

            let bare = try #require(alert(nil))
            #expect(bare.request.content.categoryIdentifier.isEmpty)
            #expect(AlertPage.link(in: bare.request.content.userInfo) == nil)
            // One already scheduled is scheduled again once a page is written.
            #expect(!(try #require(alert(Self.page))).isScheduled(as: bare.request))
        }
        #expect(AlertPage.roundCategory.actions.map(\.identifier) == [AlertPage.openAction])
    }

    /// Only a web page is opened from a notification, whatever it carries.
    @Test func onlyAWebPageIsOpened() {
        #expect(AlertPage.link(in: [AlertPage.linkKey: "tel:0312345678"]) == nil)
        #expect(AlertPage.link(in: [:]) == nil)
    }

    /// A payment's keeps its own button beside Mark as Paid.
    @Test func aPaymentsButtonsAreAsTheyWere() throws {
        let linked = try #require(TicketStageAlert.categories.first {
            $0.identifier == TicketStageAlert.category(of: .payment, linked: true)
        })
        #expect(linked.actions.map(\.identifier) == [TicketStageAlert.doneAction, AlertPage.openAction])
    }
}
