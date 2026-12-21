import Foundation
@testable import Eventrail

/// Builders for the values the tests are made of, so each test names only the
/// fields it is about.
enum Fixtures {
    static let tokyo = Event.publishedZone
    static let taipei = TimeZone(identifier: "Asia/Taipei")!

    /// An instant on a wall clock in `zone` — which is how Eventernote prints
    /// every time it publishes.
    static func date(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0,
        in zone: TimeZone = tokyo
    ) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day,
                                                  hour: hour, minute: minute))!
    }

    static func event(
        id: String = "1",
        title: String = "Live",
        venue: String = "Hall",
        venueDetail: String? = nil,
        venueAddress: String? = nil,
        date: Date = Fixtures.date(2027, 5, 9),
        doorsOpen: Date? = nil,
        startsAt: Date? = nil,
        endsAt: Date? = nil,
        timeZone: TimeZone = tokyo,
        performers: [String] = [],
        /// The bill as a page links it, in place of `performers`' bare names.
        linked: [Performer]? = nil,
        summary: String? = nil,
        imageURL: URL? = nil,
        isDetailed: Bool = false,
        detailFormat: Int? = nil
    ) -> Event {
        Event(
            id: id,
            title: title,
            artist: performers.first ?? title,
            venue: venue,
            venueDetail: venueDetail,
            venueAddress: venueAddress,
            placeID: nil,
            date: date,
            doorsOpen: doorsOpen,
            startsAt: startsAt,
            endsAt: endsAt,
            timeZone: timeZone,
            listedAttendees: nil,
            performers: linked ?? performers.map { Performer(name: $0) },
            summary: summary,
            imageURL: imageURL,
            sourceURL: URL(string: "https://www.eventernote.com/events/\(id)")!,
            isDetailed: isDetailed,
            detailFormat: detailFormat
        )
    }

    /// Midnight in Tokyo on the day `offset` days from the reader's today, as
    /// an import would date it.
    static func day(fromToday offset: Int) -> Date {
        let reader = Calendar.gregorian()
        let target = reader.date(byAdding: .day, value: offset, to: reader.startOfDay(for: .now))!
        let fields = reader.dateComponents([.year, .month, .day], from: target)
        return date(fields.year!, fields.month!, fields.day!)
    }
}

/// The groups of a round by what they are for, as the tests name them.
extension LotteryEntry {
    /// The first group for `show`, or for a pass, as a round of its own.
    func draw(for show: String) -> LotteryEntry? {
        groups.first { $0.show == show }.flatMap { draw(of: $0.id) }
    }

    /// Adds a group for a pass.
    mutating func addPass() { addGroup(for: LotteryGroup.pass, on: shows.first ?? "1") }

    /// Takes out every group for `show`, or for a pass, that can be.
    mutating func removeGroups(for show: String) {
        for group in groups where group.show == show { removeGroup(group.id) }
    }
}
