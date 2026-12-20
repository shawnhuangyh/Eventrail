import Foundation

/// What the watch's complications show and when they change: the event next,
/// and every moment something drawn of it does.
///
/// Worked out from the ``WatchLibrary`` the phone sent, so a copy days old
/// still counts down right, and the watch app never has to run for a
/// complication to move on. Read by the rules the watch app reads an event by
/// (`EventMoment`), and next as the iPhone's Next Event widget has it: the
/// soonest event kept, ticket or not, until its show has run.
///
/// In `Shared` for the tests, which run in the iPhone app.
nonisolated enum WatchComplication {
    /// The widget's kind: how the extension names it, and how the watch app
    /// asks for it to be drawn again.
    static let kind = "NextEventComplication"

    /// How far ahead a timeline is made. Before the day nothing changes but
    /// the count of days, so a week is eight entries; the system asks for the
    /// next week as it runs out.
    static let horizon: TimeInterval = 7 * 24 * 60 * 60
    /// The most entries one timeline holds. A week of shows comes to more,
    /// and the timeline then ends sooner and is asked for again.
    static let entryLimit = 60

    /// How close a time has to be for the round and the corner complications
    /// to count down to it rather than print it: the last hour, as in the
    /// compact Dynamic Island, so "59:59" takes no more room than "17:00".
    static let countdown: TimeInterval = 59 * 60 + 59
    /// How often the ring is filled a little further while the show is on.
    static let step: TimeInterval = 15 * 60
}

nonisolated extension WatchEvent {
    /// The published end, or the app's assumed length after the start. Nil
    /// with no start published.
    var runsTo: Date? {
        guard let starts else { return nil }
        return ends.flatMap { $0 > starts ? $0 : nil }
            ?? starts.addingTimeInterval(EventActivityStage.assumedLength)
    }

    /// When a complication moves on to the event after it: ``runsTo``, or
    /// with no start published the end of its day on the hall's clock — as
    /// the iPhone's widget does (`WidgetEvent.leaves`).
    var leaves: Date {
        runsTo ?? Calendar.gregorian(in: timeZone).date(byAdding: .day, value: 1, to: day) ?? day
    }

    /// When the event gives way from one stage to the next, soonest first.
    var stageChanges: [Date] {
        guard let starts, let runsTo else { return [] }
        let doors = doors.flatMap { $0 < starts ? $0 : nil }
        return [(doors ?? starts).addingTimeInterval(-EventActivityStage.lead),
                doors, starts.addingTimeInterval(-EventActivityStage.soonBeforeStart), starts, runsTo]
            .compactMap(\.self)
            .sorted()
    }

    /// Every moment a complication showing the event is drawn again, midnights
    /// aside: its stages, the last hour before the doors and before the start,
    /// where a time gives way to a countdown, and the steps its ring fills by.
    var complicationChanges: [Date] {
        guard let starts, let runsTo else { return [leaves] }
        let doors = doors.flatMap { $0 < starts ? $0 : nil }
        let countdowns = [doors, starts].compactMap { $0?.addingTimeInterval(-WatchComplication.countdown) }
        let steps = stride(from: 0, to: runsTo.timeIntervalSince(doors ?? starts), by: WatchComplication.step)
            .map { (doors ?? starts).addingTimeInterval($0) }
        return stageChanges + countdowns + steps
    }
}

nonisolated extension WatchLibrary {
    /// The event a complication shows at `now`; nil with nothing ahead.
    func next(at now: Date) -> WatchEvent? {
        events.first { $0.leaves > now }
    }

    /// A complication's timeline from `now`: each moment something drawn
    /// changes over the next ``WatchComplication/horizon``, and the event next
    /// at it. Midnights are the reader's, which is whose days are counted.
    func complicationPlan(from now: Date) -> [(date: Date, event: WatchEvent?)] {
        let ends = now.addingTimeInterval(WatchComplication.horizon)
        var moments: Set<Date> = [now]
        moments.formUnion(Calendar.gregorian().midnights(after: now, count: 7))
        for event in events { moments.formUnion(event.complicationChanges) }
        return moments.filter { $0 >= now && $0 <= ends }
            .sorted()
            .prefix(WatchComplication.entryLimit)
            .map { ($0, next(at: $0)) }
    }

    /// Whether a complication drawn from `other` would be drawn otherwise
    /// from this copy — what decides whether one is asked to draw again, and
    /// whether the phone sends it ahead of the rest. The events near enough
    /// to come up before the next copy are compared, not the season: each
    /// asking costs some of the day's allowance.
    func drawsComplications(as other: WatchLibrary?) -> Bool {
        guard let other else { return false }
        return showsLocalTime == other.showsLocalTime
            && events.prefix(Self.complicationEvents) == other.events.prefix(Self.complicationEvents)
    }

    private static let complicationEvents = 5
}
