import SwiftUI

/// When a list is held to, opened from Date in the capsule at the list's foot
/// (``DateMenuItem``) and built as the Area sheet is (``FilterSheetFrame``):
/// All Dates, which holds nothing back, alone at the head; the spans from
/// today as tiles, each with how many events it leaves; and a range of the
/// reader's own, picked on the system's calendar (``SystemRangeCalendar``).
///
/// One choice at a time: a span picked again, or the range's row, lets it go.
/// The range opens on what was chosen before it — a span's own days, or every
/// day the list reaches — so turning it on moves nothing, and the reader
/// pulls it in from there.
struct DateFilterSheet: View {
    @State private var detent = PresentationDetent.medium

    @Binding var filter: DateFilter
    /// What every count in here is counted out of: the list as the rest of
    /// its filter leaves it. Nil for a search, read from the site a page at a
    /// time, whose whole nothing here knows: no counts.
    let events: [Event]?
    /// The first day a range may start on, where days before it hold
    /// nothing to find — today, on Following, whose dates are all ahead and
    /// where a day before it is a show still running, counted as today's.
    var earliest: CalendarDay?

    var body: some View {
        let days = events?.map { event in
            let day = DateFilter.day(of: event)
            return earliest.map { max(day, $0) } ?? day
        }
        let matching = days?.count { filter.contains($0) }
        FilterSheetFrame(title: "Date", counts: days.map { (matching: matching ?? 0, total: $0.count) },
                         detent: $detent) {
            FilterChoiceRow(isOn: filter == .any, title: Text("All Dates"), count: days?.count) {
                filter = .any
            }
            .padding(.bottom, 8)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                      spacing: 8) {
                ForEach(DateFilter.Window.allCases, id: \.self) { window in
                    FilterChoiceTile(name: Text(window.label),
                                     count: days?.count { DateFilter.next(window).contains($0) },
                                     isOn: filter == .next(window)) {
                        filter = filter == .next(window) ? .any : .next(window)
                    }
                }
            }

            FilterChoiceRow(isOn: range != nil, title: Text("Custom Range"),
                            detail: range.map { Text(verbatim: DateFilter.written($0)) },
                            count: range == nil ? nil : matching) {
                if range == nil {
                    filter = .days(opening(over: days ?? []))
                    detent = .large
                } else {
                    filter = .any
                }
            }
            .padding(.top, 16)

            if let range {
                rangeCard(range)
            }
        }
    }

    /// The range picked, while one is.
    private var range: ClosedRange<CalendarDay>? {
        if case .days(let days) = filter { days } else { nil }
    }

    /// What a range opens on: the span it takes over, or every day the list
    /// reaches — and with nothing on it, the next thirty days.
    private func opening(over days: [CalendarDay]) -> ClosedRange<CalendarDay> {
        if let span = filter.days() { return span }
        guard var first = days.min(), let last = days.max() else { return DateFilter.Window.month.days() }
        if let earliest { first = max(first, earliest) }
        return first ... max(first, last)
    }

    private func rangeCard(_ range: ClosedRange<CalendarDay>) -> some View {
        SystemRangeCalendar(days: Binding(get: { range }, set: { filter = .days($0) }), earliest: earliest)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .panel(cornerRadius: 22)
    }
}

/// A range of days on the system's own calendar, `UICalendarView`.
///
/// iOS has no selection for a range — a calendar picks one day, several, or
/// a week — so this is its several-days selection driven as a range: told by
/// its delegate which day was tapped, the range is worked out
/// (``DateFilter/range(_:tapping:)``) and written back over the selection
/// whole, so what the calendar shows is always the range and nothing else.
///
/// Not SwiftUI's `MultiDatePicker`, which wraps the same calendar but only
/// hands back the set it ended on: a range handed to it day by day and read
/// back by what changed fell out of step with it, a tap inside the range
/// unpicking that day on its face and moving nothing on the filter.
///
/// Gregorian, as every day the app counts is, opened on the range's month.
/// Days before `earliest` are the system's own unavailable days: greyed, not
/// picked, and no month before its own to page back to.
struct SystemRangeCalendar: UIViewRepresentable {
    @Binding var days: ClosedRange<CalendarDay>
    var earliest: CalendarDay?

    private static let calendar = Calendar.gregorian()
    /// What the calendar matches its days by. The calendar and the era
    /// belong in it, as the view fills both in on everything it hands back.
    private static let fields: Set<Calendar.Component> = [.calendar, .era, .year, .month, .day]

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = Self.calendar
        view.locale = .autoupdatingCurrent
        view.tintColor = UIColor(resource: .brandTint)
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.availableDateRange = available
        let selection = UICalendarSelectionMultiDate(delegate: context.coordinator)
        selection.selectedDates = components(of: days)
        view.selectionBehavior = selection
        let shown = max(days.lowerBound, earliest ?? days.lowerBound)
        view.visibleDateComponents = Self.calendar.dateComponents(
            [.calendar, .era, .year, .month], from: shown.date(in: Self.calendar))
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        context.coordinator.parent = self
        // Moved on at midnight, as `earliest` is today's.
        if view.availableDateRange != available { view.availableDateRange = available }
        guard let selection = view.selectionBehavior as? UICalendarSelectionMultiDate,
              Set(selection.selectedDates.compactMap(Self.day(of:))) != Set(components(of: days).compactMap(Self.day(of:)))
        else { return }
        selection.setSelectedDates(components(of: days), animated: true)
    }

    /// Every day from `earliest` on, or every day.
    private var available: DateInterval {
        DateInterval(start: earliest?.date(in: Self.calendar) ?? .distantPast, end: .distantFuture)
    }

    /// As tall as the month on screen needs, at the width offered.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UICalendarView, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        let fitted = view.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                  withHorizontalFittingPriority: .required,
                                                  verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: fitted.height)
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionMultiDateDelegate {
        var parent: SystemRangeCalendar

        init(parent: SystemRangeCalendar) {
            self.parent = parent
        }

        func multiDateSelection(_ selection: UICalendarSelectionMultiDate, canSelectDate dateComponents: DateComponents) -> Bool {
            guard let earliest = parent.earliest, let day = SystemRangeCalendar.day(of: dateComponents) else { return true }
            return day >= earliest
        }

        func multiDateSelection(_ selection: UICalendarSelectionMultiDate, didSelectDate dateComponents: DateComponents) {
            tapped(dateComponents, on: selection)
        }

        func multiDateSelection(_ selection: UICalendarSelectionMultiDate, didDeselectDate dateComponents: DateComponents) {
            tapped(dateComponents, on: selection)
        }

        /// A tap, whether the calendar took it for picking a day or for
        /// letting one go: either way, the next range — written back over
        /// the selection at once, so it never shows anything else.
        private func tapped(_ components: DateComponents, on selection: UICalendarSelectionMultiDate) {
            guard let day = SystemRangeCalendar.day(of: components) else { return }
            let range = DateFilter.range(parent.days, tapping: day)
            selection.setSelectedDates(parent.components(of: range), animated: true)
            parent.days = range
        }

        /// A month of five weeks and one of six stand at different heights.
        func calendarView(_ calendarView: UICalendarView, didChangeVisibleDateComponentsFrom previous: DateComponents) {
            calendarView.invalidateIntrinsicContentSize()
        }
    }

    // MARK: - Days and the calendar's components

    private static func day(of components: DateComponents) -> CalendarDay? {
        guard let year = components.year, let month = components.month, let day = components.day else { return nil }
        return CalendarDay(year: year, month: month, day: day)
    }

    private static func everyDay(of range: ClosedRange<CalendarDay>) -> Set<CalendarDay> {
        var days: Set<CalendarDay> = []
        var date = range.lowerBound.date(in: calendar)
        let last = range.upperBound.date(in: calendar)
        while date <= last {
            days.insert(CalendarDay(date, in: calendar))
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
        }
        return days
    }

    /// The range as the calendar's selection, less any day before `earliest`
    /// — a range picked before midnight, on a sheet still open after it.
    private func components(of range: ClosedRange<CalendarDay>) -> [DateComponents] {
        Self.everyDay(of: range).filter { $0 >= earliest ?? $0 }.sorted()
            .map { Self.calendar.dateComponents(Self.fields, from: $0.date(in: Self.calendar)) }
    }
}

/// The Date row of a list's capsule (``ListMenu``): what the list is held to
/// by date, opening ``DateFilterSheet`` — a range is picked on a calendar,
/// which a menu has no room for.
struct DateMenuItem: View {
    let filter: DateFilter
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Label("Date", systemImage: "calendar")
            filter.summary
        }
    }
}
