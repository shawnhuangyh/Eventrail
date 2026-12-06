import Foundation

/// A prefecture's halls filed as Contacts files names in Japanese: under the
/// row of the kana a name is read from (あ か さ た な は ま や ら わ), then
/// under the letter a Latin name starts with (A–Z), and the rest under #.
/// Following's performers are filed the same way by its Sort By Performer
/// (``EventGroup/byPerformer(_:performer:)``), each by the reading the site
/// prints beside the name where there is one.
///
/// The site prints a prefecture by its characters' codes — Latin, then
/// hiragana, katakana, and the kanji by radical — and publishes no reading,
/// so a name led by kanji is read on the device (`CFStringTokenizer`'s
/// Japanese transcription of its first word; Han read as Latin where the
/// dictionary has nothing, as for a mainland hall's simplified characters). A
/// misreading files a hall under the wrong row, never out of the list.
///
/// Worked out off the main actor: 東京都's six thousand halls take about 0.15 s
/// on a Mac, nearly all of it the tokenizer.
nonisolated struct VenueIndex: Sendable {
    nonisolated struct Section: Identifiable, Sendable {
        /// The row's kana, the letter, or #: what the index beside the list
        /// prints.
        let label: String
        let places: [PlaceListing]
        /// Each hall's name and the reading it is filed by, folded as a
        /// search folds them (``LibrarySearch/folded(_:)``), in the order of
        /// ``places``.
        fileprivate let searched: [String]

        var id: String { label }
    }

    let sections: [Section]

    /// The halls whose name, or the reading it is filed by, holds every word
    /// of `search`, each in its own section, a section left with none dropped.
    /// The reading is what a name led by kanji is found by in kana (あおやま
    /// for 青山劇場), as far as the device read it: its first word.
    func sections(matching search: LibrarySearch) -> [Section] {
        guard !search.isEmpty else { return sections }
        return sections.compactMap { section in
            let kept = section.searched.indices.filter { search.matches(folded: section.searched[$0]) }
            guard !kept.isEmpty else { return nil }
            return Section(label: section.label, places: kept.map { section.places[$0] },
                           searched: kept.map { section.searched[$0] })
        }
    }

    /// The kana rows, in the syllabary's order, each by its first kana.
    static let kanaRows = ["あ", "か", "さ", "た", "な", "は", "ま", "や", "ら", "わ"]
    /// Where a name that starts with neither kana, kanji nor a letter goes,
    /// and the site's `!_…` placeholders with it.
    static let elsewhere = "#"

    /// Every row of the index in order: the kana rows, A to Z, then #.
    static let rows = kanaRows + (UInt8(ascii: "A") ... UInt8(ascii: "Z")).map { String(UnicodeScalar($0)) }
        + [elsewhere]

    /// Where a row stands in ``rows``.
    static func position(ofRow label: String) -> Int {
        rows.firstIndex(of: label) ?? rows.count
    }

    /// Whether one name comes before another filed in the same row: by how
    /// each is read, as the syllabary runs, width and case aside — nil where
    /// they read the same, for the caller to settle.
    static func precedes(_ key: String, _ other: String) -> Bool? {
        switch key.compare(other, options: [.caseInsensitive, .widthInsensitive], locale: japanese) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: nil
        }
    }

    private static let japanese = Locale(identifier: "ja")

    init(places: [PlaceListing]) {
        let filed = zip(places, Reader().filings(of: places.map(\.name))).map { place, filing in
            (place: place, label: filing.label, key: filing.key)
        }
        sections = Dictionary(grouping: filed, by: \.label)
            .sorted { Self.position(ofRow: $0.key) < Self.position(ofRow: $1.key) }
            .map { label, rows in
                let sorted = rows.sorted { a, b in
                    Self.precedes(a.key, b.key) ?? ((a.place.name, a.place.id) < (b.place.name, b.place.id))
                }
                // A line apart, so no word is found straddling the two.
                return Section(label: label, places: sorted.map(\.place),
                               searched: sorted.map { LibrarySearch.folded($0.place.name + "\n" + $0.key) })
            }
    }

    /// Where one name is filed, and what it is sorted by there.
    nonisolated struct Filing: Equatable {
        let label: String
        /// The name as it is read — kana where the name is Japanese — so the
        /// rows under one kana run as the syllabary does.
        let key: String
    }

    /// Reads names one after another with one tokenizer, which is most of
    /// the cost of making one.
    nonisolated final class Reader {
        private let tokenizer = CFStringTokenizerCreate(
            nil, "" as CFString, CFRange(location: 0, length: 0),
            kCFStringTokenizerUnitWord, Locale(identifier: "ja") as CFLocale)

        func filing(of name: String) -> Filing {
            filings(of: [name])[0]
        }

        /// Where each of `names` is filed, in their order — read in passes,
        /// each kind of transliteration done for every name before the next.
        ///
        /// The system keeps the last transliterator it used, and making one
        /// is most of the cost of using it: the dictionary's romaji for a
        /// name led by kanji is made with one, and turning it into kana takes
        /// another. Read one name after another, both were made again for
        /// every name — half a millisecond each, two hundred performers a
        /// tenth of a second — where in passes the whole list took three
        /// milliseconds.
        func filings(of names: [String]) -> [Filing] {
            // What each name opens with, and the dictionary's word for the
            // first of each led by kanji.
            var reads = names.map(firstRead(of:))
            // Romaji the system writes itself: a word the dictionary has no
            // reading for, and a name in another script.
            for index in reads.indices {
                switch reads[index] {
                case .word(let folded, let word, let rest, romaji: nil):
                    reads[index] = .word(folded, word, rest: rest, romaji: VenueIndex.latin(word))
                case .otherScript(let folded, latin: nil):
                    reads[index] = .otherScript(folded, latin: VenueIndex.latin(folded))
                default:
                    break
                }
            }
            // And the romaji in kana, last.
            return reads.map { read in
                switch read {
                case .filed(let filing):
                    return filing
                case .word(let folded, _, let rest, let romaji):
                    let reading = (romaji ?? "").applyingTransform(.latinToHiragana, reverse: false) ?? ""
                    return VenueIndex.filing(ofIdeographic: folded, reading: reading.filter { !$0.isWhitespace },
                                             rest: rest)
                case .otherScript(let folded, let latin):
                    if let letter = (latin ?? "").unicodeScalars.first.flatMap(VenueIndex.latinLetter) {
                        return Filing(label: letter, key: folded)
                    }
                    return Filing(label: VenueIndex.elsewhere, key: folded)
                }
            }
        }

        /// How far one name can be filed before any transliteration.
        private enum FirstRead {
            case filed(Filing)
            /// Led by kanji: the name as read, its first word as written, what
            /// follows it, and the dictionary's romaji for the word — nil
            /// where it has none.
            case word(String, String, rest: String, romaji: String?)
            /// Another script — hangul, Cyrillic — filed by the letter it is
            /// written with in Latin, as the system spells it.
            case otherScript(String, latin: String?)
        }

        private func firstRead(of name: String) -> FirstRead {
            let folded = VenueIndex.readable(name)
            guard let first = folded.unicodeScalars.first else {
                return .filed(Filing(label: VenueIndex.elsewhere, key: folded))
            }
            if let letter = VenueIndex.latinLetter(first) {
                return .filed(Filing(label: letter, key: folded))
            }
            if let row = VenueIndex.kanaRow(of: first) {
                return .filed(Filing(label: row, key: VenueIndex.hiragana(folded)))
            }
            if VenueIndex.isIdeograph(first) {
                guard let (word, rest, romaji) = firstWord(of: folded) else {
                    return .filed(Filing(label: VenueIndex.elsewhere, key: folded))
                }
                return .word(folded, word, rest: rest, romaji: romaji)
            }
            if first.properties.isAlphabetic {
                return .otherScript(folded, latin: nil)
            }
            return .filed(Filing(label: VenueIndex.elsewhere, key: folded))
        }

        /// The first word as written, what follows it, and the dictionary's
        /// romaji for the word — nil where it has none: a mainland hall's
        /// simplified characters, which are read as the system reads Han.
        /// Nil where the tokenizer finds no word at all.
        private func firstWord(of name: String) -> (word: String, rest: String, romaji: String?)? {
            let text = name as NSString
            guard let tokenizer else { return nil }
            CFStringTokenizerSetString(tokenizer, text, CFRange(location: 0, length: text.length))
            guard CFStringTokenizerAdvanceToNextToken(tokenizer) != [] else { return nil }
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let end = range.location + range.length
            let word = text.substring(with: NSRange(location: 0, length: end))
            let rest = text.substring(from: end)
            let transcribed = CFStringTokenizerCopyCurrentTokenAttribute(
                tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
            guard let transcribed, !transcribed.isEmpty else { return (word, rest, nil) }
            return (word, rest, transcribed.folding(options: .diacriticInsensitive, locale: nil))
        }
    }

    /// A name led by kanji, filed by its first word's reading in hiragana
    /// under the kana row the reading opens with — or under # where the
    /// reading is no kana at all.
    fileprivate static func filing(ofIdeographic folded: String, reading: String, rest: String) -> Filing {
        if let row = reading.unicodeScalars.first.flatMap(kanaRow(of:)) {
            return Filing(label: row, key: reading + hiragana(rest))
        }
        return Filing(label: elsewhere, key: folded)
    }

    // MARK: - Reading a name

    /// The name with the width and compatibility forms folded (ＡＢＣ, ｱｲｳ),
    /// and past an edition in brackets that leads it — `[初代]渋谷公会堂` is
    /// looked for under し.
    static func readable(_ name: String) -> String {
        var name = name.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespaces)
        if name.hasPrefix("["), let close = name.firstIndex(of: "]") {
            let rest = name[name.index(after: close)...].trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { name = rest }
        }
        return name
    }

    /// The capital a Latin letter files under, its accent dropped (É under E).
    static func latinLetter(_ scalar: Unicode.Scalar) -> String? {
        if scalar.isASCII {
            return scalar.properties.isAlphabetic ? String(scalar).uppercased() : nil
        }
        guard scalar.properties.isAlphabetic else { return nil }
        let base = String(scalar).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard let folded = base.unicodeScalars.first, base.unicodeScalars.count == 1,
              ("a" ... "z").contains(folded)
        else { return nil }
        return base.uppercased()
    }

    /// Kanji and the repeat mark 々: what is read through the dictionary.
    static func isIdeograph(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isIdeographic || scalar == "々"
    }

    /// Katakana as hiragana, everything else as written. Not the system's
    /// transform, which costs more than the whole of the rest.
    static func hiragana(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if (0x30A1 ... 0x30F6).contains(scalar.value), let kana = Unicode.Scalar(scalar.value - 0x60) {
                scalars.append(kana)
            } else {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    /// The row a kana belongs to — voiced and small kana with their own (が
    /// under か, ゃ under や), katakana as hiragana. Nil for anything else.
    static func kanaRow(of scalar: Unicode.Scalar) -> String? {
        var value = scalar.value
        switch value {
        case 0x30F7 ... 0x30FA: return "わ" // ヷ ヸ ヹ ヺ
        case 0x30A1 ... 0x30F6: value -= 0x60
        default: break
        }
        guard let kana = Unicode.Scalar(value) else { return nil }
        return rowByKana[Character(kana)]
    }

    private static let rowByKana: [Character: String] = {
        let rows = [
            "あ": "ぁあぃいぅうぇえぉおゔ", "か": "かがきぎくぐけげこごゕゖ", "さ": "さざしじすずせぜそぞ",
            "た": "ただちぢっつづてでとど", "な": "なにぬねの", "は": "はばぱひびぴふぶぷへべぺほぼぽ",
            "ま": "まみむめも", "や": "ゃやゅゆょよ", "ら": "らりるれろ", "わ": "ゎわゐゑをん",
        ]
        var byKana: [Character: String] = [:]
        for (row, kana) in rows { for character in kana { byKana[character] = row } }
        return byKana
    }()

    /// Text in Latin letters with the accents dropped: pinyin's tones, a
    /// macron in romaji.
    private static func latin(_ text: String) -> String {
        (text.applyingTransform(.toLatin, reverse: false) ?? text)
            .folding(options: .diacriticInsensitive, locale: nil)
    }
}
