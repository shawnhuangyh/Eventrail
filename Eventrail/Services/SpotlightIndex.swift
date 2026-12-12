import AppIntents
import CoreSpotlight
import CryptoKit
import Foundation
import Observation
import OSLog
import UniformTypeIdentifiers

/// Keeps Spotlight's copy of what can be found in the app: every event in the
/// library, ahead and past, and every followed performer's date it does not
/// hold (``EventEntity``); the performers followed (``PerformerEntity``); and
/// the halls the library is held at (``VenueEntity``). A result tapped opens
/// its sheet over whatever is up, as a Live Activity tapped does.
///
/// Public facts only, never the reader's record — see ``EventEntity``.
///
/// Written the way ``WidgetLink`` writes the widgets' copy: from ``RootView``,
/// a second after a write that can move what the index holds
/// (``EventStore/factsRevision``: not a note, a ticket or a read, which are
/// never in it) — and here after the Following dates change too, which no
/// write to the library marks — as the app opens and comes back, and only
/// where an item changed. Every item carries a fingerprint of what
/// it shows; what was written is kept in a file, and the index's own client
/// state is a digest of that file. So a launch that finds the index as it
/// left it writes nothing, and an index the system emptied — or a file the
/// system threw out of Caches — is written whole again.
///
/// Each device keeps its own: the index is the system's, on this device, and
/// follows the library as iCloud brings it here.
@MainActor
final class SpotlightIndex {
    static let shared = SpotlightIndex()

    private nonisolated static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "spotlight")

    /// Bumped where what an item is made of changes in a way its fingerprint
    /// cannot see — an identifier, a domain — so every device writes the
    /// index whole once.
    nonisolated private static let format = 1
    /// Every domain an item is written under — what a pass writing the index
    /// whole empties first.
    nonisolated fileprivate static let libraryDomain = "library"
    nonisolated fileprivate static let followingDomain = "following"
    nonisolated fileprivate static let performerDomain = "performers"
    nonisolated fileprivate static let venueDomain = "venues"
    nonisolated fileprivate static let domains = [libraryDomain, followingDomain, performerDomain, venueDomain]

    /// The index itself, written off the main actor — see ``SpotlightWriter``.
    private let writer = SpotlightWriter()
    /// What the index holds, by item, as fingerprints — read back from the
    /// file the first time, and nil while it is not known to be right.
    private var written: [String: String]?
    private var pending: Task<Void, Never>?
    private var running: Task<Void, Never>?
    /// Whether a change to the Following dates is being listened for — once
    /// at a time, since each is heard once.
    private var isWatching = false

    private init() {}

    /// Brings the index up to date a moment from now. A burst of edits reads
    /// the library once, after the last of them.
    func update(from store: EventStore, followed: FollowedDates) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            await write(from: store, followed: followed)
        }
    }

    /// One pass at a time: a pass making thumbnails can still be going when
    /// the next change comes.
    private func write(from store: EventStore, followed: FollowedDates) async {
        let previous = running
        let pass = Task { [weak self] in
            await previous?.value
            await self?.rewrite(from: store, followed: followed)
        }
        running = pass
        await pass.value
    }

    private func rewrite(from store: EventStore, followed: FollowedDates) async {
        watch(followed, store: store)
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let source = EntitySource(store: store, followed: followed)
        let before = await indexed()
        guard let pass = await Self.pass(over: source, against: before) else { return }
        do {
            try await writer.write(pass.changed, thumbnails: pass.thumbnails, deleting: pass.deletes,
                                   whole: before == nil, state: pass.state)
            written = pass.after
            await Self.save(pass.after)
        } catch {
            written = nil
            Self.log.error("Spotlight's copy could not be written: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// What has to be written for the index to hold what `source` makes, or
    /// nil where it already does.
    ///
    /// Off the main actor: a thousand items made, spelled out and hashed to
    /// find that one of them moved is three frames of a screen scrolling.
    @concurrent
    private nonisolated static func pass(over source: EntitySource, against before: [String: String]?) async -> SpotlightPass? {
        let entries = source.events().map(SpotlightEntry.event)
            + source.performers().map(SpotlightEntry.performer)
            + source.venues().map(SpotlightEntry.venue)
        let flyers = await ImageCache.shared.stored(entries.compactMap(\.flyer))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var after: [String: String] = [:]
        for entry in entries where after[entry.identifier] == nil {
            after[entry.identifier] = entry.fingerprint(hasFlyer: entry.flyer.map(flyers.contains) ?? false,
                                                        with: encoder)
        }
        let plan = SpotlightPlan(before: before ?? [:], after: after)
        if before != nil, plan.isEmpty { return nil }

        var changed: [SpotlightEntry] = []
        var flyered: [(id: String, flyer: URL)] = []
        var made: Set<String> = []
        for entry in entries where plan.writes.contains(entry.identifier) && made.insert(entry.identifier).inserted {
            changed.append(entry)
            if let flyer = entry.flyer, flyers.contains(flyer) { flyered.append((entry.identifier, flyer)) }
        }
        return SpotlightPass(after: after, changed: changed, thumbnails: await thumbnails(of: flyered),
                             deletes: plan.deletes, state: digest(of: after))
    }

    /// What the index holds, where the file and the index's client state agree
    /// on it, and nil where they do not — a first launch, an index the system
    /// emptied, a file thrown out of Caches.
    private func indexed() async -> [String: String]? {
        if let written { return written }
        guard let (stored, state) = await Self.load(), await writer.clientState() == state else { return nil }
        written = stored
        return stored
    }

    /// Writes again the next time the Following dates change: a pull, a
    /// listing read as the tab opens, a date that has ended, Clear Cache.
    private func watch(_ followed: FollowedDates, store: EventStore) {
        guard !isWatching else { return }
        isWatching = true
        withObservationTracking {
            _ = followed.dates
        } onChange: { [weak self, weak store, weak followed] in
            Task { @MainActor in
                guard let self else { return }
                self.isWatching = false
                guard let store, let followed else { return }
                self.update(from: store, followed: followed)
            }
        }
    }

    // MARK: - Opening a result

    /// What a result tapped in Spotlight opens, by the identifier its item was
    /// written under — nil for a performer no longer followed.
    static func opening(_ identifier: String, in store: EventStore) -> IntentOpen? {
        let parts = identifier.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case SpotlightEntry.eventKind:
            return .event(parts[1])
        case SpotlightEntry.performerKind:
            guard let id = Int(parts[1]), let profile = store.followedProfiles.first(where: { $0.id == id }) else {
                return nil
            }
            return .performer(profile)
        case SpotlightEntry.venueKind:
            return .venue(VenueEntity.hall(named: parts[1], in: store)?.link ?? .named(parts[1]))
        default:
            return nil
        }
    }

    // MARK: - The items

    /// The flyers held for these items, made small, a few at a time — one
    /// after another, a whole index's worth waited on each read and each
    /// encode in turn.
    private nonisolated static func thumbnails(of flyers: [(id: String, flyer: URL)]) async -> [String: Data] {
        await withTaskGroup(of: (String, Data?).self, returning: [String: Data].self) { group in
            var made: [String: Data] = [:]
            var waiting = flyers[...]
            var running = 0
            while !waiting.isEmpty || running > 0 {
                while running < 4, let item = waiting.popFirst() {
                    group.addTask {
                        guard let bytes = await ImageCache.shared.storedData(for: item.flyer) else { return (item.id, nil) }
                        return (item.id, await thumbnail(of: bytes))
                    }
                    running += 1
                }
                guard let (id, data) = await group.next() else { break }
                running -= 1
                made[id] = data
            }
            return made
        }
    }

    /// A flyer small enough to ride in the index: Spotlight draws it at the
    /// size of an app icon.
    @concurrent
    private nonisolated static func thumbnail(of bytes: Data) async -> Data? {
        Thumbnail.jpeg(of: bytes, side: 180, quality: 0.7)
    }

    // MARK: - What was written

    /// In Caches: losing it costs one pass writing the index whole.
    private nonisolated static let file = URL.cachesDirectory.appending(path: "Eventrail/Spotlight.json")

    /// What the file says was written, and the digest the index's client
    /// state is held against.
    @concurrent
    private nonisolated static func load() async -> (written: [String: String], state: Data)? {
        guard let data = try? Data(contentsOf: file),
              let written = try? JSONDecoder().decode([String: String].self, from: data)
        else { return nil }
        return (written, digest(of: written))
    }

    @concurrent
    private nonisolated static func save(_ written: [String: String]) async {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(written).write(to: file, options: .atomic)
        } catch {
            log.error("What Spotlight holds could not be written down: \(error.localizedDescription, privacy: .public)")
        }
    }

    nonisolated static func digest(of written: [String: String]) -> Data {
        var hash = SHA256()
        hash.update(data: Data("\(format)\n".utf8))
        for (identifier, fingerprint) in written.sorted(by: { $0.key < $1.key }) {
            hash.update(data: Data("\(identifier)\t\(fingerprint)\n".utf8))
        }
        return Data(hash.finalize())
    }
}

/// One pass's work, as ``SpotlightIndex/pass(over:against:)`` found it: what
/// the index will hold, by item, and what has to be written and taken out for
/// it to.
private nonisolated struct SpotlightPass: Sendable {
    let after: [String: String]
    let changed: [SpotlightEntry]
    let thumbnails: [String: Data]
    let deletes: [String]
    let state: Data
}

/// One item in the index, as plain values ``SpotlightWriter`` makes the
/// item from off the main actor.
private nonisolated enum SpotlightEntry: Sendable {
    case event(EventEntity)
    case performer(PerformerEntity)
    case venue(VenueEntity)

    static let eventKind = "event"
    static let performerKind = "performer"
    static let venueKind = "venue"

    /// The item's identifier — the kind, then the id — which is what a
    /// tapped result comes back with (``SpotlightIndex/opening(_:in:)``).
    var identifier: String {
        switch self {
        case .event(let event): "\(Self.eventKind)/\(event.id)"
        case .performer(let performer): "\(Self.performerKind)/\(performer.id)"
        case .venue(let venue): "\(Self.venueKind)/\(venue.id)"
        }
    }

    var flyer: URL? {
        if case .event(let event) = self { event.flyer } else { nil }
    }

    /// `encoder` sorts its keys, so the same item always spells the same.
    func fingerprint(hasFlyer: Bool, with encoder: JSONEncoder) -> String {
        let encoded: Data? = switch self {
        case .event(let event): try? encoder.encode(event)
        case .performer(let performer): try? encoder.encode(performer)
        case .venue(let venue): try? encoder.encode(venue)
        }
        return SpotlightPlan.fingerprint(of: (encoded ?? Data()) + [hasFlyer ? 1 : 0])
    }

    func item(thumbnail: Data?) -> CSSearchableItem {
        let item: CSSearchableItem
        switch self {
        case .event(let event):
            let set = event.attributeSet
            set.thumbnailData = thumbnail
            item = CSSearchableItem(uniqueIdentifier: identifier,
                                    domainIdentifier: event.isKept ? SpotlightIndex.libraryDomain : SpotlightIndex.followingDomain,
                                    attributeSet: set)
            // A date nobody kept goes once it is over, whether or not the
            // app runs again to take it out.
            item.expirationDate = event.expires ?? .distantFuture
            item.associateAppEntity(event)
        case .performer(let performer):
            item = CSSearchableItem(uniqueIdentifier: identifier, domainIdentifier: SpotlightIndex.performerDomain,
                                    attributeSet: performer.attributeSet)
            item.expirationDate = .distantFuture
            item.associateAppEntity(performer)
        case .venue(let venue):
            item = CSSearchableItem(uniqueIdentifier: identifier, domainIdentifier: SpotlightIndex.venueDomain,
                                    attributeSet: venue.attributeSet)
            item.expirationDate = .distantFuture
            item.associateAppEntity(venue)
        }
        return item
    }
}

/// The index, written off the main actor.
///
/// Its calls can take minutes to come back: in the Simulator the index's
/// delete-all once took six and a half, and work waiting on the main actor
/// waited with it — made from there, that is a screen that stops answering.
private actor SpotlightWriter {
    /// How many items go to the index at once: an event's carries its flyer,
    /// and nine hundred of them is too much for one message to the system.
    private static let chunk = 100

    private let index = CSSearchableIndex(name: "Eventrail")

    func clientState() async -> Data? {
        await withCheckedContinuation { continuation in
            index.fetchLastClientState { state, _ in continuation.resume(returning: state) }
        }
    }

    /// Writes the items `entries` make, takes out the items `deleting` names, and records
    /// `state` as what the index now holds. `whole` empties every domain this
    /// app writes first — by domain rather than with the index's delete-all,
    /// which took minutes where this takes moments — having first marked the
    /// state as matching nothing, so a pass cut short is redone whole rather
    /// than diffed against a file that no longer says what the index holds.
    func write(_ entries: [SpotlightEntry], thumbnails: [String: Data], deleting: [String], whole: Bool,
               state: Data) async throws {
        let items = entries.map { $0.item(thumbnail: thumbnails[$0.identifier]) }
        if whole {
            try await setClientState(Data())
            try await index.deleteSearchableItems(withDomainIdentifiers: SpotlightIndex.domains)
        }
        for start in stride(from: 0, to: items.count, by: Self.chunk) {
            try await index.indexSearchableItems(Array(items[start ..< min(start + Self.chunk, items.count)]))
        }
        if !deleting.isEmpty {
            try await index.deleteSearchableItems(withIdentifiers: deleting)
        }
        try await setClientState(state)
    }

    private func setClientState(_ state: Data) async throws {
        index.beginBatch()
        try await index.endBatch(withClientState: state)
    }
}

/// What one pass writes to Spotlight and takes out of it: every item whose
/// fingerprint changed or that is new, and every item that has gone.
nonisolated struct SpotlightPlan: Equatable {
    let writes: Set<String>
    let deletes: [String]

    init(before: [String: String], after: [String: String]) {
        writes = Set(after.compactMap { before[$0.key] == $0.value ? nil : $0.key })
        deletes = before.keys.filter { after[$0] == nil }.sorted()
    }

    var isEmpty: Bool { writes.isEmpty && deletes.isEmpty }

    static func fingerprint(of data: Data) -> String {
        SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}
