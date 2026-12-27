import Foundation

/// How one of a year's totals stands against the year before's.
nonisolated struct PassportChange: Hashable {
    /// A count by how many, an amount by how much of what it was, and a rate
    /// by its points: a win rate gone from 40% to 48% is up 8 points, where
    /// "+8%" could be read as either.
    enum Amount: Hashable {
        case count(Int)
        case percent(Int)
        case points(Int)
    }

    let amount: Amount
    /// The year it is against.
    let year: Int
    /// Whether that year was counted only up to the same day.
    let isToDate: Bool

    /// The amount with its sign, and ±0 where nothing moved: "+5", "-12%".
    /// Points are without their unit, which is a word to translate.
    var figure: String {
        switch amount {
        case .count(let count), .points(let count):
            count == 0 ? "±" + count.formatted() : count.formatted(.number.sign(strategy: .always()))
        case .percent(let percent):
            percent == 0 ? "±" + percent.formatted(.percent)
                : percent.formatted(.percent.sign(strategy: .always()))
        }
    }
}

/// A year on the Passport against the one before it.
///
/// While the year is still running, the one before is counted only up to the
/// same day: against the whole of it, every March would be down by 80%. An
/// event then counts once its day, a year on, is over in Japan, where
/// ``PassportStats/isOver(_:at:)`` has the year end too.
///
/// A total with nothing to stand against has no change, rather than one from
/// zero: a year with no prices written is not a year of free tickets.
nonisolated struct PassportComparison {
    /// The year compared with.
    let year: Int
    /// Whether only the part of it up to the same day is counted.
    let isToDate: Bool
    /// What the reader went to in that part of it, for the songs heard there
    /// (``songs(_:before:)``).
    let attended: [Event]

    let events: PassportChange?
    let time: PassportChange?
    let winRate: PassportChange?
    let spending: PassportChange?

    /// `stats`, read over `scope`, against the year before — nil over all
    /// time, and where the library has nothing in that year. `attended` and
    /// `past` are the whole library's, as ``PassportStats`` is handed a slice
    /// of each.
    init?(of stats: PassportStats, in scope: PassportScope, attended: [Event], past: [Event],
          rates: CurrencyRates? = nil, at now: Date = .now, tracking: (Event) -> Tracking) {
        guard case .year(let current) = scope else { return nil }
        let year = current - 1
        let isToDate = !PassportStats.isOver(current, at: now)
        let applied = PassportStats.events(past, in: .year(year))
        guard !applied.isEmpty else { return nil }
        let went = PassportStats.events(attended, in: .year(year))

        let today = CalendarDay(now, in: .gregorian(in: Event.publishedZone))
        func isCounted(_ event: Event) -> Bool {
            var day = CalendarDay(event.date, in: .gregorian(in: event.timeZone))
            day.year = current
            return day < today
        }
        let before = PassportStats(events: went.filter(isCounted), lotteriesOf: applied.filter(isCounted),
                                   currency: stats.currency, rates: rates,
                                   countsLotteryCost: stats.countsLotteryCost, tracking: tracking)

        self.year = year
        self.isToDate = isToDate
        self.attended = before.events

        func change(_ amount: PassportChange.Amount?) -> PassportChange? {
            amount.map { PassportChange(amount: $0, year: year, isToDate: isToDate) }
        }
        // None by the same day is a count like any other, in a year the
        // reader did go out in.
        events = change(went.isEmpty ? nil : .count(stats.totalEvents - before.totalEvents))
        time = change(Self.percent(stats.totalDuration, of: before.totalDuration))
        winRate = change(Self.points(stats.lotteryTally.winRate, from: before.lotteryTally.winRate))
        // A ticket no rate could convert is missing from its total.
        spending = change(stats.unconvertedTickets + before.unconvertedTickets > 0
            ? nil : Self.percent(stats.ticketSpending, of: before.ticketSpending))
    }

    /// The songs heard, against those heard at ``attended`` — either nil while
    /// some of its set lists are still to be read, as the count would move.
    func songs(_ heard: Int?, before: Int?) -> PassportChange? {
        guard let heard, let before, before > 0 else { return nil }
        return PassportChange(amount: .count(heard - before), year: year, isToDate: isToDate)
    }

    private static func percent(_ now: Double, of before: Double) -> PassportChange.Amount? {
        before > 0 ? .percent(Int(((now / before - 1) * 100).rounded())) : nil
    }

    /// Between the two rates as the card prints them, in whole percents, so
    /// that it is what a reader turning from one year to the other works out.
    private static func points(_ now: Double?, from before: Double?) -> PassportChange.Amount? {
        guard let now, let before else { return nil }
        func printed(_ rate: Double) -> Int { Int((rate * 100).rounded(.toNearestOrEven)) }
        return .points(printed(now) - printed(before))
    }
}
