import SwiftUI

/// Which days a list is held to — Following's and Search's, under Date: Any Time, the spans
/// from today and a range of the reader's own, as chips in one card, each with
/// how many events it leaves. Under them, while the count is known, how the
/// list's events fall week by week over the next six months, the weeks the
/// choice covers in the tint (``WeekStrip``); and once Custom is picked, the
/// range's two ends over the system's calendar, a dot under every day that
/// holds an event (``SystemRangeCalendar``).
///
/// A part of ``FilterSheet``. One choice at a time. The range opens on what
/// was chosen before it — a span's own days, or every day the list reaches —
/// so turning it on moves nothing, and the reader pulls it in from there.
struct DateFilterSection: View {
    @Binding var filter: DateFilter
    /// What every count in here is counted out of: the list as the rest of
    /// its filter leaves it. Nil for a search, read from the site a page at a
    /// time, whose whole nothing here knows: no counts, no weeks, no dots.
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
        FilterSection(title: "Date", summary: filter == .any ? Text("Any Time") : filter.summary) {
            VStack(alignment: .leading, spacing: 14) {
                FlowLayout(spacing: 7) {
                    FilterChip(label: Text("Any Time"), count: days?.count, isOn: filter == .any) {
                        filter = .any
                    }
                    ForEach(DateFilter.Window.allCases, id: \.self) { window in
                        FilterChip(label: Text(window.label),
                                   count: days?.count { DateFilter.next(window).contains($0) },
                                   isOn: filter == .next(window)) {
                            filter = .next(window)
                        }
                    }
                    FilterChip(label: range == nil ? Text("Custom…") : Text("Custom"), isOn: range != nil) {
                        if range == nil { filter = .days(opening(over: days ?? [])) }
                    }
                }

                if let range {
                    rangePicker(range, marked: Set(days ?? []))
                } else if let days {
                    WeekStrip(days: days, filter: filter)
                }
            }
            .padding(14)
            .panel(cornerRadius: 22)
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

    private func rangePicker(_ range: ClosedRange<CalendarDay>, marked: Set<CalendarDay>) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                end(Text("From"), range.lowerBound)
                end(Text("To"), range.upperBound)
            }
            SystemRangeCalendar(days: Binding(get: { range }, set: { filter = .days($0) }),
                                earliest: earliest, marked: marked)
        }
        .padding(.top, 12)
        .overlay(alignment: .top) { Divider() }
    }

    /// One end of the range, as the calendar under it last left it.
    private func end(_ name: Text, _ day: CalendarDay) -> some View {
        let calendar = Calendar.gregorian()
        var style = Date.FormatStyle.gregorian().weekday(.abbreviated).month(.abbreviated).day()
        if day.year != CalendarDay(.now, in: calendar).year { style = style.year() }
        return VStack(alignment: .leading, spacing: 2) {
            name
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(day.date(in: calendar).formatted(style))
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.fill.tertiary))
        .accessibilityElement(children: .combine)
    }
}

/// How the list's events fall over the next six months, a bar a week from
/// today, the weeks the filter covers in the tint — so a span is picked
/// knowing what it reaches, and a quiet stretch shows before it is picked.
///
/// Each bar is as tall as its week is busy beside the busiest. Under them,
/// today and every other month as it begins.
struct WeekStrip: View {
    /// The day of every event counted — a show still running from the night
    /// before already brought on to today.
    let days: [CalendarDay]
    let filter: DateFilter

    private static let weeks = 26

    var body: some View {
        let calendar = Calendar.gregorian()
        let today = calendar.startOfDay(for: .now)
        let counts = counts(from: today, in: calendar)
        let most = max(1, counts.max() ?? 0)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(counts.indices, id: \.self) { week in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(covers(week, from: today, in: calendar) ? AnyShapeStyle(Color.brandTint)
                                                                       : AnyShapeStyle(.quaternary))
                        .frame(height: max(3, 44 * CGFloat(counts[week]) / CGFloat(most)))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 44, alignment: .bottom)
            .animation(.snappy, value: filter)

            labels(from: today, in: calendar)
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Events per week over the next six months"))
    }

    private func counts(from today: Date, in calendar: Calendar) -> [Int] {
        var counts = Array(repeating: 0, count: Self.weeks)
        for day in days {
            guard let offset = calendar.dateComponents([.day], from: today, to: day.date(in: calendar)).day,
                  offset >= 0, offset / 7 < Self.weeks
            else { continue }
            counts[offset / 7] += 1
        }
        return counts
    }

    /// Whether any day of the week falls within the filter.
    private func covers(_ week: Int, from today: Date, in calendar: Calendar) -> Bool {
        guard let start = calendar.date(byAdding: .day, value: week * 7, to: today),
              let end = calendar.date(byAdding: .day, value: 6, to: start)
        else { return false }
        return !filter.isAfter(CalendarDay(start, in: calendar)) && !filter.isBefore(CalendarDay(end, in: calendar))
    }

    /// Today at the leading edge, then every other month from the first that
    /// begins clear of it, each over the week it begins in.
    private func labels(from today: Date, in calendar: Calendar) -> some View {
        var months: [(week: Int, date: Date)] = []
        var month = calendar.dateInterval(of: .month, for: today)?.end
        while let start = month,
              let offset = calendar.dateComponents([.day], from: today, to: start).day,
              offset / 7 < Self.weeks - 2 {
            if offset / 7 >= 3 { months.append((offset / 7, start)) }
            month = calendar.date(byAdding: .month, value: 1, to: start)
        }
        let shown = months.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
        return GeometryReader { proxy in
            let step = (proxy.size.width + 3) / CGFloat(Self.weeks)
            ZStack(alignment: .topLeading) {
                Text("Today")
                ForEach(shown, id: \.week) { month in
                    Text(month.date.formatted(.gregorian().month(.abbreviated)))
                        .offset(x: step * CGFloat(month.week))
                }
            }
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.secondary)
        .frame(height: 12)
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
/// picked, and no month before its own to page back to. A day in `marked` —
/// one an event of the list falls on — carries the system's own dot under it.
struct SystemRangeCalendar: UIViewRepresentable {
    @Binding var days: ClosedRange<CalendarDay>
    var earliest: CalendarDay?
    var marked: Set<CalendarDay> = []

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
        context.coordinator.marked = marked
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
        // The dots follow the rest of the filter: only the days that gained
        // or lost one are drawn again.
        let changed = context.coordinator.marked.symmetricDifference(marked)
        if !changed.isEmpty {
            context.coordinator.marked = marked
            view.reloadDecorations(forDateComponents: changed.map(Self.components(of:)), animated: true)
        }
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
        /// The days the calendar was last told carry a dot.
        var marked: Set<CalendarDay> = []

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

        /// The system's own small dot, in the tint, under a day an event of
        /// the list falls on.
        func calendarView(_ calendarView: UICalendarView, decorationFor dateComponents: DateComponents) -> UICalendarView.Decoration? {
            guard let day = SystemRangeCalendar.day(of: dateComponents), marked.contains(day) else { return nil }
            return .default(color: UIColor(resource: .brandTint), size: .small)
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

    private static func components(of day: CalendarDay) -> DateComponents {
        calendar.dateComponents(fields, from: day.date(in: calendar))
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
        Self.everyDay(of: range).filter { $0 >= earliest ?? $0 }.sorted().map(Self.components(of:))
    }
}
