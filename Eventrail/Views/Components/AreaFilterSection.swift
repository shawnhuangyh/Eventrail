import SwiftUI

/// Where in the country a list is held to, under Location: the site's five areas as rows of
/// one card, each with a check that picks the whole of it and how many of the
/// list's events stand in it — and, opened, its prefectures as chips with
/// their counts. A name alone on each row, with no line under it saying what
/// the area amounts to (Shawn): its prefectures are a tap away. At the foot,
/// 海外, then — on a list held here — Not Placed.
///
/// Several at once; nothing picked is anywhere. A part of ``FilterSheet``,
/// counted over the list as the rest of its filter leaves it.
///
/// One area is open at a time — the first with some of its prefectures
/// picked, as the sheet opens — so the card stays a card. Every prefecture
/// stands whether or not anything is in it, since the halls go on being placed
/// while the sheet is open (``SwiftUI/View/placingHalls(while:of:)``, on the
/// screen): chips that came and went as they were would move whatever the
/// reader was reaching for. A count climbs instead.
struct AreaFilterSection: View {
    @Environment(VenueRegions.self) private var venues
    @PlaceNaming private var places

    @Binding var filter: AreaFilter
    /// What every count in here is counted out of: the list as the rest of
    /// its filter leaves it. Nil for a list read from the site a page at a
    /// time, whose whole nothing here knows: no counts.
    let events: [Event]?
    /// How 海外 at the foot is answered.
    var overseas = Overseas.heldHere

    @State private var open: Region?
    @State private var hasOpened = false

    enum Overseas {
        /// Every hall whose published address names no prefecture
        /// (``AreaFilter/abroad``), beside any prefecture, with Not Placed
        /// under it — My Events' and Following's.
        case heldHere
        /// The site's 海外, asked of it as its own `area_id` — Search's and
        /// Today's. Never beside a prefecture: one `area_id` can't hold both,
        /// and nothing is placed here to be Not Placed.
        case askedOfSite
    }

    var body: some View {
        let tally = events.map(venues.tally)
        FilterSection(title: "Location", summary: filter.summary(in: places)) {
            VStack(spacing: 0) {
                ForEach(Region.allCases) { region in
                    if region != Region.allCases.first { Divider() }
                    row(region, tally: tally)
                }
                Divider()
                overseasRow(tally: tally)
                if overseas == .heldHere {
                    Divider()
                    notPlacedRow(tally: tally)
                }
            }
            .panel(cornerRadius: 22)
        }
        .onAppear {
            guard !hasOpened else { return }
            hasOpened = true
            open = Region.allCases.first { region in
                !filter.holdsWhole(region) && region.prefectures.contains(where: filter.prefectures.contains)
            }
        }
    }

    // MARK: - An area

    private func row(_ region: Region, tally: [String?: Int]?) -> some View {
        let picked = region.prefectures.filter(filter.prefectures.contains)
        let mark: AreaCheck.Mark = picked.isEmpty ? .none : picked.count == region.prefectures.count ? .all : .some
        let isOpen = open == region
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(.snappy) {
                        if overseas == .askedOfSite { filter.overseas = false }
                        filter.toggle(region)
                    }
                } label: {
                    AreaCheck(mark: mark)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(places.name(of: region))
                .accessibilityValue(mark.value)

                Button {
                    withAnimation(.snappy) { open = isOpen ? nil : region }
                } label: {
                    HStack(spacing: 10) {
                        places.name(of: region)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let tally {
                            Text(region.prefectures.reduce(0) { $0 + (tally[$1] ?? 0) }, format: .number)
                                .font(.system(size: 13, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(picked.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.brandTint))
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(isOpen ? Text("Hides its prefectures") : Text("Shows its prefectures"))
            }
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .padding(.vertical, 12)

            if isOpen {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 3), spacing: 7) {
                    ForEach(region.prefectures, id: \.self) { prefecture in
                        PrefectureChip(name: places.name(ofPrefecture: prefecture),
                                       count: tally.map { $0[prefecture] ?? 0 },
                                       isOn: filter.prefectures.contains(prefecture)) {
                            if overseas == .askedOfSite { filter.overseas = false }
                            filter.toggle(prefecture: prefecture)
                        }
                    }
                }
                .padding(.leading, 54)
                .padding(.trailing, 14)
                .padding(.bottom, 14)
            }
        }
    }

    // MARK: - Outside every area

    private func overseasRow(tally: [String?: Int]?) -> some View {
        choiceRow(isOn: filter.overseas, name: places.overseas, count: tally.map { $0[AreaFilter.abroad] ?? 0 }) {
            switch overseas {
            case .heldHere: filter.overseas.toggle()
            case .askedOfSite: filter = filter.overseas ? AreaFilter() : AreaFilter(overseas: true)
            }
        }
    }

    private func notPlacedRow(tally: [String?: Int]?) -> some View {
        choiceRow(isOn: filter.unplaced, name: Text("Not Placed"),
                  // It empties as the halls are read, and says so while they
                  // are — a status to wait on, the one line under a name here.
                  status: venues.isPlacing ? Text("Reading these venues from Eventernote…") : nil,
                  count: tally.map { $0[String?.none] ?? 0 }) {
            filter.unplaced.toggle()
        }
    }

    private func choiceRow(isOn: Bool, name: Text, status: Text? = nil, count: Int?,
                           choose: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { choose() }
        } label: {
            HStack(spacing: 12) {
                AreaCheck(mark: isOn ? .all : .none)
                VStack(alignment: .leading, spacing: 2) {
                    name
                        .font(.system(size: 15, weight: .semibold))
                    if let status {
                        status
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let count {
                    Text(count, format: .number)
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The round check in front of an area: empty, ticked for the whole of it,
/// or a dash for some of it.
private struct AreaCheck: View {
    enum Mark {
        case none, some, all

        var value: Text {
            switch self {
            case .none: Text("Not picked")
            case .some: Text("Partly picked")
            case .all: Text("Picked")
            }
        }
    }

    let mark: Mark

    var body: some View {
        ZStack {
            if mark == .none {
                Circle().strokeBorder(.tertiary, lineWidth: 1.6)
            } else {
                Circle().fill(Color.solidTint)
                Image(systemName: mark == .all ? "checkmark" : "minus")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 22, height: 22)
        .frame(width: 32, height: 32)
        .contentShape(.rect)
    }
}

/// A prefecture of an open area: its name and how many events stand in it,
/// filled in the tint while it is picked, and faint while it holds none —
/// still a choice, since a count can climb as the halls are placed.
private struct PrefectureChip: View {
    let name: Text
    let count: Int?
    let isOn: Bool
    let choose: () -> Void

    var body: some View {
        Button {
            withAnimation(.snappy) { choose() }
        } label: {
            HStack(spacing: 4) {
                name
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if let count {
                    Text(count, format: .number)
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .opacity(count == 0 ? 1 : 0.75)
                }
            }
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(isOn ? AnyShapeStyle(Color.white)
                             : count == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isOn ? AnyShapeStyle(Color.solidTint) : AnyShapeStyle(.fill.tertiary)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count.map { Text("\(name), ^[\($0) event](inflect: true)") } ?? name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension View {
    /// Goes on placing halls (``VenueRegions``) for as long as `isOn` holds
    /// — while the list is held to an area, or its filter sheet is open —
    /// run after run while each gets somewhere, and again whenever the halls
    /// still to place change.
    ///
    /// A screen's own load places a ration of halls, which a list held to an
    /// area can outrun: what nothing has placed is under Not Placed until it
    /// is. `events` is read again before every run, so what it places follows
    /// the list — which on Search and the site's lists grows a page at a
    /// time. So a run with nothing left to place waits for more rather than
    /// ending: ended, the halls of every page read after it went unplaced,
    /// and their rows, held back until placed, never showed. A run that
    /// placed nothing means the site stopped answering, and pressing it
    /// further would only make that worse: it waits too, for the list to
    /// change. And another run already placing — a screen's own load — is
    /// waited out rather than taken for one that got nowhere.
    func placingHalls(while isOn: Bool, of events: @escaping () -> [Event]) -> some View {
        modifier(HallPlacing(isOn: isOn, events: events))
    }
}

private struct HallPlacing: ViewModifier {
    @Environment(VenueRegions.self) private var venues
    let isOn: Bool
    let events: () -> [Event]
    /// What wakes a run with nothing to do: the halls still to place
    /// changing — a page read on, a listing come in, another run's placing.
    @State private var changes = Wakeups()

    func body(content: Content) -> some View {
        // Counted only while placing is on: it goes over the whole list.
        let pending = isOn ? venues.pendingCount(events()) : 0
        content
            .task(id: isOn) { await place() }
            .onChange(of: pending) { changes.wake() }
    }

    private func place() async {
        guard isOn else { return }
        while !Task.isCancelled {
            let events = events()
            let waiting = venues.pendingCount(events)
            if waiting > 0 {
                guard !venues.isPlacing else {
                    // ``VenueRegions/place(_:)`` asks nothing while a run is
                    // going, so this one would get nowhere: the other is
                    // waited out instead, a second at a time.
                    try? await Task.sleep(for: .seconds(1))
                    continue
                }
                await venues.settle(events)
                if venues.pendingCount(events) < waiting { continue }
            }
            await changes.next()
        }
    }
}

/// A run waiting for something to change, and what wakes it: a wake that
/// comes while the run is busy is kept for its next wait, so none is missed.
private final class Wakeups {
    private var waiting: CheckedContinuation<Void, Never>?
    private var isOwed = false

    func wake() {
        if let waiting {
            self.waiting = nil
            waiting.resume()
        } else {
            isOwed = true
        }
    }

    /// Returns at the next wake — at once where one came meanwhile — or as
    /// the task waiting is cancelled.
    func next() async {
        if isOwed {
            isOwed = false
            return
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { waiting = $0 }
        } onCancel: {
            Task { @MainActor in self.wake() }
        }
    }
}

#Preview {
    @Previewable @State var filter = AreaFilter(prefectures: ["東京都", "大阪府"])
    Color.clear
        .sheet(isPresented: .constant(true)) {
            FilterSheet(scope: Text(verbatim: "Preview"), counts: (3, 8), isPristine: false,
                        reset: { filter = AreaFilter() }) {
                AreaFilterSection(filter: $filter, events: PreviewData.events)
            }
        }
        .library(EventStore.preview)
        .environment(VenueRegions.preview)
}
