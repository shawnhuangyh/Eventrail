import CoreLocation
import Foundation
import Testing
@testable import Eventrail

struct DayForecastTests {
    private static let newYork = TimeZone(identifier: "America/New_York")!
    private static let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    private static func celsius(_ degrees: Double) -> Measurement<UnitTemperature> {
        Measurement(value: degrees, unit: .celsius)
    }

    /// Ten days from 5 May 2027, each starting at midnight in `zone` and named
    /// for the day of the month it is there.
    private static func days(in zone: TimeZone) -> [DayForecast.Day] {
        (5 ..< 15).map {
            DayForecast.Day(starts: Fixtures.date(2027, 5, $0, in: zone), condition: "\($0)", symbol: "sun.max",
                            high: celsius(20), low: celsius(10), precipitationChance: 0)
        }
    }

    /// Every hour from midnight on 9 May 2027 in `zone`, as warm as its number.
    private static func forecast(hours: Int = 36, in zone: TimeZone = Fixtures.tokyo) -> DayForecast {
        let midnight = Fixtures.date(2027, 5, 9, in: zone)
        return DayForecast(days: days(in: zone), hours: (0 ..< hours).map {
            DayForecast.Hour(starts: midnight.addingTimeInterval(Double($0) * 3600), condition: "Clear",
                             symbol: "sun.max", temperature: celsius(Double($0)), precipitationChance: 0)
        }, dayStarts: midnight, expires: .distantFuture)
    }

    private static func stops(_ event: Event, in forecast: DayForecast) -> [DayForecast.Stop.Kind: Double] {
        Dictionary(uniqueKeysWithValues: forecast.stops(of: event).map { ($0.kind, $0.hour.temperature.value) })
    }

    // MARK: - Which day

    @Test func theHallsOwnDayIsPicked() {
        let day = DayForecast.day(startingAt: Fixtures.date(2027, 5, 9), in: Self.days(in: Fixtures.tokyo))
        #expect(day?.condition == "9")
    }

    @Test func daysCutAnHourAwayAreStillTheHallsDays() {
        // A Tokyo hall on a phone in Shanghai: its days start an hour late, so
        // the one Tokyo's midnight falls in is the day before.
        let day = DayForecast.day(startingAt: Fixtures.date(2027, 5, 9), in: Self.days(in: Self.shanghai))
        #expect(day?.condition == "9")
    }

    @Test func daysCutHalfTheWorldAwayAreNot() {
        let midnight = Fixtures.date(2027, 5, 9, in: Self.newYork)
        #expect(DayForecast.day(startingAt: midnight, in: Self.days(in: Self.shanghai)) == nil)
    }

    @Test func aDayPastTheLastForecastIsNone() {
        #expect(DayForecast.day(startingAt: Fixtures.date(2027, 5, 15), in: Self.days(in: Fixtures.tokyo)) == nil)
        #expect(DayForecast.day(startingAt: Fixtures.date(2027, 5, 9), in: []) == nil)
    }

    // MARK: - Which hours

    @Test func eachTimeTakesTheHourItFallsIn() {
        let event = Fixtures.event(doorsOpen: Fixtures.date(2027, 5, 9, 16, 59),
                                   startsAt: Fixtures.date(2027, 5, 9, 18, 0),
                                   endsAt: Fixtures.date(2027, 5, 9, 20, 30))
        #expect(Self.stops(event, in: Self.forecast()) == [.doors: 16, .start: 18, .end: 20])
        #expect(Self.forecast().stops(of: event).map(\.kind) == [.doors, .start, .end])
    }

    @Test func aTimeNotPublishedIsLeftOut() {
        let event = Fixtures.event(startsAt: Fixtures.date(2027, 5, 9, 18, 0))
        #expect(Self.stops(event, in: Self.forecast()) == [.start: 18])
        #expect(Self.forecast().stops(of: Fixtures.event()).isEmpty)
    }

    @Test func anEndAfterMidnightIsTheNextMornings() {
        let event = Fixtures.event(startsAt: Fixtures.date(2027, 5, 9, 23, 0),
                                   endsAt: Fixtures.date(2027, 5, 9, 4, 30))
        #expect(Self.stops(event, in: Self.forecast()) == [.start: 23, .end: 28])
    }

    @Test func aTimeTheForecastStopsShortOfIsLeftOut() {
        let event = Fixtures.event(startsAt: Fixtures.date(2027, 5, 9, 18, 0),
                                   endsAt: Fixtures.date(2027, 5, 9, 21, 0))
        #expect(Self.stops(event, in: Self.forecast(hours: 20)) == [.start: 18])
    }

    @Test func aHallAbroadIsReadOnItsOwnClock() {
        // 18:00 as the page prints it, read on Tokyo time until the hall is placed.
        let event = Fixtures.event(startsAt: Fixtures.date(2027, 5, 9, 18, 0)).published(in: Self.newYork)
        #expect(Self.stops(event, in: Self.forecast(in: Self.newYork)) == [.start: 18])
    }

    // MARK: - Which events

    @Test func anEventIsForecastFromNineDaysBeforeUntilItsDayIsOver() {
        let event = Fixtures.event()
        #expect(!DayForecast.reaches(event, at: Fixtures.date(2027, 4, 29, 23, 59)))
        #expect(DayForecast.reaches(event, at: Fixtures.date(2027, 4, 30, 0, 0)))
        #expect(DayForecast.reaches(event, at: Fixtures.date(2027, 5, 9, 23, 59)))
        #expect(!DayForecast.reaches(event, at: Fixtures.date(2027, 5, 10, 0, 0)))
    }

    @Test func theForecastOpensOnTheHallsOwnMidnight() {
        #expect(DayForecast.opens(for: Fixtures.event()) == Fixtures.date(2027, 4, 30))
        #expect(DayForecast.opens(for: Fixtures.event().published(in: Self.newYork))
                == Fixtures.date(2027, 4, 30, in: Self.newYork))
    }

    @Test func theDaysUntilItOpensRunOutAsItDoes() {
        let event = Fixtures.event()
        #expect(DayForecast.daysUntilOpen(for: event, at: Fixtures.date(2027, 4, 20, 12, 0)) == 10)
        #expect(DayForecast.daysUntilOpen(for: event, at: Fixtures.date(2027, 4, 29, 23, 59)) == 1)
        #expect(DayForecast.daysUntilOpen(for: event, at: Fixtures.date(2027, 4, 30, 0, 0)) == 0)
    }

    @Test func aHallPlacedMoreFinelyIsNotAskedAboutAgain() {
        let now = Fixtures.date(2027, 5, 8)
        let block = EventWeather.Question(Fixtures.event(), at: .init(latitude: 35.6931, longitude: 139.7498), now: now)
        let building = EventWeather.Question(Fixtures.event(), at: .init(latitude: 35.6933, longitude: 139.7502), now: now)
        #expect(block != nil)
        #expect(block == building)
        #expect(EventWeather.Question(Fixtures.event(), at: .init(latitude: 35.69, longitude: 139.75),
                                      now: Fixtures.date(2027, 4, 1)) == nil)
    }

    // MARK: - How it is printed

    @Test func degreesAreTheRegionsAndNeverMinusZero() {
        let japan = Locale(identifier: "ja_JP"), america = Locale(identifier: "en_US")
        #expect(DayForecast.degrees(Self.celsius(11.6), locale: japan) == "12°")
        #expect(DayForecast.degrees(Self.celsius(-0.3), locale: japan) == "0°")
        #expect(DayForecast.degrees(Self.celsius(-2.6), locale: japan) == "-3°")
        #expect(DayForecast.degrees(Self.celsius(10), locale: america) == "50°")
    }
}
