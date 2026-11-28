import SwiftUI

/// Where in the country a list is held to, picked out of the country laid out
/// as the Venues directory lays it out: each of the site's areas over its
/// prefectures, each prefecture with how many of the list's events stand
/// there — My Events' and Following's alike, opened from Area in the capsule
/// at the list's foot (``AreaMenuItem``), and built as the Date sheet is
/// (``FilterSheetFrame``).
///
/// Written as answered: a tap narrows the list behind at once, and Done only
/// closes. Several at once, an area's heading picking or letting go of the
/// whole of it; Anywhere, which holds nothing back, alone above them, and
/// Not Placed at the foot.
///
/// Every prefecture stands whether or not anything is in it, since the halls
/// go on being placed while the sheet is open (``SwiftUI/View/placingHalls(while:of:)``,
/// on the screen): tiles that came and went as they were would move whatever
/// the reader was reaching for. A count climbs instead.
struct AreaFilterSheet: View {
    @Environment(VenueRegions.self) private var venues
    @PlaceNaming private var places
    @State private var detent = PresentationDetent.medium

    @Binding var filter: AreaFilter
    /// What every count in here is counted out of: the list as the rest of
    /// its filter leaves it.
    let events: [Event]

    var body: some View {
        let tally = venues.tally(events)
        let matching = events.count { filter.matches(prefecture: venues.prefecture(of: $0)) }
        FilterSheetFrame(title: "Area", matching: matching, total: events.count, detent: $detent) {
            FilterChoiceRow(isOn: !filter.isNarrowing, title: Text("Anywhere"), count: events.count) {
                filter = AreaFilter()
            }
            .padding(.bottom, 8)

            ForEach(Region.allCases) { region in
                heading(region, count: region.prefectures.reduce(0) { $0 + (tally[$1] ?? 0) })
                    .padding(.top, region == Region.allCases.first ? 0 : 8)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                    ForEach(region.prefectures, id: \.self) { prefecture in
                        FilterChoiceTile(name: places.name(ofPrefecture: prefecture),
                                         count: tally[prefecture] ?? 0,
                                         isOn: filter.prefectures.contains(prefecture)) {
                            filter.toggle(prefecture: prefecture)
                        }
                    }
                }
            }

            // Only while it has anything, or is picked: it empties as the
            // halls are read. At the foot, so nothing above it moves as it
            // goes.
            let unplaced = tally[String?.none] ?? 0
            if unplaced > 0 || filter.unplaced {
                FilterChoiceRow(isOn: filter.unplaced, title: Text("Not Placed"),
                                detail: venues.isPlacing ? Text("Reading these venues from Eventernote…") : nil,
                                count: unplaced) {
                    filter.unplaced.toggle()
                }
                .padding(.top, 16)
            }
        }
    }

    /// The area's name and how many events are in it, with what picks the
    /// whole of it — or lets it go, once it is all picked.
    private func heading(_ region: Region, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            SectionLabel(text: places.name(of: region))
            Text(count, format: .number)
                .scalingFont(size: 11.5, weight: .semibold)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
            Spacer(minLength: 12)
            Button(filter.holdsWhole(region) ? "Deselect All" : "Select All") {
                withAnimation(.snappy) { filter.toggle(region) }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.brandTint)
            .buttonStyle(.plain)
            .padding(.trailing, 6)
        }
    }
}

/// The Area row of a list's capsule (``ListMenu``): what the list is held to
/// by area, opening ``AreaFilterSheet`` — a prefecture is too many choices for
/// a menu a level down.
struct AreaMenuItem: View {
    @PlaceNaming private var places
    let filter: AreaFilter
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Label("Area", systemImage: "map")
            filter.summary(in: places)
        }
    }
}

extension View {
    /// Goes on placing halls (``VenueRegions``) for as long as `isOn` holds
    /// and each run gets somewhere — while the list is held to an area, or
    /// its Area sheet is open.
    ///
    /// A screen's own load places a ration of halls, which a list held to an
    /// area can outrun: what nothing has placed is under Not Placed until it
    /// is. A run that placed nothing means the site stopped answering, and
    /// pressing it further would only make that worse. `events` is read again
    /// before every run, so what it places follows the list.
    func placingHalls(while isOn: Bool, of events: @escaping () -> [Event]) -> some View {
        modifier(HallPlacing(isOn: isOn, events: events))
    }
}

private struct HallPlacing: ViewModifier {
    @Environment(VenueRegions.self) private var venues
    let isOn: Bool
    let events: () -> [Event]

    func body(content: Content) -> some View {
        content.task(id: isOn) {
            guard isOn else { return }
            while !Task.isCancelled {
                let events = events()
                let waiting = venues.pendingCount(events)
                guard waiting > 0 else { return }
                await venues.settle(events)
                guard venues.pendingCount(events) < waiting else { return }
            }
        }
    }
}

#Preview {
    @Previewable @State var filter = AreaFilter(prefectures: ["東京都", "大阪府"])
    Color.clear
        .sheet(isPresented: .constant(true)) {
            AreaFilterSheet(filter: $filter, events: PreviewData.events)
        }
        .library(EventStore.preview)
        .environment(VenueRegions.preview)
}
