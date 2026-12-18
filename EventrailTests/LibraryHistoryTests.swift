import Foundation
import SwiftData
import Testing
@testable import Eventrail

/// What an import from iCloud is taken to have brought. The mirror is stood in
/// for by a second context over the same file, signing as Core Data's does.
@MainActor
struct LibraryHistoryTests {
    private let container: ModelContainer
    private var own: ModelContext { container.mainContext }
    private let mirror: ModelContext

    init() throws {
        let folder = URL.temporaryDirectory.appending(path: "history-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        container = try ModelContainer(for: LibraryDatabase.schema, configurations: ModelConfiguration(
            "Library", schema: LibraryDatabase.schema, url: folder.appending(path: "Library.store"), cloudKitDatabase: .none))
        mirror = ModelContext(container)
        container.mainContext.author = LibraryHistory.author
        mirror.author = LibraryHistory.importAuthor
    }

    private func write(_ id: String, in context: ModelContext) throws {
        context.insert(LibraryEntry(eventID: id))
        try context.save()
    }

    /// Whether an import ending at `end` is taken for news. A step of its
    /// own, since `#expect` cannot call what changes the history.
    private func isNews(_ history: inout LibraryHistory, endedAt end: Date = .now) -> Bool {
        history.hasNews(ofImportEndedAt: end, in: own)
    }

    /// Begun as if everything so far had been written well before.
    private func begin(_ history: inout LibraryHistory) {
        history.begin(at: .now.addingTimeInterval(LibraryHistory.margin))
    }

    /// A history that has read everything so far, an import among it.
    private func begun() throws -> LibraryHistory {
        try write("before", in: mirror)
        var history = LibraryHistory()
        begin(&history)
        return history
    }

    @Test func anImportThatBroughtNothingIsNoNews() throws {
        var history = try begun()
        let answer1 = isNews(&history)
        #expect(!answer1)
        let answer2 = isNews(&history)
        #expect(!answer2)
    }

    @Test func whatAnImportBroughtIsNewsOnce() throws {
        var history = try begun()
        try write("1", in: mirror)
        let answer1 = isNews(&history)
        #expect(answer1)
        let answer2 = isNews(&history)
        #expect(!answer2)

        // A change to a row and a row taken out, as well as a new one.
        let row = try #require(try mirror.fetch(FetchDescriptor<LibraryEntry>()).first { $0.eventID == "1" })
        row.inLibrary = true
        try mirror.save()
        let answer3 = isNews(&history)
        #expect(answer3)
        mirror.delete(row)
        try mirror.save()
        let answer4 = isNews(&history)
        #expect(answer4)
        let answer5 = isNews(&history)
        #expect(!answer5)
    }

    @Test func whatThisAppWroteIsNoNews() throws {
        var history = try begun()
        try write("mine", in: own)
        let answer1 = isNews(&history)
        #expect(!answer1)
        // Nor does it hide what came beside it.
        try write("theirs", in: mirror)
        try write("mine too", in: own)
        let answer2 = isNews(&history)
        #expect(answer2)
    }

    /// Signed by nobody, as every build before this one wrote: whose it is is
    /// not known.
    @Test func whatNobodySignedIsNews() throws {
        var history = try begun()
        let unsigned = ModelContext(container)
        try write("1", in: unsigned)
        let answer1 = isNews(&history)
        #expect(answer1)
    }

    /// Written while the next import was still going on: found now, and again
    /// as that one ends, by when its rows have reached the context.
    @Test func whatIsWrittenAfterAnImportEndedIsLeftForTheNext() throws {
        var history = try begun()
        let ended = Date.now
        Thread.sleep(forTimeInterval: 0.02)
        try write("next", in: mirror)
        let answer1 = isNews(&history, endedAt: ended)
        #expect(answer1)
        let answer2 = isNews(&history)
        #expect(answer2)
        let answer3 = isNews(&history)
        #expect(!answer3)
    }

    @Test func everythingIsNewsUntilTheHistoryHasShownAnImport() throws {
        let unsigned = ModelContext(container)
        try write("older build", in: unsigned)
        try write("mine", in: own)
        var history = LibraryHistory()
        begin(&history)
        let answer1 = isNews(&history)
        #expect(answer1)
        let answer2 = isNews(&history)
        #expect(answer2)
        try write("1", in: mirror)
        let answer3 = isNews(&history)
        #expect(answer3)
        let answer4 = isNews(&history)
        #expect(!answer4)
    }

    @Test func everythingIsNewsWhereNothingHasBeenRead() throws {
        try write("1", in: mirror)
        var history = LibraryHistory()
        let answer1 = isNews(&history)
        #expect(answer1)
    }

    /// What is dated just before the rows were read may have landed just
    /// after, and is read once more.
    @Test func whatIsWrittenAsTheRowsAreReadIsNewsOnce() throws {
        try write("1", in: mirror)
        var history = LibraryHistory()
        history.begin()
        let answer1 = isNews(&history)
        #expect(answer1)
        let answer2 = isNews(&history)
        #expect(!answer2)
    }

    /// The clock set back since: nothing written now is dated after the rows.
    @Test func anImportIsNewsOnceTheClockIsSetBack() throws {
        try write("before", in: mirror)
        var history = LibraryHistory()
        history.begin(at: .now.addingTimeInterval(3600))
        let answer1 = isNews(&history)
        #expect(answer1)
    }
}
