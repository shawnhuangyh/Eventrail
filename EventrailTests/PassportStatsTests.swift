import Foundation
import Testing
@testable import Eventrail

struct PassportStatsTests {
    static let budokan = "東京都千代田区北の丸公園2-3"
    static let osakajo = "大阪府大阪市中央区大阪城3-1"

    /// Four events across three years, two halls in two prefectures, and one
    /// hall with no address.
    static let events: [Event] = [
        Fixtures.event(id: "a", venue: "日本武道館", venueAddress: budokan,
                       date: Fixtures.date(2023, 3, 5),
                       startsAt: Fixtures.date(2023, 3, 5, 18, 0),
                       endsAt: Fixtures.date(2023, 3, 5, 21, 0),
                       performers: ["水瀬いのり", "水瀬いのり"]),
        Fixtures.event(id: "b", venue: "日本武道館", venueAddress: budokan,
                       date: Fixtures.date(2025, 6, 1),
                       startsAt: Fixtures.date(2025, 6, 1, 17, 0),
                       endsAt: Fixtures.date(2025, 6, 1, 19, 0),
                       performers: ["水瀬いのり", "小倉唯"]),
        Fixtures.event(id: "c", venue: "大阪城ホール", venueDetail: osakajo + " · 16,000人",
                       date: Fixtures.date(2025, 9, 20),
                       startsAt: Fixtures.date(2025, 9, 20, 18, 0),
                       performers: ["小倉唯"]),
        Fixtures.event(id: "d", venue: "Somewhere", date: Fixtures.date(2025, 12, 24)),
    ]

    static let lottery: [Event.ID: Int] = ["a": 5, "b": 2]

    let stats = PassportStats(events: Self.events) {
        var tracking = Tracking()
        // Split over two rounds where there are enough, so the figures are
        // the applications added up rather than the rounds counted; and a
        // first-come round beside them, which adds nothing.
        if let count = Self.lottery[$0.id] {
            tracking.lotteries = count > 1
                ? [LotteryEntry(round: "最速先行抽選", applications: count - 1), LotteryEntry(round: "プレイガイド先行")]
                : [LotteryEntry(applications: count)]
            tracking.lotteries.append(LotteryEntry(round: "一般発売", applications: 4))
        }
        return tracking
    }

    @Test func countsTheEvents() {
        #expect(stats.totalEvents == 4)
        #expect(stats.events.map(\.id) == ["d", "c", "b", "a"])
        #expect(stats.firstEvent == Fixtures.date(2023, 3, 5))
        #expect(stats.lastEvent == Fixtures.date(2025, 12, 24))
    }

    @Test func measuresOnlyEventsWithBothEnds() {
        #expect(stats.timedEvents == 2)
        #expect(stats.totalDuration == 5 * 3600)
        #expect(stats.spans.map(\.event.id) == ["b", "a"])
    }

    @Test func ranksPerformersOncePerEvent() {
        #expect(stats.performers == 2)
        // Billed twice on one event is still one event.
        #expect(stats.topPerformers.map(\.name) == ["小倉唯", "水瀬いのり"])
        #expect(stats.topPerformers.map(\.count) == [2, 2])
    }

    @Test func ranksVenuesWithTheirPrefecture() {
        #expect(stats.venues == 3)
        let top = stats.topVenues.first
        #expect(top?.name == "日本武道館")
        #expect(top?.count == 2)
        #expect(top?.detail == "東京都")
        #expect(stats.topVenues.first { $0.name == "大阪城ホール" }?.detail == "大阪府")
        #expect(stats.topVenues.first { $0.name == "Somewhere" }?.detail == nil)
        #expect(stats.prefectures == 2)
    }

    /// A hall's events all count for its prefecture, though the address was
    /// read with only one of them — and the history behind the prefecture
    /// lists just those the count took.
    @Test func gathersAPrefecturesEventsByItsHalls() throws {
        let events = Self.events + [
            Fixtures.event(id: "e", venue: "日本武道館", date: Fixtures.date(2025, 7, 7)),
            Fixtures.event(id: "f", venue: "東京ドーム", venueAddress: "東京都文京区後楽1-3-61",
                           date: Fixtures.date(2025, 8, 8)),
            Fixtures.event(id: "g", venue: "!_東京都内某所", venueAddress: "東京都"),
        ]
        let stats = PassportStats(events: events) { _ in Tracking() }
        let visited = stats.visitedPrefectures
        #expect(visited.count == stats.prefectures)
        #expect(Set(visited.keys) == ["東京都", "大阪府"])
        #expect(stats.venuesInNoPrefecture == 1)

        let tokyo = try #require(visited["東京都"])
        #expect(tokyo.venues == ["日本武道館", "東京ドーム"])
        #expect(tokyo.count == 4)
        let link = AttendedLink(tokyo, scope: .allTime)
        #expect(Set(events.filter { link.counts($0, groups: .none) }.map(\.id)) == ["a", "b", "e", "f"])
    }

    /// A postal code left at the head of an address is read past, as the Area
    /// filter reads it: the hall stands in Japan, not abroad.
    @Test func readsAPrefecturePastAPostalCode() {
        let event = Fixtures.event(venue: "日本武道館", venueAddress: "〒102-8321 " + Self.budokan)
        #expect(PassportStats.prefecture(of: event) == "東京都")
        #expect(PassportStats.prefecture(of: Fixtures.event(venueAddress: "1600 Main St")) == nil)
        #expect(PassportStats.prefecture(of: Fixtures.event()) == nil)
    }

    /// A stream, an undisclosed room and a row with no venue are events the
    /// reader went to, but none of them is a hall.
    @Test func leavesPlaceholderVenuesOutOfTheHalls() {
        let events = Self.events + [
            Fixtures.event(id: "e", venue: "!_国内外各所 (ライブビューイング等)"),
            Fixtures.event(id: "f", venue: "!_東京都内某所", venueAddress: "東京都"),
            Fixtures.event(id: "g", venue: "  "),
        ]
        let stats = PassportStats(events: events) { _ in Tracking() }
        #expect(stats.totalEvents == 7)
        #expect(stats.venues == 3)
        #expect(stats.prefectures == 2)
        #expect(!stats.topVenues.contains { $0.name.hasPrefix("!_") || $0.name.trimmingCharacters(in: .whitespaces).isEmpty })
    }

    @Test func countsLotteriesOverTheEventsTheyWereWrittenOn() {
        #expect(stats.topLotteries.count == 2)
        #expect(stats.drawnLotteryEvents == 0)
        #expect(stats.lotteryEntries == 7)
        #expect(stats.topLotteries.map(\.event.id) == ["a", "b"])
        // Nothing was drawn, so there is no rate — rather than a 0%.
        #expect(stats.lotteryTally == PassportStats.LotteryTally(won: 0, lost: 0, unknown: 4))
        #expect(stats.lotteryTally.winRate == nil)
        #expect(stats.roundsToWin == nil)
        #expect(stats.lotteryRounds.map(\.round) == ["最速先行抽選", "プレイガイド先行"])
    }

    /// The Passport hands the attended events and the whole past apart: a
    /// lottery lost on an event never attended still counts, and the event
    /// itself does not.
    @Test func countsLotteriesOverThePastItIsHanded() {
        let lost = Fixtures.event(id: "lost", date: Fixtures.date(2025, 2, 1))
        let won = Fixtures.event(id: "won", date: Fixtures.date(2025, 3, 1))
        let records: [Event.ID: Tracking] = [
            "lost": Tracking(lotteries: [LotteryEntry(applications: 3, result: .lost)]),
            "won": Tracking(lotteries: [LotteryEntry(applications: 1, result: .won(nil))]),
        ]
        let stats = PassportStats(events: [won], lotteriesOf: [lost, won]) { records[$0.id] ?? Tracking() }
        #expect(stats.totalEvents == 1)
        #expect(stats.lotteryEntries == 4)
        #expect(stats.lotteryTally == PassportStats.LotteryTally(won: 1, lost: 1, unknown: 0))
        #expect(stats.topLotteries.map(\.event.id) == ["lost", "won"])
    }

    /// Three lotteries won at the second try, one won at the first beside a
    /// seat got on general sale, a ticket from before entries, and a count
    /// carried over with no result.
    @Test func readsHowTheLotteriesWent() {
        let s = LotteryChoice(seatClass: "S席"), a = LotteryChoice(seatClass: "A席")
        let rounds: [Event.ID: [LotteryEntry]] = [
            // Written out of order: read in the order the sale ran them.
            "a": [
                LotteryEntry(round: "プレイガイド二次先行", choices: [LotteryChoice(seatClass: "S席")], result: .lost),
                LotteryEntry(round: "最速先行抽選", choices: [s, a], result: .lost),
                LotteryEntry(round: "プレイガイド先行", choices: [s, a], result: .won(a.id)),
            ],
            "b": [
                LotteryEntry(round: "最速先行抽選", choices: [s, a], result: .won(s.id)),
                LotteryEntry(round: "一般発売", applications: 2, choices: [LotteryChoice(seatClass: "A席")]),
            ],
            "c": [LotteryEntry(id: LotteryEntry.carriedOverTicketID, applications: 0, result: .won(nil))],
            "d": [LotteryEntry(applications: 3)],
        ]
        let stats = PassportStats(events: Self.events) {
            var tracking = Tracking()
            tracking.lotteries = rounds[$0.id] ?? []
            return tracking
        }

        // The general sale is a seat got and the old ticket a seat held:
        // neither is a draw.
        #expect(stats.lotteryTally == PassportStats.LotteryTally(won: 2, lost: 2, unknown: 1))
        #expect(stats.lotteryTally.winRate == 0.5)
        #expect(stats.topLotteries.count == 3)
        // "d" has only a round with no result: the rate is not out of it.
        #expect(stats.drawnLotteryEvents == 2)
        #expect(stats.lotteryEntries == 7)
        // Ties on applications go to the newer event.
        #expect(stats.topLotteries.map(\.event.id) == ["d", "a", "b"])
        #expect(stats.topLotteries[1].outcomes == [.lost, .won(a.id), .lost])
        #expect(stats.roundsToWin == 1.5)

        #expect(stats.lotteryRounds.map(\.round) == ["最速先行抽選", "プレイガイド先行", "プレイガイド二次先行", ""])
        #expect(stats.lotteryRounds[0].tally == PassportStats.LotteryTally(won: 1, lost: 1))

        // An S seat asked for in four rounds, won in one and won lower, an A
        // seat, in another. The A seat's round won with an S seat is not one
        // of its rounds at all, so it was won in one of two.
        #expect(stats.lotterySeats.map(\.seatClass) == ["S席", "A席"])
        #expect(stats.lotterySeats[0] == PassportStats.SeatTally(seatClass: "S席", won: 1, otherSeat: 1, lost: 2))
        #expect(stats.lotterySeats[0].winRate == 0.25)
        #expect(stats.lotterySeats[1] == PassportStats.SeatTally(seatClass: "A席", won: 1, lost: 1))
        #expect(stats.namedWins == 2)
        #expect(stats.firstChoiceWins == 1)
        #expect(stats.hasRankedChoices)
    }

    /// S, A and General asked for at once: won in S, the round is not one of
    /// A's or General's; won in General, it is an other seat for S and A;
    /// lost, it is lost for all three. General is never an other seat.
    @Test func aRoundWonHigherIsNoRoundOfTheLowerClasses() {
        let s = LotteryChoice(seatClass: "S席"), a = LotteryChoice(seatClass: "A席"),
            general = LotteryChoice(seatClass: "一般席")
        let rounds: [Event.ID: [LotteryEntry]] = [
            "a": [LotteryEntry(choices: [s, a, general], result: .won(s.id))],
            "b": [LotteryEntry(choices: [s, a, general], result: .won(general.id))],
            "c": [LotteryEntry(choices: [s, a, general], result: .lost)],
        ]
        let stats = PassportStats(events: Self.events) {
            var tracking = Tracking()
            tracking.lotteries = rounds[$0.id] ?? []
            return tracking
        }
        #expect(stats.lotterySeats == [
            PassportStats.SeatTally(seatClass: "S席", won: 1, otherSeat: 1, lost: 1),
            PassportStats.SeatTally(seatClass: "A席", otherSeat: 1, lost: 1),
            PassportStats.SeatTally(seatClass: "一般席", won: 1, lost: 1),
        ])
        #expect(stats.lotterySeats[2].winRate == 0.5)

        // Behind each row, newest first, the events it counted and how each
        // went for it: the round won with an S seat is not among A's.
        #expect(stats.roundEvents[""]?.map(\.event.id) == ["c", "b", "a"])
        #expect(stats.seatEvents["A席"]?.map(\.event.id) == ["c", "b"])
        #expect(stats.seatEvents["A席"]?.map(\.outcomes) == [[.lost], [.otherSeat]])
        #expect(stats.seatEvents["一般席"]?.map(\.outcomes) == [[.lost], [.won]])
        #expect(stats.seatEvents["S席"]?.map(\.outcomes) == [[.lost], [.otherSeat], [.won]])
        // A dot a choice, as in every list, to the one won: won lower than
        // the row's class, that one is other seat.
        #expect(stats.seatEvents["S席"]?.map(\.choices)
                == [[[.lost, .lost, .lost]], [[.lost, .lost, .otherSeat]], [[.won]]])
        #expect(stats.seatEvents["A席"]?.map(\.choices)
                == [[[.lost, .lost, .lost]], [[.lost, .lost, .otherSeat]]])
        #expect(stats.seatEvents["一般席"]?.map(\.choices) == [[[.lost, .lost, .lost]], [[.lost, .lost, .won]]])
    }

    /// An S seat lost in the first round, and S then General asked for in
    /// the second, won in General: both rounds are S's, and the second
    /// carries its S choice lost before the General won.
    @Test func aRoundLostBeforeAnotherShowsInTheSeatsList() {
        let s = LotteryChoice(seatClass: "S席")
        let secondS = LotteryChoice(seatClass: "S席"), general = LotteryChoice(seatClass: "一般席")
        let rounds: [Event.ID: [LotteryEntry]] = [
            "a": [
                LotteryEntry(round: "最速先行抽選", applications: 2, choices: [s], result: .lost),
                LotteryEntry(round: "プレイガイド二次先行", applications: 1, choices: [secondS, general],
                             result: .won(general.id)),
            ],
        ]
        let stats = PassportStats(events: Self.events) {
            var tracking = Tracking()
            tracking.lotteries = rounds[$0.id] ?? []
            return tracking
        }
        #expect(stats.lotterySeats[0] == PassportStats.SeatTally(seatClass: "S席", otherSeat: 1, lost: 1))
        #expect(stats.seatEvents["S席"]?.map(\.choices) == [[[.lost], [.lost, .otherSeat]]])
        #expect(stats.seatEvents["一般席"]?.map(\.choices) == [[[.lost, .won]]])
        #expect(stats.topLotteries.map(\.choices) == [[[.lost], [.lost, .won]]])
    }

    /// A win took every application over the rounds up to and including the
    /// first one won, filed under the class that round won: not the rounds
    /// after it, which are a second seat, nor a win with no applications
    /// written down. A win naming no class goes last, as Unspecified.
    @Test func countsTheEntriesEachWinTook() {
        let s = LotteryChoice(seatClass: "S席"), a = LotteryChoice(seatClass: "A席")
        let rounds: [Event.ID: [LotteryEntry]] = [
            // Written out of order: the sale ran 最速先行 (lost) before
            // プレイガイド先行 (won in A), and the 二次 after it is a second seat.
            "a": [
                LotteryEntry(round: "プレイガイド二次先行", applications: 9, choices: [s], result: .won(s.id)),
                LotteryEntry(round: "プレイガイド先行", applications: 2, choices: [s, a], result: .won(a.id)),
                LotteryEntry(round: "最速先行抽選", applications: 5, choices: [s, a], result: .lost),
            ],
            "b": [LotteryEntry(round: "最速先行抽選", applications: 3, choices: [s, a], result: .won(s.id))],
            "c": [LotteryEntry(round: "最速先行抽選", applications: 1, choices: [a], result: .won(a.id))],
            "d": [LotteryEntry(applications: 4, result: .won(nil))],
            "e": [LotteryEntry(round: "最速先行抽選", applications: 0, choices: [s], result: .won(s.id))],
            "f": [LotteryEntry(round: "最速先行抽選", applications: 6, choices: [s], result: .lost)],
        ]
        let events = ["a", "b", "c", "d", "e", "f"].enumerated().map {
            Fixtures.event(id: $0.element, date: Fixtures.date(2025, 1, $0.offset + 1))
        }
        let stats = PassportStats(events: events) {
            var tracking = Tracking()
            tracking.lotteries = rounds[$0.id] ?? []
            return tracking
        }

        #expect(stats.winTypes.map(\.seatClass) == ["S席", "A席", ""])
        #expect(stats.winTypes[0].wins.map(\.entries) == [3])
        // Most applications first.
        #expect(stats.winTypes[1].wins.map(\.event.id) == ["a", "c"])
        #expect(stats.winTypes[1].wins.map(\.entries) == [7, 1])
        #expect(stats.winTypes[1].wins[0].outcomes == [.lost, .won])
        #expect(stats.winTypes[1].average == 4)
        #expect(stats.winTypes[2].wins.map(\.entries) == [4])
        #expect(stats.lotteryWins == 4)
        #expect(stats.entriesToWin == 3.75)
        #expect(stats.entriesToWinScale == 1 ... 7)
    }

    /// A round's dots are its choices: each before the one won lost, the one
    /// won, and nothing after it; every choice where it was lost or has no
    /// result; and one for a round with no choice, or won with none named.
    @Test func marksARoundChoiceByChoice() {
        let s = LotteryChoice(seatClass: "S席"), a = LotteryChoice(seatClass: "A席"),
            general = LotteryChoice(seatClass: "一般席")
        func marks(_ entry: LotteryEntry) -> [PassportStats.RoundOutcome] { PassportStats.choiceMarks(of: entry) }
        #expect(marks(LotteryEntry(choices: [s, a, general], result: .won(general.id))) == [.lost, .lost, .won])
        #expect(marks(LotteryEntry(choices: [s, a, general], result: .won(s.id))) == [.won])
        #expect(marks(LotteryEntry(choices: [s, a, general], result: .lost)) == [.lost, .lost, .lost])
        #expect(marks(LotteryEntry(choices: [s, a])) == [.noResult, .noResult])
        #expect(marks(LotteryEntry(applications: 3)) == [.noResult])
        #expect(marks(LotteryEntry(choices: [s, a], result: .won(nil))) == [.won])
    }

    /// Classes the chips do not offer have no tier, so the order the round
    /// ranked them in stands for one.
    @Test func typedClassesAreRankedByTheRoundsChoices() {
        let box = LotteryChoice(seatClass: "BOX席"), standing = LotteryChoice(seatClass: "立見")
        let rounds: [Event.ID: [LotteryEntry]] = [
            "a": [LotteryEntry(choices: [box, standing], result: .won(box.id))],
            "b": [LotteryEntry(choices: [box, standing], result: .won(standing.id))],
        ]
        let stats = PassportStats(events: Self.events) {
            var tracking = Tracking()
            tracking.lotteries = rounds[$0.id] ?? []
            return tracking
        }
        #expect(Set(stats.lotterySeats) == [
            PassportStats.SeatTally(seatClass: "BOX席", won: 1, otherSeat: 1),
            PassportStats.SeatTally(seatClass: "立見", won: 1),
        ])
    }

    /// Prices on three of four events — one of them free — across two
    /// classes and one event that names none.
    @Test func addsUpTheTicketsThatHaveAPrice() {
        let costs: [Event.ID: (Int?, String)] = [
            "a": (9_900, "S席"), "b": (0, " S席 "), "c": (7_000, ""), "d": (nil, "A席"),
        ]
        let stats = PassportStats(events: Self.events) {
            var tracking = Tracking()
            tracking.cost = costs[$0.id]?.0.map { Decimal($0) }
            tracking.seatClass = costs[$0.id]?.1 ?? ""
            return tracking
        }
        // A free seat is a price; a class with no price is not a ticket here.
        #expect(stats.tickets.map(\.id) == ["a", "c", "b"])
        #expect(stats.ticketSpending == 16_900)
        #expect(stats.highestTicketPrice == 9_900)
        #expect(stats.lowestTicketPrice == 0)
        #expect(stats.averageTicketPrice == 16_900.0 / 3)
        // Trimmed into one class, and the event that names none goes last.
        #expect(stats.ticketTypes.map(\.seatClass) == ["S席", ""])
        #expect(stats.ticketTypes.first?.count == 2)
        #expect(stats.ticketTypes.first?.spent == 9_900)
        #expect(stats.ticketTypes.first?.lowest == 0)
        #expect(stats.ticketTypes.first?.highest == 9_900)
    }

    @Test func ordersTicketTypesByHowManyThenByPrice() {
        let classes: [Event.ID: (Int, String)] = [
            "a": (5_000, "A席"), "b": (12_000, "S席"), "c": (3_000, ""), "d": (4_000, ""),
        ]
        let stats = PassportStats(events: Self.events) {
            var tracking = Tracking()
            tracking.cost = classes[$0.id].map { Decimal($0.0) }
            tracking.seatClass = classes[$0.id]?.1 ?? ""
            return tracking
        }
        #expect(stats.ticketTypes.map(\.seatClass) == ["S席", "A席", ""])
    }

    // MARK: - Tickets in other currencies

    /// A euro buys 180 yen, 36 Taiwan dollars and 7.5 yuan.
    static let rates = CurrencyRates(base: "EUR", rates: ["JPY": 180, "TWD": 36, "CNY": 7.5],
                                     published: .now, readAt: .now)

    func stats(paying paid: [Event.ID: Money], in currency: String,
               at rates: CurrencyRates?) -> PassportStats {
        PassportStats(events: Self.events, currency: currency, rates: rates) { event in
            var tracking = Tracking()
            tracking.cost = paid[event.id]?.amount
            tracking.currency = paid[event.id]?.currency ?? ""
            return tracking
        }
    }

    /// Yen and Taiwan dollars added up in yen, through the euro: NT$1,000 is
    /// 1000 / 36 euros, which is 5,000 yen.
    @Test func addsUpTicketsPaidInSeveralCurrencies() {
        let stats = stats(paying: ["a": Money(amount: 9000, currency: "JPY"),
                                   "b": Money(amount: 1000, currency: "TWD")],
                          in: "JPY", at: Self.rates)
        #expect(stats.tickets.map(\.id) == ["a", "b"])
        #expect(abs(stats.ticketSpending - 14_000) < 0.001)
        #expect(stats.isConverted)
        #expect(stats.unconvertedTickets == 0)
        // Paid in two currencies, so there is no one figure as it was paid.
        #expect(stats.paidCurrency == nil)
        #expect(!stats.showsPaid)
        #expect(stats.paidSpending == nil)
    }

    /// Every ticket paid in yen and read in yuan: each figure can also say
    /// what it was in yen, exactly.
    @Test func readsYenInAnotherCurrency() {
        let stats = stats(paying: ["a": Money(amount: 9000, currency: "JPY"),
                                   "b": Money(amount: 18000, currency: "JPY")],
                          in: "CNY", at: Self.rates)
        #expect(abs(stats.ticketSpending - 1125) < 0.001)
        #expect(stats.paidCurrency == "JPY")
        #expect(stats.showsPaid)
        #expect(stats.paidSpending == Money(amount: 27000, currency: "JPY"))
        #expect(stats.averagePaid == 13500)
        #expect(stats.tickets.first?.paid == Money(amount: 18000, currency: "JPY"))
        #expect(stats.ticketTypes.first?.paidAverage == Money(amount: 13500, currency: "JPY"))
    }

    /// With no rates on the device, a ticket paid in another currency is left
    /// out and counted — never read as though it were yen.
    @Test func leavesOutWhatTheRatesCannotConvert() {
        let stats = stats(paying: ["a": Money(amount: 9000, currency: "JPY"),
                                   "b": Money(amount: 1000, currency: "TWD")],
                          in: "JPY", at: nil)
        #expect(stats.tickets.map(\.id) == ["a"])
        #expect(stats.ticketSpending == 9000)
        #expect(stats.unconvertedTickets == 1)
        #expect(!stats.isConverted)
    }

    @Test func readsRatesThroughTheirBase() {
        #expect(Self.rates.rate(from: "JPY", to: "JPY") == 1)
        #expect(Self.rates.rate(from: "EUR", to: "TWD") == 36)
        #expect(Self.rates.rate(from: "TWD", to: "EUR") == 1.0 / 36)
        #expect(Self.rates.rate(from: "TWD", to: "JPY") == 5)
        #expect(Self.rates.rate(from: "JPY", to: "XYZ") == nil)
    }

    @Test func tallyByYearFillsTheGaps() {
        let years = stats.tally(by: .year)
        #expect(years.map(\.value) == [2023, 2024, 2025])
        #expect(years.map(\.count) == [1, 0, 3])
    }

    @Test func tallyByMonthHasTwelveColumns() {
        let months = stats.tally(by: .month)
        #expect(months.count == 12)
        #expect(months.map(\.count).reduce(0, +) == 4)
        #expect(months[2].count == 1)
    }

    @Test func tallyByWeekdayHasSevenColumns() {
        let days = stats.tally(by: .weekday)
        #expect(days.count == 7)
        #expect(days.map(\.count).reduce(0, +) == 4)
    }

    @Test func anEmptyLibraryAddsUpToNothing() {
        let empty = PassportStats(events: []) { _ in Tracking() }
        #expect(empty.totalEvents == 0)
        #expect(empty.topLotteries.isEmpty)
        #expect(empty.lotteryTally.winRate == nil)
        #expect(empty.tickets.isEmpty)
        #expect(empty.averageTicketPrice == 0)
        #expect(empty.highestTicketPrice == nil)
        #expect(empty.tally(by: .year).isEmpty)
        #expect(empty.firstEvent == nil)
    }

    @Test func scopesByYear() {
        #expect(PassportStats.years(of: Self.events) == [2025, 2023])
        #expect(PassportStats.events(Self.events, in: .year(2025)).map(\.id) == ["b", "c", "d"])
        #expect(PassportStats.events(Self.events, in: .allTime).count == 4)
    }

    /// All Time is a year's only where the library has no other, and then no
    /// chip offers the year.
    @Test func offersAReviewOfOneYearAlone() {
        #expect(PassportStats.reviewYear(in: .year(2025), of: [2025, 2023]) == 2025)
        #expect(PassportStats.reviewYear(in: .allTime, of: [2025, 2023]) == nil)
        #expect(PassportStats.reviewYear(in: .allTime, of: [2025]) == 2025)
        #expect(PassportStats.reviewYear(in: .allTime, of: []) == nil)
    }

    /// A year ends as Japan's does, whatever clock the reader is on.
    @Test func aYearIsOverOnceJapanIsInTheNext() {
        #expect(!PassportStats.isOver(2026, at: Fixtures.date(2026, 12, 31, 23, 59)))
        #expect(PassportStats.isOver(2026, at: Fixtures.date(2027, 1, 1)))
        #expect(PassportStats.isOver(2025, at: Fixtures.date(2026, 12, 16)))
    }

    /// A zone as far east as the calendar goes, so its New Year's midnight is
    /// still the 31st of December wherever the tests happen to run.
    @Test func readsTheYearWhereTheEventWasHeld() {
        let kiritimati = TimeZone(identifier: "Pacific/Kiritimati")!
        let newYear = Fixtures.event(date: Fixtures.date(2026, 1, 1, in: kiritimati),
                                     timeZone: kiritimati)
        #expect(PassportStats.year(of: newYear) == 2026)
        #expect(PassportStats.years(of: [newYear]) == [2026])
        #expect(PassportStats(events: [newYear]) { _ in Tracking() }
            .tally(by: .year).map(\.value) == [2026])
    }

    /// A finish typed earlier than the start is read as the next morning, and
    /// an event that long is a typo, not the longest event on record.
    @Test func leavesOutAnEventThatWrappedRoundTheClock() {
        let events = [
            Fixtures.event(id: "typo", date: Fixtures.date(2024, 5, 1),
                           startsAt: Fixtures.date(2024, 5, 1, 18, 0),
                           endsAt: Fixtures.date(2024, 5, 2, 17, 30)),
            Fixtures.event(id: "allnight", date: Fixtures.date(2024, 6, 1),
                           startsAt: Fixtures.date(2024, 6, 1, 22, 0),
                           endsAt: Fixtures.date(2024, 6, 2, 5, 0)),
        ]
        let stats = PassportStats(events: events) { _ in Tracking() }
        #expect(stats.timedEvents == 1)
        #expect(stats.totalDuration == 7 * 3600)
        #expect(stats.spans.map(\.event.id) == ["allnight"])
    }

    /// A copy stored before the page reader put the times in order holds the
    /// morning's end on the day the show began: read as the next morning,
    /// as everywhere else, rather than left out as untimed.
    @Test func readsAnAllNighterStoredOutOfOrder() {
        let events = [
            Fixtures.event(id: "allnight", date: Fixtures.date(2024, 6, 1),
                           startsAt: Fixtures.date(2024, 6, 1, 22, 0),
                           endsAt: Fixtures.date(2024, 6, 1, 5, 0)),
            Fixtures.event(id: "typo", date: Fixtures.date(2024, 5, 1),
                           startsAt: Fixtures.date(2024, 5, 1, 18, 0),
                           endsAt: Fixtures.date(2024, 5, 1, 17, 30)),
        ]
        let stats = PassportStats(events: events) { _ in Tracking() }
        #expect(stats.spans.map(\.event.id) == ["allnight"])
        #expect(stats.totalDuration == 7 * 3600)
    }

    /// Events of equal length keep one order: by the date, then the id.
    @Test func ordersEventsOfEqualLengthByDate() {
        let events = ["x", "w", "v", "u"].enumerated().map { index, id in
            Fixtures.event(id: id, date: Fixtures.date(2024, 1, 1 + index),
                           startsAt: Fixtures.date(2024, 1, 1 + index, 18, 0),
                           endsAt: Fixtures.date(2024, 1, 1 + index, 20, 0))
        }
        let stats = PassportStats(events: events) { _ in Tracking() }
        #expect(stats.spans.map(\.event.id) == ["x", "w", "v", "u"])
    }
}
