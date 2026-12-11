import Foundation
import Testing
@testable import Eventrail

struct SummaryEditsTests {
    // MARK: - The diff

    @Test func theSameLinesAreNoEdit() {
        #expect(SummaryEdits(from: "A\nB", to: "A\nB") == nil)
        // Spaces trailing a line, and blank lines, are the markup's.
        #expect(SummaryEdits(from: "A  \nB", to: "A\n\nB\n") == nil)
        #expect(SummaryEdits(from: "", to: "") == nil)
    }

    @Test func aLineRewrittenIsTakenOutThenPutIn() throws {
        let edits = try #require(SummaryEdits(from: "【料金】\n9,900円\n※未就学児入場不可",
                                              to: "【料金】\n11,000円\n※未就学児入場不可"))
        #expect(edits.lines.map(\.kind) == [.kept, .removed, .added, .kept])
        #expect(edits.lines.map(\.text) == ["【料金】", "9,900円", "11,000円", "※未就学児入場不可"])
        #expect(edits.added == 1)
        #expect(edits.removed == 1)
    }

    @Test func aLineRewrittenInPartMarksWhatChanged() throws {
        let edits = try #require(SummaryEdits(from: "開場 17:00 / 開演 18:00", to: "開場 17:30 / 開演 18:30"))
        let removed = try #require(edits.lines.first { $0.kind == .removed })
        let added = try #require(edits.lines.first { $0.kind == .added })
        // "00" → "30" in each time: the figures alone, not the line.
        #expect(removed.marked.allSatisfy { $0.count <= 2 })
        #expect(added.marked.allSatisfy { $0.count <= 2 })
        #expect(added.marked.count == 2)
        let characters = Array(added.text)
        #expect(added.marked.map { String(characters[$0]) }.allSatisfy { $0.contains("3") })
    }

    @Test func aLineReplacedWholeIsNotMarkedWithin() throws {
        let edits = try #require(SummaryEdits(from: "一般発売未定", to: "Zepp Haneda にて開催"))
        #expect(edits.lines.allSatisfy { $0.marked.isEmpty })
    }

    @Test func aLineAddedStandsAmongTheKept() throws {
        let edits = try #require(SummaryEdits(from: "A\nB\nC", to: "A\nB\nNEW\nC"))
        #expect(edits.lines.map(\.kind) == [.kept, .kept, .added, .kept])
        #expect(edits.added == 1)
        #expect(edits.removed == 0)
    }

    @Test func aSummaryFirstWrittenIsEveryLinePutIn() throws {
        let edits = try #require(SummaryEdits(from: "", to: "A\nB"))
        #expect(edits.lines.map(\.kind) == [.added, .added])
    }

    @Test func nearbyOffsetsRunTogether() {
        #expect(SummaryEdits.runs(of: [1, 2, 3, 7]) == [1..<4, 7..<8])
        // One character between two runs is taken in with them.
        #expect(SummaryEdits.runs(of: [1, 3]) == [1..<4])
        #expect(SummaryEdits.runs(of: []) == [])
    }

    @Test func longRunsOfKeptLinesFoldAway() throws {
        let old = (1...20).map { "line \($0)" }
        var new = old
        new[9] = "line ten"
        let edits = try #require(SummaryEdits(from: old.joined(separator: "\n"), to: new.joined(separator: "\n")))
        let stretches = edits.stretches(context: 2)
        guard stretches.count == 3,
              case .folded(let before) = stretches[0],
              case .shown(let shown) = stretches[1],
              case .folded(let after) = stretches[2]
        else {
            Issue.record("Expected a fold, the change, a fold: \(stretches)")
            return
        }
        #expect(before.count == 7)
        #expect(shown.map(\.kind) == [.kept, .kept, .removed, .added, .kept, .kept])
        #expect(after.count == 8)
    }

    @Test func aFoldOfOneLineIsShown() throws {
        let edits = try #require(SummaryEdits(from: "A\nB\nC\nD", to: "A\nB\nC\nE"))
        let stretches = edits.stretches(context: 2)
        // A is one line past the context: shown rather than folded.
        #expect(stretches.count == 1)
    }

    // MARK: - Through the store

    private static let ahead = Date.now.addingTimeInterval(30 * 24 * 60 * 60)

    private func page(_ summary: String?) -> Event {
        Fixtures.event(date: Self.ahead, summary: summary, isDetailed: true,
                       detailFormat: Event.currentDetailFormat)
    }

    @MainActor private func store() -> EventStore {
        EventStore(database: LibraryDatabase(at: .memory, syncing: false), libraryFile: nil, calendar: nil,
                   venues: nil, pageReads: nil, readCopies: ReadCopies(persists: false))
    }

    @MainActor @Test func aSummarySeenOnceIsNoEdit() {
        let store = store()
        store.sawSummary(of: page("A"))
        #expect(store.summaryEdits(in: page("A")) == nil)
        // A copy that has not been read again says nothing either way.
        #expect(store.summaryEdits(in: page("B")) == nil)
    }

    @MainActor @Test func aSummaryRewrittenSinceItWasSeenSaysSo() throws {
        let store = store()
        store.sawSummary(of: page("A\nB"))
        store.sawSummary(of: page("A\nC"))
        let edits = try #require(store.summaryEdits(in: page("A\nC")))
        #expect(edits.was == "A\nB")
        #expect(edits.added == 1)
        // Seen again unchanged, it still says what changed until the app quits.
        store.sawSummary(of: page("A\nC"))
        #expect(store.summaryEdits(in: page("A\nC")) != nil)
    }

    @MainActor @Test func aListingRowIsNoSummarySeen() {
        let store = store()
        store.sawSummary(of: page("A"))
        // A row carries no 概要: it is not the page having none.
        store.sawSummary(of: Fixtures.event(date: Self.ahead))
        store.sawSummary(of: page("A"))
        #expect(store.summaryEdits(in: page("A")) == nil)
    }

    @MainActor @Test func aSummaryTakenOffThePageIsAnEdit() throws {
        let store = store()
        store.sawSummary(of: page("A"))
        store.sawSummary(of: page(nil))
        let edits = try #require(store.summaryEdits(in: page(nil)))
        #expect(edits.removed == 1)
    }
}
