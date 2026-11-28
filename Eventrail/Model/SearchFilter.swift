import Foundation
import SwiftUI

/// What the Search tab's event results are narrowed to: whether an event is
/// still ahead, the days it falls on, and the part of the world — each picked
/// as Following's are (``DateFilterSheet``, ``AreaFilterSheet``), Upcoming or
/// Past a choice of its own.
///
/// Answered in two places, because the site answers only part of it. Its
/// search takes one `area_id` and counts what it found, so whatever of the
/// area one `area_id` can say is asked of the site (``siteAreaID``): a whole
/// area, 海外, or the area every prefecture picked lies in. What it can't —
/// a prefecture, or areas apart — is held here by the prefecture of each
/// row's hall (``VenueRegions``). Ahead or past and the days are held here
/// too, over the pages read, since the site's search knows nothing of
/// "upcoming" and takes one day, not a range.
///
/// What is held here leans on the listing being in date order, whichever way
/// round the reader asked for it (``SearchOrder``): the rows wanted are one
/// unbroken run of it. So the pages wholly in front of that run are skipped
/// rather than read — see ``comesBeforeMatches(_:reading:)`` — and the
/// reading stops at the first row past it — see
/// ``comesAfterMatches(_:reading:)``.
struct SearchFilter: Hashable {
    /// Whether an event is still ahead.
    enum When: CaseIterable, Hashable {
        case any, upcoming, past

        var label: LocalizedStringKey {
            switch self {
            case .any: "All"
            case .upcoming: "Upcoming"
            case .past: "Past"
            }
        }
    }

    var when: When = .any
    /// The days, past ones included — the site's own listing reaches back.
    var date = DateFilter.any
    /// The prefectures, or 海外, and never both.
    var area = AreaFilter()

    var isNarrowing: Bool { when != .any || date.isNarrowing || area.isNarrowing }

    /// The one area the site is asked for: 海外, or the area every prefecture
    /// picked lies in. Nil for anywhere, and for prefectures in areas apart,
    /// which no single `area_id` holds.
    var siteAreaID: Int? {
        if area.overseas { return Self.overseasID }
        guard area.regions.count == 1, let region = area.regions.first else { return nil }
        return region.areaID
    }

    /// Whether rows are held back here by their hall's prefecture: what the
    /// site was asked says more than what was picked — part of an area, or
    /// areas apart.
    var holdsArea: Bool {
        guard !area.prefectures.isEmpty else { return false }
        return !(area.regions.count == 1 && area.regions.first.map(area.holdsWhole) == true)
    }

    /// Whether rows are held back here, over the pages read, rather than by
    /// the site — so a count of what is shown is not the site's total.
    var holdsRows: Bool { when != .any || date.isNarrowing || holdsArea }

    /// What decides what is read from the site and where the reading starts:
    /// a change in anything else narrows what has been read without reading
    /// it again.
    var reading: Reading { Reading(areaID: siteAreaID, when: when, date: date) }

    struct Reading: Hashable {
        let areaID: Int?
        let when: When
        let date: DateFilter
    }

    /// Whether a row the site sent survives what is held here, given the
    /// prefecture its hall is known to stand in — nil where nothing has
    /// placed it, which a filter holding the area here leaves out until
    /// something has.
    func matches(_ event: Event, in prefecture: String?) -> Bool {
        guard !isBeforeMatches(event), !isAfterMatches(event) else { return false }
        return !holdsArea || prefecture.map(area.prefectures.contains) == true
    }

    /// Whether, in a listing read in `order`, the rows the filter wants have
    /// not begun yet at `event` — so a page ending on it can be skipped.
    func comesBeforeMatches(_ event: Event, reading order: SearchOrder) -> Bool {
        switch order {
        case .oldestFirst: isBeforeMatches(event)
        case .newestFirst: isAfterMatches(event)
        }
    }

    /// Whether, in a listing read in `order`, nothing from `event` on can
    /// match — so the reading can stop: the other way round.
    func comesAfterMatches(_ event: Event, reading order: SearchOrder) -> Bool {
        switch order {
        case .oldestFirst: isAfterMatches(event)
        case .newestFirst: isBeforeMatches(event)
        }
    }

    /// Whether `event` is earlier than anything the filter wants: gone, where
    /// only what is ahead is wanted, or before the days picked.
    private func isBeforeMatches(_ event: Event) -> Bool {
        (when == .upcoming && !event.isUpcoming) || date.isBefore(DateFilter.day(of: event))
    }

    /// Whether `event` is later than anything the filter wants.
    private func isAfterMatches(_ event: Event) -> Bool {
        (when == .past && event.isUpcoming) || date.isAfter(DateFilter.day(of: event))
    }

    /// What the filter holds a list to, in as few words as will say it: when,
    /// the days and where, named as `places` names them — "All" while it holds
    /// nothing back. The face of the capsule over every list it narrows.
    func summary(in places: PlaceNames) -> Text {
        var parts: [Text] = []
        if when != .any { parts.append(Text(when.label)) }
        if date.isNarrowing { parts.append(date.summary) }
        if area.isNarrowing { parts.append(area.summary(in: places)) }
        guard let first = parts.first else { return Text("All") }
        return parts.dropFirst().reduce(first) { Text("\($0) · \($1)") }
    }

    /// The site's number for 海外, the sixth of its areas — see ``Region``.
    static let overseasID = 6
}

/// Which way round the Search tab's event results run: by date, the newest or
/// the oldest first. Asked of the site, which sorts the whole listing rather
/// than the page in hand.
///
/// As `sort=event_date` and `order`, not as the `sort_by` its search page's
/// menu is named: the page's own script splits the menu's "event_date,ASC"
/// into those two before asking, and `sort_by` sent as it stands is ignored —
/// the site answers newest first whatever it says.
nonisolated enum SearchOrder: Hashable, CaseIterable, Sendable {
    case newestFirst, oldestFirst

    /// The value of the site's own `order` field.
    var order: String {
        switch self {
        case .newestFirst: "DESC"
        case .oldestFirst: "ASC"
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .newestFirst: "Newest First"
        case .oldestFirst: "Oldest First"
        }
    }

    var systemImage: String {
        switch self {
        case .newestFirst: "arrow.down"
        case .oldestFirst: "arrow.up"
        }
    }
}
