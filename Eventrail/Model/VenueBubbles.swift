import CoreLocation
import Foundation
import MapKit

/// A hall the reader has been to, as the Passport's map draws it: where it
/// stands and how many events they spent there.
nonisolated struct VisitedVenue: Identifiable, Hashable, Sendable {
    /// As Eventernote names it, which is how the Passport counts halls.
    let name: String
    /// The prefecture it stands in, as the site spells it — nil for a hall
    /// abroad, and for one whose address names none.
    let prefecture: String?
    let count: Int
    let isAbroad: Bool
    /// Where it stands, in `MKMapPoint`s: flat, so near and far are read off
    /// it as they are drawn.
    let x: Double
    let y: Double

    var id: String { name }

    init(name: String, prefecture: String?, count: Int, isAbroad: Bool = false,
         coordinate: CLLocationCoordinate2D) {
        self.name = name
        self.prefecture = prefecture
        self.count = count
        self.isAbroad = isAbroad
        let point = MKMapPoint(coordinate)
        x = point.x
        y = point.y
    }

    var point: MKMapPoint { MKMapPoint(x: x, y: y) }
}

/// One bubble on the Passport's map: a hall, or the halls that stand too near
/// one another to be told apart at the scale the map is drawn at.
///
/// A dot per hall was unreadable wherever the reader goes most. At the scale
/// the whole country fits a phone, the twenty-three wards are four points
/// across: forty halls of Kantō were one smudge, and nothing on it said there
/// were forty. So halls that would be drawn over one another are drawn as one
/// bubble, with the events spent at them added up and the place named — and
/// come apart as the map is drawn closer, until each stands alone under its
/// own name.
nonisolated struct VenueBubble: Identifiable, Hashable, Sendable {
    /// Busiest first, and never empty.
    let venues: [VisitedVenue]
    let name: Name
    /// The events spent at all of them.
    let count: Int
    /// Where it is drawn: the middle of its halls, each pulling by its events,
    /// so it stands where the reader was rather than between two halls they
    /// hardly go to.
    let x: Double
    let y: Double

    /// The busiest hall's, so the bubble that keeps it as the map comes closer
    /// is the same bubble, with the others coming out of it.
    var id: String { venues[0].id }

    var coordinate: CLLocationCoordinate2D { MKMapPoint(x: x, y: y).coordinate }

    /// What a bubble is called: a place where it holds most of what the reader
    /// went to there, and its busiest hall otherwise.
    nonisolated struct Name: Hashable, Sendable {
        enum Place: Hashable, Sendable {
            case venue(String)
            case prefecture(String)
            case region(Region)
        }

        let place: Place
        /// How many more there are beside it: prefectures beside a
        /// prefecture, halls beside a hall.
        var more = 0
    }
}

/// How large a bubble is drawn for the events it holds.
///
/// Against every event on the map rather than against the busiest bubble, so
/// a hall keeps its size as the bubbles round it come apart and join.
nonisolated struct VenueBubbleSize: Hashable, Sendable {
    /// Radii, in points: a hall been to once among hundreds, and the only
    /// place the reader has ever been.
    let least: Double
    let most: Double
    let total: Int

    /// By its area, as a disc is read.
    func radius(of count: Int) -> Double {
        guard total > 0 else { return least }
        return least + (most - least) * (Double(count) / Double(total)).squareRoot()
    }
}

extension VenueBubble {
    /// `venues` drawn at `scale` — points on screen to a map point — as as
    /// many bubbles as can be told apart there.
    ///
    /// The busiest are drawn first and take in what they would cover. Every
    /// hall is in exactly one bubble, whatever the scale. `namesVenues` calls
    /// a hall standing alone by its own name, as the open map does; the card,
    /// on which no hall could be told from its neighbour, calls it by its
    /// prefecture.
    nonisolated static func bubbles(
        of venues: [VisitedVenue], scale: Double, size: VenueBubbleSize, namesVenues: Bool
    ) -> [VenueBubble] {
        var groups = venues.map(Group.init).sorted(by: Group.isBusier)
        var hasMerged = true
        while hasMerged {
            hasMerged = false
            var kept: [Group] = []
            for group in groups {
                if let index = kept.firstIndex(where: {
                    $0.covers(group, scale: scale, size: size)
                }) {
                    kept[index].take(group)
                    hasMerged = true
                } else {
                    kept.append(group)
                }
            }
            groups = kept.sorted(by: Group.isBusier)
        }
        let census = Census(venues)
        return groups.map { group in
            let venues = group.venues.sorted(by: isBusier)
            return VenueBubble(venues: venues, name: census.name(of: venues, namesVenues: namesVenues),
                               count: group.count, x: group.x, y: group.y)
        }
    }

    /// How far into one another two bubbles may be drawn, as a fraction of
    /// what would just touch. Their rims keep them apart by eye, and 愛知 and
    /// 大阪 are worth telling apart on the card.
    nonisolated private static let closest = 0.86

    /// By events, then by name, so nothing tied changes places between two
    /// drawings.
    nonisolated private static func isBusier(_ one: VisitedVenue, _ other: VisitedVenue) -> Bool {
        one.count == other.count ? one.name < other.name : one.count > other.count
    }

    /// A bubble being put together.
    nonisolated private struct Group {
        var venues: [VisitedVenue]
        var count: Int
        var x: Double
        var y: Double
        /// The name ties are broken by — its busiest hall's.
        var lead: String

        init(_ venue: VisitedVenue) {
            venues = [venue]
            count = venue.count
            x = venue.x
            y = venue.y
            lead = venue.name
        }

        static func isBusier(_ one: Group, _ other: Group) -> Bool {
            one.count == other.count ? one.lead < other.lead : one.count > other.count
        }

        func covers(_ other: Group, scale: Double, size: VenueBubbleSize) -> Bool {
            let reach = (size.radius(of: count) + size.radius(of: other.count)) * VenueBubble.closest
            let dx = (x - other.x) * scale, dy = (y - other.y) * scale
            return dx * dx + dy * dy < reach * reach
        }

        mutating func take(_ other: Group) {
            let total = Double(count + other.count)
            x = (x * Double(count) + other.x * Double(other.count)) / total
            y = (y * Double(count) + other.y * Double(other.count)) / total
            count += other.count
            venues += other.venues
        }
    }

    /// How many events each prefecture and each area holds on the map, which
    /// is what says whether a bubble can go by its name.
    nonisolated private struct Census {
        private var prefectures: [String: Int] = [:]
        private var regions: [Region: Int] = [:]

        init(_ venues: [VisitedVenue]) {
            for venue in venues {
                guard let prefecture = venue.prefecture else { continue }
                prefectures[prefecture, default: 0] += venue.count
                if let region = Region.containing(prefecture: prefecture) {
                    regions[region, default: 0] += venue.count
                }
            }
        }

        /// The place, as long as the bubble is two thirds of it or more: the
        /// wards are 東京都 with 立川 drawn apart from them, and two bubbles
        /// can never both be. Short of that it goes by its busiest hall and
        /// how many stand with it.
        func name(of held: [VisitedVenue], namesVenues: Bool) -> Name {
            let lead = held[0]
            if namesVenues, held.count == 1 { return Name(place: .venue(lead.name)) }
            let byHall = Name(place: .venue(lead.name), more: held.count - 1)

            var here: [String: Int] = [:]
            for venue in held {
                guard let prefecture = venue.prefecture else { return byHall }
                here[prefecture, default: 0] += venue.count
            }
            let most = here.max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }
            guard let most else { return byHall }
            // Only the three areas a single name says: the other two are
            // chains of four, 北海道・東北・甲信・北陸.
            if here.count > 1, let region = Region.containing(prefecture: most.key),
               [.kanto, .kansai, .tokai].contains(region),
               here.keys.allSatisfy({ Region.containing(prefecture: $0) == region }),
               Self.isMost(here.values.reduce(0, +), of: regions[region]) {
                return Name(place: .region(region))
            }
            guard Self.isMost(most.value, of: prefectures[most.key]) else { return byHall }
            return Name(place: .prefecture(most.key), more: here.count - 1)
        }

        private static func isMost(_ part: Int, of whole: Int?) -> Bool { part * 3 >= (whole ?? 0) * 2 }
    }
}

/// Where a bubble's name stands beside it.
nonisolated enum VenueBubbleSide: CaseIterable, Sendable {
    /// In the order they are tried: centred on the bubble first, and then off
    /// to one side of it.
    case below, above, trailing, leading
    case belowTrailing, aboveTrailing, belowLeading, aboveLeading

    /// How far the middle of a label of `size` stands from the middle of a
    /// bubble of `radius`.
    func offset(radius: Double, label size: CGSize) -> CGSize {
        let gap = 2.0
        let down = radius + gap + size.height / 2
        let across = radius + gap + size.width / 2
        // Off to one side, a label starts under the bubble rather than past
        // it, and stands as near as the round of it lets.
        let aside = size.width / 2, near = down - gap
        return switch self {
        case .below: CGSize(width: 0, height: down)
        case .above: CGSize(width: 0, height: -down)
        case .trailing: CGSize(width: across, height: 0)
        case .leading: CGSize(width: -across, height: 0)
        case .belowTrailing: CGSize(width: aside, height: near)
        case .aboveTrailing: CGSize(width: aside, height: -near)
        case .belowLeading: CGSize(width: -aside, height: near)
        case .aboveLeading: CGSize(width: -aside, height: -near)
        }
    }
}

extension VenueBubble {
    /// Which side each bubble's name goes on, keyed by the bubble — and no
    /// entry for one with no room for it: a name over another bubble's number
    /// costs two bubbles to say one.
    ///
    /// The busiest choose first. `bounds` is the map's own frame where it
    /// doesn't move, in the same points as `scale` gives, whose edges cut a
    /// name off.
    nonisolated static func sides(
        for bubbles: [VenueBubble], scale: Double, size: VenueBubbleSize, bounds: CGRect? = nil,
        label: (VenueBubble) -> CGSize
    ) -> [VenueBubble.ID: VenueBubbleSide] {
        let discs = bubbles.map { bubble in
            (x: bubble.x * scale, y: bubble.y * scale, radius: size.radius(of: bubble.count))
        }
        var taken: [CGRect] = []
        var sides: [VenueBubble.ID: VenueBubbleSide] = [:]
        for (index, bubble) in bubbles.enumerated() {
            let label = label(bubble)
            let disc = discs[index]
            for side in VenueBubbleSide.allCases {
                let offset = side.offset(radius: disc.radius, label: label)
                let frame = CGRect(x: disc.x + offset.width - label.width / 2,
                                   y: disc.y + offset.height - label.height / 2,
                                   width: label.width, height: label.height)
                if let bounds, !bounds.contains(frame) { continue }
                // With a little between them: the open map is drawn at any
                // scale, and its names placed for the nearest quarter step.
                if taken.contains(where: frame.insetBy(dx: -2, dy: -2).intersects) { continue }
                // Nor one that would be read as a neighbour's: its middle much
                // nearer another bubble than the one it names.
                let own = hypot(offset.width, offset.height)
                let isTaken = discs.indices.contains {
                    $0 != index && (covers(discs[$0], frame)
                        || hypot(discs[$0].x - frame.midX, discs[$0].y - frame.midY) < own * 0.6)
                }
                if isTaken { continue }
                taken.append(frame)
                sides[bubble.id] = side
                break
            }
        }
        return sides
    }

    /// Whether `frame` reaches in over a disc, past its rim.
    nonisolated private static func covers(
        _ disc: (x: Double, y: Double, radius: Double), _ frame: CGRect
    ) -> Bool {
        let dx = disc.x - min(max(disc.x, frame.minX), frame.maxX)
        let dy = disc.y - min(max(disc.y, frame.minY), frame.maxY)
        let rim = 3.0
        return dx * dx + dy * dy < (disc.radius - rim) * (disc.radius - rim)
    }
}

/// What the Passport's map is framed on.
nonisolated enum PassportMapFrame {
    /// The country, as the card draws it: Hokkaidō to Kyūshū, and down to
    /// Okinawa once the reader has been there.
    ///
    /// The whole country or none of it: a frame drawn around wherever the
    /// reader happens to have been would redraw itself every time they went
    /// somewhere new, and a Passport that only showed Kantō until you left it
    /// would never show you that you had not. But Okinawa costs the rest of
    /// it a quarter of its scale, for a third of sea.
    static func japan(reachingOkinawa: Bool) -> MKMapRect {
        reachingOkinawa
            ? rect(north: 45.8, south: 24.6, west: 126.4, east: 146.4)
            : rect(north: 45.8, south: 29.6, west: 128.4, east: 146.4)
    }

    /// The country as far as `venues` ask for.
    static func japan(for venues: [VisitedVenue]) -> MKMapRect {
        let kyushu = MKMapPoint(CLLocationCoordinate2D(latitude: 30.6, longitude: 130)).y
        return japan(reachingOkinawa: venues.contains { !$0.isAbroad && $0.y > kyushu })
    }

    /// Round `venues` with room beside them for their names: close enough to
    /// part any two that are not ``isOneSpot(_:)``, and for a hall alone never
    /// so close that its own block fills the map.
    static func around(_ venues: [VisitedVenue]) -> MKMapRect {
        guard let first = venues.first else { return japan(reachingOkinawa: false) }
        let held = venues.reduce(MKMapRect(x: first.x, y: first.y, width: 0, height: 0)) {
            $0.union(MKMapRect(x: $1.x, y: $1.y, width: 0, height: 0))
        }
        let least = (venues.count > 1 ? 400 : 1_500) * MKMapPointsPerMeterAtLatitude(first.point.coordinate.latitude)
        let width = max(held.width * 2, least), height = max(held.height * 1.6, least)
        return MKMapRect(x: held.midX - width / 2, y: held.midY - height / 2, width: width, height: height)
    }

    /// Whether `venues` stand so near one another that no map tells them
    /// apart: the halls of one building, or one hall the site files twice.
    static func isOneSpot(_ venues: [VisitedVenue]) -> Bool {
        guard let first = venues.first else { return true }
        return venues.allSatisfy { $0.point.distance(to: first.point) < 60 }
    }

    /// `rect` widened or heightened to the proportion of `size`, which is what
    /// a map of that size shows when it is asked for `rect`.
    static func fitted(_ rect: MKMapRect, to size: CGSize) -> MKMapRect {
        guard size.width > 0, size.height > 0, rect.width > 0, rect.height > 0 else { return rect }
        let scale = min(size.width / rect.width, size.height / rect.height)
        let width = size.width / scale, height = size.height / scale
        return MKMapRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
    }

    /// How many steps (``step(showing:across:)``) a map takes to be drawn
    /// twice as close.
    static let stepsToDouble = 4.0

    /// How close a map `width` points wide is drawn when it shows `rect`, in
    /// quarters of a doubling. Nil for a rect with no width, as MapKit's own
    /// null rect is: its step is infinite, and no `Int` can be made of that.
    static func step(showing rect: MKMapRect, across width: CGFloat) -> Int? {
        let step = (log2(width / rect.width) * stepsToDouble).rounded()
        return step.isFinite ? Int(step) : nil
    }

    private static func rect(north: Double, south: Double, west: Double, east: Double) -> MKMapRect {
        let top = MKMapPoint(CLLocationCoordinate2D(latitude: north, longitude: west))
        let foot = MKMapPoint(CLLocationCoordinate2D(latitude: south, longitude: east))
        return MKMapRect(x: top.x, y: top.y, width: foot.x - top.x, height: foot.y - top.y)
    }
}
