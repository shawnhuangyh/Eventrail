import Foundation

/// A day on the calendar, with no time and no clock: the day a ticket site
/// says results are out, which is the same day wherever the reader is.
///
/// Kept as `2026-10-12`, so a record reads the same in every zone and in the
/// CloudKit Console — a Gregorian year, month and day, whatever calendar the
/// phone that wrote it is set to. Every `calendar` handed in below is read
/// for its clock alone; the day is counted on the Gregorian calendar
/// (``Foundation/Calendar/gregorian(in:)``). Taken from the reader's own on a
/// phone set to the Japanese calendar, the day was kept as `0008-10-12` — the
/// year of Reiwa — and read back on every other device as the year 8.
nonisolated struct CalendarDay: Hashable, Comparable, Sendable {
    var year: Int
    var month: Int
    var day: Int

    /// The day a moment falls on, on `calendar`'s clock — the reader's, by
    /// default.
    init(_ date: Date, in calendar: Calendar = .current) {
        let parts = calendar.asGregorian.dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 1970
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Midnight starting the day, on `calendar`'s clock.
    func date(in calendar: Calendar = .current) -> Date {
        calendar.asGregorian.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    /// Whole days from today to this one: 0 today, negative once it is past.
    func daysAway(from now: Date = .now, in calendar: Calendar = .current) -> Int {
        let counted = calendar.asGregorian
        return counted.dateComponents([.day], from: counted.startOfDay(for: now), to: date(in: counted)).day ?? 0
    }

    static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    var text: String { String(format: "%04d-%02d-%02d", year, month, day) }

    init?(text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        let year = Self.gregorianYear(parts[0])
        // A day its month does not have — the 31st of February, only ever in
        // a record damaged or written by hand, since nothing here writes one
        // — is read as the month's last, not rolled on into the next month,
        // where ``date(in:)`` put it days later than anything written. Held
        // to the month rather than refused, so the record holding it reads.
        self.init(year: year, month: parts[1], day: min(parts[2], Self.days(inMonth: parts[1], of: year)))
    }

    /// How many days `month` of `year` has.
    private static func days(inMonth month: Int, of year: Int) -> Int {
        switch month {
        case 2: isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// The Gregorian year a kept year stands for. The builds before every day
    /// was counted on the Gregorian calendar kept the year of the reader's own:
    /// on a phone set to the Japanese calendar the year of Reiwa (8 for 2026),
    /// on one set to the Buddhist calendar the Buddhist Era (2569). Neither is
    /// a year a results day falls in, so each is read back as the year it
    /// was — save a day picked in Heisei, early in 2019, which reads as Reiwa
    /// and cannot be told apart.
    ///
    /// Read so and not written back: the old column is never written again,
    /// and the first change to the list moves it into rows of this build's
    /// own (``LibraryLottery``).
    private static func gregorianYear(_ year: Int) -> Int {
        switch year {
        case 1 ..< 100: year + 2018
        case 2400...: year - 543
        default: year
        }
    }
}

nonisolated extension CalendarDay: Codable {
    init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let day = CalendarDay(text: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "Not a day: \(text)"))
        }
        self = day
    }

    func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(text)
    }
}

nonisolated extension CalendarDay {
    /// How many days either side of today On This Day looks, so a show is
    /// brought back in the days around it rather than on its one day a year.
    static let memoryReach = 3

    /// A day coming round again in a later year.
    struct Round: Equatable, Sendable {
        /// How many years on it is — one at the least.
        let years: Int
        /// How many days from today: 0 today, negative once it is past.
        let days: Int
    }

    /// This day's coming round nearest `today`, where that is within
    /// ``memoryReach`` of it. What On This Day reads its memories by, in the
    /// app and on its widget.
    ///
    /// Looked for in the years either side as well: at New Year, a 30th of
    /// December comes round in the year before. The day itself is never one,
    /// so what was gone to the day before yesterday is no memory yet.
    ///
    /// The 29th of February comes round on the 28th in a year without one, so
    /// an event on a leap day comes round every year rather than every fourth.
    func comesRound(near today: CalendarDay) -> Round? {
        (today.year - 1 ... today.year + 1).lazy
            .filter { $0 > year }
            .map { Round(years: $0 - year, days: held(to: $0).serial - today.serial) }
            .first { abs($0.days) <= Self.memoryReach }
    }

    /// The first day, `first` or after it, this one comes round on.
    func comingRound(from first: CalendarDay) -> CalendarDay? {
        (first.year ... first.year + 1).lazy.filter { $0 > year }.map(held(to:)).first { $0 >= first }
    }

    /// Whether this day comes round on `today` itself.
    func comesRound(on today: CalendarDay) -> Bool { comesRound(near: today)?.days == 0 }

    /// The same month and day of another year, or its month's last.
    private func held(to year: Int) -> CalendarDay {
        CalendarDay(year: year, month: month, day: min(day, Self.days(inMonth: month, of: year)))
    }

    /// Days counted from one far-off day, to tell how far apart two are
    /// without a calendar: every event of the library is asked as the Me tab
    /// is drawn. Counted in years starting in March, whose leap day is last.
    private var serial: Int {
        let year = month > 2 ? year : year - 1
        let month = month > 2 ? month - 3 : month + 9
        return year * 365 + year / 4 - year / 100 + year / 400 + (month * 153 + 2) / 5 + day
    }

    private static func isLeapYear(_ year: Int) -> Bool {
        year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400))
    }
}
