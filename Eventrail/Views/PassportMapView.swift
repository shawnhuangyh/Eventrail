import MapKit
import SwiftUI

/// What the Passport's map was opened on: the country, or the halls of the
/// bubble that was tapped.
struct PassportMapOpening: Identifiable {
    let id = UUID()
    let rect: MKMapRect
}

/// The map at the head of the Passport: the country, and how many events the
/// reader went to in each part of it.
///
/// A bubble for every place that can be told from the next at this scale,
/// with its events written on it and its name beside it (``VenueBubble``) —
/// and a tap on one opens the map there (``PassportMapSheet``), where its
/// halls come apart. Any other tap opens the country.
///
/// **Eventernote publishes no coordinate**, only an address, so a hall is on
/// this map because ``VenuePlaces`` has already been asked about it — by an
/// event's sheet, by the hall's own page, or by the placement run behind an
/// import. A hall nothing has asked about yet is not drawn in the middle of
/// the sea; it is simply missing from the map until one of those asks, or
/// Settings' Refresh Venue Locations does — the Passport itself asks nothing.
///
/// Fixed rather than scrollable, for the reason ``VenueMap`` gives: this sits
/// inside a page that scrolls, and a map that swallowed the drag would trap
/// it. What moves is the one it opens.
struct PassportCountryMap: View {
    @PlaceNaming private var places

    let venues: [VisitedVenue]
    /// How many of the 47 the reader has been to — read off the addresses, so
    /// a hall with no pin counts too.
    let prefectures: Int
    /// The map as a picture, where the card is drawn as one: a `Map` comes
    /// out blank there.
    var picture: PassportMapPicture?
    let open: (PassportMapOpening) -> Void
    /// Opens the 47, been to and not (``PassportPrefecturesSheet``).
    let openPrefectures: () -> Void
    let share: () -> Void

    @Environment(\.drawsPassportImage) private var isImage

    var body: some View {
        let home = venues.filter { !$0.isAbroad }
        let abroad = venues.filter(\.isAbroad)
        GeometryReader { proxy in
            if proxy.size.width > 0, proxy.size.height > 0 {
                country(home, in: proxy.size)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // On the map rather than under it: they are readings of the map,
            // and the figures below are readings of the library. Over the foot
            // of it, where the Maps logo stands: Apple's at the left, and the
            // mainland-China provider's at the right, neither ours to cover.
            VStack(alignment: .trailing, spacing: 6) {
                if !abroad.isEmpty { overseas(abroad) }
                if prefectures > 0 { reached }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 24)
        }
        .overlay(alignment: .top) {
            // The card has no header to carry these, and both corners are sea.
            HStack {
                Button { openCountry(home) } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12.5, weight: .semibold))
                        .passportHeaderCapsule()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Map of the venues you have been to")
                .leftOutOfPassportImage()
                Spacer()
                PassportShareButton(action: share)
            }
            .padding(12)
        }
    }

    private func openCountry(_ home: [VisitedVenue]) {
        open(PassportMapOpening(rect: PassportMapFrame.japan(for: home)))
    }

    private func country(_ home: [VisitedVenue], in size: CGSize) -> some View {
        let rect = PassportMapFrame.fitted(PassportMapFrame.japan(for: home), to: size)
        let scale = size.width / rect.width
        let drawing = VenueBubbleDrawing(
            home, scale: scale, size: VenueBubbleSize(least: 9, most: 18, total: home.reduce(0) { $0 + $1.count }),
            namesVenues: false, places: places,
            bounds: CGRect(x: rect.minX * scale, y: rect.minY * scale, width: size.width, height: size.height)
                .insetBy(dx: 4, dy: 4))
        return ZStack(alignment: .topLeading) {
            if let picture {
                Image(uiImage: picture.image)
                    .resizable()
            } else {
                Map(position: .constant(.rect(rect)), interactionModes: [])
                    .mapStyle(.passport)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                // Hidden from VoiceOver, which has the button in the corner
                // for it: spread over the whole map, it stood in front of
                // every bubble.
                Button { openCountry(home) } label: { Color.clear.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
            }
            // The busiest last, so over whatever it touches.
            ForEach(drawing.bubbles.reversed()) { bubble in
                let mark = VenueBubbleMark(drawing: drawing, bubble: bubble)
                Group {
                    if isImage {
                        mark
                    } else {
                        Button { open(PassportMapOpening(rect: PassportMapFrame.around(bubble.venues))) } label: { mark }
                            .buttonStyle(.plain)
                    }
                }
                .position(x: (bubble.x - rect.minX) * scale, y: (bubble.y - rect.minY) * scale)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    /// The events abroad, which no bubble on a map of the country can say —
    /// and the way to them. In the app's language whatever ``PlaceNames``
    /// says, as Japan is beside it on the open map: the two are the map's
    /// own words, and 海外 stood next to Japan under the site's spelling.
    @ViewBuilder
    private func overseas(_ venues: [VisitedVenue]) -> some View {
        let label = reading(Text("\(Text("Overseas")) \(venues.reduce(0) { $0 + $1.count })"))
        if isImage {
            label
        } else {
            Button { open(PassportMapOpening(rect: PassportMapFrame.around(venues))) } label: { label }
                .buttonStyle(.plain)
        }
    }

    /// How many of the 47, and the way to which: a chevron on it, since what
    /// it opens is a list rather than more of the map.
    @ViewBuilder
    private var reached: some View {
        let count = Text("\(prefectures) of 47 prefectures")
        if isImage {
            reading(count)
        } else {
            Button(action: openPrefectures) {
                reading(count) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .accessibilityHidden(true)
                }
                // Room for a finger round it, short of the capsule over it,
                // and none of it taken up in the layout.
                .padding(EdgeInsets(top: 3, leading: 12, bottom: 16, trailing: 12))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(EdgeInsets(top: -3, leading: -12, bottom: -16, trailing: -12))
        }
    }

    private func reading(_ text: Text, @ViewBuilder accessory: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: 4) {
            text
            accessory()
        }
        .font(.system(size: 10.5, weight: .semibold))
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(.background.opacity(0.7), in: .capsule)
        .capsulePanel()
    }
}

extension MapStyle {
    /// Muted, so the bubbles are what is read and the country is what they
    /// stand on.
    static var passport: MapStyle {
        .standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll)
    }
}

// MARK: - The bubbles

/// The bubbles of one map at one scale, with what is written beside each and
/// where.
@MainActor
struct VenueBubbleDrawing {
    let bubbles: [VenueBubble]
    let size: VenueBubbleSize
    private let sides: [VenueBubble.ID: VenueBubbleSide]
    private let places: PlaceNames

    init(_ venues: [VisitedVenue], scale: Double, size: VenueBubbleSize, namesVenues: Bool,
         places: PlaceNames, bounds: CGRect? = nil) {
        let bubbles = VenueBubble.bubbles(of: venues, scale: scale, size: size, namesVenues: namesVenues)
        self.bubbles = bubbles
        self.size = size
        self.places = places
        sides = VenueBubble.sides(for: bubbles, scale: scale, size: size, bounds: bounds) {
            Self.measure(Self.spelling($0.name, in: places))
        }
    }

    /// What `bubble` is called, for what is read aloud as well as drawn.
    func name(of bubble: VenueBubble) -> String { Self.spelling(bubble.name, in: places) }

    /// Where its name is drawn and how large — nil where there is no room.
    func label(of bubble: VenueBubble) -> (offset: CGSize, size: CGSize)? {
        guard let side = sides[bubble.id] else { return nil }
        let label = Self.measure(name(of: bubble))
        return (side.offset(radius: size.radius(of: bubble.count), label: label), label)
    }

    private static func spelling(_ name: VenueBubble.Name, in places: PlaceNames) -> String {
        let place = switch name.place {
        case .venue(let venue): venue
        case .prefecture(let prefecture): places.spelling(ofPrefecture: prefecture)
        case .region(let region): places.spelling(of: region)
        }
        return name.more > 0 ? "\(place) +\(name.more)" : place
    }

    static let labelFont = UIFont.systemFont(ofSize: 10.5, weight: .semibold)
    /// Room round the words, for the plate they stand on.
    static let labelPadding = CGSize(width: 4, height: 1)
    /// How wide a name is drawn before it is broken over two lines, and the
    /// most either of the two may be.
    private static let labelWidth: CGFloat = 112

    /// Measured once a name: the open map asks for every hall's each time its
    /// scale moves on.
    private static var measured: [String: CGSize] = [:]

    private static func measure(_ text: String) -> CGSize {
        if let size = measured[text] { return size }
        let whole = words(text, within: .greatestFiniteMagnitude)
        var size = whole
        if whole.width > labelWidth {
            // Two lines of about a length, rather than a full one and the
            // last kana of アリーナ under it.
            for width in stride(from: (whole.width / 2 + 6).rounded(.up), through: labelWidth, by: 6) {
                size = words(text, within: width)
                if size.height <= whole.height * 2 + 1 { break }
            }
            size.width = min(size.width, labelWidth)
            size.height = whole.height * 2
        }
        size = CGSize(width: size.width.rounded(.up) + 1 + labelPadding.width * 2,
                      height: size.height.rounded(.up) + labelPadding.height * 2)
        measured[text] = size
        return size
    }

    private static func words(_ text: String, within width: CGFloat) -> CGSize {
        (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
            attributes: [.font: labelFont], context: nil).size
    }
}

/// One bubble: its events on a disc sized by them, its name beside it, and a
/// ring round a bubble of several halls — what says there is more to see in
/// it.
struct VenueBubbleMark: View {
    let drawing: VenueBubbleDrawing
    let bubble: VenueBubble
    var isSelected = false

    var body: some View {
        let radius = drawing.size.radius(of: bubble.count)
        let label = drawing.label(of: bubble)
        ZStack {
            if bubble.venues.count > 1 || isSelected {
                Circle()
                    .fill(Color.brandTint.opacity(isSelected ? 0.45 : 0.24))
                    .frame(width: radius * 2 + 8, height: radius * 2 + 8)
            }
            Circle()
                .fill(Color.brandTint)
                .overlay { Circle().strokeBorder(Color(.systemBackground).opacity(0.9), lineWidth: 1) }
                .frame(width: radius * 2, height: radius * 2)
            Text(bubble.count.formatted())
                .font(.system(size: min(15, radius * 0.95), weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // White on the tint, and black on the dark one, which is too
                // light for white.
                .foregroundStyle(Color(.systemBackground))
                .frame(width: radius * 1.75)
        }
        .scaleEffect(isSelected ? 1.15 : 1)
        .animation(.snappy, value: isSelected)
        // Room for a finger round the smallest of them.
        .frame(width: max(40, radius * 2 + 8), height: max(40, radius * 2 + 8))
        .contentShape(.circle)
        .overlay {
            if let label {
                Text(verbatim: drawing.name(of: bubble))
                    .font(Font(VenueBubbleDrawing.labelFont))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, VenueBubbleDrawing.labelPadding.width)
                    .padding(.vertical, VenueBubbleDrawing.labelPadding.height)
                    .frame(width: label.size.width, height: label.size.height)
                    // Its own plate, since the map under it has names of its
                    // own that can't be turned off.
                    .background(Color(.systemBackground).opacity(0.78), in: .rect(cornerRadius: 5))
                    .offset(label.offset)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(drawing.name(of: bubble)), ^[\(bubble.count) event](inflect: true)"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - The map opened

/// The Passport's map, to move about in: the same bubbles, which come apart
/// as it is drawn closer until every hall stands alone under its own name.
///
/// A tap on a bubble goes in to its halls; a tap on a hall says how many
/// events the reader went to there, and opens them. A drawer like every See
/// All on the Passport, with the stack ``PassportRankingSheet`` has for the
/// same reason: the history a hall opens is pushed inside it.
struct PassportMapSheet: View {
    /// Set beside the Duo's fold, where the drawer is drawn on the Passport's
    /// own stack — see ``PassportRankingSheet``.
    @Environment(\.closesPassportDrawer) private var closesBesideFold

    let opening: PassportMapOpening
    /// The halls that have been placed, in the Passport's slice.
    let venues: [VisitedVenue]
    /// Every hall in it, placed or not.
    let total: Int
    let scope: PassportScope

    var body: some View {
        Group {
            if closesBesideFold != nil {
                page.washBackground()
            } else {
                NavigationStack {
                    page
                        .toolbar(.hidden, for: .navigationBar)
                        .washBackground()
                        .venueDestination()
                        .padNavigationBarOnMac()
                }
            }
        }
        .presentationDetents([.large])
        // A page rather than a form on an iPad held upright, since a map is
        // read by how much of it there is. Not on a Mac, where asking for one
        // crashed and every sheet is given its size (``macSheetSize(_:)``).
        #if !targetEnvironment(macCatalyst)
        .presentationSizing(.page)
        #endif
        .opensFromOutside()
    }

    private var page: some View {
        VStack(spacing: 0) {
            PassportSheetHeader(eyebrow: eyebrow, title: "Venue Map")
            PassportOpenMap(opening: opening, venues: venues, scope: scope)
        }
    }

    /// How many halls are on it — and out of how many, where some have yet to
    /// be found.
    private var eyebrow: Text {
        venues.count < total
            ? Text("\(venues.count) of ^[\(total) venue](inflect: true)")
            : Text("^[\(venues.count) venue](inflect: true)")
    }
}

private struct PassportOpenMap: View {
    @PlaceNaming private var places

    let venues: [VisitedVenue]
    let scope: PassportScope
    private let opening: MKMapRect

    @State private var camera: MapCameraPosition
    /// How close the map is drawn, in quarters of a doubling: the bubbles are
    /// worked out again as it moves on a step, rather than in every frame of
    /// a pinch. Nil until the map has said.
    @State private var step: Int?
    /// The halls the card at the foot is about: the one tapped, or several
    /// standing on one spot.
    @State private var shown: [VisitedVenue.ID] = []

    init(opening: PassportMapOpening, venues: [VisitedVenue], scope: PassportScope) {
        self.opening = opening.rect
        self.venues = venues
        self.scope = scope
        _camera = State(initialValue: .rect(opening.rect))
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width > 0, proxy.size.height > 0 {
                map(in: proxy.size)
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .overlay(alignment: .topLeading) { jumps.padding(12) }
    }

    private func map(in size: CGSize) -> some View {
        let step = self.step ?? Self.step(of: size.width / PassportMapFrame.fitted(opening, to: size).width)
        let drawing = VenueBubbleDrawing(
            venues, scale: pow(2, Double(step) / Self.stepsToDouble),
            size: VenueBubbleSize(least: 12, most: 22, total: venues.reduce(0) { $0 + $1.count }),
            namesVenues: true, places: places)
        return Map(position: $camera, bounds: MapCameraBounds(minimumDistance: 400),
                   interactionModes: [.pan, .zoom]) {
            // The busiest last, so over whatever it touches.
            ForEach(drawing.bubbles.reversed()) { bubble in
                Annotation(coordinate: bubble.coordinate) {
                    // A button rather than the map's `selection`: most taps
                    // go somewhere instead of leaving something selected.
                    Button { open(bubble) } label: {
                        VenueBubbleMark(drawing: drawing, bubble: bubble,
                                        isSelected: bubble.venues.contains { shown.contains($0.id) })
                    }
                    .buttonStyle(.plain)
                } label: {
                    Text(verbatim: drawing.name(of: bubble))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.passport)
        .onMapCameraChange(frequency: .continuous) { context in
            let now = Self.step(of: size.width / context.rect.width)
            if now != self.step { self.step = now }
        }
        // Anywhere but on a bubble, the hall tapped is let go.
        .onTapGesture { withAnimation(.snappy) { shown = [] } }
        .safeAreaInset(edge: .bottom) { foot }
    }

    private static let stepsToDouble = 4.0

    private static func step(of scale: Double) -> Int {
        Int((log2(scale) * stepsToDouble).rounded())
    }

    /// In to a bubble's halls — or, where no closer map would part them, what
    /// they are.
    private func open(_ bubble: VenueBubble) {
        if PassportMapFrame.isOneSpot(bubble.venues) {
            withAnimation(.snappy) { shown = bubble.venues.map(\.id) }
        } else {
            go(to: PassportMapFrame.around(bubble.venues))
        }
    }

    private func go(to rect: MKMapRect) {
        withAnimation(.smooth(duration: 0.6)) {
            shown = []
            camera = .rect(rect)
        }
    }

    // MARK: Where to look

    /// The way back to the whole country, and to what lies outside it.
    private var jumps: some View {
        let home = venues.filter { !$0.isAbroad }
        let abroad = venues.filter(\.isAbroad)
        return HStack(spacing: 8) {
            if !home.isEmpty {
                jump(Text("Japan"), to: home, rect: PassportMapFrame.japan(for: home))
            }
            if !abroad.isEmpty {
                jump(Text("Overseas"), to: abroad, rect: PassportMapFrame.around(abroad))
            }
        }
    }

    private func jump(_ name: Text, to venues: [VisitedVenue], rect: MKMapRect) -> some View {
        Button { go(to: rect) } label: {
            Text("\(name) \(venues.reduce(0) { $0 + $1.count })")
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .padding(.horizontal, 15)
                .padding(.vertical, 9)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassCapsule(interactive: true)
    }

    // MARK: The hall tapped

    @ViewBuilder
    private var foot: some View {
        let halls = venues.filter { shown.contains($0.id) }.sorted { $0.count > $1.count }
        if !halls.isEmpty {
            ViewThatFits(in: .vertical) {
                rows(halls)
                ScrollView { rows(halls) }
            }
            .frame(maxHeight: 260)
            .fixedSize(horizontal: false, vertical: true)
            .glassBackground(in: .rect(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func rows(_ halls: [VisitedVenue]) -> some View {
        let most = max(1, venues.map(\.count).max() ?? 1)
        return VStack(spacing: 14) {
            ForEach(halls) { hall in
                NavigationLink(value: AttendedLink(subject: .venue(hall.name), scope: scope)) {
                    HStack(spacing: 12) {
                        PassportRankRow(
                            row: PassportStats.Ranking(name: hall.name, count: hall.count,
                                                       detail: hall.prefecture),
                            most: most, total: 0, tint: .brandTint, showsShare: false)
                        RowChevron()
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
    }
}
