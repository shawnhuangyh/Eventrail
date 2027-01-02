import Foundation
import os
import SwiftData

/// Whether an import from iCloud brought anything, read off the store's own
/// history.
///
/// CloudKit says an import has ended and not what it brought, and most bring
/// nothing: one is made each time the app is come back to. Each had the whole
/// library read again on the main thread, a fifth of a second for nine hundred
/// events, and every screen drawn again (``LibraryDatabase/takeImport()``).
///
/// **Anything this cannot tell is taken for news**, since the cost of that is
/// one reading and the cost of the other is another device's changes not
/// shown. So is everything until this store's history has been seen to hold an
/// import at all: that Core Data's mirror signs what it writes there, and that
/// SwiftData hands it on, is written down nowhere.
struct LibraryHistory {
    /// What this app's own writes are signed with, so they are told apart from
    /// what the mirror wrote. The rows in hand already hold them.
    static let author = "Eventrail"
    /// What Core Data's mirror signs an import with.
    static let importAuthor = "NSCloudKitMirroringDelegate.import"

    private static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "library")

    /// When the rows in hand were read, nil where they have not been: what the
    /// history is looked through from until there is a place in it to go by.
    private var readSince: Date?
    /// How far into the history the rows in hand were read, once an import has
    /// had it looked through.
    private var readUpTo: DefaultHistoryToken?
    /// How far into the history rows taken out have been looked for while an
    /// import was going on (``hasLostRows(in:)``).
    private var lookedUpTo: DefaultHistoryToken?
    /// Whether the history has been seen to hold an import.
    private var tellsOfImports = false

    /// How long before the rows are read a transaction may be dated and still
    /// have landed after them: one is dated as it is made.
    static let margin: TimeInterval = 10

    /// Marks everything written so far as read, as the rows are **about to
    /// be**: what lands between the two is then read twice rather than never.
    ///
    /// By the clock, since the history's own place costs a first query of it,
    /// a hundredth of a second of every launch.
    mutating func begin(at now: Date = .now) {
        readSince = now.addingTimeInterval(-Self.margin)
        readUpTo = nil
        lookedUpTo = nil
    }

    /// Whether the rows have to be read again for an import that ended at
    /// `end`, marking what it wrote as read.
    ///
    /// Marked only as far as `end`: a transaction after it is of an import
    /// still going on, whose rows may not have reached the context yet, and is
    /// left to be found as that one ends.
    mutating func hasNews(ofImportEndedAt end: Date, in context: ModelContext) -> Bool {
        // Not read yet, or the clock was set back since and dates nothing.
        guard let readSince, readSince <= .now else {
            begin()
            return true
        }
        do {
            let written = try context.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>(
                predicate: readUpTo.map { place in #Predicate { $0.token > place } }
                    ?? #Predicate { $0.timestamp >= readSince }))
            if let last = written.lazy.filter({ $0.timestamp <= end }).map(\.token).max() { readUpTo = last }
            if written.contains(where: Self.isFromElsewhere) { return true }
            // Asked only of an import that seems to have brought nothing, and
            // until it is once answered yes.
            if !tellsOfImports { tellsOfImports = try Self.holdsAnImport(in: context) }
            if tellsOfImports { Self.log.info("An import from iCloud brought nothing; the rows stand.") }
            return !tellsOfImports
        } catch {
            // The history this counts from may have been cut off.
            Self.log.error("The library's history could not be read: \(error.localizedDescription, privacy: .public)")
            begin()
            return true
        }
    }

    /// Whether somebody else has taken out a row since the rows in hand were
    /// read, asked while the import that did it may still be going on: that
    /// row may be one in hand, and what is written to it is saved nowhere and
    /// said by nothing — no error, and the row still looks like any other.
    ///
    /// Leaves everything to be found again by ``hasNews(ofImportEndedAt:in:)``
    /// as the import ends.
    mutating func hasLostRows(in context: ModelContext) -> Bool {
        guard let readSince, readSince <= .now else {
            begin()
            return true
        }
        do {
            let written = try context.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>(
                predicate: [readUpTo, lookedUpTo].compactMap(\.self).max().map { place in #Predicate { $0.token > place } }
                    ?? #Predicate { $0.timestamp >= readSince }))
            if let last = written.lazy.map(\.token).max() { lookedUpTo = last }
            return written.contains { transaction in
                Self.isFromElsewhere(transaction) && transaction.changes.contains {
                    if case .delete = $0 { true } else { false }
                }
            }
        } catch {
            Self.log.error("The library's history could not be read: \(error.localizedDescription, privacy: .public)")
            begin()
            return true
        }
    }

    /// Whether a transaction changed rows, and was not this app's. One signed
    /// by nobody counts: every write here is signed, so it is not known whose
    /// it is.
    private static func isFromElsewhere(_ transaction: DefaultHistoryTransaction) -> Bool {
        transaction.author != author && !transaction.changes.isEmpty
    }

    /// Whether one of the latest imports in the history changed rows.
    private static func holdsAnImport(in context: ModelContext) throws -> Bool {
        let importAuthor = importAuthor
        var imports = HistoryDescriptor<DefaultHistoryTransaction>(
            predicate: #Predicate { $0.author == importAuthor },
            sortBy: [SortDescriptor(\.transactionIdentifier, order: .reverse)])
        imports.fetchLimit = 10
        return try context.fetchHistory(imports).contains { !$0.changes.isEmpty }
    }
}
