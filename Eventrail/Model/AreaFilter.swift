import SwiftUI

/// Which parts of the country a list of events is held to — Following's, My
/// Events' and Search's alike, picked in ``AreaFilterSheet``.
///
/// Prefectures, picked one at a time or an area (``Region``) at a time: an
/// area picked whole is every one of its prefectures, so there is one set to
/// match against and nothing to keep in step with it. The areas stay the
/// site's five; a prefecture is only ever a part of one of them, which is
/// not splitting an area.
///
/// It starts empty, and empty narrows nothing.
struct AreaFilter: Hashable {
    /// The prefectures the list is held to, spelled as ``Region/prefectures``
    /// spells them.
    var prefectures: Set<String> = []
    /// Whether the halls nothing has placed are shown too. Kept apart from
    /// ``prefectures`` because "nowhere yet" is not a place: it is a hall
    /// whose page has not been read, or that published no address, and an
    /// event is never filed anywhere it might not be.
    var unplaced = false
    /// The site's sixth area, 海外. On Search the site is asked for it as its
    /// own `area_id`, never beside a prefecture (``SearchFilter/siteAreaID``);
    /// on a list held here it is every hall whose published address names no
    /// prefecture (``abroad``), and stands beside any.
    var overseas = false

    /// Where a hall abroad is filed — the site's own name for its sixth area,
    /// which its directory of halls lists beside the prefectures as though it
    /// were one (``VenueRegions/prefecture(of:)``).
    static let abroad = "海外"

    /// Whether the list is held to anywhere — the half of a filter that needs
    /// the halls placed.
    var isNarrowing: Bool { !prefectures.isEmpty || unplaced || overseas }

    /// The areas the picked prefectures fall in.
    var regions: Set<Region> { Set(prefectures.compactMap(Region.containing(prefecture:))) }

    /// Whether an event whose hall stands in `prefecture` — nil where nothing
    /// has placed it — survives the filter.
    func matches(prefecture: String?) -> Bool {
        guard isNarrowing else { return true }
        guard let prefecture else { return unplaced }
        if prefecture == Self.abroad { return overseas }
        return prefectures.contains(prefecture)
    }

    /// Whether every prefecture of `region` is picked.
    func holdsWhole(_ region: Region) -> Bool {
        region.prefectures.allSatisfy(prefectures.contains)
    }

    /// Picks the whole of `region`, or — where it was all picked already —
    /// lets the whole of it go.
    mutating func toggle(_ region: Region) {
        if holdsWhole(region) {
            prefectures.subtract(region.prefectures)
        } else {
            prefectures.formUnion(region.prefectures)
        }
    }

    mutating func toggle(prefecture: String) {
        if prefectures.remove(prefecture) == nil { prefectures.insert(prefecture) }
    }

    /// One thing picked, as the filter is named.
    enum Pick: Equatable {
        case region(Region)
        case prefecture(String)
        case unplaced
        case overseas
    }

    /// What is picked, each named once and in the site's order: an area
    /// picked whole by the area, any other prefecture by itself, then 海外,
    /// then Not Placed.
    var picks: [Pick] {
        var picks: [Pick] = Region.allCases.flatMap { region -> [Pick] in
            if holdsWhole(region) { return [.region(region)] }
            return region.prefectures.filter(prefectures.contains).map(Pick.prefecture)
        }
        if overseas { picks.append(.overseas) }
        if unplaced { picks.append(.unplaced) }
        return picks
    }

    /// The picks in as few words as will say them, named as `places` names
    /// them: Anywhere, the one name, or the first of them and how many more.
    func summary(in places: PlaceNames) -> Text {
        let picks = self.picks
        guard let first = picks.first else { return Text("Anywhere") }
        let name: Text = switch first {
        case .region(let region): places.name(of: region)
        case .prefecture(let prefecture): places.name(ofPrefecture: prefecture)
        case .unplaced: Text("Not Placed")
        case .overseas: places.overseas
        }
        return picks.count == 1 ? name : Text("\(name) +\(picks.count - 1)")
    }
}
