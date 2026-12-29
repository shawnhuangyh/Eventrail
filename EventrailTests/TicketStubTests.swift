import Foundation
import Testing
import UIKit
@testable import Eventrail

struct TicketStubTests {
    private let event = Fixtures.event(
        title: "Liella! 6th", venue: "大阪城ホール", date: Fixtures.date(2025, 6, 14),
        doorsOpen: Fixtures.date(2025, 6, 14, 14, 30), startsAt: Fixtures.date(2025, 6, 14, 15, 30))
    private let after = Fixtures.date(2025, 6, 20)
    private let before = Fixtures.date(2025, 6, 1)

    @Test func printsTheDayInTheHallsFigures() {
        let face = TicketStubFace(event: event, tracking: Tracking(seat: "A5ブロック 12番"), on: .venue, at: after)
        #expect(face.monthDay == "06/14")
        #expect(face.weekday == "SAT")
        #expect(face.year == "2025")
        #expect(face.hasTimes)
    }

    @Test func aDayAfterMidnightAtTheHallStaysTheHallsDay() {
        // 01:00 in Tokyo is the afternoon before in London, and the venue's
        // clock prints the hall's day whatever the reader's.
        let late = Fixtures.event(date: Fixtures.date(2025, 6, 14), startsAt: Fixtures.date(2025, 6, 14, 1))
        let face = TicketStubFace(event: late, tracking: Tracking(seat: "1"), on: .venue, at: after)
        #expect(face.monthDay == "06/14")
    }

    @Test func usedOnceTheDayIsOverWithATicket() {
        let won = LotteryEntry(round: "最速先行抽選", result: .won(nil))
        let face = TicketStubFace(event: event, tracking: Tracking(seat: "1", lotteries: [won]), on: .venue, at: after)
        #expect(face.stamp == .used)
    }

    @Test func noStampForAPastEventWithoutATicket() {
        let face = TicketStubFace(event: event, tracking: Tracking(seat: "1"), on: .venue, at: after)
        #expect(face.stamp == nil)
    }

    @Test func wonForALotteryWonAhead() {
        let won = LotteryEntry(round: "最速先行抽選", result: .won(nil))
        let face = TicketStubFace(event: event, tracking: Tracking(seat: "1", lotteries: [won]), on: .venue, at: before)
        #expect(face.stamp == .won)
    }

    @Test func aFirstComeSeatAheadIsNoWin() {
        let got = LotteryEntry(round: "一般発売", choices: [LotteryChoice(seatClass: "一般席")])
        let face = TicketStubFace(event: event, tracking: Tracking(seat: "1", lotteries: [got]), on: .venue, at: before)
        #expect(face.stamp == nil)
        #expect(face.seatClass == "一般席")
    }

    @Test func offeredOnlyWithATicket() {
        let won = LotteryEntry(round: "最速先行抽選", result: .won(nil))
        let got = LotteryEntry(round: "一般発売", choices: [LotteryChoice(seatClass: "一般席")])
        #expect(TicketStubFace.offered(for: Tracking(lotteries: [won])))
        #expect(TicketStubFace.offered(for: Tracking(lotteries: [got])))
        #expect(!TicketStubFace.offered(for: Tracking()))
        // A lottery pending or lost, or a seat written, is not a ticket.
        let pending = LotteryEntry(round: "最速先行抽選")
        let lost = LotteryEntry(round: "プレイガイド先行", result: .lost)
        #expect(!TicketStubFace.offered(for: Tracking(seat: "B-670", lotteries: [pending, lost])))
    }

    @Test func aSeatOfSpacesIsNoSeat() {
        #expect(TicketStubFace(event: event, tracking: Tracking(seat: "B-670"), on: .venue, at: after).hasSeat)
        #expect(!TicketStubFace(event: event, tracking: Tracking(seat: "  "), on: .venue, at: after).hasSeat)
        #expect(!TicketStubFace(event: event, tracking: Tracking(), on: .venue, at: after).hasSeat)
    }

    @Test func thePriceIsPrintedAsPaid() {
        let face = TicketStubFace(event: event, tracking: Tracking(seat: "1", cost: 9900), on: .venue, at: after)
        #expect(face.price == Money(amount: 9900, currency: Currencies.yen).formatted)
        #expect(TicketStubFace(event: event, tracking: Tracking(seat: "1"), on: .venue, at: after).price == nil)
    }

    @Test func theMaskIsAsLongAsTheSeatWouldPrint() {
        // Full-width one em each, a space under a third, the rest two thirds.
        let width = TicketStubFace.ems(of: "A5ブロック 12番")
        #expect(abs(width - 7.78) < 0.001)
        #expect(TicketStubFace.ems(of: "") == 0)
    }

    // MARK: Its title

    @Test func aLongerTitleIsSetSmaller() {
        let sizes = ["朗読劇", "水瀬いのり LIVE TOUR 2027 ＜東京公演＞ Day2", String(repeating: "夜の部", count: 40)].map(TicketStub.titleSize)
        #expect(sizes == [30, 26, 18])
    }

    @Test func aBracketedPartOfATitleIsNotBrokenAcrossLines() {
        let joined = "＜\u{2060}昼\u{2060}公\u{2060}演\u{2060}＞"
        #expect(TicketStub.keepingBracketsWhole("1st LIVE ＜昼公演＞ Day2") == "1st LIVE \(joined) Day2")
        // Too long for a line: the brackets alone are held to it.
        #expect(TicketStub.keepingBracketsWhole("「僕たちのいまを越えて」") == "「\u{2060}僕たちのいまを越えて\u{2060}」")
        // Nothing to hold: no brackets, or one with no other.
        #expect(TicketStub.keepingBracketsWhole("18:00～ Day1") == "18:00～ Day1")
        #expect(TicketStub.keepingBracketsWhole("") == "")
    }

    // MARK: Its colours

    /// A picture of stripes, each as wide as it says.
    private func flyer(_ stripes: [(UIColor, CGFloat)]) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100), format: format).image { context in
            var x: CGFloat = 0
            for (color, width) in stripes {
                color.setFill()
                context.fill(CGRect(x: x, y: 0, width: width, height: 100))
                x += width
            }
        }
        return try #require(image.cgImage)
    }

    @Test func theTicketTakesTheFlyersColour() throws {
        let blue = try #require(FlyerHue.hue(of: flyer([(UIColor(hue: 0.6, saturation: 0.8, brightness: 0.8, alpha: 1), 100)])))
        #expect(abs(blue - 0.6) < 0.03)
        // Red is at both ends of the circle.
        let red = try #require(FlyerHue.hue(of: flyer([(UIColor(hue: 0, saturation: 0.9, brightness: 0.9, alpha: 1), 100)])))
        #expect(min(red, 1 - red) < 0.03)
    }

    @Test func aStrongColourOutweighsMoreOfAPaleOne() throws {
        let skin = UIColor(hue: 0.06, saturation: 0.28, brightness: 0.95, alpha: 1)
        let green = UIColor(hue: 0.4, saturation: 0.9, brightness: 0.7, alpha: 1)
        let hue = try #require(FlyerHue.hue(of: flyer([(skin, 60), (.white, 15), (green, 25)])))
        #expect(abs(hue - 0.4) < 0.03)
    }

    @Test func aFlyerWithoutColourGivesNone() throws {
        #expect(try FlyerHue.hue(of: flyer([(.white, 50), (.gray, 30), (.black, 20)])) == nil)
        #expect(TicketPalette(look: .light, hue: nil).hue == TicketPalette.ownHue)
    }

    @Test func theSeatReadsOnEveryColour() {
        let dark = TicketPalette.luminance(hue: 0, saturation: 0, brightness: 0.09)
        for step in 0..<100 {
            let palette = TicketPalette(look: .light, hue: Double(step) / 100)
            let ink = palette.isBright ? dark : 1
            let lighter = max(ink, palette.blockLuminance), darker = min(ink, palette.blockLuminance)
            #expect((lighter + 0.05) / (darker + 0.05) >= 4.5, "hue \(palette.hue)")
        }
    }
}
