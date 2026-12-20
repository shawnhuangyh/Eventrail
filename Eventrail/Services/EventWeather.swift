import CoreLocation
import Observation
import WeatherKit
import os

/// The weather Apple Weather forecasts for an event's day at its hall.
///
/// Asked as the reader opens an event of theirs, and nowhere else. What comes
/// back is held in memory until it expires and never written down: Apple's
/// terms allow a forecast to be kept only to spare asking again, so none goes
/// into the library, a backup, iCloud or a reminder.
///
/// Where the hall is comes from ``VenuePlaces``; the reader's own location is
/// neither asked for nor sent.
@Observable
final class EventWeather {
    static let shared = EventWeather()

    /// Where Apple lists who its weather comes from. A link to it has to stand
    /// wherever the weather does, as `WeatherAttribution.legalPageURL` gives it.
    nonisolated static let legalPage = URL(string: "https://weatherkit.apple.com/legal-attribution.html")!

    /// One hall's day — the same question for every event held there that day.
    nonisolated struct Question: Hashable, Sendable {
        let latitude: Double
        let longitude: Double
        /// Midnight at the hall.
        let dayStarts: Date

        /// Nil for an event that is over or still too far off. `event` has to
        /// be on its hall's clock (``Event/published(in:)``).
        ///
        /// To a hundredth of a degree, about a kilometre: weather is no finer,
        /// and a hall narrowed from its block to its building is not asked
        /// about twice.
        init?(_ event: Event, at hall: CLLocationCoordinate2D, now: Date = .now) {
            guard DayForecast.reaches(event, at: now) else { return nil }
            latitude = (hall.latitude * 100).rounded() / 100
            longitude = (hall.longitude * 100).rounded() / 100
            dayStarts = event.date
        }
    }

    private static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "weather")

    private var known: [Question: DayForecast] = [:]
    /// What Apple Weather could not be asked, the last time it was.
    private var unanswered: Set<Question> = []

    private init() {}

    /// What has been forecast already. Asks nothing.
    func forecast(for question: Question) -> DayForecast? {
        known[question]
    }

    /// Whether the last asking came to nothing, and nothing is held from
    /// before it.
    func hasFailed(_ question: Question) -> Bool {
        unanswered.contains(question)
    }

    /// Asks Apple Weather, unless what it last said still stands. An answer
    /// that has expired stays on screen while it is asked again, and goes if
    /// that fails.
    func ask(_ question: Question) async {
        if let held = known[question], held.expires > .now { return }
        let hall = CLLocation(latitude: question.latitude, longitude: question.longitude)
        do {
            // Every day there is, and the hall's picked out of them: asked for
            // one day by its dates, WeatherKit answers with the day before
            // wherever its days start later than the hall's.
            //
            // The hours run on past midnight, for a show that does.
            let (days, hours) = try await WeatherService.shared.weather(
                for: hall, including: .daily,
                .hourly(startDate: question.dayStarts, endDate: question.dayStarts.addingTimeInterval(36 * 60 * 60)))
            known = known.filter { $0.value.expires > .now }
            unanswered.remove(question)
            known[question] = DayForecast(
                days: days.map(DayForecast.Day.init), hours: hours.map(DayForecast.Hour.init),
                dayStarts: question.dayStarts,
                expires: min(days.metadata.expirationDate, hours.metadata.expirationDate))
        } catch {
            // A sheet closed while it was asking says nothing about the answer.
            guard !Task.isCancelled else { return }
            Self.log.error("weather → \(error, privacy: .public)")
            known[question] = nil
            unanswered.insert(question)
        }
    }
}

private nonisolated extension DayForecast.Day {
    init(_ day: DayWeather) {
        self.init(starts: day.date, condition: day.condition.description, symbol: day.symbolName,
                  high: day.highTemperature, low: day.lowTemperature,
                  precipitationChance: day.precipitationChance)
    }
}

private nonisolated extension DayForecast.Hour {
    init(_ hour: HourWeather) {
        self.init(starts: hour.date, condition: hour.condition.description, symbol: hour.symbolName,
                  temperature: hour.temperature, precipitationChance: hour.precipitationChance)
    }
}
