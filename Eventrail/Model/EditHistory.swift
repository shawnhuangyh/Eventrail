import Foundation

/// An event's page as this device read it on one occasion: what a listing row
/// prints of it, and its 概要.
///
/// Dated by the read, not by the edit: `readAt` is when Eventrail first saw
/// the page say this, which may be days after a member wrote it. The site
/// prints only its last edit, and says nothing of what that edit was.
nonisolated struct PageVersion: Codable, Hashable, Sendable, Identifiable {
    var readAt: Date
    var copy: ListingCopy
    /// Empty where the page had none.
    var summary: String

    var id: Date { readAt }

    init(_ event: Event, readAt: Date) {
        self.readAt = readAt
        copy = ListingCopy(event)
        summary = event.summary ?? ""
    }

    /// Whether the two say the same, whenever and on whichever clock each was
    /// read. A 概要 laid out differently and no more is the same one, as it is
    /// to ``SummaryEdits``.
    func saysTheSame(as other: PageVersion) -> Bool {
        copy.printsTheSame(as: other.copy) && SummaryEdits(from: other.summary, to: summary) == nil
    }
}

/// Every version of an event's page this device has read, for the Edit
/// History its sheet's ⋯ menu opens (``EditHistoryView``) — kept by
/// ``EditHistories``.
nonisolated struct EditHistory: Hashable, Sendable {
    /// Oldest first, and never two in a row that say the same.
    private(set) var versions: [PageVersion] = []

    /// The versions in order, whatever order they come in, without any that
    /// says nothing new: a file that would not open is folded in beneath what
    /// was read meanwhile (``KeptFile``), whose first version is often the
    /// file's last.
    init(_ versions: some Sequence<PageVersion> = []) {
        for version in versions.sorted(by: { $0.readAt < $1.readAt }) { add(version) }
    }

    /// Adds what a read of the page found, and says whether it was new. One
    /// that found the page as it stood adds nothing.
    ///
    /// Always dated after the version before it: on a clock set back since,
    /// it would sort in under one it was read after, and every read from then
    /// on would be compared with the wrong one and added again.
    @discardableResult
    mutating func add(_ version: PageVersion) -> Bool {
        guard let last = versions.last else {
            versions.append(version)
            return true
        }
        guard !version.saysTheSame(as: last) else { return false }
        var version = version
        version.readAt = max(version.readAt, last.readAt.addingTimeInterval(1))
        versions.append(version)
        return true
    }

    /// One version, with what it changed from the one before it.
    struct Entry: Hashable, Sendable, Identifiable {
        let version: PageVersion
        /// The version before it. Nil for the first this device read, which
        /// has nothing to have changed from.
        let previous: PageVersion?
        let changes: ListingChanges?
        let summary: SummaryEdits?

        var id: Date { version.id }

        /// How many changes are listed under it.
        var count: Int { (changes?.count ?? 0) + (summary == nil ? 0 : 1) }
    }

    /// Every version of `event`'s page, newest first.
    func entries(of event: Event) -> [Entry] {
        versions.indices.reversed().map { index in
            let version = versions[index]
            guard index > versions.startIndex else {
                return Entry(version: version, previous: nil, changes: nil, summary: nil)
            }
            let previous = versions[index - 1]
            return Entry(version: version, previous: previous,
                         changes: ListingChanges(from: previous.copy, to: version.copy, of: event),
                         summary: SummaryEdits(from: previous.summary, to: version.summary))
        }
    }
}
