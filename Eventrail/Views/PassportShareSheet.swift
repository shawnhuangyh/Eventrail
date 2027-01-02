import MapKit
import SwiftUI

/// One of the Passport's cards, as the reader can share it as a picture —
/// each card with a Share of its own, as Flighty shares its passport section
/// by section.
nonisolated enum PassportCard: Hashable, Identifiable {
    /// The map and the figures under it.
    case summary
    case events
    case time
    case songs
    case performers
    case venues
    case lotteries
    case spending
    /// A whole year as one long picture — no card on the page, but made of
    /// them (``PassportReviewRow``).
    case review(Int)

    var id: Self { self }

    /// What the sheet is titled, and the picture's file named.
    var title: LocalizedStringResource {
        switch self {
        case .summary: "Event Passport"
        case .events: "Events"
        case .time: "Time at Events"
        case .songs: "Songs Heard"
        case .performers: "Top Performers"
        case .venues: "Top Venues"
        case .lotteries: "Lottery Entries"
        case .spending: "Ticket Spending"
        case .review: "Year in Review"
        }
    }

    /// Whether this is a year's picture, made up of several cards.
    var isReview: Bool {
        if case .review = self { true } else { false }
    }
}

extension EnvironmentValues {
    /// Whether a Passport card is being drawn as a picture to share rather
    /// than on screen — set by ``PassportCardImage``. What leads anywhere —
    /// a See All, a menu, the Share itself — is left out of the picture
    /// (``View/leftOutOfPassportImage()``).
    @Entry var drawsPassportImage = false
}

extension View {
    /// Leaves this out of a Passport card drawn as a picture: a control with
    /// nothing to do in an image.
    func leftOutOfPassportImage() -> some View {
        modifier(LeftOutOfPassportImage())
    }

    /// The capsule a control in a Passport card's header is drawn in — the
    /// spending card's currency, every card's Share — so the two read as a
    /// pair where they stand side by side.
    func passportHeaderCapsule() -> some View {
        foregroundStyle(Color.brandTint)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Color(.secondarySystemGroupedBackground), in: .capsule)
            .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
    }
}

private struct LeftOutOfPassportImage: ViewModifier {
    @Environment(\.drawsPassportImage) private var isImage

    func body(content: Content) -> some View {
        if !isImage { content }
    }
}

/// The Share on a Passport card: opens the card as a picture, to save or
/// send (``PassportShareSheet``). A word in the header's corner — and on the
/// map, which has no header, a capsule to be read over it, its word beside the
/// symbol where there is room for both.
struct PassportShareButton: View {
    var isOnMap = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isOnMap {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        symbol
                        word
                    }
                    symbol
                }
                .passportHeaderCapsule()
            } else {
                word
                    .foregroundStyle(Color.brandTint)
                    .fixedSize()
                    .widerTapArea()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Share"))
        .leftOutOfPassportImage()
    }

    private var word: some View {
        Text("Share")
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
    }

    private var symbol: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.system(size: 12.5, weight: .semibold))
    }
}

/// The Passport's map, drawn ahead as a picture for its card shared as one:
/// a `Map` is the one thing ``PassportCardImage`` cannot draw, and comes out
/// blank.
struct PassportMapPicture {
    let image: UIImage

    /// What the map is of, and its proportion on the card.
    struct Request {
        let rect: MKMapRect
        let aspect: CGFloat
    }

    /// The map `request` asks for, as wide as the card drawn as a picture,
    /// in `scheme` — or nil where it could not be drawn, offline say.
    ///
    /// At `displayScale`, the screen's own: Maps refuses any other, and asked
    /// for at the picture's three, an iPad's came out with no map.
    static func take(_ request: Request, scheme: ColorScheme,
                     displayScale: CGFloat) async -> PassportMapPicture? {
        let width = PassportCardImage.cardWidth
        let options = MKMapSnapshotter.Options()
        options.size = CGSize(width: width, height: width / request.aspect)
        // As the card works its own frame out, so the bubbles land where the
        // country is drawn (``PassportCountryMap``).
        options.mapRect = PassportMapFrame.fitted(request.rect, to: options.size)
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = configuration
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = scheme == .dark ? .dark : .light
            traits.displayScale = displayScale
        }
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }
        return PassportMapPicture(image: snapshot.image)
    }
}

/// A Passport card as a picture: the card at a phone's width on the wash,
/// with the app and the slice it was read over under it, since a card says
/// neither.
enum PassportCardImage {
    /// The card's width in points — a phone's.
    static let cardWidth: CGFloat = 360
    static let scale: CGFloat = 3
    /// The most pixels a picture is drawn down: past 8,192, the Simulator's
    /// limit, a year's with every part in it came out black. A device takes
    /// more, but how many is not said.
    private static let mostPixels: CGFloat = 8000

    /// How a picture of `size`, in whole points, is drawn: at ``scale``, or as
    /// near it as ``mostPixels`` allows — with the size filled out to whole
    /// pixels, for the reason it is measured to whole points.
    static func fitting(_ size: CGSize) -> (size: CGSize, scale: CGFloat) {
        guard size.height * scale > mostPixels else { return (size, scale) }
        let fitted = (mostPixels / size.height * size.width).rounded(.down) / size.width
        return (CGSize(width: size.width, height: (size.height * fitted).rounded(.up) / fitted), fitted)
    }

    static func render(_ card: some View, scope: PassportScope, scheme: ColorScheme) -> UIImage? {
        let content = VStack(alignment: .leading, spacing: 12) {
            card.frame(width: cardWidth)
            footer(scope)
        }
        .padding(20)
        .fixedSize(horizontal: false, vertical: true)
        // Measured first, and drawn to the whole point: a height a fraction
        // of a point over left the last row of pixels black.
        var size = CGSize.zero
        ImageRenderer(content: drawn(content, in: scheme)).render { measured, _ in size = measured }
        guard size.height > 0 else { return nil }
        let fitted = fitting(CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up)))
        let renderer = ImageRenderer(content: drawn(
            content
                .frame(width: fitted.size.width, height: fitted.size.height, alignment: .top)
                .background { WashBackground() },
            in: scheme))
        renderer.scale = fitted.scale
        renderer.isOpaque = true
        return renderer.uiImage
    }

    /// `content` in the environment a picture is drawn in.
    private static func drawn(_ content: some View, in scheme: ColorScheme) -> some View {
        content
            .environment(\.drawsPassportImage, true)
            .environment(\.washCanvas, nil)
            .environment(\.colorScheme, scheme)
            .environment(\.legibilityWeight, .regular)
    }

    /// How a picture of `size` is shown in `room` before it is sent: whole,
    /// where that leaves it large enough to read, and otherwise as wide as the
    /// room and scrolled through — a year's, several screens long, always.
    /// Never up past its own size.
    static func preview(of size: CGSize, in room: CGSize) -> (fit: CGFloat, isScrolled: Bool) {
        let across = min(1, room.width / size.width)
        let whole = min(across, room.height / size.height)
        let isScrolled = whole < across * leastShrunk
        return (max(0.1, isScrolled ? across : whole), isScrolled)
    }

    /// How far a picture is shrunk to show the whole of it, of its size at the
    /// room's width, before it is scrolled through instead.
    private static let leastShrunk: CGFloat = 0.7

    private static func footer(_ scope: PassportScope) -> some View {
        HStack(spacing: 8) {
            AppIconBadge(width: 22)
            // The app's name, not a string to translate.
            Text(verbatim: "Eventrail")
                .font(.system(size: 13, weight: .bold))
            Spacer(minLength: 8)
            Text("\(Text("Event Passport")) · \(scope.chipLabel)")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .frame(width: cardWidth)
    }
}

/// One of the Passport's cards as a picture, to save or send — opened from
/// the Share on the card, and presented by the Passport, which hands it the
/// card as it stands (`content`).
///
/// The preview is the picture itself, so what is saved is what was seen. It
/// is drawn as the sheet opens and again whenever `drawing` changes — a sync
/// landing, the exchange rates arriving — or the reader turns it light or
/// dark or, for a year's, leaves a part of it off; and Save Image and Share
/// stay off until the file matches, as the ticket stub's do.
struct PassportShareSheet<Card: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    let card: PassportCard
    let scope: PassportScope
    /// What the card is drawn from.
    let drawing: AnyHashable
    /// The card's map, where it has one.
    let map: PassportMapPicture.Request?
    /// The parts a year's picture can print, which the reader picks among: the
    /// ones the year has something for.
    var parts: [PassportReviewPart] = []
    /// The card, handed its map as a picture where it has one, and those of
    /// ``parts`` that go in.
    @ViewBuilder let content: (PassportMapPicture?, Set<PassportReviewPart>) -> Card

    @State private var drawn: Drawn?
    /// What could not be drawn, or written to a file, when last tried.
    @State private var failed: Key?
    /// The map as last taken: a part left off, or a playlist come in, draws
    /// the picture again but not the map.
    @State private var taken: (picture: PassportMapPicture, rect: MKMapRect, scheme: ColorScheme)?
    /// Light or dark, once the reader has picked: the phone's own until then,
    /// as the card stood on screen.
    @State private var pickedScheme: ColorScheme?
    /// What the tickets cost is left off each time the sheet opens: a year's
    /// picture is made to be shown to others. Held here rather than by the
    /// Passport, which the sheet opened on as it had been before — the switch
    /// one way and the picture the other.
    @State private var leftOff: Set<PassportReviewPart> = [.spending]
    /// Counted up as each save lands, for the tap and the word that say so.
    @State private var saves = 0

    private struct Key: Hashable {
        let drawing: AnyHashable
        let scheme: ColorScheme
        let parts: Set<PassportReviewPart>
    }

    private struct Drawn {
        let key: Key
        let image: UIImage
        let file: URL
    }

    private static var files: PictureFolder { PictureFolder(name: "Passport Cards") }

    var body: some View {
        let scheme = pickedScheme ?? colorScheme
        let key = Key(drawing: drawing, scheme: scheme, parts: Set(parts).subtracting(leftOff))
        VStack(spacing: 0) {
            header
            preview
                .savedToPhotosNote(saves: saves)
            VStack(spacing: 16) {
                Picker("Style", selection: Binding { scheme } set: { pickedScheme = $0 }) {
                    Text("Light").tag(ColorScheme.light)
                    Text("Night").tag(ColorScheme.dark)
                }
                .pickerStyle(.segmented)
                if !parts.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(parts) { part in
                            PictureOptionTile(title: part.title, systemImage: part.systemImage, isOn: isOn(part))
                        }
                    }
                }
                PictureFileButtons(file: drawn?.key == key ? drawn?.file : nil, saves: $saves,
                                   retry: failed == key ? { Task { await draw(key) } } : nil)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
        .washBackground()
        .task(id: key) {
            // The first at once; then a moment after the last change, so a run
            // of taps draws once.
            if drawn != nil { try? await Task.sleep(for: .milliseconds(250)) }
            guard !Task.isCancelled else { return }
            await draw(key)
        }
        .sensoryFeedback(.selection, trigger: scheme)
        .sensoryFeedback(.selection, trigger: leftOff)
        // Before the first picture is written, so only this sheet's is kept.
        .onAppear { Self.files.discardAll() }
        .onDisappear {
            if let drawn { Self.files.discard(drawn.file) }
        }
        .opensFromOutside()
    }

    private func isOn(_ part: PassportReviewPart) -> Binding<Bool> {
        Binding { !leftOff.contains(part) } set: { isOn in
            if isOn { leftOff.remove(part) } else { leftOff.insert(part) }
        }
    }

    private var header: some View {
        ZStack {
            Text(card.title)
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1)
                .padding(.horizontal, 56)
            HStack {
                CloseButton { dismiss() }
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 64)
    }

    /// The picture as it will be saved, scaled down to fit the sheet — a long
    /// one to its width alone (``PassportCardImage/preview(of:in:)``).
    private var preview: some View {
        GeometryReader { proxy in
            if let image = drawn?.image {
                let room = CGSize(width: proxy.size.width - 48, height: proxy.size.height - 24)
                let shown = PassportCardImage.preview(of: image.size, in: room)
                if shown.isScrolled {
                    ScrollView {
                        picture(image, fit: shown.fit)
                            .padding(.vertical, 12)
                            .frame(width: proxy.size.width)
                    }
                } else {
                    picture(image, fit: shown.fit)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            } else {
                Group {
                    if failed == nil {
                        ProgressView()
                    } else {
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.system(size: 34, weight: .light))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
    }

    private func picture(_ image: UIImage, fit: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22 * fit, style: .continuous)
        return Image(uiImage: image)
            .resizable()
            .frame(width: image.size.width * fit, height: image.size.height * fit)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.panelRim, lineWidth: 1) }
            .shadow(color: .black.opacity(0.14), radius: 18, y: 10)
            .accessibilityLabel(Text(card.title))
    }

    /// Draws the picture for `key` and writes it to a file, throwing away the
    /// one it replaces.
    private func draw(_ key: Key) async {
        failed = nil
        let picture = await mapPicture(in: key.scheme)
        guard !Task.isCancelled else { return }
        guard let image = PassportCardImage.render(content(picture, key.parts), scope: scope, scheme: key.scheme),
              let file = try? await Self.files.write(image, named: fileName)
        else {
            if !Task.isCancelled { failed = key }
            return
        }
        guard !Task.isCancelled else {
            Self.files.discard(file)
            return
        }
        if let drawn { Self.files.discard(drawn.file) }
        drawn = Drawn(key: key, image: image, file: file)
    }

    private func mapPicture(in scheme: ColorScheme) async -> PassportMapPicture? {
        guard let map else { return nil }
        if let taken, taken.scheme == scheme, MKMapRectEqualToRect(taken.rect, map.rect) { return taken.picture }
        let picture = await PassportMapPicture.take(map, scheme: scheme, displayScale: displayScale)
        if let picture { taken = (picture, map.rect, scheme) }
        return picture
    }

    /// "Lottery Entries 2025", "Events All Time".
    private var fileName: String {
        let slice = switch scope {
        case .allTime: String(localized: "All Time")
        case .year(let year): String(year)
        }
        return ImageCache.fileName("\(String(localized: card.title)) \(slice)")
    }
}
