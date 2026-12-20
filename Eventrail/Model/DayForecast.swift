import Foundation

/// The weather forecast for an event's day at its hall: the day as a whole,
/// and the hours its doors, start and end fall in.
///
/// Plain values rather than WeatherKit's own, which nothing outside WeatherKit
/// can make: what is picked out of a forecast is what can go wrong here, and
/// this is what the tests hand it.
nonisolated struct DayForecast: Equatable, Sendable {
    /// A day as Apple Weather sums it up.
    struct Day: Equatable, Sendable {
        let starts: Date
        let condition: String
        let symbol: String
        let high: Measurement<UnitTemperature>
        let low: Measurement<UnitTemperature>
        /// Of rain, snow or anything else falling, from 0 to 1.
        let precipitationChance: Double
    }

    struct Hour: Equatable, Sendable {
        let starts: Date
        let condition: String
        let symbol: String
        let temperature: Measurement<UnitTemperature>
        let precipitationChance: Double
    }

    /// Nil where none of the days forecast is the hall's — see
    /// ``day(startingAt:in:)``.
    let day: Day?
    let hours: [Hour]
    /// When Apple Weather says to ask again.
    let expires: Date

    init(days: [Day], hours: [Hour], dayStarts: Date, expires: Date) {
        day = Self.day(startingAt: dayStarts, in: days)
        self.hours = hours
        self.expires = expires
    }

    /// How far from the hall's midnight a day may start and still be its day.
    static let leeway: TimeInterval = 3 * 60 * 60

    /// The day forecast for the hall's day, which starts at `dayStarts`.
    ///
    /// WeatherKit does not say whose midnight its days start at, and it is not
    /// always the hall's: where it cannot work out where the hall is — any hall
    /// in Japan or America, on a phone whose maps are mainland China's — they
    /// start at the reader's. An hour out is Tokyo read in Shanghai, and the
    /// same weather; thirteen is New York, whose high came back five degrees
    /// out. So a day too far off is none, and only the hours are shown, which
    /// are instants and right whoever reads them.
    static func day(startingAt dayStarts: Date, in days: [Day]) -> Day? {
        days.min { abs($0.starts.timeIntervalSince(dayStarts)) < abs($1.starts.timeIntervalSince(dayStarts)) }
            .flatMap { abs($0.starts.timeIntervalSince(dayStarts)) <= leeway ? $0 : nil }
    }

    /// The forecast for the hour `moment` falls in.
    func hour(at moment: Date) -> Hour? {
        hours.last { $0.starts <= moment && moment < $0.starts.addingTimeInterval(60 * 60) }
    }

    /// One of the event's times, and the weather forecast for it.
    struct Stop: Equatable, Identifiable {
        enum Kind { case doors, start, end }
        let kind: Kind
        let hour: Hour
        var id: Kind { kind }
    }

    /// The weather at the event's doors, start and end — those its page
    /// publishes and the forecast reaches. The event has to be on its hall's
    /// clock (``Event/published(in:)``).
    func stops(of event: Event) -> [Stop] {
        let times = Event.inOrder(event.doorsOpen, event.startsAt, event.endsAt)
        let stops: [(Stop.Kind, Date?)] = [(.doors, times.doors), (.start, times.starts), (.end, times.ends)]
        return stops.compactMap { kind, moment in
            moment.flatMap(hour(at:)).map { Stop(kind: kind, hour: $0) }
        }
    }

    /// How many days Apple Weather forecasts, today among them.
    static let reach = 10

    /// When an event comes near enough to be forecast: the midnight, at its
    /// hall, that starts the first day whose forecast reaches it. The event
    /// has to be on its hall's clock.
    static func opens(for event: Event) -> Date {
        Calendar.gregorian(in: event.timeZone).date(byAdding: .day, value: 1 - reach, to: event.date) ?? event.date
    }

    /// How many days until then, counted on the hall's clock: 1 the day before,
    /// and 0 or less once it has come.
    static func daysUntilOpen(for event: Event, at now: Date = .now) -> Int {
        let calendar = Calendar.gregorian(in: event.timeZone)
        return CalendarDay(opens(for: event), in: calendar).daysAway(from: now, in: calendar)
    }

    /// Whether an event is near enough to be forecast, and not over.
    static func reaches(_ event: Event, at now: Date = .now) -> Bool {
        event.isUpcoming(at: now) && opens(for: event) <= now
    }

    /// A temperature as a weather forecast prints one, "12°", in the degrees
    /// the reader's region reads the weather in.
    ///
    /// Rounded here rather than by a format style, which prints a third of a
    /// degree of frost as "-0°".
    static func degrees(_ temperature: Measurement<UnitTemperature>, locale: Locale = .current) -> String {
        let unit = UnitTemperature(forLocale: locale, usage: .weather)
        return "\(Int(temperature.converted(to: unit).value.rounded()).formatted(.number.locale(locale)))°"
    }
}
