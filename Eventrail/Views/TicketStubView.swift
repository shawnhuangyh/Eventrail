import SwiftUI

// MARK: - What the ticket prints

/// What a ticket stub prints for one event — the day, what the event is and
/// where, its times and price, the seat and how the reader came by it — read
/// off the event and the reader's record as they stand. Nothing here is kept.
///
/// The ticket's own printing — its labels, the day's figures, the stamp — is a
/// ticket's, the same in every language, as a Japanese ticket prints OPEN and
/// START; the seat class is printed as the ticket prints it (一般席), not in
/// the reader's language.
nonisolated struct TicketStubFace: Hashable, Sendable {
    /// "06/14", "SAT" and "2025": the day, on the clock the times are on.
    let monthDay: String
    let weekday: String
    let year: String
    let title: String
    let venue: String
    let doors: Date?
    let starts: Date?
    /// The clock ``doors`` and ``starts`` are printed on.
    let timeZone: TimeZone
    /// What the ticket cost, as paid; nil where nothing is written.
    let price: String?
    /// The class the ticket is (``Tracking/ticketClass``), empty for none.
    let seatClass: String
    let seat: String
    /// The rubber stamp beside the day, where the record earns one.
    let stamp: Stamp?

    /// The stamp's word: 使用済 once the reader has been — the day over with
    /// a ticket held, which is what attending is (``EventStore/hasAttended(_:)``)
    /// — as e+, the official ticket platform, stamps a ticket the gate has
    /// taken; and 当選 for a lottery won for an event still ahead. A seat got
    /// first come is no win, and an event ahead with no lottery won has no
    /// stamp.
    enum Stamp: String, Sendable {
        case used = "使用済"
        case won = "当選"
    }

    /// The face for `event`, its day and times on `display`'s clock — the one
    /// Settings › Time Zone names, as the Live Activity prints on.
    init(event: Event, tracking: Tracking, on display: TimeDisplay, at now: Date = .now) {
        let shown = event.shown(on: display)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shown.timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let day = calendar.dateComponents([.year, .month, .day, .weekday], from: shown.date)
        let year = day.year ?? 0, month = day.month ?? 0, date = day.day ?? 0
        monthDay = String(format: "%02d/%02d", month, date)
        weekday = day.weekday.map { calendar.shortWeekdaySymbols[$0 - 1].uppercased() } ?? ""
        self.year = String(year)

        title = event.title
        venue = event.venue
        doors = shown.doorsOpen
        starts = shown.startsAt
        timeZone = shown.timeZone
        price = tracking.ticketPrice?.formatted
        seatClass = tracking.ticketClass
        seat = tracking.seat.trimmingCharacters(in: .whitespacesAndNewlines)
        // Whether the day is over on the hall's own clock, as every list in
        // the app draws that line — never on the copy shown on another.
        if event.dayEnds <= now {
            stamp = tracking.hasTicket ? .used : nil
        } else {
            stamp = tracking.draws.contains { $0.isLottery && $0.holdsTicket } ? .won : nil
        }
    }

    /// Whether a seat is written down. Without one the stub prints none — the
    /// class alone where one is known — and there is nothing to mask.
    var hasSeat: Bool { !seat.isEmpty }

    /// Whether the event sheet offers a stub: only where the reader holds a
    /// ticket (``Tracking/hasTicket`` — a lottery won or a first-come round
    /// got), ahead or past alike. Without one there is no ticket to keep.
    static func offered(for tracking: Tracking) -> Bool {
        tracking.hasTicket
    }

    var hasTimes: Bool { doors != nil || starts != nil }

    /// How wide `text` prints, in ems: a full-width character one, a space
    /// under a third, anything else about two thirds. The mask is drawn as long
    /// as the seat under it, so it reads as one without saying which, and the
    /// title is set as large as its length leaves room for.
    static func ems(of text: String) -> CGFloat {
        text.unicodeScalars.reduce(0) { width, scalar in
            if scalar.properties.isWhitespace { return width + 0.3 }
            switch scalar.value {
            case 0x3000...0x9FFF, 0xFF00...0xFFEF: return width + 1
            default: return width + 0.62
            }
        }
    }
}

/// What the reader chose to print, for as long as the composer is open — not
/// remembered between visits, so a seat shown once is masked the next time.
struct TicketStubOptions: Hashable {
    var look: TicketStubLook = .light
    var showsFlyer = true
    var masksSeat = true
    var showsTimes = true
    var showsPrice = true
}

// MARK: - Its colours

/// Whether the ticket is on light paper or dark.
enum TicketStubLook: String, CaseIterable, Identifiable {
    case light, night

    var id: Self { self }

    var label: LocalizedStringKey {
        switch self {
        case .light: "Light"
        case .night: "Night"
        }
    }

    var symbol: String { self == .light ? "sun.max.fill" : "moon.fill" }

    /// What the composer is drawn in over this look's canvas.
    var colorScheme: ColorScheme { self == .light ? .light : .dark }
}

/// The colour a flyer is mostly printed in, which the ticket takes after: no
/// two events' tickets are alike, and each is the colour the reader knows the
/// event by.
nonisolated enum FlyerHue {
    /// The hue of `image`, from 0 to 1 — nil for one with next to no colour in
    /// it.
    ///
    /// Each pixel is counted by the square of how strong its colour is, so a
    /// poster's own colour outweighs the skin and the shadows that cover more
    /// of it.
    static func hue(of image: CGImage) -> Double? {
        let side = 40
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return nil }

        let count = 36
        var weights = [Double](repeating: 0, count: count)
        for pixel in stride(from: 0, to: pixels.count, by: 4) {
            let red = Double(pixels[pixel]) / 255, green = Double(pixels[pixel + 1]) / 255
            let blue = Double(pixels[pixel + 2]) / 255
            let most = max(red, green, blue), chroma = most - min(red, green, blue)
            guard chroma > 0.08 else { continue }
            let sixth = most == red ? (green - blue) / chroma
                : most == green ? (blue - red) / chroma + 2
                : (red - green) / chroma + 4
            let hue = (sixth / 6 + 1).truncatingRemainder(dividingBy: 1)
            weights[min(count - 1, Int(hue * Double(count)))] += chroma * chroma
        }
        guard weights.reduce(0, +) / Double(side * side) > 0.004 else { return nil }

        // The strongest three neighbours, and the middle of them.
        func near(_ index: Int) -> [Double] { (-1...1).map { weights[(index + $0 + count) % count] } }
        let peak = weights.indices.max { near($0).reduce(0, +) < near($1).reduce(0, +) } ?? 0
        let around = near(peak)
        let lean = (around[2] - around[0]) / around.reduce(0, +)
        let hue = (Double(peak) + 0.5 + lean) / Double(count)
        return (hue + 1).truncatingRemainder(dividingBy: 1)
    }

    @concurrent
    static func read(_ image: UIImage) async -> Double? {
        image.cgImage.flatMap(hue(of:))
    }
}

/// The ticket's colours, and those of the canvas it is laid on: one hue, the
/// flyer's, at strengths fixed so that whatever is printed over them reads.
/// Fixed colours rather than the app's: the stub is a picture, and reads the
/// same whatever the phone it is saved on is set to.
nonisolated struct TicketPalette: Hashable, Sendable {
    let look: TicketStubLook
    /// The flyer's hue, or the app's own blue where there is none to take.
    let hue: Double

    static let ownHue = 0.59

    init(look: TicketStubLook, hue: Double?) {
        self.look = look
        self.hue = hue ?? Self.ownHue
    }

    var paper: Color { look == .light ? .white : shade(0.26, 0.17) }
    var ink: Color { look == .light ? Color(white: 0.09) : Color(white: 0.96) }
    var muted: Color { ink.opacity(look == .light ? 0.6 : 0.66) }
    var rule: Color { ink.opacity(0.14) }
    /// e+'s red, a shade lighter on the night look so it reads on the dark
    /// paper.
    var stamp: Color {
        look == .light ? Color(red: 0.84, green: 0.2, blue: 0.17) : Color(red: 1, green: 0.42, blue: 0.37)
    }

    /// The part torn off, whole in the ticket's colour.
    ///
    var block: Color { shade(blockShade.saturation, blockShade.brightness) }
    var blockInk: Color { isBright ? Color(white: 0.09) : .white }

    /// How strong the block's colour is. Orange to cyan stay bright under dark
    /// print, since dark enough for white they are mud; the rest are dark
    /// enough for white. Both stop short of what glows: green at an orange's
    /// strength, and violet as bright as white on it would allow.
    private var blockShade: (saturation: Double, brightness: Double) {
        let saturation = !isBright ? 0.8 : hue > 0.19 ? 0.56 : 0.74
        let brightness = Self.brightness(hue: hue, saturation: saturation, luminance: isBright ? 0.6 : 0.16)
        return (saturation, min(brightness, isBright ? 0.94 : 0.82))
    }

    /// How light the block is, as contrast is measured.
    var blockLuminance: Double {
        Self.luminance(hue: hue, saturation: blockShade.saturation, brightness: blockShade.brightness)
    }

    /// The ticket's shadow, which shows through its holes as well: of its own
    /// colour, where a black one greyed them.
    var shadow: Color { shade(0.7, look == .light ? 0.35 : 0.02).opacity(look == .light ? 0.2 : 0.5) }

    /// The composer's controls: keys of the ticket's paper under its ink, and
    /// Share on its block.
    var controls: PictureControlColors {
        let key = Color.white.opacity(look == .light ? 0.8 : 0.17)
        return PictureControlColors(key: (fill: key, ink: ink), share: (fill: block, ink: blockInk))
    }

    var canvas: LinearGradient {
        let colors = look == .light ? [shade(0.05, 0.98), shade(0.17, 0.92)] : [shade(0.5, 0.2), shade(0.6, 0.08)]
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    var isBright: Bool { (0.045...0.53).contains(hue) }

    private func shade(_ saturation: Double, _ brightness: Double) -> Color {
        Color(hue: hue, saturation: saturation, brightness: brightness)
    }

    /// How bright a colour can be and be no lighter than `luminance`, as
    /// contrast is measured: at 0.16, white on it is at five to one.
    static func brightness(hue: Double, saturation: Double, luminance: Double) -> Double {
        var low = 0.0, high = 1.0
        for _ in 0..<12 {
            let middle = (low + high) / 2
            if Self.luminance(hue: hue, saturation: saturation, brightness: middle) > luminance {
                high = middle
            } else {
                low = middle
            }
        }
        return low
    }

    static func luminance(hue: Double, saturation: Double, brightness: Double) -> Double {
        func channel(_ offset: Double) -> Double {
            let place = (offset + hue * 6).truncatingRemainder(dividingBy: 6)
            let value = brightness * (1 - saturation * max(0, min(place, 4 - place, 1)))
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(5) + 0.7152 * channel(3) + 0.0722 * channel(1)
    }
}

// MARK: - The ticket

/// The ticket itself, 312 points wide: the flyer where it is asked for, the
/// event in its heaviest type and its hall, then the day, the times and the
/// price in a table — and, past a row of punched holes, the seat, on a block of
/// the ticket's colour.
///
/// What is saved and shared, and what the composer previews. A masked seat is
/// not drawn under its mask: the mask stands in its place, so the picture
/// holds no seat to unblur or crop back.
struct TicketStub: View {
    let face: TicketStubFace
    let options: TicketStubOptions
    /// The event's flyer, printed across the top where ``TicketStubOptions/showsFlyer``.
    let flyer: UIImage?
    let palette: TicketPalette

    static let width: CGFloat = 312
    private static let margin: CGFloat = 22
    private static let seatSize: CGFloat = 25
    private static let daySize: CGFloat = 46

    var body: some View {
        VStack(spacing: 0) {
            main
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.paper)
                .clipShape(TicketPart(holes: .bottom))
            stub
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.block)
                .clipShape(TicketPart(holes: .top))
        }
        .frame(width: Self.width)
        .foregroundStyle(palette.ink)
        .compositingGroup()
        .shadow(color: palette.shadow, radius: 18, y: 12)
    }

    private static func label(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight).width(.condensed)
    }

    // MARK: Above the holes

    private var main: some View {
        VStack(alignment: .leading, spacing: 0) {
            if options.showsFlyer, let flyer { poster(flyer) }
            VStack(alignment: .leading, spacing: 18) {
                name
                VStack(alignment: .leading, spacing: 12) {
                    day
                    if !facts.isEmpty { factsRow }
                }
            }
            .padding(EdgeInsets(top: 20, leading: Self.margin, bottom: 26, trailing: Self.margin))
        }
    }

    /// The event and its hall: what the ticket is for, and the first thing
    /// read on it.
    private var name: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: Self.keepingBracketsWhole(face.title))
                .font(.system(size: Self.titleSize(face.title), weight: .heavy))
                .lineSpacing(1)
                // Nearly any title whole: a long one ends in which night it
                // was.
                .lineLimit(7)
            if !face.venue.isEmpty {
                Text(verbatim: face.venue)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineSpacing(2)
                    .foregroundStyle(palette.muted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The largest type `title` is set in without running to more lines than
    /// that size is good for: a short one fills two, and a long one is set
    /// smaller rather than cut.
    static func titleSize(_ title: String) -> CGFloat {
        let ems = TicketStubFace.ems(of: title)
        let sizes: [(size: CGFloat, lines: CGFloat)] = [(30, 2), (26, 3), (23, 4), (20, 5)]
        // A line is seldom filled to its end, so each counts for a little less.
        return sizes.first { ems * $0.size <= $0.lines * (width - margin * 2) * 0.93 }?.size ?? 18
    }

    /// `title` with what it sets in brackets (＜昼公演＞) kept on one line, by
    /// word joiners between its characters: a line of Japanese breaks anywhere,
    /// and a full-width ＞ was left on one of its own. What is too long for a
    /// line has only its brackets held to it.
    static func keepingBracketsWhole(_ title: String) -> String {
        let closers: [Character: Character] = [
            "＜": "＞", "<": ">", "〈": "〉", "《": "》", "「": "」", "『": "』", "【": "】",
            "（": "）", "(": ")", "［": "］", "[": "]", "～": "～", "〜": "〜",
        ]
        let characters = Array(title)
        var held = Set<Int>()
        var index = 0
        while index < characters.count {
            guard let closer = closers[characters[index]],
                  let end = characters[(index + 1)...].firstIndex(of: closer)
            else {
                index += 1
                continue
            }
            if TicketStubFace.ems(of: String(characters[index...end])) <= 8 {
                held.formUnion(index..<end)
            } else {
                held.formUnion([index, end - 1])
            }
            index = end + 1
        }
        var whole = ""
        for (index, character) in characters.enumerated() {
            whole.append(character)
            // Not inside a word, which breaks nowhere and would lose its kerning.
            if held.contains(index), !(character.isASCII && character.isLetter && characters[index + 1].isASCII && characters[index + 1].isLetter) {
                whole.append("\u{2060}")
            }
        }
        return whole
    }

    /// The flyer across the ticket, as deep as its own shape makes it between
    /// a banner's and two thirds of a square. What a tall one loses is lost
    /// from its foot more than its head, where the faces and the title are.
    private func poster(_ flyer: UIImage) -> some View {
        let whole = Self.width * flyer.size.height / max(1, flyer.size.width)
        let height = min(max(whole, 150), 200)
        let drawn = max(whole, height)
        return Image(uiImage: flyer)
            .resizable()
            .scaledToFill()
            .frame(width: Self.width, height: drawn)
            .offset(y: -(drawn - height) * 0.25)
            .frame(width: Self.width, height: height, alignment: .top)
            .clipped()
    }

    /// The day as e+ prints it: the year small over the month and the day in
    /// figures, the weekday small after them — and the stamp in the room beside.
    private var day: some View {
        ruled {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: face.year)
                    .font(Self.label(15))
                    .monospacedDigit()
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    // Large, but lighter than the title, which leads.
                    Text(verbatim: face.monthDay)
                        .font(Self.label(Self.daySize, .semibold))
                        .monospacedDigit()
                    Text(verbatim: "(\(face.weekday))")
                        .font(Self.label(16))
                        .foregroundStyle(palette.muted)
                }
                // A line is taller than its figures; less is taken from under
                // them, where the stroke between them reaches.
                .padding(.top, -Self.daySize * 0.16)
                .padding(.bottom, -Self.daySize * 0.08)
            }
            .lineLimit(1)
            .fixedSize()
        }
        .overlay(alignment: .trailing) {
            // Always, where the record earns one: it is what the ticket went
            // on to be, not a detail to leave off.
            if let stamp = face.stamp {
                stampMark(stamp)
                    .offset(x: 6, y: 5)
            }
        }
    }

    /// One cell of the table under its rule: what it is, and what it says.
    private func cell(_ label: String, @ViewBuilder value: () -> some View) -> some View {
        ruled {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: label)
                    .font(Self.label(11.5))
                    .tracking(0.8)
                    .foregroundStyle(palette.muted)
                value()
            }
        }
    }

    private func ruled(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(.top, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(palette.rule)
                    .frame(height: 1.5)
            }
    }

    private struct Fact: Identifiable {
        let label: String
        let value: Text
        var id: String { label }
    }

    /// The doors and the start where the page published them, and the price
    /// where one is written — each only where the reader asked for it.
    private var facts: [Fact] {
        var facts: [Fact] = []
        if options.showsTimes {
            if let doors = face.doors { facts.append(Fact(label: "OPEN", value: time(doors))) }
            if let starts = face.starts { facts.append(Fact(label: "START", value: time(starts))) }
        }
        if options.showsPrice, let price = face.price {
            facts.append(Fact(label: "PRICE", value: Text(verbatim: price)))
        }
        return facts
    }

    private var factsRow: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(facts) { fact in
                cell(fact.label) {
                    fact.value
                        .font(Self.label(23))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                // A price is longer than a time, so beside both it has more.
                .frame(maxWidth: facts.count == 3 && fact.label != "PRICE" ? 74 : .infinity)
            }
        }
    }

    /// A time as the reader's locale writes it, with the AM or PM a
    /// twelve-hour clock carries set small beside the digits — as the event
    /// sheet prints its times.
    private func time(_ instant: Date) -> Text {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = face.timeZone
        var time = instant.formatted(style.attributedStyle)
        let periods = time.runs[\.dateField].compactMap { field, range in
            field == .amPM ? range : nil
        }
        for range in periods {
            time[range].font = Self.label(13)
        }
        return Text(time)
    }

    /// A rubber stamp, a little crooked, as e+ stamps a ticket the gate has
    /// taken: the word alone in heavy type, inside one thick rounded frame.
    private func stampMark(_ stamp: TicketStubFace.Stamp) -> some View {
        Text(verbatim: stamp.rawValue)
            .font(.system(size: 20, weight: .black))
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(lineWidth: 3)
            }
            .foregroundStyle(palette.stamp)
            .rotationEffect(.degrees(-12))
            .opacity(0.92)
    }

    // MARK: Below them

    /// The seat with its class over it, as far as either is written down, and
    /// the fine print.
    private var stub: some View {
        VStack(alignment: .leading, spacing: 9) {
            if face.hasSeat || !face.seatClass.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(verbatim: "SEAT")
                        .font(Self.label(11.5))
                        .tracking(0.8)
                        .opacity(0.8)
                    Spacer(minLength: 0)
                    if face.hasSeat {
                        Text(verbatim: face.seatClass)
                            .font(.system(size: 13, weight: .bold))
                            .lineLimit(1)
                    }
                }
                // The class is the seat where no other is written.
                if face.hasSeat { seat } else { seatText(face.seatClass) }
            }
            Text(verbatim: "KEEPSAKE · NOT VALID FOR ENTRY")
                .font(Self.label(10.5, .semibold))
                .tracking(0.9)
                .opacity(0.8)
                .padding(.top, 3)
        }
        .foregroundStyle(palette.blockInk)
        .padding(EdgeInsets(top: 24, leading: Self.margin, bottom: 18, trailing: Self.margin))
    }

    private func seatText(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: Self.seatSize, weight: .heavy))
            .monospacedDigit()
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The seat, or a mosaic as long as it would print in its place.
    @ViewBuilder
    private var seat: some View {
        if options.masksSeat {
            // A line of the seat's own type, unseen, so a masked stub is as
            // tall as one with its seat showing.
            seatText(" ")
                .hidden()
                .frame(maxWidth: TicketStubFace.ems(of: face.seat) * Self.seatSize, alignment: .leading)
                .overlay {
                    SeatMask(color: palette.blockInk)
                        .frame(height: Self.seatSize * 0.84)
                }
                .accessibilityElement()
                .accessibilityLabel(Text("Masked"))
        } else {
            seatText(face.seat)
        }
    }
}

/// One part of the ticket either side of its holes: the far corners rounded,
/// and half of each hole bitten out of the edge between the two — a larger one
/// at either end.
nonisolated private struct TicketPart: Shape {
    /// Which edge of this part the holes run along.
    let holes: VerticalEdge

    func path(in rect: CGRect) -> Path {
        let corner: CGFloat = 22, notch: CGFloat = 10, hole: CGFloat = 2.75
        let isTop = holes == .bottom
        let body = UnevenRoundedRectangle(
            topLeadingRadius: isTop ? corner : 0, bottomLeadingRadius: isTop ? 0 : corner,
            bottomTrailingRadius: isTop ? 0 : corner, topTrailingRadius: isTop ? corner : 0,
            style: .continuous
        ).path(in: rect)
        let y = isTop ? rect.maxY : rect.minY
        var cut = Path()
        func punch(_ x: CGFloat, _ radius: CGFloat) {
            cut.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        punch(rect.minX, notch)
        punch(rect.maxX, notch)
        let run = rect.width - notch * 2
        let count = Int(run / 11)
        for index in 1..<max(2, count) {
            punch(rect.minX + notch + run * CGFloat(index) / CGFloat(count), hole)
        }
        return body.subtracting(cut)
    }
}

/// Square cells of ink at uneven strengths, three rows deep, a strip of eight
/// repeated along the width.
private struct SeatMask: View {
    let color: Color

    private static let strengths: [Double] = [
        0.90, 0.35, 0.62, 0.22, 0.80, 0.48, 0.95, 0.30,
        0.42, 0.74, 0.26, 0.90, 0.34, 0.60, 0.50, 0.84,
        0.70, 0.28, 0.56, 0.94, 0.24, 0.46, 0.88, 0.38,
    ]

    var body: some View {
        Canvas { context, size in
            let cell = size.height / 3
            // Whole cells only: a sliver at the end reads as a fault.
            for row in 0..<3 {
                for column in 0..<max(1, Int(size.width / cell)) {
                    let square = CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    context.fill(Path(square), with: .color(color.opacity(Self.strengths[row * 8 + column % 8])))
                }
            }
        }
    }
}

// MARK: - The picture

/// The ticket on its canvas, and the app's icon and name along the foot — the
/// one place they are, as under a Passport card shared as a picture. What the
/// composer previews and what is saved are both this, at their own sizes.
struct TicketPicture: View {
    let ticket: TicketStub
    /// How tall the ticket is at its own size, to fit it by.
    let ticketHeight: CGFloat
    let size: CGSize
    /// The room over the ticket, and under the name.
    var margins = (top: CGFloat(28), bottom: CGFloat(26))
    var measured: (CGFloat) -> Void = { _ in }

    private static let signatureHeight: CGFloat = 24
    private static let gap: CGFloat = 24

    private var room: CGFloat {
        size.height - margins.top - Self.gap - Self.signatureHeight - margins.bottom
    }

    private var scale: CGFloat {
        guard ticketHeight > 0 else { return 1 }
        return max(0.1, min(1.1, room / ticketHeight, (size.width - 40) / TicketStub.width))
    }

    var body: some View {
        VStack(spacing: Self.gap) {
            ticket
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured($0) }
                .scaleEffect(scale)
                .frame(width: size.width, height: max(0, room))
            HStack(spacing: 7) {
                AppIconBadge(width: Self.signatureHeight)
                // The app's name, not a string to translate.
                Text(verbatim: "Eventrail")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ticket.palette.ink)
            }
            .frame(height: Self.signatureHeight)
            .accessibilityHidden(true)
        }
        .padding(.top, margins.top)
        .padding(.bottom, margins.bottom)
        .frame(width: size.width, height: size.height)
    }
}

/// The picture as a file: 1080 × 1920 — the shape of a story, so it is posted
/// whole rather than cropped — and a PNG for Photos and the share sheet.
enum TicketStubImage {
    /// The canvas in points, drawn at 3×.
    static let canvas = CGSize(width: 360, height: 640)

    static func render(_ ticket: TicketStub) -> UIImage? {
        var height: CGFloat = 0
        ImageRenderer(content: drawn(ticket.fixedSize(horizontal: false, vertical: true)))
            .render { size, _ in height = size.height }
        guard height > 0 else { return nil }
        let renderer = ImageRenderer(content: drawn(
            TicketPicture(ticket: ticket, ticketHeight: height, size: canvas)
                .background(ticket.palette.canvas)))
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.uiImage
    }

    /// `content` in the environment the picture is drawn in, whatever the
    /// phone's.
    private static func drawn(_ content: some View) -> some View {
        content
            .environment(\.colorScheme, .light)
            .environment(\.legibilityWeight, .regular)
    }

    /// Where the image is written, as a PNG named for the event.
    nonisolated static let files = PictureFolder(name: "Ticket Stubs")
}

// MARK: - The composer

/// A keepsake image of the reader's ticket for one event, opened from the
/// event's tickets once one is held: the picture itself, over the whole
/// screen, and under it what it prints or leaves off, then Save Image and
/// Share. The controls take the look and the ticket's colour, so that nothing
/// on the screen is not the picture's.
///
/// The image is drawn again a moment after each change and written to a file,
/// and nothing is shared or saved until the file matches what is on screen —
/// a seat masked a second ago is never sent unmasked.
struct TicketStubView: View {
    @Environment(EventStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Which clock the day and times are printed on — see ``TimeDisplay``.
    @AppStorage(TimeDisplay.storageKey) private var timeDisplay = TimeDisplay.venue

    let event: Event

    @State private var options = TicketStubOptions()
    /// The event's flyer, once the cache has handed it over; the Flyer switch
    /// is offered only then.
    @State private var flyer: UIImage?
    /// The colour it is mostly printed in — see ``FlyerHue``.
    @State private var hue: Double?
    /// How tall the ticket is unscaled, so the preview can fit it.
    @State private var ticketHeight: CGFloat = 0
    /// The image as last drawn, and what it was drawn from.
    @State private var drawn: Drawn?
    /// What could not be drawn, or written to a file, when last tried.
    @State private var failed: Drawing?
    /// Counted up as each save lands, for the tap and the word that say so.
    @State private var saves = 0

    /// What the image is drawn from: when any of it changes, it is drawn again.
    private struct Drawing: Hashable {
        let face: TicketStubFace
        let options: TicketStubOptions
        /// The picture itself: one flyer loaded over another is another image
        /// to draw, and not only whether there is one.
        let flyer: UIImage?
        let palette: TicketPalette
    }

    private struct Drawn {
        let drawing: Drawing
        let file: URL
    }

    private var face: TicketStubFace {
        let event = store.event(id: event.id) ?? event
        return TicketStubFace(event: event, tracking: store.tracking(for: event), on: timeDisplay)
    }

    var body: some View {
        let face = face
        let palette = TicketPalette(look: options.look, hue: hue)
        let drawing = Drawing(face: face, options: options, flyer: flyer, palette: palette)
        let file = drawn?.drawing == drawing ? drawn?.file : nil
        VStack(spacing: 0) {
            header
            preview(drawing)
            controls(face, palette: palette, file: file,
                     retry: failed == drawing ? { Task { await draw(drawing) } } : nil)
        }
        .background { palette.canvas.ignoresSafeArea() }
        .environment(\.colorScheme, options.look.colorScheme)
        .animation(.snappy, value: options)
        .task(id: event.imageURL) { await loadFlyer() }
        .task(id: drawing) {
            // A moment after the last change, so a run of taps draws once.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await draw(drawing)
        }
        .sensoryFeedback(.selection, trigger: options)
        // Before the first image is written, so only this composer's is kept.
        .onAppear { TicketStubImage.files.discardAll() }
        .onDisappear {
            if let drawn { TicketStubImage.files.discard(drawn.file) }
        }
        .opensFromOutside()
    }

    /// The flyer as the cache holds it — at once where this device has it,
    /// as the sheet behind this one almost always does.
    private func loadFlyer() async {
        guard let url = event.imageURL else { return }
        // Nothing drawn once the event has another flyer: the fetch for the
        // old one goes on past this task's cancelling, and landing late it
        // would print the old flyer on the stub.
        var image = await ImageCache.shared.storedImage(for: url)
        if image == nil, !Task.isCancelled { image = await ImageCache.shared.image(for: url) }
        guard let image else { return }
        let read = await FlyerHue.read(image)
        guard !Task.isCancelled else { return }
        flyer = image
        hue = read
    }

    /// Draws the image for `drawing` and writes it to a file, throwing away
    /// the one it replaces.
    private func draw(_ drawing: Drawing) async {
        failed = nil
        let ticket = ticket(drawing)
        guard let image = TicketStubImage.render(ticket),
              let file = try? await TicketStubImage.files.write(image, named: ImageCache.fileName(drawing.face.title))
        else {
            if !Task.isCancelled { failed = drawing }
            return
        }
        guard !Task.isCancelled else {
            TicketStubImage.files.discard(file)
            return
        }
        if let drawn { TicketStubImage.files.discard(drawn.file) }
        drawn = Drawn(drawing: drawing, file: file)
    }

    private func ticket(_ drawing: Drawing) -> TicketStub {
        TicketStub(face: drawing.face, options: drawing.options, flyer: drawing.flyer, palette: drawing.palette)
    }

    // MARK: Chrome

    private var header: some View {
        ZStack {
            Text("Ticket Stub")
                .font(.system(size: 17, weight: .bold))
            HStack {
                CloseButton { dismiss() }
                Spacer()
                Picker("Style", selection: $options.look) {
                    ForEach(TicketStubLook.allCases) { look in
                        Image(systemName: look.symbol)
                            .accessibilityLabel(Text(look.label))
                            .tag(look)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 92)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 64)
    }

    /// The picture as it will be saved, in the room there is between the bar
    /// and the controls.
    private func preview(_ drawing: Drawing) -> some View {
        GeometryReader { proxy in
            TicketPicture(ticket: ticket(drawing), ticketHeight: ticketHeight, size: proxy.size,
                          margins: (top: 6, bottom: 14), measured: { ticketHeight = $0 })
        }
        .accessibilityElement(children: .combine)
        .savedToPhotosNote(saves: saves)
    }

    // MARK: Controls

    /// What the ticket prints, and what to do with it.
    private func controls(_ face: TicketStubFace, palette: TicketPalette, file: URL?,
                          retry: (() -> Void)?) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                optionTiles(face)
            }
            PictureFileButtons(file: file, saves: $saves, retry: retry)
        }
        .environment(\.pictureControlColors, palette.controls)
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    /// Everything the ticket can print or leave off, as one row of tiles that
    /// all work the same way — the seat's mask first, since it is the one to
    /// think about before sharing, then only what this event has to print.
    @ViewBuilder
    private func optionTiles(_ face: TicketStubFace) -> some View {
        if face.hasSeat {
            PictureOptionTile(title: "Mask Seat", systemImage: "eye.slash", isOn: $options.masksSeat)
        }
        if flyer != nil {
            PictureOptionTile(title: "Flyer", systemImage: "photo", isOn: $options.showsFlyer)
        }
        if face.hasTimes {
            PictureOptionTile(title: "Times", systemImage: "clock", isOn: $options.showsTimes)
        }
        if face.price != nil {
            PictureOptionTile(title: "Price", systemImage: "banknote", isOn: $options.showsPrice)
        }
    }
}
