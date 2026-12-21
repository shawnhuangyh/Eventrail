import Foundation

/// Every version of each event's page this device has read — what an event's
/// Edit History lists (``EditHistory``).
///
/// Written where every read of a page lands (``EventStore/apply(_:asked:announcing:)``),
/// and only where the page says something the last read did not. A listing row
/// carries no 概要 and no times, so it is no version of the page.
///
/// Per device and never synced, as ``PageReads`` is: a version is dated by the
/// read that found it, and another device's reads are not this one's.
///
/// **In Application Support, and not reached by Clear Cache.** Eventernote
/// serves a page only as it stands, so a version lost is one nobody can read
/// again — unlike ``ReadCopies``, which costs only what the next change can
/// say.
///
/// A file to an event, each a ``KeptFile`` keyed by the moment of the read:
/// a 概要 runs to a few kilobytes, and one file for every event whose sheet
/// was ever opened would be written over whole at each. So one is read as its
/// event is first asked about, and a file that would not open has what was
/// read meanwhile folded in beside it, not laid over it.
@Observable
final class EditHistories {
    static let shared = EditHistories()

    /// How long a history nothing has been added to is kept: longer than an
    /// event is announced ahead of its day.
    private static let keep: TimeInterval = 400 * 24 * 60 * 60

    /// Nil in previews and tests that pass `persists: false`.
    @ObservationIgnored private let directory: URL?
    /// The histories asked for so far, an empty one where there is none.
    @ObservationIgnored private var held: [Event.ID: EditHistory] = [:]
    /// Kept once made: a removal and the write after it are in order only
    /// within one ``KeptFile``.
    @ObservationIgnored private var files: [Event.ID: KeptFile<Date, PageVersion>] = [:]
    /// Moved on as a version is added, for whatever drew from ``held``.
    private var revision = 0

    convenience init(persists: Bool = true) {
        self.init(directory: persists
            ? URL.applicationSupportDirectory.appending(path: "Eventrail/EditHistory", directoryHint: .isDirectory)
            : nil)
    }

    /// The histories in a folder anywhere, which is how the tests make one.
    init(directory: URL?) {
        self.directory = directory
        guard let directory else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let settled = Date.now.addingTimeInterval(-Self.keep)
        Task.detached(priority: .utility) { Self.prune(directory, before: settled) }
    }

    /// The versions of `id`'s page this device has read, or nil where it has
    /// read none since it began keeping them.
    func history(of id: Event.ID) -> EditHistory? {
        _ = revision
        let history = holding(id)
        return history.versions.isEmpty ? nil : history
    }

    /// Adds `event`, just read from its own page, where it says something new.
    func record(_ event: Event) {
        guard event.isFullyDetailed else { return }
        var history = holding(event.id)
        guard history.add(PageVersion(event, readAt: event.readAt ?? .now)) else { return }
        if let file = file(for: event.id) {
            var contents = Dictionary(history.versions.map { ($0.readAt, $0) }) { _, later in later }
            file.write(&contents)
            // The file would not open until now, and what it held is in too.
            if contents.count != history.versions.count { history = EditHistory(contents.values) }
        }
        held[event.id] = history
        revision += 1
    }

    /// Forgets every history — with Delete All.
    func clear() {
        held = held.mapValues { _ in EditHistory() }
        for file in files.values { file.remove() }
        if let directory {
            let opened = Set(files.keys.map(Self.name(for:)))
            for file in Self.contents(of: directory) where !opened.contains(file.lastPathComponent) {
                try? FileManager.default.removeItem(at: file)
            }
        }
        revision += 1
    }

    /// Waits until every version added so far is on disk.
    func settled() async {
        for file in files.values { await file.settled() }
    }

    private func holding(_ id: Event.ID) -> EditHistory {
        if let known = held[id] { return known }
        let history = EditHistory(file(for: id)?.read().values.map(\.self) ?? [])
        held[id] = history
        return history
    }

    /// Named by the event's id, which is a number in its page's path — and
    /// nothing kept for one that is not, which might name another folder.
    private func file(for id: Event.ID) -> KeptFile<Date, PageVersion>? {
        if let known = files[id] { return known }
        guard let directory, !id.isEmpty, id.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let file = KeptFile<Date, PageVersion>(url: directory.appending(path: Self.name(for: id)),
                                               formerKey: "editHistory", defaults: .standard)
        files[id] = file
        return file
    }

    private nonisolated static func name(for id: Event.ID) -> String { "\(id).json" }

    private nonisolated static func contents(of directory: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    }

    /// Drops the histories last added to before `settled`.
    private nonisolated static func prune(_ directory: URL, before settled: Date) {
        for file in contents(of: directory) {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified < settled { try? FileManager.default.removeItem(at: file) }
        }
    }
}
