import Foundation
import Synchronization

/// What a search of the reader's own dates looks for — the search fields of
/// My Events and Following, which ask nothing of Eventernote.
///
/// Every word typed has to turn up somewhere in the event: its title, the
/// names billed on it, its hall, or the reader's own note. So 武道館 TrySail
/// finds TrySail at the Budokan, wherever each word is.
///
/// Read the way the site's own text is typed in, rather than letter for
/// letter: full- and half-width alike (ＴｒｙＳａｉｌ, ﾄﾗｲｾｲﾙ), either case,
/// and hiragana as katakana — a title spells a reading one way and the reader
/// the other. Voiced marks stay: ハル is not バル.
nonisolated struct LibrarySearch: Hashable, Sendable {
    let words: [String]

    init(_ query: String) {
        words = Self.folded(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Whether nothing is asked for, which is every event.
    var isEmpty: Bool { words.isEmpty }

    func matches(_ event: Event, note: String) -> Bool {
        guard !isEmpty else { return true }
        return matches(folded: Self.searched(event, note: note))
    }

    /// Everything a search reads of an event, folded — kept for each event
    /// with the fields it was folded from, and folded again only where one
    /// has moved. Each keystroke searches every date on the list again, and
    /// folding them all was most of what it cost.
    private static func searched(_ event: Event, note: String) -> String {
        if let kept = foldedFields.withLock({ $0[event.id] }), kept.title == event.title,
           kept.artist == event.artist, kept.venue == event.venue, kept.note == note,
           kept.performers == event.performers {
            return kept.folded
        }
        // A line apart, so no word is found straddling two of them.
        let fields = [event.title, event.artist, event.venue, note] + event.performers.map(\.name)
        let folded = folded(fields.joined(separator: "\n"))
        foldedFields.withLock {
            $0[event.id] = FoldedFields(title: event.title, artist: event.artist, venue: event.venue,
                                        note: note, performers: event.performers, folded: folded)
        }
        return folded
    }

    /// What ``searched(_:note:)`` folded for each event, and from what.
    private struct FoldedFields: Sendable {
        let title: String
        let artist: String
        let venue: String
        let note: String
        let performers: [Performer]
        let folded: String
    }

    private static let foldedFields = Mutex<[Event.ID: FoldedFields]>([:])

    /// Whether every word is somewhere in `text`, already folded as
    /// ``folded(_:)`` folds it — a venue directory's halls, folded once as
    /// they are filed.
    func matches(folded text: String) -> Bool {
        words.allSatisfy { Self.find($0, in: text) }
    }

    /// Whether `word` is in `text` as whole characters: found among the
    /// bytes, then held to start and end where a character does — so a
    /// letter is never found inside an emoji sequence, as a search by
    /// character would not find it either. Every keystroke asks this of
    /// every word for every date on the list, and asked of the strings
    /// themselves it was most of what a search cost; both are composed
    /// alike (``folded(_:)``), so the bytes say what the characters do.
    private static func find(_ word: String, in text: String) -> Bool {
        let found = text.utf8.withContiguousStorageIfAvailable { haystack in
            word.utf8.withContiguousStorageIfAvailable { needle -> Bool in
                guard let needleStart = needle.baseAddress, !needle.isEmpty else { return true }
                guard let base = haystack.baseAddress, haystack.count >= needle.count else { return false }
                var offset = 0
                while haystack.count - offset >= needle.count,
                      let hit = memmem(base + offset, haystack.count - offset, needleStart, needle.count) {
                    let start = base.distance(to: hit.assumingMemoryBound(to: UInt8.self))
                    if isCharacterBoundary(start, in: text), isCharacterBoundary(start + needle.count, in: text) {
                        return true
                    }
                    offset = start + 1
                }
                return false
            }
        }
        return (found ?? nil) ?? text.contains(word)
    }

    /// Whether the byte `offset` into `text` falls between two characters.
    private static func isCharacterBoundary(_ offset: Int, in text: String) -> Bool {
        let index = text.utf8.index(text.utf8.startIndex, offsetBy: offset)
        return index.samePosition(in: text) != nil
    }

    /// `text` as it is compared: compatibility-composed (full-width letters
    /// to plain ones, half-width kana to whole ones with their marks), in
    /// lower case, and with hiragana written as katakana.
    static func folded(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars {
            // ぁ to ゖ and the iteration marks ゝゞ sit 0x60 below their katakana.
            if (0x3041...0x3096).contains(scalar.value) || (0x309D...0x309E).contains(scalar.value),
               let katakana = Unicode.Scalar(scalar.value + 0x60) {
                scalars.append(katakana)
            } else {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }
}
