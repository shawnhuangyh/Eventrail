import RelevanceKit
import SwiftUI
import WidgetKit

/// The next event in the library on the watch face — how many days are left,
/// and on the day the countdown to its doors, its start and its end — round,
/// in a corner, as three lines and as one.
///
/// Next is the soonest event kept that is not over, ticket or not, as on the
/// iPhone's Next Event widget (``WatchComplication``), and each is read by the
/// watch app's own rules (``EventMoment``), so a complication never says
/// otherwise than the page its tap opens.
///
/// It reads the copy the watch app keeps and asks nothing of anybody: no
/// store, no iPhone, no flyer.
struct NextEventComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchComplication.kind, provider: NextEventProvider()) { entry in
            NextEventComplicationView(entry: entry)
        }
        .configurationDisplayName("Next Event")
        .description("Counts down to the next event in your library, and on the day to its doors and start.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

nonisolated struct NextEventEntry: TimelineEntry, Sendable {
    let date: Date
    let state: State

    enum State: Sendable {
        case next(WatchEvent, showsLocalTime: Bool)
        case nothingAhead
        /// The iPhone has sent the watch nothing yet.
        case nothingSent
    }
}

nonisolated struct NextEventProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextEventEntry {
        NextEventEntry(date: .now, state: .next(.sample(), showsLocalTime: false))
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (NextEventEntry) -> Void) {
        let now = Self.entries(from: .now)[0]
        // The gallery shows what the complication looks like, which an empty
        // library would not.
        if context.isPreview, case .next = now.state {
            completion(now)
        } else {
            completion(context.isPreview ? placeholder(in: context) : now)
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<NextEventEntry>) -> Void) {
        completion(Timeline(entries: Self.entries(from: .now), policy: .atEnd))
    }

    /// When the Smart Stack should bring it up by itself: from two hours
    /// before the doors until the show has run, ticket or not. The Live
    /// Activity's card stands there only once the reader has started one.
    func relevance() async -> WidgetRelevance<Void> {
        let now = Date.now
        let ahead = (WatchLibrary.read()?.events ?? []).filter { $0.leaves > now }
        return WidgetRelevance(ahead.compactMap { event in
            guard let comesOn = event.stageChanges.first, let runsTo = event.runsTo, comesOn < runsTo else { return nil }
            return WidgetRelevanceAttribute(context: .date(interval: DateInterval(start: comesOn, end: runsTo),
                                                           kind: .scheduled))
        })
    }

    /// Never empty: the plan starts at `now`, whatever is ahead.
    private static func entries(from now: Date) -> [NextEventEntry] {
        guard let library = WatchLibrary.read() else { return [NextEventEntry(date: now, state: .nothingSent)] }
        return library.complicationPlan(from: now).map { date, event in
            NextEventEntry(date: date, state: event.map { .next($0, showsLocalTime: library.showsLocalTime) }
                           ?? .nothingAhead)
        }
    }
}

// MARK: - The faces

struct NextEventComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextEventEntry

    var body: some View {
        NextEventComplicationFace(entry: entry, family: family)
    }
}

/// The complication for one family, handed it rather than reading it from the
/// environment, so a preview can draw every family at once.
struct NextEventComplicationFace: View {
    let entry: NextEventEntry
    let family: WidgetFamily

    var body: some View {
        switch entry.state {
        case let .next(event, showsLocalTime):
            let moment = EventMoment(event, showsLocalTime: showsLocalTime, at: entry.date)
            face(moment)
                .containerBackground(for: .widget) { background(moment.tint) }
                .widgetURL(event.link)
        case .nothingAhead:
            empty(Text("No events ahead"))
                .containerBackground(for: .widget) { background(EventMoment.ahead) }
        case .nothingSent:
            empty(Text("Open Eventrail on Your iPhone"))
                .containerBackground(for: .widget) { background(EventMoment.ahead) }
        }
    }

    /// Drawn in the Smart Stack alone: a watch face takes it out.
    private func background(_ tint: Color) -> some View {
        LinearGradient(colors: [tint.opacity(0.32), tint.opacity(0.1)], startPoint: .top, endPoint: .bottom)
            .background(.black)
    }

    @ViewBuilder private func face(_ moment: EventMoment) -> some View {
        switch family {
        case .accessoryCorner: corner(moment)
        case .accessoryRectangular: rectangular(moment)
        case .accessoryInline: inline(moment)
        default: circular(moment)
        }
    }

    /// The days left in a ring that fills over the last week — and on the day
    /// the time it waits for, in the ring the event's own page fills. Where a
    /// face has a bezel around it, the event's name runs along that.
    private func circular(_ moment: EventMoment) -> some View {
        Gauge(value: moment.ring) {
            moment.glanceUnit
        } currentValueLabel: {
            moment.glance
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
        }
        .gaugeStyle(.accessoryCircular)
        .tint(moment.tint)
        .widgetAccentable()
        .widgetLabel { Text(verbatim: moment.event.title) }
    }

    /// The days left, or the time, along the corner — and the event's name
    /// along the dial beneath it.
    private func corner(_ moment: EventMoment) -> some View {
        moment.cornerGlance
            .font(.system(size: 20, weight: .semibold))
            .monospacedDigit()
            .minimumScaleFactor(0.5)
            .foregroundStyle(moment.tint)
            .widgetCurvesContent()
            .widgetAccentable()
            .widgetLabel { moment.named }
    }

    /// "In 4 days · 17:00", or on the day the countdown; the title; and the
    /// hall, or on the day the seat, where one is written — set smaller before
    /// it is cut, since its row and number are the end of it.
    private func rectangular(_ moment: EventMoment) -> some View {
        let showsSeat = moment.daysAway == 0 && !moment.event.seat.isEmpty
        return VStack(alignment: .leading, spacing: 1) {
            moment.line
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .foregroundStyle(moment.tint)
                .widgetAccentable()
            Text(verbatim: moment.event.title)
                .font(.system(size: 15, weight: .medium))
            Text(verbatim: showsSeat ? moment.event.seat : moment.event.venue)
                .font(.system(size: 14, weight: .medium))
                .minimumScaleFactor(showsSeat ? 0.7 : 1)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "4d · 水瀬いのり Autumn Live" — how soon first, since the rest is cut
    /// off wherever the face runs out of room.
    private func inline(_ moment: EventMoment) -> some View {
        Text("\(moment.inlineGlance) · \(moment.event.title)")
    }

    @ViewBuilder private func empty(_ words: Text) -> some View {
        switch family {
        case .accessoryCorner:
            Image(systemName: "ticket")
                .font(.system(size: 20, weight: .semibold))
                .widgetAccentable()
                .widgetLabel { words }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("Next Event")
                    .font(.system(size: 16, weight: .semibold))
                    .widgetAccentable()
                words
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            words
        default:
            Gauge(value: 0) {
                EmptyView()
            } currentValueLabel: {
                Image(systemName: "ticket")
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .accessibilityLabel(words)
        }
    }
}

// MARK: - An event in a few characters

private extension EventMoment {
    /// How full the ring is: over the last week before the day, and from the
    /// doors to the end on it (``EventMoment/fraction``). Never quite empty:
    /// the system marks the place with a dot, which at 0 sat on the first
    /// letter of the word at the ring's foot.
    var ring: Double {
        max(0.07, stage == nil ? min(1, Double(7 - daysAway) / 7) : fraction)
    }

    /// What is waited for on the day: the doors, then the start. Nil on any
    /// other day, and once the show is on.
    private var awaited: (name: LocalizedStringKey, time: Date)? {
        guard let stage, let starts else { return nil }
        switch stage {
        case .beforeDoors: return ("Doors", doors ?? starts)
        case .beforeShow, .doorsOpen, .startingSoon: return ("Start", starts)
        case .onNow, .wrapped: return nil
        }
    }

    /// The awaited time, counted down to through its last hour.
    private func clock(to time: Date) -> Text {
        time.timeIntervalSince(now) <= WatchComplication.countdown
            ? countdown(to: time)
            : Text(verbatim: time.shortClock(in: zone))
    }

    /// The ring's centre: "4", "17:00", "47:13", "LIVE".
    var glance: Text {
        if let awaited { return clock(to: awaited.time) }
        if stage != nil { return Text("LIVE") }
        return daysAway == 0 ? Text("Today") : Text(daysAway, format: .number)
    }

    /// What ``glance`` counts, at the ring's foot.
    var glanceUnit: Text {
        if let awaited { return Text(awaited.name) }
        guard stage == nil, daysAway > 0 else { return Text(verbatim: "") }
        return daysAway == 1 ? Text("DAY") : Text("DAYS")
    }

    /// ``glance`` with its unit beside it: "4 days".
    var cornerGlance: Text {
        stage == nil && daysAway > 0 ? Text("^[\(daysAway) day](inflect: true)") : glance
    }

    /// The event's name, after what the time beside it is of.
    var named: Text {
        guard let awaited else { return Text(verbatim: event.title) }
        return Text("\(Text(awaited.name)) · \(event.title)")
    }

    /// "4d", "Tomorrow", "Today", "Doors 17:00", "On now".
    var inlineGlance: Text {
        if let awaited { return Text("\(Text(awaited.name)) \(clock(to: awaited.time))") }
        if stage != nil { return Text("On now") }
        return switch daysAway {
        case 0: Text("Today")
        case 1: Text("Tomorrow")
        default: Text("\(daysAway)d")
        }
    }

    /// The first of the three lines: how many days and the first time to be
    /// there by — and on the day the countdown, in the Live Activity's words
    /// save where those count nothing.
    var line: Text {
        if let stage, let starts {
            switch stage {
            case .beforeDoors, .beforeShow, .startingSoon:
                return stage.headline(doors: doors, starts: starts) { countdown(to: $0) }
            case .doorsOpen:
                return Text("Show in \(countdown(to: starts))")
            case .onNow, .wrapped:
                return ends.map { Text("Ends in \(countdown(to: $0))") } ?? Text("On now")
            }
        }
        let days = switch daysAway {
        case 0: Text("Today")
        case 1: Text("Tomorrow")
        default: Text("^[In \(daysAway) day](inflect: true)")
        }
        guard let first = doors ?? starts else { return days }
        return Text("\(days) · \(time(first))")
    }
}

// MARK: - The gallery's event

private nonisolated extension WatchEvent {
    /// What the gallery shows before the iPhone has sent anything: the
    /// iPhone widget's own sample, `days` off — or, at 0, an hour and a half
    /// before its doors.
    static func sample(daysAway days: Int = 4, now: Date = .now) -> WatchEvent {
        let tokyo = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        let calendar = Calendar.gregorian(in: tokyo)
        let today = calendar.startOfDay(for: now)
        let day = calendar.date(byAdding: .day, value: days, to: today) ?? now
        let doors = days == 0
            ? now.addingTimeInterval(90 * 60)
            : calendar.date(bySettingHour: 17, minute: 0, second: 0, of: day) ?? day
        return WatchEvent(
            id: "sample", title: "水瀬いのり Autumn Live 2026 ＜東京公演＞", venue: "東京ガーデンシアター",
            link: URL(string: "https://www.eventernote.com/")!, flyer: nil, day: day,
            doors: doors, starts: doors.addingTimeInterval(60 * 60), ends: nil, timeZone: tokyo,
            hasTicket: true, seat: "2階 C列 14番", seatClass: "", cost: nil, currency: nil,
            lotteryEntries: nil, lottery: nil
        )
    }
}

#if DEBUG
private let previews = [
    NextEventEntry(date: .now, state: .next(.sample(), showsLocalTime: false)),
    NextEventEntry(date: .now, state: .next(.sample(daysAway: 0), showsLocalTime: false)),
    NextEventEntry(date: .now.addingTimeInterval(45 * 60), state: .next(.sample(daysAway: 0), showsLocalTime: false)),
    NextEventEntry(date: .now.addingTimeInterval(3 * 60 * 60), state: .next(.sample(daysAway: 0), showsLocalTime: false)),
    NextEventEntry(date: .now, state: .nothingAhead),
]

#Preview("Circular", as: .accessoryCircular) { NextEventComplication() } timeline: { for entry in previews { entry } }
#Preview("Corner", as: .accessoryCorner) { NextEventComplication() } timeline: { for entry in previews { entry } }
#Preview("Rectangular", as: .accessoryRectangular) { NextEventComplication() } timeline: { for entry in previews { entry } }
#Preview("Inline", as: .accessoryInline) { NextEventComplication() } timeline: { for entry in previews { entry } }
#endif
