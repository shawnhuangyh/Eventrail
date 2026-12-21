import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import Vision

/// Finds the serial codes in a line of text — read off a photo of the slip
/// packed in a CD, or pasted.
///
/// A code is letters and digits together, eight or more of them, in one run
/// or in groups set apart by hyphens — A3F9-K27Q-PX4M — or by spaces, where
/// the groups are of one length. What else a slip prints with digits in it is
/// passed over: a web address, a telephone number, a date, a barcode's
/// number, the disc's catalogue number (BRMM-10812). What is left and is not
/// one still is shown to the reader before any is added (``CodeFinds``).
nonisolated enum SerialCodeText {
    /// One code in a line: as printed, and where it stands in the line,
    /// counted in characters.
    nonisolated struct Found: Equatable, Sendable {
        var code: String
        var range: Range<Int>
        /// Whether one of its letters was read as a bar.
        var hasBar = false
        /// The characters that came back different when it was read again
        /// (``SerialCodeText/settled(_:by:japanese:)``).
        var differing: [Doubt] = []

        /// What to check in it, where it was read off a photo.
        var doubts: [Doubt] {
            var doubts = differing
            if hasBar, !doubts.contains(.one) { doubts.append(.one) }
            if !doubts.contains(.zero), code.contains(where: { "0Oo".contains($0) }) { doubts.append(.zero) }
            return doubts
        }
    }

    /// A pair of characters most faces print alike, which a photo may have
    /// been misread for.
    nonisolated enum Doubt: Equatable, Sendable {
        /// A zero or a letter O.
        case zero
        /// A one, an I or an l — asked only where the photo gave a bar, or
        /// one of them and then another.
        case one
        /// Two others, read one way and then the other.
        case either(Character, Character)
    }

    static func codes(in line: String) -> [Found] {
        // Character for character, so a place in one is a place in the other.
        var characters = line.map(plain)
        for match in String(characters).matches(of: /[!-~]*(?::\/\/|@|\.(?:com|jp|net|org))[!-~]*|#[!-~]+/) {
            blank(match.range, of: String(characters), in: &characters)
        }
        let bars = letterBars(in: &characters)
        let text = String(characters)
        guard text.count == characters.count else { return [] }
        var found: [Found] = []
        /// Takes a match as a code, its groups joined by `separator`.
        func take(_ range: Range<String.Index>, joinedBy separator: String) {
            let start = text.distance(from: text.startIndex, to: range.lowerBound)
            let places = start..<(start + text.distance(from: range.lowerBound, to: range.upperBound))
            guard !found.contains(where: { $0.range.overlaps(places) }) else { return }
            let groups = text[range].split { $0 == "-" || $0 == " " }.map(String.init)
            guard isCode(groups) else { return }
            found.append(Found(code: groups.joined(separator: separator), range: places,
                               hasBar: bars.contains(where: places.contains)))
        }
        // Set apart by spaces first: a group on its own is too short to be
        // one, and three in a run can be.
        for match in text.matches(of: /[A-Za-z0-9]+(?: [A-Za-z0-9]+){2,}/) {
            let groups = text[match.range].split(separator: " ")
            // Of one length, one of them a letter and a digit together: a
            // code rather than LIVE 2026 TOUR.
            guard Set(groups.map(\.count)).count == 1, (3...6).contains(groups[0].count),
                  groups.contains(where: isMixed)
            else { continue }
            take(match.range, joinedBy: "")
        }
        // Hyphens with room on either side, which prose has too: held to the
        // same, and all of them spaced — DAY1 - A3F9-K27Q is a day and a code.
        for match in text.matches(of: /[A-Za-z0-9]+(?: ?- ?[A-Za-z0-9]+)+/) {
            let run = text[match.range]
            guard run.contains(" - "), !run.contains(/[A-Za-z0-9]-[A-Za-z0-9]/) else { continue }
            let groups = run.split { $0 == "-" || $0 == " " }
            guard Set(groups.map(\.count)).count == 1, groups.contains(where: isMixed) else { continue }
            take(match.range, joinedBy: "-")
        }
        // A space Vision reads beside a hyphen is not printed.
        for match in text.matches(of: /[A-Za-z0-9]+(?:(?:- |-| -)[A-Za-z0-9]+)*/) {
            take(match.range, joinedBy: "-")
        }
        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// The code as it is told apart from another: a letter O and a zero, an
    /// I or an l and a one, are read for one another off a photo, and no two
    /// codes differ by one of those alone.
    static func comparable(_ code: String) -> String {
        code.compactMap { character -> String? in
            switch character {
            case "O", "o": "0"
            case "I", "i", "l": "1"
            case "-", " ": nil
            default: character.uppercased()
            }
        }.joined()
    }

    /// How many characters each of its groups has: a slip's codes are all of
    /// one shape.
    static func shape(of code: String) -> [Int] { code.split(separator: "-").map(\.count) }

    /// The one code `pieces` make, where they are known to be one, whatever
    /// it is made of: letters and digits, six or more, with any space Vision
    /// read among them left out. Nil where something else is.
    ///
    /// A slash in it is a 7, or a 1, whose top was not made out.
    static func code(ofPieces pieces: [String]) -> Found? {
        var characters = pieces.joined(separator: " ").map(plain).filter { $0 != " " }
        let hasSlash = characters.contains("/")
        for index in characters.indices where characters[index] == "/" { characters[index] = "7" }
        let bars = letterBars(in: &characters)
        // The box it is printed in, read as part of it.
        let code = String(characters).trimmingCharacters(in: CharacterSet(charactersIn: "|[]()-:._"))
        guard code.wholeMatch(of: /[A-Za-z0-9-]{6,32}/) != nil else { return nil }
        return Found(code: code, range: 0..<characters.count, hasBar: !bars.isEmpty,
                     differing: hasSlash ? [.either("7", "1")] : [])
    }

    /// `found` with each character as most of its readings have it — its own
    /// and `readings`, the same code read again larger and smaller — and the
    /// ones they differ on to be checked.
    ///
    /// `japanese`, the same read as Japanese, only raises a doubt: it knows a
    /// q from a g where the others don't, and takes a Q for a zero. A reading
    /// of another length is of something else, or of part of it, and is
    /// passed over; a w for a W is no difference.
    static func settled(_ found: Found, by readings: [String], japanese: String? = nil) -> Found {
        let own = inOneCase(found.code.filter { $0 != "-" })
        func like(_ reading: String) -> [Character]? {
            let read = inOneCase(reading.map(plain).filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
            guard read.count == own.count else { return nil }
            return zip(read, own).map { $0.lowercased() == $1.lowercased() ? $1 : $0 }
        }
        let votes = [own] + readings.compactMap(like)
        let all = votes + [japanese].compactMap { $0.flatMap(like) }
        var settled = found
        var characters: [Character] = []
        for index in own.indices {
            let read = votes.map { $0[index] }
            let most = read.first { one in read.count { $0 == one } * 2 > read.count } ?? own[index]
            characters.append(most)
            guard let other = all.map({ $0[index] }).first(where: { $0 != most }) else { continue }
            let pair = Set([most, other])
            let doubt: Doubt = pair.isSubset(of: ["0", "O", "o"]) ? .zero
                : pair.isSubset(of: ["1", "I", "l", "i"]) ? .one : .either(most, other)
            if !settled.differing.contains(doubt) { settled.differing.append(doubt) }
        }
        var next = characters.makeIterator()
        settled.code = String(found.code.map { $0 == "-" ? "-" : next.next() ?? $0 })
        return settled
    }

    /// A code is set in small letters or in capitals: one the two share the
    /// shape of is of the case the rest are in. Among small letters a capital
    /// O is a zero and a capital I an l — what was seen was as tall as a
    /// digit.
    private static func inOneCase(_ code: some Sequence<Character>) -> [Character] {
        let code = Array(code)
        let alike = Set("CIKOPSUVWXZciklopsuvwxz")
        let others = code.filter { $0.isLetter && !alike.contains($0) }
        guard !others.isEmpty else { return code }
        if others.allSatisfy(\.isLowercase) {
            return code.map { $0 == "O" ? "0" : $0 == "I" ? "l" : $0.isUppercase ? Character($0.lowercased()) : $0 }
        }
        if others.allSatisfy(\.isUppercase) {
            return code.map { $0 == "l" ? "I" : $0.isLowercase ? Character($0.uppercased()) : $0 }
        }
        return code
    }

    /// Whether a line holds letters and digits enough in a row to be a code,
    /// whatever else it says.
    static func hasRun(in line: String) -> Bool {
        String(line.map(plain)).matches(of: /[A-Za-z0-9]+(?:[- ][A-Za-z0-9]+)*/).contains { match in
            match.output.count { $0 != "-" && $0 != " " } >= 6
        }
    }

    /// As the reader typed it: its ends trimmed, full-width letters and
    /// digits made plain.
    static func typed(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).map(plain))
    }

    // MARK: - Telling a code

    private static func isCode(_ groups: [String]) -> Bool {
        let code = groups.joined()
        guard (8...32).contains(code.count), code.contains(where: \.isNumber) else { return false }
        if isMixed(code) {
            // A disc's catalogue number.
            return groups.joined(separator: "-").wholeMatch(of: /[A-Z]{4}-[0-9]{4,5}/) == nil
        }
        // Digits alone: not a date or a telephone number, nor a barcode's
        // number (JAN).
        guard code.count >= 10 else { return false }
        if code.hasPrefix("0"), code.count <= 11 { return false }
        return !(code.count == 13 && (code.hasPrefix("45") || code.hasPrefix("49")))
    }

    private static func isMixed(_ text: some StringProtocol) -> Bool {
        text.contains(where: \.isLetter) && text.contains(where: \.isNumber)
    }

    /// One character with its width folded, and any dash a hyphen.
    private static func plain(_ character: Character) -> Character {
        if "‐‑‒–—―−ー－ｰ".contains(character) { return "-" }
        let folded = String(character).precomposedStringWithCompatibilityMapping
        return folded.count == 1 ? folded.first! : character
    }

    /// Vision reads an l or an I as a bar, h8wd2|zr6c9t: writes the letter
    /// over each bar that stands within a code, an l among small letters, and
    /// gives where they were.
    private static func letterBars(in characters: inout [Character]) -> [Int] {
        func isOfCode(_ index: Int) -> Bool {
            guard characters.indices.contains(index) else { return false }
            let character = characters[index]
            return character.isASCII && (character.isLetter || character.isNumber || character == "-")
        }
        let bars = characters.indices.filter { characters[$0] == "|" && isOfCode($0 - 1) && isOfCode($0 + 1) }
        let isSmall = characters.contains { $0.isASCII && $0.isLowercase }
            && !characters.contains { $0.isASCII && $0.isUppercase }
        for bar in bars { characters[bar] = isSmall ? "l" : "I" }
        return bars
    }

    /// Writes spaces over `range` of `text`, whose characters these are.
    private static func blank(_ range: Range<String.Index>, of text: String, in characters: inout [Character]) {
        let start = text.distance(from: text.startIndex, to: range.lowerBound)
        let count = text.distance(from: range.lowerBound, to: range.upperBound)
        guard start + count <= characters.count else { return }
        characters.replaceSubrange(start..<(start + count), with: repeatElement(" ", count: count))
    }
}

/// The codes found in the pictures read so far, or in what was pasted, as the
/// reader picks among them on Add Codes (``AddCodesView``): every one shown,
/// those that say something against themselves saying it (``Note``).
nonisolated struct CodeFinds: Equatable, Sendable {
    /// One code found.
    nonisolated struct Find: Identifiable, Equatable, Sendable {
        var id = UUID()
        var code: String
        /// Which picture it was in, counted from one; nil where it was
        /// pasted.
        var picture: Int?
        /// What may be misread in it, as in one read off a picture, until the
        /// reader has written it.
        var doubts: [SerialCodeText.Doubt] = []
        /// Whether the reader picked it or put it back; nil until they do.
        var choice: Bool?
    }

    /// What is said of a code under it.
    nonisolated enum Note: Equatable, Sendable {
        /// The same as one before it, by that one's number.
        case sameAs(Int)
        /// Already on the round.
        case held
        /// Not of the shape most of them are.
        case odd
        /// It holds characters that may be others.
        case doubtful([SerialCodeText.Doubt])
    }

    /// A code with what is said of it.
    nonisolated struct Row: Identifiable, Equatable, Sendable {
        var find: Find
        var number: Int
        var note: Note?
        var isPicked: Bool

        var id: UUID { find.id }
        /// Whether it can be picked at all: not where it is one already here.
        var canBePicked: Bool {
            switch note {
            case .sameAs, .held: false
            case .odd, .doubtful, nil: true
            }
        }
    }

    var finds: [Find] = []
    /// The codes the round already has.
    var held: [String] = []

    /// Every code in the order it was found, picked unless something is said
    /// against it — a doubtful character in it alone is only worth a look.
    var rows: [Row] {
        let held = Set(held.map(SerialCodeText.comparable))
        var first: [String: Int] = [:]
        var shapes: [[Int]: Int] = [:]
        for shape in self.held.map(SerialCodeText.shape) { shapes[shape, default: 0] += 1 }
        for (index, find) in finds.enumerated() {
            let code = SerialCodeText.comparable(find.code)
            guard !held.contains(code), first[code] == nil else { continue }
            first[code] = index + 1
            shapes[SerialCodeText.shape(of: find.code), default: 0] += 1
        }
        let most = shapes.values.max() ?? 0
        return finds.enumerated().map { index, find in
            let code = SerialCodeText.comparable(find.code)
            let note: Note? = if held.contains(code) {
                .held
            } else if let earlier = first[code], earlier != index + 1 {
                .sameAs(earlier)
            } else if most > 1, shapes[SerialCodeText.shape(of: find.code), default: 0] < most {
                .odd
            } else if !find.doubts.isEmpty {
                .doubtful(find.doubts)
            } else {
                nil
            }
            var row = Row(find: find, number: index + 1, note: note, isPicked: false)
            row.isPicked = row.canBePicked && (find.choice ?? (note != .odd))
            return row
        }
    }

    /// The codes picked, in order.
    var picked: [String] { rows.filter(\.isPicked).map(\.find.code) }

    mutating func pick(_ isPicked: Bool, _ id: Find.ID) {
        change(id) { $0.choice = isPicked }
    }

    /// Writes a code as the reader read it, which picks it.
    mutating func write(_ code: String, _ id: Find.ID) {
        change(id) {
            $0.code = code
            $0.doubts = []
            $0.choice = true
        }
    }

    private mutating func change(_ id: Find.ID, _ change: (inout Find) -> Void) {
        guard let index = finds.firstIndex(where: { $0.id == id }) else { return }
        change(&finds[index])
    }
}

/// A picture codes were read off, held while Add Codes is open: small enough
/// to draw, turned upright, with where on it each code stands.
nonisolated struct CodePicture: Identifiable, Sendable {
    let id = UUID()
    let image: CGImage
    /// Each code's corners, top left first and clockwise as it reads, in
    /// fractions of the picture from its upper-left corner.
    let boxes: [[CGPoint]]

    /// The part of the picture to show in a frame `aspect` times as wide as
    /// it is high, in fractions of the picture's width and height: the codes
    /// with room round them, so they can be read there, or the whole picture
    /// where it has none.
    func focus(aspect: CGFloat) -> CGRect {
        Self.focus(on: boxes, in: CGSize(width: image.width, height: image.height), aspect: aspect)
    }

    static func focus(on boxes: [[CGPoint]], in size: CGSize, aspect: CGFloat) -> CGRect {
        let points = boxes.flatMap { $0 }
        var part = CGRect(origin: .zero, size: size)
        if let left = points.map(\.x).min(), let right = points.map(\.x).max(),
           let top = points.map(\.y).min(), let bottom = points.map(\.y).max() {
            part = CGRect(x: left * size.width, y: top * size.height,
                          width: (right - left) * size.width, height: (bottom - top) * size.height)
            let room = max(part.width, part.height) * 0.2
            part = part.insetBy(dx: -room, dy: -room)
        }
        // As wide or as high as the frame asks, about the same middle.
        let width = max(part.width, part.height * aspect)
        let height = max(part.height, part.width / aspect)
        part = CGRect(x: part.midX - width / 2, y: part.midY - height / 2, width: width, height: height)
        // Within the picture where it fits, and in the middle of it where
        // the picture is the smaller.
        part.origin.x = width >= size.width ? (size.width - width) / 2 : min(max(part.minX, 0), size.width - width)
        part.origin.y = height >= size.height ? (size.height - height) / 2 : min(max(part.minY, 0), size.height - height)
        return CGRect(x: part.minX / size.width, y: part.minY / size.height,
                      width: part.width / size.width, height: part.height / size.height)
    }
}

/// A line of a slip as Vision read it, with where it stands.
nonisolated struct SlipLine: Sendable {
    /// A code in the line, and its own corners.
    nonisolated struct Code: Equatable, Sendable {
        var found: SerialCodeText.Found
        var place: SlipPlace
    }

    var text: String
    var place: SlipPlace
    var codes: [Code] = []

    /// Whether the line runs over the middle of `other`.
    func contains(_ other: SlipPlace) -> Bool {
        let offset = place.offset(to: other.center)
        return abs(offset.along) < place.width / 2 && abs(offset.down) < place.height / 2
    }
}

/// Where something stands on a picture, in its pixels from the upper-left
/// corner: its corners, top left first and clockwise as it reads, so a slip
/// photographed askew or on its side is measured along its own lines.
nonisolated struct SlipPlace: Equatable, Sendable {
    var corners: [CGPoint]

    var center: CGPoint { middle(middle(corners[0], corners[2]), middle(corners[1], corners[3])) }
    var width: CGFloat { distance(middle(corners[0], corners[3]), middle(corners[1], corners[2])) }
    var height: CGFloat { distance(middle(corners[0], corners[1]), middle(corners[3], corners[2])) }

    /// How far `point` is from this one's middle, along its line and down
    /// from it.
    func offset(to point: CGPoint) -> (along: CGFloat, down: CGFloat) {
        let start = middle(corners[0], corners[3]), end = middle(corners[1], corners[2])
        let length = max(distance(start, end), 0.001)
        let x = (end.x - start.x) / length, y = (end.y - start.y) / length
        let away = CGPoint(x: point.x - center.x, y: point.y - center.y)
        return (away.x * x + away.y * y, away.y * x - away.x * y)
    }

    /// The place with room round it: its corners farther out along its own
    /// lines.
    func widened(across: CGFloat, down: CGFloat) -> SlipPlace {
        func unit(_ from: CGPoint, _ to: CGPoint) -> CGPoint {
            let length = max(distance(from, to), 0.001)
            return CGPoint(x: (to.x - from.x) / length, y: (to.y - from.y) / length)
        }
        let right = unit(corners[0], corners[1]), under = unit(corners[0], corners[3])
        let signs: [(CGFloat, CGFloat)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        return SlipPlace(corners: zip(corners, signs).map { corner, sign in
            CGPoint(x: corner.x + right.x * sign.0 * across + under.x * sign.1 * down,
                    y: corner.y + right.y * sign.0 * across + under.y * sign.1 * down)
        })
    }

    /// The place from this one's start to `end`'s end.
    func joined(to end: SlipPlace) -> SlipPlace {
        SlipPlace(corners: [corners[0], end.corners[1], end.corners[2], corners[3]])
    }

    private func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}

/// Which of the codes read on a picture are the slip's own.
///
/// The slip packed in a BanG Dream! single prints シリアルナンバー and, in the
/// same box, a code of eight small letters and digits, set wide; round it
/// stand the show's name, two web addresses and a dozen lines of small print.
/// Read as English, that Japanese comes back as letters and digits too —
/// 2027年開催予定 as 2027FMTE — so the picture is read as Japanese as well,
/// for what the label is beside and what is not a code at all.
nonisolated enum SlipCodes {
    /// The codes on a picture, out of its lines read as English and the same
    /// read as Japanese.
    ///
    /// With a label on it, the codes are those beside the labels or right
    /// under them, and any like them — a second slip in the same photo whose
    /// label was not read. With none, every code that is not Japanese.
    static func codes(latin: [SlipLine], japanese: [SlipLine]) -> [SlipLine.Code] {
        let all = latin.flatMap(\.codes).filter { code in !japanese.contains { isJapanese($0, at: code.place) } }
        var labelled: [SlipLine.Code] = []
        for label in japanese where isLabel(label.text) {
            for code in codes(of: label.place, among: all, latin: latin, japanese: japanese) where !labelled.contains(code) {
                labelled.append(code)
            }
        }
        guard !labelled.isEmpty else { return all }
        let others = all.filter { code in
            !labelled.contains(code) && labelled.contains { isLike($0, code) }
        }
        return (labelled + others).sorted { $0.place.center.y < $1.place.center.y }
    }

    /// Where the label stands in a line: シリアルナンバー, and what other
    /// slips call it.
    static func label(in text: String) -> Range<String.Index>? {
        text.firstRange(of: /(?:シリア[ルレ]|抽選|応募|申込)\s?(?:ナン[バパ][ーー一-]?|コード|番号|N[oO]\.?)/)
    }

    /// Whether a line is the label, alone or with its code, rather than small
    /// print that speaks of it: シリアルナンバーは半角英数字8桁です.
    static func isLabel(_ text: String) -> Bool {
        guard let label = label(in: text) else { return false }
        var rest = text
        rest.removeSubrange(label)
        return rest.count(where: isJapanese) <= 2
    }

    // MARK: - Beside a label

    /// The codes `label` is of: those on its line after it, or the nearest
    /// under it.
    private static func codes(of label: SlipPlace, among all: [SlipLine.Code],
                              latin: [SlipLine], japanese: [SlipLine]) -> [SlipLine.Code] {
        func isBeside(_ place: SlipPlace) -> Bool {
            let offset = label.offset(to: place.center)
            // From the label's end on, and level with it — the code is set
            // the larger, and the farther off, the more a tilt is off by.
            return offset.along - place.width / 2 > label.width / 2 - label.height
                && abs(offset.down) < (label.height + place.height) / 2 + offset.along * 0.03
        }
        func along(_ place: SlipPlace) -> CGFloat { label.offset(to: place.center).along }
        let beside = all.filter { isBeside($0.place) }
        if !beside.isEmpty { return beside }
        // Set wide, a code can come back in pieces, emy 64753, none of them
        // one by itself. On the label's line they are the code whatever they
        // are made of.
        for lines in [latin, japanese] {
            let pieces = lines.filter { isBeside($0.place) }.sorted { along($0.place) < along($1.place) }
            if let first = pieces.first, let last = pieces.last,
               let code = SerialCodeText.code(ofPieces: pieces.map(\.text)) {
                return [SlipLine.Code(found: code, place: first.place.joined(to: last.place))]
            }
        }
        let under = all.filter {
            let offset = label.offset(to: $0.place.center)
            return offset.down > 0 && offset.down < label.height * 2 + $0.place.height * 2
                && abs(offset.along) < (label.width + $0.place.width) / 2
        }
        return under.min { label.offset(to: $0.place.center).down < label.offset(to: $1.place.center).down }
            .map { [$0] } ?? []
    }

    /// Whether two codes are of one print: as many characters in the same
    /// groups, about as large.
    private static func isLike(_ one: SlipLine.Code, _ other: SlipLine.Code) -> Bool {
        SerialCodeText.shape(of: one.found.code) == SerialCodeText.shape(of: other.found.code)
            && (0.6...1.7).contains(other.place.height / max(one.place.height, 0.001))
    }

    // MARK: - Japanese

    /// What was read as Japanese at `place`.
    static func reading(at place: SlipPlace, in japanese: [SlipLine]) -> String? {
        japanese.first { $0.contains(place) }?.text
    }

    /// Whether `line`, read as Japanese, is what stands at `place` and holds
    /// nothing that could be a code.
    private static func isJapanese(_ line: SlipLine, at place: SlipPlace) -> Bool {
        guard line.contains(place), line.text.count(where: isJapanese) >= 2 else { return false }
        return !SerialCodeText.hasRun(in: line.text)
    }

    /// A kana or a kanji.
    private static func isJapanese(_ character: Character) -> Bool {
        character.unicodeScalars.contains { (0x3041...0x30FA).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
    }
}

/// Reads the codes off a picture on the device, with Apple's Vision: the
/// picture never leaves the phone and goes with the sheet it is shown on.
nonisolated enum SerialCodeScanner {
    /// The picture to show, and the codes on it as they stand down it. Nil
    /// where `data` is no picture.
    ///
    /// The codes are read as English and with nothing corrected: read as
    /// Japanese, as a ticket is (``TicketScanner``), a Q on a slip came back
    /// as a zero or a nine. Read as Japanese too, for which of them are the
    /// slip's (``SlipCodes``).
    @concurrent static func read(_ data: Data) async -> (picture: CodePicture, codes: [SerialCodeText.Found])? {
        // Whole up to a phone camera's 12 megapixels.
        guard let whole = upright(data, side: 4096), let shown = upright(data, side: 2000) else { return nil }
        let size = CGSize(width: whole.width, height: whole.height)
        let latin = await lines(of: whole, in: "en-US").compactMap { line -> SlipLine? in
            guard let text = line.topCandidates(1).first else { return nil }
            let place = place(of: line, in: size)
            let codes = SerialCodeText.codes(in: text.string).map { found in
                let start = text.string.index(text.string.startIndex, offsetBy: found.range.lowerBound)
                let end = text.string.index(start, offsetBy: found.range.count)
                return SlipLine.Code(found: found,
                                     place: text.boundingBox(for: start..<end).map { Self.place(of: $0, in: size) } ?? place)
            }
            return SlipLine(text: text.string, place: place, codes: codes)
        }
        let japanese = await lines(of: whole, in: "ja-JP").compactMap { line -> SlipLine? in
            guard let text = line.topCandidates(1).first else { return nil }
            // A label read in one line with its code stands where it stands.
            let label = SlipCodes.isLabel(text.string) ? SlipCodes.label(in: text.string) : nil
            return SlipLine(text: text.string,
                            place: label.flatMap { text.boundingBox(for: $0) }.map { place(of: $0, in: size) }
                                ?? place(of: line, in: size))
        }
        var codes = SlipCodes.codes(latin: latin, japanese: japanese)
        let context = CIContext()
        for index in codes.indices {
            var readings: [String] = []
            for height in Self.rereadHeights {
                guard let line = straightened(codes[index].place, of: whole, height: height, in: context) else { continue }
                readings.append(await lines(of: line, in: "en-US").compactMap { $0.topCandidates(1).first?.string }.joined())
            }
            codes[index].found = SerialCodeText.settled(codes[index].found, by: readings,
                                                          japanese: SlipCodes.reading(at: codes[index].place, in: japanese))
        }
        let boxes = codes.map { code in
            code.place.corners.map { CGPoint(x: $0.x / size.width, y: $0.y / size.height) }
        }
        return (CodePicture(image: shown, boxes: boxes), codes.map(\.found))
    }

    /// How high a code is made to stand, in pixels, each time it is read
    /// again: Vision takes a q for a g at one size and not at another.
    private static let rereadHeights: [CGFloat] = [45, 110]

    /// What stands at `place` cut out of `image` and squared up, with a
    /// little of the paper round it and nothing of the lines above and below.
    private static func straightened(_ place: SlipPlace, of image: CGImage, height: CGFloat,
                                     in context: CIContext) -> CGImage? {
        guard place.width > 0, place.height > 0 else { return nil }
        let room = place.height * 0.3
        // Core Image measures from the lower-left corner.
        let corners = place.widened(across: room, down: room).corners
            .map { CGPoint(x: $0.x, y: CGFloat(image.height) - $0.y) }
        let cut = CIFilter.perspectiveCorrection()
        cut.inputImage = CIImage(cgImage: image).clampedToExtent()
        cut.topLeft = corners[0]
        cut.topRight = corners[1]
        cut.bottomRight = corners[2]
        cut.bottomLeft = corners[3]
        let scale = CIFilter.lanczosScaleTransform()
        scale.inputImage = cut.outputImage
        scale.scale = Float(height / place.height)
        guard let line = scale.outputImage, !line.extent.isInfinite, !line.extent.isEmpty else { return nil }
        return context.createCGImage(line, from: line.extent.integral)
    }

    private static func lines(of image: CGImage, in language: String) async -> [RecognizedTextObservation] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = [Locale.Language(identifier: language)]
        request.usesLanguageCorrection = false
        return (try? await request.perform(on: image)) ?? []
    }

    /// Vision measures in fractions from the lower-left corner.
    private static func place(of box: some QuadrilateralProviding, in size: CGSize) -> SlipPlace {
        SlipPlace(corners: [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft].map {
            CGPoint(x: $0.x * size.width, y: (1 - $0.y) * size.height)
        })
    }

    /// The picture turned upright, at most `side` pixels on its longest side.
    private static func upright(_ data: Data, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
    }
}
