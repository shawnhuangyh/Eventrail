import Foundation

/// What was rewritten in an event's 概要 since the reader last read it on its
/// sheet, line by line as a diff prints it: each line kept, taken out or put
/// in, and within a line rewritten rather than replaced, the characters that
/// changed.
///
/// The 概要 is in no listing row, so it is in no fingerprint and makes no date
/// Updated (``ListingCopy``): it is only ever known from the event's own page,
/// and only said on the sheet that read it — the What Changed card, and the
/// page it opens (``SummaryEditsView``). What it is compared against is this
/// device's own copy of what the sheet last showed (``ReadCopies``).
nonisolated struct SummaryEdits: Hashable, Sendable {
    /// One line of the diff.
    struct Line: Hashable, Sendable, Identifiable {
        enum Kind: Hashable, Sendable {
            case kept, removed, added
        }

        /// Its place in ``SummaryEdits/lines``.
        let id: Int
        let kind: Kind
        let text: String
        /// The characters — counted as `Character`s — this line changed
        /// against the one it took the place of, or that took its place.
        /// Empty for a line kept, and for one put in or taken out whole.
        let marked: [Range<Int>]
    }

    /// What the diff prints between two changes, or before the first and
    /// after the last: lines shown, or a run of kept lines folded away.
    enum Stretch: Hashable, Sendable, Identifiable {
        case shown([Line])
        case folded([Line])

        var id: Int {
            switch self {
            case .shown(let lines), .folded(let lines): lines.first?.id ?? 0
            }
        }
    }

    /// The 概要 as the sheet last showed it — empty where the page had none.
    let was: String
    /// The 概要 as it is now — empty where the page has none.
    let now: String
    let lines: [Line]

    /// How many lines are new, and how many are gone.
    var added: Int { lines.count { $0.kind == .added } }
    var removed: Int { lines.count { $0.kind == .removed } }

    /// Nil where the two say the same, line for line: spaces at the end of a
    /// line and blank lines are how the page's markup was written out, not
    /// anything a member wrote.
    init?(from was: String, to now: String) {
        let old = Self.lines(of: was)
        let new = Self.lines(of: now)
        guard old.filter({ !$0.isEmpty }) != new.filter({ !$0.isEmpty }) else { return nil }
        self.was = was
        self.now = now
        lines = Self.diff(old, new)
    }

    /// The lines as compared and printed: split at every line break, each
    /// without what trails it, and without blank lines at either end.
    static func lines(of text: String) -> [String] {
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { line in String(line.reversed().drop(while: \.isWhitespace).reversed()) }
        while lines.last?.isEmpty == true { lines.removeLast() }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        return lines
    }

    /// Every line of both, in order: where lines were replaced, those taken
    /// out before those put in, as a diff prints them.
    private static func diff(_ old: [String], _ new: [String]) -> [Line] {
        var removedAt = Set<Int>()
        var insertedAt = Set<Int>()
        for change in new.difference(from: old) {
            switch change {
            case .remove(let offset, _, _): removedAt.insert(offset)
            case .insert(let offset, _, _): insertedAt.insert(offset)
            }
        }

        var lines: [Line] = []
        func append(_ kind: Line.Kind, _ text: String, marked: [Range<Int>] = []) {
            lines.append(Line(id: lines.count, kind: kind, text: text, marked: marked))
        }
        var i = 0
        var j = 0
        while i < old.count || j < new.count {
            var gone: [String] = []
            var came: [String] = []
            while i < old.count, removedAt.contains(i) { gone.append(old[i]); i += 1 }
            while j < new.count, insertedAt.contains(j) { came.append(new[j]); j += 1 }
            if gone.isEmpty, came.isEmpty {
                // What neither side changed is the same line on both.
                guard i < old.count, j < new.count else { break }
                append(.kept, old[i])
                i += 1
                j += 1
                continue
            }
            // A line taken out and the one put in its place, side by side,
            // are one line rewritten where most of it stayed.
            let marks = (0..<max(gone.count, came.count)).map { k in
                k < gone.count && k < came.count ? Self.marks(from: gone[k], to: came[k]) : nil
            }
            for (k, line) in gone.enumerated() { append(.removed, line, marked: marks[k]?.was ?? []) }
            for (k, line) in came.enumerated() { append(.added, line, marked: marks[k]?.now ?? []) }
        }
        return lines
    }

    /// The characters a line rewritten took out and put in, or nil where it
    /// was rewritten whole — under half of it standing — and is marked whole
    /// by its colour already.
    static func marks(from was: String, to now: String) -> (was: [Range<Int>], now: [Range<Int>])? {
        let old = Array(was)
        let new = Array(now)
        var gone: [Int] = []
        var came: [Int] = []
        for change in new.difference(from: old) {
            switch change {
            case .remove(let offset, _, _): gone.append(offset)
            case .insert(let offset, _, _): came.append(offset)
            }
        }
        let stood = old.count - gone.count
        guard stood > 0, stood * 2 >= max(old.count, new.count) else { return nil }
        return (runs(of: gone.sorted()), runs(of: came.sorted()))
    }

    /// Offsets run together, and a single character standing between two
    /// runs taken in with them: a figure rewritten as 17:00 → 18:30 is one
    /// change, not three.
    static func runs(of offsets: [Int]) -> [Range<Int>] {
        var runs: [Range<Int>] = []
        for offset in offsets {
            if let last = runs.last, offset <= last.upperBound + 1 {
                runs[runs.count - 1] = last.lowerBound..<(offset + 1)
            } else {
                runs.append(offset..<(offset + 1))
            }
        }
        return runs
    }

    /// The diff as printed: every change with `context` kept lines either
    /// side of it, and each longer run of kept lines folded away.
    func stretches(context: Int = 2) -> [Stretch] {
        let changed = lines.indices.filter { lines[$0].kind != .kept }
        func isNear(_ index: Int) -> Bool {
            changed.contains { abs($0 - index) <= context }
        }
        var stretches: [Stretch] = []
        var shown: [Line] = []
        var folded: [Line] = []
        for line in lines {
            if line.kind != .kept || isNear(line.id) {
                if !folded.isEmpty { stretches.append(.folded(folded)); folded = [] }
                shown.append(line)
            } else {
                if !shown.isEmpty { stretches.append(.shown(shown)); shown = [] }
                folded.append(line)
            }
        }
        if !shown.isEmpty { stretches.append(.shown(shown)) }
        if !folded.isEmpty { stretches.append(.folded(folded)) }
        // A fold of one line hides no more than the line saying it is folded.
        return stretches.reduce(into: []) { merged, stretch in
            let stretch = if case .folded(let lines) = stretch, lines.count == 1 { Stretch.shown(lines) } else { stretch }
            if case .shown(let next) = stretch, case .shown(let before)? = merged.last {
                merged[merged.count - 1] = .shown(before + next)
            } else {
                merged.append(stretch)
            }
        }
    }
}
