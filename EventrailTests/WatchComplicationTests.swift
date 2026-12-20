import Foundation
import Testing
@testable import Eventrail

/// What the watch's complications show and when they change — see
/// ``WatchComplication``. Their faces are the watch's alone, and are not
/// tested here.
@MainActor
struct WatchComplicationTests {
    /// Doors 17:00, start 18:00, on until 20:30.
    let evening = Self.event("evening", Fixtures.date(2026, 11, 14),
                             doors: Fixtures.date(2026, 11, 14, 17), starts: Fixtures.date(2026, 11, 14, 18),
                             ends: Fixtures.date(2026, 11, 14, 20, 30))
    /// The next day, with no times published.
    let bare = Self.event("bare", Fixtures.date(2026, 11, 15))

    static func event(_ id: String, _ day: Date, doors: Date? = nil, starts: Date? = nil, ends: Date? = nil,
                      seat: String = "", in zone: TimeZone = Fixtures.tokyo) -> WatchEvent {
        WatchEvent(id: id, title: "Live", venue: "Hall", link: URL(string: "https://www.eventernote.com/events/\(id)")!,
                   flyer: nil, day: day, doors: doors, starts: starts, ends: ends, timeZone: zone,
                   hasTicket: false, seat: seat, seatClass: "", cost: nil, currency: nil,
                   lotteryEntries: nil, lottery: nil)
    }

    func library(_ events: WatchEvent..., sent: Date? = nil) -> WatchLibrary {
        WatchLibrary(events: events, showsLocalTime: false, sent: sent)
    }

    // MARK: Which event is next

    /// The one after it is next the moment a show has run, with the day it
    /// was on still to finish — and an event with no start goes with its day.
    @Test func theNextEventGivesWayAsItsShowEnds() {
        let library = library(evening, bare)
        #expect(library.next(at: Fixtures.date(2026, 11, 1))?.id == "evening")
        #expect(library.next(at: Fixtures.date(2026, 11, 14, 20, 29))?.id == "evening")
        #expect(library.next(at: Fixtures.date(2026, 11, 14, 20, 30))?.id == "bare")
        #expect(library.next(at: Fixtures.date(2026, 11, 15, 23, 59))?.id == "bare")
        #expect(library.next(at: Fixtures.date(2026, 11, 16)) == nil)
    }

    /// The watch and the iPhone's widget move on at the same moment.
    @Test func anEventLeavesTheWatchAsItLeavesThePhonesWidget() {
        let day = Fixtures.date(2026, 11, 14)
        for event in [
            Fixtures.event(date: day),
            Fixtures.event(date: day, startsAt: Fixtures.date(2026, 11, 14, 18)),
            Fixtures.event(date: day, doorsOpen: Fixtures.date(2026, 11, 14, 23),
                           startsAt: Fixtures.date(2026, 11, 14, 23, 30), endsAt: Fixtures.date(2026, 11, 14, 5)),
            Fixtures.event(date: Fixtures.date(2026, 11, 14, in: Fixtures.taipei), timeZone: Fixtures.taipei),
        ] {
            #expect(WatchEvent(event, tracking: Tracking()).leaves
                    == WidgetEvent(event, tracking: Tracking(), display: .venue).leaves)
        }
    }

    // MARK: When it is drawn again

    /// From the morning of the day: the last hour before the doors and before
    /// the start, each stage, and the event after it — in order, each once.
    @Test func aDayIsDrawnAgainWhereverWhatItSaysChanges() {
        let now = Fixtures.date(2026, 11, 14, 9)
        let plan = library(evening, bare).complicationPlan(from: now)
        let moments = plan.map(\.date)
        #expect(moments.first == now)
        #expect(moments == Set(moments).sorted())
        for moment in [Fixtures.date(2026, 11, 14, 15),
                       Fixtures.date(2026, 11, 14, 17).addingTimeInterval(-WatchComplication.countdown),
                       Fixtures.date(2026, 11, 14, 17),
                       Fixtures.date(2026, 11, 14, 18).addingTimeInterval(-WatchComplication.countdown),
                       Fixtures.date(2026, 11, 14, 17, 55),
                       Fixtures.date(2026, 11, 14, 18),
                       Fixtures.date(2026, 11, 14, 20, 30)] {
            #expect(moments.contains(moment), "\(moment)")
        }
        #expect(plan.first { $0.date == Fixtures.date(2026, 11, 14, 20, 30) }?.event?.id == "bare")
    }

    /// Weeks off, only the count of days moves: now and a week of midnights.
    @Test func anEventFarOffIsDrawnOnceADay() {
        let now = Fixtures.date(2026, 10, 1, 9)
        let plan = library(evening).complicationPlan(from: now)
        #expect(plan.map(\.date) == [now] + Calendar.gregorian().midnights(after: now, count: 7))
        #expect(plan.allSatisfy { $0.event?.id == "evening" })
    }

    /// A timeline is never empty, with nothing ahead, and never longer than
    /// its limit, with a show every day.
    @Test func aTimelineIsNeitherEmptyNorEndless() {
        let now = Fixtures.date(2026, 11, 14, 9)
        #expect(library().complicationPlan(from: now).first?.event == nil)
        #expect(!library().complicationPlan(from: now).isEmpty)

        let tour = WatchLibrary(events: (14 ... 21).map { day in
            Self.event("\(day)", Fixtures.date(2026, 11, day), doors: Fixtures.date(2026, 11, day, 11),
                       starts: Fixtures.date(2026, 11, day, 12), ends: Fixtures.date(2026, 11, day, 22))
        }, showsLocalTime: false)
        let plan = tour.complicationPlan(from: now)
        #expect(plan.count == WatchComplication.entryLimit)
        #expect(plan.first?.date == now)
    }

    /// An end printed before the start is not one; the show runs its assumed
    /// length.
    @Test func anEndBeforeTheStartIsNoEnd() {
        let starts = Fixtures.date(2026, 11, 14, 18)
        let odd = Self.event("odd", Fixtures.date(2026, 11, 14), starts: starts, ends: Fixtures.date(2026, 11, 14, 12))
        #expect(odd.runsTo == starts.addingTimeInterval(EventActivityStage.assumedLength))
    }

    // MARK: What is sent

    /// Only what a complication draws asks for one to be drawn again: a seat
    /// on the next event does, an event a season off does not, and nor does
    /// the same copy sent later.
    @Test func onlyWhatIsNearDrawsAComplicationAgain() {
        let near = (1 ... 5).map { Self.event("\($0)", Fixtures.date(2026, 11, $0)) }
        let held = WatchLibrary(events: near, showsLocalTime: false, sent: .now)
        func drawsTheSame(_ events: [WatchEvent], local: Bool = false) -> Bool {
            WatchLibrary(events: events, showsLocalTime: local).drawsComplications(as: held)
        }
        #expect(drawsTheSame(near))
        #expect(drawsTheSame(near + [bare]))
        #expect(!drawsTheSame(near, local: true))
        #expect(!drawsTheSame([Self.event("1", near[0].day, seat: "A12")] + near.dropFirst()))
        #expect(!held.drawsComplications(as: nil))
    }

    /// A copy sent ahead for a complication waits in a queue, and can come in
    /// behind a context sent after it.
    @Test func aCopyThatComesInLateIsNotTaken() {
        let now = Fixtures.date(2026, 11, 14, 12)
        let held = library(evening, sent: now.addingTimeInterval(-60))
        #expect(!library(bare, sent: now.addingTimeInterval(-120)).isNewer(than: held, asOf: now))
        #expect(library(bare, sent: now.addingTimeInterval(-30)).isNewer(than: held, asOf: now))
        #expect(library(bare, sent: now).isNewer(than: nil, asOf: now))
        // From a phone a build behind, which says nothing of when.
        #expect(library(bare).isNewer(than: held, asOf: now))
        // The phone's clock was a day fast when the held one was sent.
        let fast = library(evening, sent: now.addingTimeInterval(24 * 60 * 60))
        #expect(library(bare, sent: now).isNewer(than: fast, asOf: now))
    }

    /// When it was sent comes across, and a copy without it still reads.
    @Test func whenItWasSentComesAcross() throws {
        let sent = Fixtures.date(2026, 11, 14, 12)
        let copy = try #require(WatchLink.payload(for: library(evening, sent: sent)))
        #expect(try JSONDecoder().decode(WatchLibrary.self, from: copy).sent == sent)
        let older = try #require(WatchLink.payload(for: library(evening)))
        #expect(try JSONDecoder().decode(WatchLibrary.self, from: older).sent == nil)
    }
}
