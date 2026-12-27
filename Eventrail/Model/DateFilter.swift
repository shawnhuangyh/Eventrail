import SwiftUI

/// When a list of events is held to — Following's, picked in
/// ``DateFilterSheet``: anything, a span from today, or the days the reader
/// picked on a calendar.
///
/// Counted in written dates, as ``Event/daysAway`` counts them: an event
/// is on the day its hall's page prints (``Event/localDay``), whatever the
/// hour, and every day here is Gregorian.
enum DateFilter: Hashable {
    case any
    /// A rolling span from today — see ``Window``.
    case next(Window)
    /// The days from the first to the last, both included.
    case days(ClosedRange<CalendarDay>)

    /// The spans offered beside a range of the reader's own: rolling ones
    /// rather than "this week" or "this month", which near their end hold
    /// almost nothing.
    enum Window: CaseIterable, Hashable {
        case week, month, threeMonths, sixMonths

        var label: LocalizedStringKey {
            switch self {
            case .week: "Next 7 Days"
            case .month: "Next 30 Days"
            case .threeMonths: "Next 3 Months"
            case .sixMonths: "Next 6 Months"
            }
        }

        /// The days the span covers from `now`: today and the six after it
        /// are the next seven, and the months are as the calendar has them,
        /// so three months from 30 November is the end of February.
        func days(asOf now: Date = .now) -> ClosedRange<CalendarDay> {
            let calendar = Calendar.gregorian()
            let today = calendar.startOfDay(for: now)
            let (unit, count): (Calendar.Component, Int) = switch self {
            case .week: (.day, 7)
            case .month: (.day, 30)
            case .threeMonths: (.month, 3)
            case .sixMonths: (.month, 6)
            }
            let end = calendar.date(byAdding: unit, value: count, to: today) ?? today
            // Cut short to a month with no such day, the end is the span's
            // last day already.
            let isCutShort = unit == .month
                && calendar.component(.day, from: end) < calendar.component(.day, from: today)
            let last = isCutShort ? end : max(today, calendar.date(byAdding: .day, value: -1, to: end) ?? today)
            return CalendarDay(today, in: calendar) ... CalendarDay(last, in: calendar)
        }
    }

    var isNarrowing: Bool { self != .any }

    /// The days the filter covers, nil where it covers every day — what a
    /// range picked on the calendar opens on.
    func days(asOf now: Date = .now) -> ClosedRange<CalendarDay>? {
        switch self {
        case .any: nil
        case .next(let window): window.days(asOf: now)
        case .days(let days): days
        }
    }

    /// Whether `event` falls on one of the days.
    func contains(_ event: Event, asOf now: Date = .now) -> Bool {
        contains(Self.day(of: event), asOf: now)
    }

    /// Whether `day` is one of the days: a span runs from today.
    func contains(_ day: CalendarDay, asOf now: Date = .now) -> Bool {
        !isBefore(day, asOf: now) && !isAfter(day, asOf: now)
    }

    /// The same for an event on a list of what is still on — Following's —
    /// where a day before today is a show running past midnight, still on,
    /// and so counted as today's.
    func holds(stillOn event: Event, asOf now: Date = .now) -> Bool {
        let today = CalendarDay(now, in: .gregorian())
        return contains(max(Self.day(of: event), today), asOf: now)
    }

    /// Whether `day` falls before every day the filter covers — what a
    /// listing in date order is read past, or stops at.
    func isBefore(_ day: CalendarDay, asOf now: Date = .now) -> Bool {
        switch self {
        case .any: false
        case .next: day < CalendarDay(now, in: .gregorian())
        case .days(let days): day < days.lowerBound
        }
    }

    /// Whether `day` falls after every day the filter covers.
    func isAfter(_ day: CalendarDay, asOf now: Date = .now) -> Bool {
        switch self {
        case .any: false
        case .next(let window): day > window.days(asOf: now).upperBound
        case .days(let days): day > days.upperBound
        }
    }

    /// The written day an event is on, as a day of the Gregorian calendar.
    static func day(of event: Event) -> CalendarDay {
        CalendarDay(event.localDay, in: .gregorian())
    }

    /// The range a tap on `day` leaves, on a calendar holding `range`: two
    /// taps make a range — the first closes it onto the day it runs from, the
    /// second opens it out to the day it runs to — and a tap on a range
    /// already made starts the next one.
    ///
    /// Whichever way round the two taps come, the earlier day is the start:
    /// the range is built from the pair rather than assigned to an end. The
    /// nearer end used to move to the day tapped instead, which falls apart
    /// over a long range — the second tap of a short one is nearly always
    /// nearer the end just set, so the range could never be closed.
    static func range(_ range: ClosedRange<CalendarDay>, tapping day: CalendarDay) -> ClosedRange<CalendarDay> {
        guard range.lowerBound == range.upperBound else { return day ... day }
        let anchor = range.lowerBound
        return min(anchor, day) ... max(anchor, day)
    }

    /// What the filter holds a list to, in as few words as will say it: All,
    /// the span, or the days — the year said only where it is not this one.
    var summary: Text {
        switch self {
        case .any: Text("All")
        case .next(let window): Text(window.label)
        case .days(let days): Text(verbatim: Self.written(days))
        }
    }

    /// A range of days written out — "Dec 3 – Jan 14", or one day alone.
    static func written(_ days: ClosedRange<CalendarDay>, asOf now: Date = .now) -> String {
        let calendar = Calendar.gregorian()
        let start = days.lowerBound.date(in: calendar)
        let end = days.upperBound.date(in: calendar)
        let thisYear = CalendarDay(now, in: calendar).year
        let showsYear = days.lowerBound.year != thisYear || days.upperBound.year != thisYear
        guard start < end else {
            var style = Date.FormatStyle.gregorian().month(.abbreviated).day()
            if showsYear { style = style.year() }
            return start.formatted(style)
        }
        var style = Date.IntervalFormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .month(.abbreviated).day()
        if showsYear { style = style.year() }
        return (start ..< end).formatted(style)
    }
}
