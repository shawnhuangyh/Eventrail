import CoreLocation
import Foundation
import MapKit
import Testing
@testable import Eventrail

/// The Passport's map: which halls are drawn as one at which scale, what each
/// bubble is called, and where its name goes.
struct VenueBubbleTests {
    static func venue(_ name: String, _ prefecture: String?, _ count: Int,
                      _ latitude: Double, _ longitude: Double, isAbroad: Bool = false) -> VisitedVenue {
        VisitedVenue(name: name, prefecture: prefecture, count: count, isAbroad: isAbroad,
                     coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
    }

    static let budokan = venue("日本武道館", "東京都", 9, 35.6933, 139.7499)
    static let dome = venue("東京ドーム", "東京都", 5, 35.7056, 139.7519)
    static let tachikawa = venue("TACHIKAWA STAGE GARDEN", "東京都", 2, 35.7029, 139.4096)
    static let yokohama = venue("横浜アリーナ", "神奈川県", 5, 35.5119, 139.6203)
    static let saitama = venue("さいたまスーパーアリーナ", "埼玉県", 7, 35.8949, 139.6308)
    static let osaka = venue("大阪城ホール", "大阪府", 5, 34.6890, 135.5300)
    static let nagoya = venue("日本ガイシホール", "愛知県", 3, 35.0930, 136.9310)
    static let sendai = venue("仙台サンプラザホール", "宮城県", 2, 38.2610, 140.8930)
    static let yamagata = venue("やまぎん県民ホール", "山形県", 1, 38.2460, 140.3280)
    static let sapporo = venue("北海きたえーる", "北海道", 2, 43.0490, 141.3800)

    static let all = [budokan, dome, tachikawa, yokohama, saitama, osaka, nagoya, sendai, yamagata, sapporo]
    static let card = CGSize(width: 361, height: 368)
    static let size = VenueBubbleSize(least: 9, most: 18, total: all.reduce(0) { $0 + $1.count })

    /// The scale a map of the card's size is drawn at, framed on `rect`.
    static func scale(_ rect: MKMapRect) -> Double {
        card.width / PassportMapFrame.fitted(rect, to: card).width
    }

    static func bubbles(_ venues: [VisitedVenue] = all, on rect: MKMapRect, namesVenues: Bool = true) -> [VenueBubble] {
        VenueBubble.bubbles(of: venues, scale: scale(rect), size: size, namesVenues: namesVenues)
    }

    static var country: MKMapRect { PassportMapFrame.japan(for: all) }

    /// The scales between the whole country and a city block.
    static var scales: [Double] { (0...56).map { scale(country) * pow(2, Double($0) / 4) } }

    // MARK: Which halls are one

    @Test func onTheCardEachPartOfTheCountryIsOneBubble() {
        let bubbles = Self.bubbles(on: Self.country, namesVenues: false)
        #expect(Dictionary(uniqueKeysWithValues: bubbles.map { ($0.name, $0.count) }) == [
            .init(place: .region(.kanto)): 28,
            .init(place: .prefecture("大阪府")): 5,
            .init(place: .prefecture("愛知県")): 3,
            .init(place: .prefecture("宮城県"), more: 1): 3,
            .init(place: .prefecture("北海道")): 2,
        ])
    }

    @Test func hallsComeApartAsTheMapIsDrawnCloser() {
        let kanto = Self.bubbles(on: PassportMapFrame.around([Self.budokan, Self.yokohama, Self.saitama]))
        #expect(kanto.first?.venues.map(\.name) == ["日本武道館", "東京ドーム"])
        #expect(kanto.contains { $0.venues == [Self.yokohama] })

        let close = Self.bubbles(on: PassportMapFrame.around([Self.budokan, Self.dome]))
        #expect(close.allSatisfy { $0.venues.count == 1 })
        #expect(close.count == Self.all.count)
    }

    @Test func everyHallIsInOneBubbleAtEveryScale() {
        for scale in Self.scales {
            let bubbles = VenueBubble.bubbles(of: Self.all, scale: scale, size: Self.size, namesVenues: true)
            #expect(bubbles.flatMap(\.venues).map(\.name).sorted() == Self.all.map(\.name).sorted())
            #expect(bubbles.allSatisfy { $0.count == $0.venues.reduce(0) { $0 + $1.count } })
            #expect(Set(bubbles.map(\.id)).count == bubbles.count)
        }
    }

    @Test func noBubbleHidesAnotherAtAnyScale() {
        for scale in Self.scales {
            let bubbles = VenueBubble.bubbles(of: Self.all, scale: scale, size: Self.size, namesVenues: true)
            for (index, one) in bubbles.enumerated() {
                for other in bubbles[(index + 1)...] {
                    let apart = hypot(one.x - other.x, one.y - other.y) * scale
                    let radii = Self.size.radius(of: one.count) + Self.size.radius(of: other.count)
                    #expect(apart >= radii * 0.85)
                }
            }
        }
    }

    /// The order the library lists them in says nothing about the map.
    @Test func theOrderOfTheHallsChangesNothing() {
        #expect(Self.bubbles(on: Self.country) == Self.bubbles(Self.all.reversed(), on: Self.country))
    }

    /// Two halls of one exhibition centre, seventy metres apart: a tap on
    /// them has to lead somewhere.
    @Test func aTapPartsAnyTwoHallsNotOnOneSpot() {
        let halls = [Self.venue("幕張メッセ 国際展示場", "千葉県", 4, 35.6484, 140.0346),
                     Self.venue("幕張メッセ イベントホール", "千葉県", 5, 35.6478, 140.0352)]
        #expect(!PassportMapFrame.isOneSpot(halls))
        #expect(Self.bubbles(halls, on: PassportMapFrame.around(halls)).count == 2)

        let twice = [Self.venue("Zepp DiverCity(TOKYO)", "東京都", 3, 35.6251, 139.7756),
                     Self.venue("Zepp DiverCity", "東京都", 1, 35.6251, 139.7756)]
        #expect(PassportMapFrame.isOneSpot(twice))
        #expect(Self.bubbles(twice, on: PassportMapFrame.around(twice)).count == 1)
    }

    // MARK: What a bubble is called

    @Test func aPrefectureMostlyInOneBubbleNamesIt() {
        // The wards and 立川, the second of them drawn apart.
        let bubbles = Self.bubbles([Self.budokan, Self.dome, Self.tachikawa],
                                   on: PassportMapFrame.around([Self.budokan, Self.tachikawa]))
        #expect(bubbles.map(\.name) == [.init(place: .prefecture("東京都")),
                                        .init(place: .venue("TACHIKAWA STAGE GARDEN"))])
    }

    @Test func aPrefectureInPartsNamesNoneOfThem() {
        let apart = Self.venue("八王子市民会館", "東京都", 8, 35.6560, 139.3390)
        let beside = Self.venue("J:COMホール八王子", "東京都", 4, 35.6561, 139.3391)
        let bubbles = Self.bubbles([Self.budokan, Self.dome, apart, beside],
                                   on: PassportMapFrame.around([Self.budokan, apart]))
        #expect(bubbles.map(\.name) == [.init(place: .venue("日本武道館"), more: 1),
                                        .init(place: .venue("八王子市民会館"), more: 1)])
    }

    @Test func aHallAloneIsNamedOnTheOpenMapAndPlacedOnTheCard() {
        #expect(Self.bubbles([Self.sapporo], on: Self.country).map(\.name.place) == [.venue("北海きたえーる")])
        #expect(Self.bubbles([Self.sapporo], on: Self.country, namesVenues: false).map(\.name.place)
                == [.prefecture("北海道")])
    }

    @Test func hallsWithNoPrefectureGoByTheBusiest() {
        let taipei = [Self.venue("臺北小巨蛋", nil, 2, 25.0513, 121.5500, isAbroad: true),
                      Self.venue("Zepp New Taipei", nil, 1, 25.0600, 121.4500, isAbroad: true)]
        let bubbles = Self.bubbles(taipei, on: PassportMapFrame.japan(reachingOkinawa: true), namesVenues: false)
        #expect(bubbles.map(\.name) == [.init(place: .venue("臺北小巨蛋"), more: 1)])
    }

    @Test func noTwoBubblesShareANameAtAnyScale() {
        for scale in Self.scales {
            for namesVenues in [true, false] {
                let bubbles = VenueBubble.bubbles(of: Self.all, scale: scale, size: Self.size, namesVenues: namesVenues)
                #expect(Set(bubbles.map(\.name)).count == bubbles.count)
            }
        }
    }

    // MARK: Where its name goes

    @Test func namesAreKeptOffOneAnotherAndInsideTheMap() {
        let label = CGSize(width: 60, height: 15)
        for scale in Self.scales {
            let bubbles = VenueBubble.bubbles(of: Self.all, scale: scale, size: Self.size, namesVenues: true)
            let frame = CGRect(x: bubbles[0].x * scale - 150, y: bubbles[0].y * scale - 150, width: 300, height: 300)
            let sides = VenueBubble.sides(for: bubbles, scale: scale, size: Self.size, bounds: frame) { _ in label }
            let frames = bubbles.compactMap { bubble in
                sides[bubble.id].map { side in
                    let offset = side.offset(radius: Self.size.radius(of: bubble.count), label: label)
                    return CGRect(x: bubble.x * scale + offset.width - 30, y: bubble.y * scale + offset.height - 7.5,
                                  width: 60, height: 15)
                }
            }
            #expect(sides[bubbles[0].id] != nil)
            #expect(frames.allSatisfy(frame.contains))
            for (index, one) in frames.enumerated() {
                #expect(!frames[(index + 1)...].contains(where: one.intersects))
            }
        }
    }

    // MARK: What it is framed on

    @Test func theCountryReachesOkinawaOnceTheReaderHas() {
        let okinawa = Self.venue("沖縄アリーナ", "沖縄県", 2, 26.3340, 127.7850)
        #expect(!Self.country.contains(okinawa.point))
        #expect(PassportMapFrame.japan(for: Self.all + [okinawa]).contains(okinawa.point))
        // A hall abroad no farther north opens nothing: it isn't on the card.
        let taipei = Self.venue("臺北小巨蛋", nil, 2, 25.0513, 121.5500, isAbroad: true)
        #expect(PassportMapFrame.japan(for: Self.all + [taipei]).width == Self.country.width)
    }

    @Test func aFrameFittedHoldsWhatItWasAskedFor() {
        for size in [Self.card, CGSize(width: 439, height: 290), CGSize(width: 300, height: 700)] {
            let fitted = PassportMapFrame.fitted(Self.country, to: size)
            #expect(fitted.insetBy(dx: -1, dy: -1).contains(Self.country))
            #expect(abs(fitted.width / fitted.height - size.width / size.height) < 0.0001)
        }
    }
    /// A rect with no width made the step infinite, and making an `Int` of
    /// that stops the app.
    @Test func aMapShowingNothingHasNoStep() {
        let world = MKMapRect.world
        #expect(PassportMapFrame.step(showing: world, across: world.width) == 0)
        #expect(PassportMapFrame.step(showing: world, across: world.width * 2) == 4)
        #expect(PassportMapFrame.step(showing: .null, across: 390) == nil)
        #expect(PassportMapFrame.step(showing: world, across: 0) == nil)
    }
}
