import CloudKit
import CoreData
import Foundation
import OSLog
import SwiftData
import Synchronization
import UIKit

/// Where the reader's library is kept, and how it reaches their other devices.
///
/// A SwiftData store in Application Support, holding one row per record —
/// ``LibraryEntry``, ``LibraryEvent``, ``LibraryLottery``,
/// ``FollowingReadMark``, ``FollowedPerformer``, ``FollowArrangement``,
/// ``LibrarySettings`` and ``LibraryRecents``. With iCloud Sync on, SwiftData
/// mirrors it into the reader's private CloudKit database by itself, and
/// nothing here second-guesses what it does: a record another device wrote
/// lands as CloudKit settled it. The rows are cut so that is always the right
/// answer — see ``LibraryEntry``. Off, the same store is opened with no
/// CloudKit at all. The switch is per device, so turning it opens the store
/// again the other way (``setSyncing(_:)``), and ``EventStore`` reads every
/// row again off the new container (``onReopened``).
///
/// **Two devices can write two rows for one thing**, and nothing can stop
/// them: CloudKit has no unique constraint to refuse the second. So after
/// every import from iCloud, ``deduplicate(in:)`` keeps one and deletes the
/// rest — Apple's own answer to it — by a rule every device applies alike, so
/// they all keep the same one.
///
/// **A file that will not open is never written over.** The store is created
/// with the system's default protection, so before a device's first unlock it
/// will not open at all. The library is then kept in memory instead
/// (``isBlocked``), where the reader can go on using it, and ``reopen()``
/// tries the file again — folding whatever was written meanwhile into what
/// the file holds, by ``LibraryArchive``'s merge, once it opens.
@Observable
final class LibraryDatabase {
    static let containerID = "iCloud.moe.shawn.Eventrail"

    private static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "library")

    /// ``LibraryMembership`` is in it only so what the builds before
    /// ``LibraryEntry`` wrote can be read once and taken in.
    static let schema = Schema([LibraryEntry.self, LibraryEvent.self, LibraryLottery.self, LibraryPlanItem.self,
                                FollowingReadMark.self, FollowedPerformer.self, FollowArrangement.self,
                                LibrarySettings.self, LibraryRecents.self, LibraryMembership.self])

    /// How syncing stands, in terms the Settings row can state plainly.
    enum SyncStatus: Equatable, Sendable {
        case synced
        /// This build carries no CloudKit entitlement, or the container is not
        /// set up for it.
        case notConfigured
        /// No iCloud account on this device, so there is nowhere to sync to.
        case signedOut
        /// Signed in, but iCloud cannot be reached for the moment.
        case unavailable
        /// No connection. SwiftData sends what is waiting once there is one.
        case offline
        /// The reader's iCloud storage is full.
        case iCloudFull
        /// The iCloud account the library synced with signed out or was
        /// swapped for another, so syncing stopped — see
        /// ``checkAccount()``. Said while the switch is off, since it is why.
        case accountChanged
        /// The reader deleted Eventrail's data from iCloud (Settings › iCloud ›
        /// Manage Storage), so syncing stopped rather than send the library
        /// straight back. Said while the switch is off, like ``accountChanged``.
        case cloudDataDeleted
        case failed(String)

        /// Whether it passes by itself once iCloud can be reached again, so any
        /// setup, import or export that succeeds has shown it over.
        var isPassing: Bool { self == .offline || self == .unavailable }

        /// Whether an import from iCloud may still come while it stands: not
        /// where iCloud has said none will — no account on the device, none
        /// set up for this build, the account changed or its data deleted, or
        /// a failure.
        var mayStillImport: Bool {
            switch self {
            case .synced, .unavailable, .offline, .iCloudFull: true
            case .notConfigured, .signedOut, .accountChanged, .cloudDataDeleted, .failed: false
            }
        }
    }

    /// How the last setup, import and export each ended, and so how syncing
    /// stands.
    ///
    /// Kept apart because each answers for itself: an export that succeeds
    /// says nothing about the import that failed before it, and an import
    /// arriving from the other device says nothing about this one's changes
    /// that iCloud refused for want of space — which is how iCloud Full used
    /// to read as synced the moment the other device wrote anything.
    struct SyncOutcomes: Equatable {
        enum Kind: Hashable { case setup, `import`, export }

        private var failures: [Kind: SyncStatus] = [:]

        /// How syncing stands: what went wrong last, sending before fetching
        /// before setting up, or synced where nothing did.
        var status: SyncStatus {
            [.export, .import, .setup].lazy.compactMap { failures[$0] }.first ?? .synced
        }

        /// One setup, import or export has ended — failed with `failure`, or
        /// succeeded where that is nil.
        mutating func record(_ kind: Kind, failure: SyncStatus?) {
            if let failure {
                failures[kind] = failure
            } else {
                failures[kind] = nil
                failures = failures.filter { !$0.value.isPassing }
            }
        }
    }

    enum Location: Equatable {
        case file(URL)
        /// A store that lives and dies with this value — previews and tests.
        case memory
    }

    static var defaultLocation: Location {
        let directory = URL.applicationSupportDirectory.appending(path: "Eventrail", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return .file(directory.appending(path: "Library.store"))
    }

    /// The store, or one held in memory while the file will not open — see
    /// ``isBlocked``.
    private(set) var container: ModelContainer
    private(set) var syncStatus: SyncStatus?
    /// What ``syncStatus`` is worked out from while syncing — see
    /// ``SyncOutcomes``.
    @ObservationIgnored private var outcomes = SyncOutcomes()
    /// When this device last fetched from iCloud: the end of the last import
    /// that succeeded, kept across launches.
    ///
    /// Not an export. Every launch and every return to the app sends
    /// whatever is waiting, usually nothing, and a time that moved with those
    /// said "just now" on a device that had not heard from the other one in
    /// minutes. What the reader wants to know from it is whether this device
    /// has the other one's changes, and only an import answers that.
    private(set) var lastFetched: Date? = UserDefaults.standard.object(forKey: LibraryDatabase.lastFetchedKey) as? Date {
        didSet { UserDefaults.standard.set(lastFetched, forKey: Self.lastFetchedKey) }
    }
    /// Whether the store is open with CloudKit. Not the switch: with the
    /// switch on, the store is opened without CloudKit until the iCloud user
    /// has been checked (``checkAccount()``).
    private(set) var isSyncing = false
    /// Whether the file would not open, so ``container`` is held in memory.
    private(set) var isBlocked = false
    /// The container this one replaced, kept for a moment so a screen still
    /// drawing one of its rows is not left holding a row whose store has gone
    /// — and only for a moment, since a CloudKit container kept alive goes on
    /// mirroring the file the new one writes to (``replace(with:mirroring:)``).
    @ObservationIgnored private var retired: ModelContainer?
    /// Whether ``container`` and ``retired`` were opened with CloudKit. A
    /// retired one goes on mirroring the file until it is let go, and holds
    /// this process's claim on the file until then (``syncingFiles``).
    @ObservationIgnored private var containerMirrors = false
    @ObservationIgnored private var retiredMirrors = false
    /// Whether syncing was turned on again while the container it was turned
    /// off from was still being let go, and waits for that.
    @ObservationIgnored private var startsWhenLetGo = false

    /// Run once another device's changes have landed and been folded in.
    @ObservationIgnored var onRemoteChanges: (() -> Void)?
    /// The rows the store was last settled with, until the index is made from
    /// them — see ``takeRows()``.
    @ObservationIgnored private var settled: LibraryRows?
    /// What tells an import that brought something from one that did not —
    /// see ``takeImport()``.
    @ObservationIgnored private var history = LibraryHistory()
    /// The imports ended and not looked at yet, `fetched` when the last of
    /// them to succeed did — see ``importEnded(at:succeeded:)``.
    @ObservationIgnored private var owedImport: (since: ContinuousClock.Instant, end: Date, fetched: Date?)?
    @ObservationIgnored private var pendingImport: Task<Void, Never>?
    /// Whether the file was written since ``takeDeletions()`` last looked, by
    /// this app or by the mirror.
    @ObservationIgnored private let fileWrites = FileWrites()
    /// Run when iCloud stops the library syncing — the account changed, or
    /// the reader deleted its data there — to turn the switch off, which
    /// opens the store without CloudKit. Without it the store is simply
    /// opened that way.
    @ObservationIgnored var onSyncStopped: (() -> Void)?
    /// Run whenever the store has been opened again, on a new container —
    /// which can be a while after the switch is turned, since syncing starts
    /// only once the account has been checked.
    @ObservationIgnored var onReopened: (() -> Void)?

    @ObservationIgnored private let location: Location
    /// Whether the switch is on: the store is to be synced once the iCloud
    /// user is known to be the one it synced with.
    @ObservationIgnored private var wantsSyncing: Bool
    @ObservationIgnored private var retry: Task<Void, Never>?
    /// Whether iCloud has said the account changed and no check has had an
    /// answer since. A store already syncing goes on meanwhile, since the news
    /// comes without any change of user too and reopening costs a mirror held
    /// and let go, but it keeps asking until it is told: left at one failed
    /// check, the old library could go on mirroring under the new account.
    @ObservationIgnored private var accountCheckOwed = false
    @ObservationIgnored private var isReadingLegacyZone = false
    /// When the old zone was last asked — see ``legacyZonePatience``.
    @ObservationIgnored private var legacyZoneAsked: Date?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    /// Which iCloud user this device's library syncs with (the container's
    /// user record name), written the first time syncing finds one. Per
    /// device, like the switch, and cleared when the switch goes off.
    private static let accountKey = "iCloudSyncAccount"
    /// Where this device last read the old sync's zone up to — see
    /// ``LegacyCloudZone``. Cleared with the account, since it belongs to one.
    private static let legacyTokenKey = "iCloudLegacyZoneToken"
    /// How long a return to the app leaves the old zone unasked: a device still
    /// on an old build is heard from without a restart, and every return is
    /// not a request.
    nonisolated static let legacyZonePatience: TimeInterval = 15 * 60

    nonisolated static func legacyZoneIsDue(asked: Date?, at now: Date) -> Bool {
        asked.map { now.timeIntervalSince($0) >= legacyZonePatience } ?? true
    }

    /// Whether a check that could not tell is asked again: where syncing waits
    /// on it, and where iCloud said the account changed (``accountCheckOwed``).
    nonisolated static func asksAboutAccountAgain(isSyncing: Bool, owed: Bool) -> Bool {
        !isSyncing || owed
    }
    /// ``lastFetched``, per device. Cleared with the account, since it says
    /// when this device last heard from that account's iCloud.
    private static let lastFetchedKey = "iCloudLastFetched"

    init(at location: Location = LibraryDatabase.defaultLocation, syncing: Bool) {
        self.location = location
        wantsSyncing = syncing && location != .memory
        container = Self.memoryContainer()
        // Without CloudKit even with the switch on: the account may have
        // changed while the app was not running, and a store opened with
        // CloudKit starts sending before any check could answer.
        open()
        observeSyncEvents()
        if wantsSyncing { checkAccount() }
    }

    isolated deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        if containerMirrors || retiredMirrors { releaseFile() }
    }

    /// The context everything reads and writes through.
    var context: ModelContext { container.mainContext }

    /// Tries the file again after it would not open. Answers whether it is
    /// open now.
    @discardableResult
    func reopen() -> Bool {
        guard isBlocked else { return true }
        open()
        return !isBlocked
    }

    /// Turns syncing on or off. On, the store is opened with CloudKit once
    /// the account has been checked; off, at once without it.
    func setSyncing(_ syncing: Bool) {
        guard location != .memory, syncing != wantsSyncing else { return }
        wantsSyncing = syncing
        syncStatus = nil
        outcomes = SyncOutcomes()
        retry?.cancel()
        // Turned on, it is whichever account is signed in now that the reader
        // said yes to, so the record is written afresh.
        UserDefaults.standard.removeObject(forKey: Self.accountKey)
        UserDefaults.standard.removeObject(forKey: Self.legacyTokenKey)
        lastFetched = nil
        if syncing {
            checkAccount()
        } else {
            startsWhenLetGo = false
            guard isSyncing else { return }
            // The file stays claimed until the container that mirrored it is
            // let go (``replace(with:mirroring:)``), not until now.
            isSyncing = false
            open()
        }
    }

    /// Which files a database in this process is mirroring to CloudKit.
    private static var syncingFiles: Set<URL> = []

    private func releaseFile() {
        if case .file(let url) = location { Self.syncingFiles.remove(url) }
    }

    /// Asks again whether syncing can start, where the switch is on and the
    /// last check could not tell — offline, say. Syncing already, asks what is
    /// still owed: whether the account changed, and what a device still on an
    /// old build has written. Run on coming back to the app.
    func resumeSyncing() {
        guard wantsSyncing, syncStatus != .notConfigured else { return }
        guard isSyncing else {
            checkAccount()
            return
        }
        if accountCheckOwed { checkAccount() }
        if Self.legacyZoneIsDue(asked: legacyZoneAsked, at: .now) { readLegacyZone() }
    }

    /// Opens the store with CloudKit, now that the account is the one the
    /// reader said yes to.
    private func startSyncing() {
        guard wantsSyncing, !isSyncing, !isBlocked else { return }
        // Turned off and on again within ``retiredHold``: the container it
        // was turned off from mirrors the file until it is let go, and a
        // second mirror now would be refused — so this waits for it.
        if retiredMirrors {
            startsWhenLetGo = true
            return
        }
        // Core Data refuses a second CloudKit mirror of one file in a process,
        // and goes on retrying it.
        if case .file(let url) = location {
            guard Self.syncingFiles.insert(url).inserted else {
                Self.log.fault("The library is already syncing in this process; not mirroring it twice.")
                return
            }
        }
        isSyncing = true
        syncStatus = nil
        outcomes = SyncOutcomes()
        open()
        if isSyncing { readLegacyZone() }
    }

    /// Merges in what the sync before SwiftData left in iCloud, or what a
    /// device still on it has written there since — see ``LegacyCloudZone``.
    private func readLegacyZone() {
        guard !isReadingLegacyZone else { return }
        isReadingLegacyZone = true
        legacyZoneAsked = .now
        Task {
            defer { isReadingLegacyZone = false }
            let defaults = UserDefaults.standard
            let token = defaults.data(forKey: Self.legacyTokenKey).flatMap {
                try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0)
            }
            let database = CKContainer(identifier: Self.containerID).privateCloudDatabase
            do {
                guard let (legacy, next) = try await LegacyCloudZone.changes(in: database, since: token),
                      isSyncing
                else { return }
                if !legacy.holdsNothing {
                    let held = try Self.archive(in: context)
                    if try Self.apply(held.merging(legacy), to: context) {
                        try context.save()
                        Self.log.notice("Merged in what the old iCloud zone held.")
                        onRemoteChanges?()
                    }
                }
                if let next {
                    let saved = try NSKeyedArchiver.archivedData(withRootObject: next, requiringSecureCoding: true)
                    defaults.set(saved, forKey: Self.legacyTokenKey)
                }
            } catch {
                Self.log.error("The old iCloud zone could not be read: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func open() {
        forgetSettledRows()
        // What the old container holds and has not written, folded into the
        // new one below so a swap never drops an edit: all of it while the
        // file would not open, and otherwise whatever a failed save left.
        var meanwhile: LibraryArchive?
        if isBlocked {
            meanwhile = try? Self.archive(in: context)
        } else if context.hasChanges {
            do {
                try context.save()
            } catch {
                Self.log.error("Library could not be saved before reopening: \(error.localizedDescription, privacy: .public)")
                meanwhile = try? Self.archive(in: context)
            }
        }
        do {
            let opened = try Self.makeContainer(at: location, syncing: isSyncing)
            replace(with: opened, mirroring: isSyncing)
            isBlocked = false
        } catch where isSyncing {
            Self.log.error("Library could not be opened with CloudKit: \(error.localizedDescription, privacy: .public)")
            isSyncing = false
            releaseFile()
            if let opened = try? Self.makeContainer(at: location, syncing: false) {
                // Open without CloudKit: it was CloudKit that refused.
                syncStatus = .notConfigured
                replace(with: opened, mirroring: false)
                isBlocked = false
            } else {
                // Not open either way, so the file, not iCloud — one locked
                // before the first unlock, say. Said as not configured, it
                // would never be asked again this launch once the file opened
                // (``resumeSyncing()``).
                block()
            }
        } catch {
            Self.log.error("Library could not be opened: \(error.localizedDescription, privacy: .public)")
            block()
        }
        defer { onReopened?() }
        // Every row is about to be read, whatever an import had brought.
        pendingImport?.cancel()
        owedImport = nil
        guard !isBlocked else { return }
        history = LibraryHistory()
        history.begin()
        do {
            if let meanwhile, !meanwhile.holdsNothing {
                let held = try Self.archive(in: context)
                try Self.apply(held.merging(meanwhile), to: context)
                try context.save()
            }
            settled = try Self.settle(in: context)
            if try Self.pruneReads(in: context) {
                settled?.marks = try context.fetch(FetchDescriptor<FollowingReadMark>())
            }
        } catch {
            // Some of them may have been deleted since.
            forgetSettledRows()
            // A merge that would not save stays in the context, to be written
            // with the next edit.
            Self.log.error("Library could not be tidied: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Keeps the library in memory until the file will open. Only the first
    /// refusal swaps the container: a second leaves what the reader wrote
    /// meanwhile where it is.
    private func block() {
        guard !isBlocked else { return }
        isBlocked = true
        replace(with: Self.memoryContainer(), mirroring: false)
    }

    private func replace(with opened: ModelContainer, mirroring: Bool) {
        let outgoing = container
        // One still held from the last swap goes now.
        letGoOfRetired()
        retired = outgoing
        retiredMirrors = containerMirrors
        opened.mainContext.author = LibraryHistory.author
        container = opened
        containerMirrors = mirroring
        // Let go once the screens have drawn on the new one. The store keeps
        // its rows and the screens re-read it at once, but a container opened
        // with CloudKit and held after sync is turned off goes on importing
        // pushes and exporting whatever the new one writes to the same file —
        // so the off switch would not keep the library out of iCloud.
        Task { [weak self] in
            try? await Task.sleep(for: Self.retiredHold)
            guard let self, retired === outgoing else { return }
            letGoOfRetired()
        }
    }

    /// Drops the replaced container, and with a mirror its claim on the file
    /// — then starts syncing, if it was turned on again meanwhile.
    private func letGoOfRetired() {
        retired = nil
        guard retiredMirrors else { return }
        retiredMirrors = false
        if !containerMirrors { releaseFile() }
        guard startsWhenLetGo else { return }
        startsWhenLetGo = false
        // Not from here, which may be the middle of a swap.
        Task { [weak self] in self?.startSyncing() }
    }

    /// How long a replaced container is held: past the redraw that moves the
    /// screens onto the new one, and no longer.
    private static let retiredHold = Duration.seconds(1)

    private static func memoryContainer() -> ModelContainer {
        do {
            return try makeContainer(at: .memory, syncing: false)
        } catch {
            fatalError("A library held in memory could not be made: \(error)")
        }
    }

    private static func makeContainer(at location: Location, syncing: Bool) throws -> ModelContainer {
        let configuration: ModelConfiguration = switch location {
        case .memory:
            // Named afresh each time, so two stores in one test run are two.
            ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true,
                               cloudKitDatabase: .none)
        case .file(let url):
            // Always named explicitly: left alone, SwiftData picks `.automatic`
            // and syncs the moment the entitlement is there, switch or not.
            ModelConfiguration("Library", schema: schema, url: url,
                               cloudKitDatabase: syncing ? .private(containerID) : .none)
        }
        return try ModelContainer(for: schema, configurations: configuration)
    }

    // MARK: - Syncing

    /// Checks the iCloud user before the store is synced, and again whenever
    /// CloudKit says the account changed.
    ///
    /// A store synced with one person's iCloud holds that person's library;
    /// handed on to whoever signs in next it would be uploaded into their
    /// private database. So the store is opened with CloudKit only once the
    /// signed-in user is the one it first synced with — or, the first time,
    /// once there is a user to write down — and a sign-out or a different
    /// user turns the switch off, to wait for the reader to say yes to the new
    /// account. What the build before SwiftData did on the same news.
    ///
    /// Also says early what an import would only say by failing: no account,
    /// or one iCloud cannot reach.
    private func checkAccount() {
        Task {
            let container = CKContainer(identifier: Self.containerID)
            let status: CKAccountStatus
            do {
                status = try await container.accountStatus()
            } catch {
                // Said rather than left blank: the switch has just cleared the
                // status, and blank reads as syncing fine.
                couldNotCheck(error)
                return
            }
            guard wantsSyncing else { return }
            let syncedWith = UserDefaults.standard.string(forKey: Self.accountKey)
            switch status {
            case .available:
                let user: String
                do {
                    user = try await container.userRecordID().recordName
                } catch {
                    couldNotCheck(error)
                    return
                }
                guard wantsSyncing else { return }
                if let syncedWith, syncedWith != user {
                    accountCheckOwed = false
                    stopSyncing(.accountChanged)
                } else {
                    if syncedWith == nil { UserDefaults.standard.set(user, forKey: Self.accountKey) }
                    // What the check that could not tell said no longer stands.
                    if accountCheckOwed, isSyncing { syncStatus = nil }
                    accountCheckOwed = false
                    startSyncing()
                }
            case .noAccount:
                accountCheckOwed = false
                if syncedWith != nil { stopSyncing(.accountChanged) } else { syncStatus = .signedOut }
            case .temporarilyUnavailable, .couldNotDetermine:
                // Asked again, as a check that could not get through is:
                // left at that, syncing waited for the app to come back.
                syncStatus = .unavailable
                retryInAMinute()
            case .restricted:
                syncStatus = .unavailable
            @unknown default:
                syncStatus = .unavailable
            }
        }
    }

    /// The account could not be checked. A store already syncing goes on, and
    /// asks again only where iCloud said the account changed
    /// (``accountCheckOwed``); one waiting to start stays unsynced — nothing is
    /// sent to a user nobody has named. Each asks again in a minute, and on
    /// coming back to the app.
    private func couldNotCheck(_ error: any Error) {
        guard wantsSyncing else { return }
        syncStatus = Self.status(for: error)
        retryInAMinute()
    }

    /// Asks about the account again in a minute, unless the store is already
    /// syncing with nothing owed (``asksAboutAccountAgain(isSyncing:owed:)``).
    private func retryInAMinute() {
        guard Self.asksAboutAccountAgain(isSyncing: isSyncing, owed: accountCheckOwed) else { return }
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled, let self else { return }
            self.resumeSyncing()
        }
    }

    /// Turns syncing off because iCloud said to, and says why until the reader
    /// turns it on again.
    private func stopSyncing(_ reason: SyncStatus) {
        Self.log.notice("Syncing stopped: \(String(describing: reason), privacy: .public)")
        if let onSyncStopped { onSyncStopped() } else { setSyncing(false) }
        // After the switch, which clears the status on its way down.
        syncStatus = reason
    }

    private func observeSyncEvents() {
        // Told on the thread that wrote, and only noted there: brought to the
        // main actor first, it could come after the write it is to stop.
        observers.append(NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange, object: nil, queue: nil
        ) { [fileWrites] _ in fileWrites.note() })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event
            else { return }
            let kind: SyncOutcomes.Kind = switch event.type {
            case .import: .import
            case .export: .export
            default: .setup
            }
            let succeeded = event.succeeded
            let error = event.error
            guard let ended = event.endDate else { return }
            MainActor.assumeIsolated {
                self?.finished(kind, at: ended, succeeded: succeeded, error: error)
            }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: .CKAccountChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.wantsSyncing else { return }
                self.accountCheckOwed = true
                self.checkAccount()
            }
        })
    }

    /// An import or an export has ended. What an import brought is read a
    /// moment later, and only then is it said to have come.
    private func finished(_ kind: SyncOutcomes.Kind, at date: Date, succeeded: Bool, error: (any Error)?) {
        guard isSyncing else { return }
        let failure = succeeded ? nil : Self.status(for: error)
        guard failure != .cloudDataDeleted else {
            // Left syncing, SwiftData would make the zone again and send the
            // whole library back into it, undoing what the reader just did.
            return stopSyncing(.cloudDataDeleted)
        }
        outcomes.record(kind, failure: failure)
        guard kind == .import else {
            syncStatus = outcomes.status
            return
        }
        importEnded(at: date, succeeded: succeeded)
    }

    /// Reads what an import brought once no other has ended for
    /// ``importPause``, so several in a row are read as one — a library
    /// arriving on a new device comes in dozens. Never put off past
    /// ``importPatience``, and not at all in the background, where the app may
    /// be stopped before the pause is over.
    ///
    /// Not private only for the tests, which no import reaches.
    func importEnded(at date: Date, succeeded: Bool) {
        let now = ContinuousClock.now
        let since = owedImport?.since ?? now
        owedImport = (since, max(owedImport?.end ?? date, date), succeeded ? date : owedImport?.fetched)
        pendingImport?.cancel()
        let pause = min(Self.importPause, Self.importPatience - (now - since))
        guard pause > .zero, UIApplication.shared.applicationState != .background else { return takeImport() }
        pendingImport = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            self?.takeImport()
        }
    }

    private static let importPause: Duration = .milliseconds(300)
    private static let importPatience: Duration = .seconds(2)

    /// What landed is taken as it landed: the only things done to it are
    /// taking in what an older build left there and folding two rows for one
    /// thing into one (``settle(in:)``). Then the screens and the calendar are
    /// told. An import that brought nothing changes neither
    /// (``LibraryHistory``); a failed one may have landed part of what it
    /// read, and is looked at like any other.
    ///
    /// **How it went is said last, once the rows are read**: on either word
    /// the app reads the linked account by itself
    /// (``EventStore/refreshAccountIfStale()``), and told before, it found no
    /// account yet on a device set up afresh, or added back what another
    /// device had taken out.
    ///
    /// Asked for too before anything is written (``EventStore``): what landed
    /// may have put another row in the place of one the store still holds, and
    /// what is written to that one goes nowhere.
    func takeImport() {
        guard let owed = owedImport else { return }
        owedImport = nil
        pendingImport?.cancel()
        if history.hasNews(ofImportEndedAt: owed.end, in: context) { readAgain() }
        if let fetched = owed.fetched { lastFetched = fetched }
        // Where nothing syncs there is nothing to say: only a test gets here.
        if isSyncing { syncStatus = outcomes.status }
    }

    /// ``takeImport()``, and the rows read again too where an import still
    /// going on has taken one out: that is known here only as it ends, and an
    /// edit made meanwhile went to the row already gone.
    ///
    /// **Only as an edit begins**, with no row in hand yet: the mirror writes
    /// on a thread of its own, so this can find something between any two
    /// lines, and a row held from before it would be the one gone.
    func takeDeletions() {
        takeImport()
        if fileWrites.take(), history.hasLostRows(in: context) { readAgain() }
    }

    private func readAgain() {
        do {
            settled = try Self.settle(in: context)
        } catch {
            Self.log.error("Library could not be folded after an import: \(error.localizedDescription, privacy: .public)")
            // Read again after the next, whatever that one brings.
            history = LibraryHistory()
        }
        onRemoteChanges?()
        settled = nil
    }

    static func status(for error: (any Error)?) -> SyncStatus {
        guard let error else { return .failed(String(localized: "iCloud did not say why")) }
        let ckError = error as? CKError
        // Usually one record's answer inside a partial failure, not the whole.
        let partial = ckError?.partialErrorsByItemID?.values.compactMap { ($0 as? CKError)?.code } ?? []
        if ckError?.code == .userDeletedZone || partial.contains(.userDeletedZone) { return .cloudDataDeleted }
        // A partial failure is read by what went wrong inside it — iCloud full
        // or offline, as a batch of exports says it — rather than said raw.
        // The records only turned away with the one that failed say nothing.
        let code = ckError?.code == .partialFailure
            ? partial.first { $0 != .batchRequestFailed } ?? ckError?.code
            : ckError?.code
        switch code {
        case .notAuthenticated: return .signedOut
        case .quotaExceeded: return .iCloudFull
        case .networkUnavailable, .networkFailure: return .offline
        case .serviceUnavailable, .requestRateLimited, .zoneBusy, .accountTemporarilyUnavailable:
            return .unavailable
        default: return .failed(error.localizedDescription)
        }
    }

    // MARK: - Tidying

    /// What is done to the store every time it opens and after every import
    /// from iCloud: what an older build left is taken in where nothing answers
    /// for it yet (``adoptLegacyRecords(in:)``), then two rows for one thing
    /// are folded into one (``deduplicate(in:)``). Answers with the rows it
    /// read, for the index made next — nil where a fold moved any of them.
    @discardableResult
    static func settle(in context: ModelContext) throws -> LibraryRows? {
        try adoptLegacyRecords(in: context)
        let rows = try LibraryRows(in: context)
        return try deduplicate(rows, in: context) ? nil : rows
    }

    /// Every row the store holds: those it was just settled with, or read
    /// now. Reading them is most of what an open or an import costs the main
    /// thread — a tenth of a second for nine hundred events — so each reads
    /// them once, not once to settle and again to index.
    func takeRows() throws -> LibraryRows {
        defer { settled = nil }
        do {
            return try settled ?? LibraryRows(in: context)
        } catch {
            history = LibraryHistory()
            throw error
        }
    }

    /// Lets go of the rows the store was settled with, where something may
    /// have written to it since.
    func forgetSettledRows() { settled = nil }

    /// Keeps one row of every set about one thing, and deletes the rest.
    ///
    /// Which one is kept is up to each model's `isPreferred` — the entry the
    /// reader wrote last, the fullest copy of an event's page, the mark,
    /// follow or order written last — with the lower `uid` breaking a tie, so
    /// every device keeps the same row and none deletes the one another kept.
    ///
    /// Four kinds are folded rather than dropped. An entry kept takes from the
    /// others every part they gave later (``LibraryEntry/absorb(_:)``): each
    /// was written by a device that had not seen the other's, so the one
    /// written last is not the reader's word on the parts it never gave — an
    /// import that added an event before the entry holding its note had
    /// arrived would otherwise have deleted the note on every device. A
    /// performer kept takes a star given later
    /// (``FollowedPerformer/absorb(_:)``). And the settings and the recents, two
    /// rows of which are ordinary, are folded field by field
    /// (``LibrarySettings/absorb(_:)``, ``LibraryRecents/absorb(_:)``).
    @discardableResult
    static func deduplicate(in context: ModelContext) throws -> Bool {
        try deduplicate(LibraryRows(in: context), in: context)
    }

    private static func deduplicate(_ rows: LibraryRows, in context: ModelContext) throws -> Bool {
        var changed = keepOne(of: rows.entries, by: \.eventID, preferring: LibraryEntry.isPreferred,
                              folding: { $0.absorb($1) }, in: context)
        changed = keepOne(of: rows.events, by: \.eventID,
                          preferring: LibraryEvent.isPreferred, in: context) || changed
        changed = keepOne(of: rows.lotteries, by: LotteryKey.init,
                          preferring: LibraryLottery.isPreferred, in: context) || changed
        changed = keepOne(of: rows.plan, by: PlanKey.init,
                          preferring: LibraryPlanItem.isPreferred, in: context) || changed
        changed = keepOne(of: rows.marks, by: \.eventID,
                          preferring: FollowingReadMark.isPreferred, in: context) || changed
        changed = keepOne(of: rows.performers, by: \.actorID,
                          preferring: FollowedPerformer.isPreferred,
                          folding: { $0.absorb($1) }, in: context) || changed
        // Of these there is one row for the whole library.
        changed = keepOne(of: rows.arrangements, by: { _ in true },
                          preferring: FollowArrangement.isPreferred, in: context) || changed
        changed = keepOne(of: rows.settings, by: { _ in true },
                          preferring: LibrarySettings.isPreferred,
                          folding: { $0.absorb($1) }, in: context) || changed
        changed = keepOne(of: rows.recents, by: { _ in true },
                          preferring: LibraryRecents.isPreferred,
                          folding: { $0.absorb($1) }, in: context) || changed
        if changed { try context.save() }
        return changed
    }

    private static func keepOne<Row: PersistentModel, Key: Hashable>(
        of rows: [Row], by key: (Row) -> Key, preferring: (Row, Row) -> Bool,
        folding fold: ((_ kept: Row, _ extra: Row) -> Void)? = nil, in context: ModelContext
    ) -> Bool {
        var changed = false
        for group in Dictionary(grouping: rows, by: key).values where group.count > 1 {
            let sorted = group.sorted(by: preferring)
            for extra in sorted.dropFirst() {
                fold?(sorted[0], extra)
                context.delete(extra)
                changed = true
            }
        }
        return changed
    }

    /// The row every screen and every write should use for each thing — the
    /// one ``deduplicate(in:)`` will keep, so nothing written between an
    /// import and its fold lands on a row about to go.
    nonisolated static func index<Row, Key: Hashable>(
        _ rows: [Row], by key: (Row) -> Key, preferring: (Row, Row) -> Bool
    ) -> [Key: Row] {
        Dictionary(rows.map { (key($0), $0) }, uniquingKeysWith: { preferring($0, $1) ? $0 : $1 })
    }

    // MARK: - Lotteries

    /// What two rows for one lottery round share: the event and the round.
    nonisolated struct LotteryKey: Hashable {
        let eventID: String
        let entryID: String

        init(_ row: LibraryLottery) {
            eventID = row.eventID
            entryID = row.entryID
        }
    }

    /// Every event's lottery rows, by event and then by round — the row
    /// ``deduplicate(in:)`` will keep for each round.
    nonisolated static func lotteryIndex(_ rows: [LibraryLottery]) -> [String: [String: LibraryLottery]] {
        Dictionary(grouping: rows, by: \.eventID).mapValues { rows in
            index(rows, by: \.entryID, preferring: LibraryLottery.isPreferred)
        }
    }

    /// The passes (``LibraryLottery/sharedEventID``), by each event they are
    /// for and then by round: what every one of those events reads in its
    /// record beside its own rows (``tracking(of:rows:plan:shared:)``). A row
    /// this build cannot read is no event's, so it is never taken for a
    /// round taken out of one.
    nonisolated static func sharedIndex(_ lotteries: [String: [String: LibraryLottery]]) -> [String: [String: LibraryLottery]] {
        var index: [String: [String: LibraryLottery]] = [:]
        for (id, row) in lotteries[LibraryLottery.sharedEventID] ?? [:] {
            guard let round = row.lottery else { continue }
            for show in Set(round.shows) { index[show, default: [:]][id] = row }
        }
        return index
    }

    /// The rounds an event's rows hold, in the order the reader wrote them —
    /// nil where it has no row yet, taken-out rounds included, and its list
    /// is still the one its entry kept.
    nonisolated static func lotteries(in rows: [String: LibraryLottery]?) -> [LotteryEntry]? {
        guard let rows, !rows.isEmpty else { return nil }
        return rows.values
            .sorted { ($0.position, $0.entryID) < ($1.position, $1.entryID) }
            .compactMap(\.lottery)
    }

    /// What the reader wrote on an event: its entry's answers, with the
    /// rounds its rows hold — or, where it has none yet, the list the entry
    /// kept before rows — then the rounds of several events it is one of
    /// (`shared`, from ``sharedIndex(_:)``), and the plan its own rows hold.
    /// Each round read on `eventID` (``LotteryEntry/readOn``), so a choice
    /// won for another of its shows is no ticket here.
    nonisolated static func tracking(of entry: LibraryEntry?, rows: [String: LibraryLottery]?,
                         plan: [String: LibraryPlanItem]? = nil,
                         shared: [String: LibraryLottery]? = nil, on eventID: String? = nil) -> Tracking {
        let lotteries = lotteries(in: rows)
        var record = entry?.tracking(lotteries: lotteries) ?? Tracking(lotteries: lotteries ?? [])
        if let passes = self.lotteries(in: shared) { record.lotteries += passes }
        if let eventID {
            for index in record.lotteries.indices { record.lotteries[index].readOn = eventID }
        }
        record.reminders = EventReminder.inOrder(planItems(EventReminder.self, in: plan))
        record.queueTickets = QueueTicket.inOrder(planItems(QueueTicket.self, in: plan))
        record.setLists = SetList.inOrder(planItems(SetList.self, in: plan))
        record.goodsNotices = GoodsNotice.inOrder(planItems(GoodsNotice.self, in: plan))
        return record
    }

    /// When the newest of an event's lottery rows was written, if it has any
    /// — its passes' (`shared`) among them.
    nonisolated static func lotteriesChanged(in rows: [String: LibraryLottery]?,
                                 shared: [String: LibraryLottery]? = nil) -> Date? {
        ((rows?.values.map(\.modified) ?? []) + (shared?.values.map(\.modified) ?? [])).max()
    }

    /// Writes `lotteries` as an event's rounds, dated `when`: its own to its
    /// rows (``writeLotteries``), and its passes to theirs, which are no one
    /// event's (``LibraryLottery/sharedEventID``) — one row whichever event
    /// they are written from. A pass the event read in its record
    /// (`shared[eventID]`) and no longer lists is taken out, for every event
    /// it was for: a removal that leaves a pass to the events still kept
    /// lists it (``EventStore``). A pass's own rows are dated as the rounds
    /// of one event are, and `shared` is read again where any moved.
    ///
    /// A round moved from one to the other — an event's round given a second
    /// event, or a pass left with one — is taken out of the rows it was in
    /// and written to the others, its id kept. Answers whether anything moved.
    @discardableResult
    static func writeRounds(_ lotteries: [LotteryEntry], for eventID: String,
                            rows: inout [String: [String: LibraryLottery]],
                            shared: inout [String: [String: LibraryLottery]],
                            entry: LibraryEntry?, dated when: Date, redating: Bool = false,
                            clearing: Bool = false, in context: ModelContext) -> Bool {
        var changed = writeLotteries(lotteries.filter { !$0.spansShows }, for: eventID, rows: &rows, entry: entry,
                                     dated: when, redating: redating, clearing: clearing, in: context)
        let passes = lotteries.filter(\.spansShows)
        let held = shared[eventID] ?? [:]
        guard !passes.isEmpty || !held.isEmpty else { return changed }
        var passRows = rows[LibraryLottery.sharedEventID] ?? [:]
        var moved = false
        for pass in passes {
            let id = pass.id.uuidString
            let target: LibraryLottery
            if let row = passRows[id] {
                target = row
            } else {
                target = LibraryLottery(eventID: LibraryLottery.sharedEventID, entryID: id)
                context.insert(target)
                passRows[id] = target
            }
            if target.write(pass, at: 0, dated: when) {
                moved = true
            } else if redating, when.toTheMillisecond > target.modified.toTheMillisecond {
                target.modified = when.toTheMillisecond
                moved = true
            }
        }
        let wanted = Set(passes.map(\.id.uuidString))
        for (id, target) in held where !wanted.contains(id) {
            moved = target.write(nil, at: target.position, dated: when) || moved
        }
        rows[LibraryLottery.sharedEventID] = passRows
        if moved {
            shared = sharedIndex(rows)
            changed = true
        }
        return changed
    }

    /// Writes `lotteries` as an event's rows, dated `when`, touching only the
    /// rounds that move — a round added is a row inserted, a round changed or
    /// moved the row rewritten, and a round taken out the row marked removed.
    /// Answers whether anything moved.
    ///
    /// The first change to an event whose list is still the one its entry
    /// kept writes the whole list into rows: a round left as it was is dated
    /// when the entry last changed rather than now, so a device moving its
    /// copy across cannot outrank a round another device has since changed
    /// or taken out; one already taken out of the list is a removed row, so
    /// the old list is never read again.
    ///
    /// A round this build cannot read (``LibraryLottery/holdsUnreadableRound``)
    /// is missing from every list it is handed, and is left as it is rather
    /// than taken out: written by a later build, it is the reader's on every
    /// device that can read it. Only `clearing` takes it out too — a removal
    /// of the event, or Delete All, which empty the whole record.
    ///
    /// `redating` dates again a round left as it was, where `when` is later
    /// than its row says — what a restore raising its answers as of now asks
    /// (``apply(_:to:)``). Not saved; the caller saves.
    @discardableResult
    static func writeLotteries(_ lotteries: [LotteryEntry], for eventID: String,
                               rows: inout [String: [String: LibraryLottery]], entry: LibraryEntry?,
                               dated when: Date, redating: Bool = false, clearing: Bool = false,
                               in context: ModelContext) -> Bool {
        var held = rows[eventID] ?? [:]
        var changed = false
        func row(for id: String) -> LibraryLottery {
            if let row = held[id] { return row }
            let row = LibraryLottery(eventID: eventID, entryID: id)
            context.insert(row)
            held[id] = row
            return row
        }
        let wanted = Set(lotteries.map(\.id.uuidString))
        if held.isEmpty, let entry {
            // Moved across from the entry's own list, in one go.
            let kept = entry.tracking.lotteries
            let keptDate = entry.changed(.tracking)
            for lottery in kept where !wanted.contains(lottery.id.uuidString) {
                row(for: lottery.id.uuidString).write(nil, at: 0, dated: when)
                changed = true
            }
            for (position, lottery) in lotteries.enumerated() {
                let unchanged = kept.contains(lottery)
                row(for: lottery.id.uuidString).write(lottery, at: position, dated: unchanged ? keptDate : when)
                changed = true
            }
        } else {
            // A round keeps its place wherever the list still runs past it in
            // order, and only one out of order — or new — takes the next
            // after the one before it. Counted afresh from its index, every
            // round after one taken out moved up a place, and was written
            // again, though the reader never touched it: a result given to it
            // on another device meanwhile could lose to the copy written here.
            var last = -1
            for lottery in lotteries {
                let position: Int
                if let existing = held[lottery.id.uuidString], !existing.isRemoved, existing.position > last {
                    position = existing.position
                } else {
                    position = last + 1
                }
                last = position
                let target = row(for: lottery.id.uuidString)
                if target.write(lottery, at: position, dated: when) {
                    changed = true
                } else if redating, when.toTheMillisecond > target.modified.toTheMillisecond {
                    target.modified = when.toTheMillisecond
                    changed = true
                }
            }
            for (id, target) in held where !wanted.contains(id) && (clearing || !target.holdsUnreadableRound) {
                changed = target.write(nil, at: target.position, dated: when) || changed
            }
        }
        rows[eventID] = held
        return changed
    }

    // MARK: - The plan

    /// What two rows for one item share: the event and the item.
    nonisolated struct PlanKey: Hashable {
        let eventID: String
        let itemID: String

        init(_ row: LibraryPlanItem) {
            eventID = row.eventID
            itemID = row.itemID
        }
    }

    /// Every event's plan rows, by event and then by item — the row
    /// ``deduplicate(in:)`` will keep for each.
    nonisolated static func planIndex(_ rows: [LibraryPlanItem]) -> [String: [String: LibraryPlanItem]] {
        Dictionary(grouping: rows, by: \.eventID).mapValues { rows in
            index(rows, by: \.itemID, preferring: LibraryPlanItem.isPreferred)
        }
    }

    /// The items of one kind an event's rows hold, in no order.
    nonisolated static func planItems<Item: PlanItem>(_ type: Item.Type, in rows: [String: LibraryPlanItem]?) -> [Item] {
        rows?.values.compactMap { $0.item(as: type) } ?? []
    }

    /// When the newest row of one kind was written, if the event has any.
    nonisolated static func planChanged<Item: PlanItem>(_ type: Item.Type, in rows: [String: LibraryPlanItem]?) -> Date? {
        rows?.values.filter { $0.kind == Item.rowKind }.map(\.modified).max()
    }

    /// Writes `items` as an event's rows of their kind, dated `when`, touching
    /// only those that move — an item added is a row inserted, one changed the
    /// row rewritten, and one taken out the row marked removed. Answers
    /// whether anything moved.
    ///
    /// An item this build cannot read is missing from every list it is handed,
    /// and is left as it is rather than taken out: written by a later build,
    /// it is the reader's on every device that can read it. Only
    /// ``clearPlan(for:rows:dated:)`` takes it out.
    ///
    /// `redating` dates again an item left as it was, where `when` is later
    /// than its row says — what a restore asks (``apply(_:to:)``). Not saved;
    /// the caller saves.
    @discardableResult
    static func writePlan<Item: PlanItem>(_ items: [Item], for eventID: String,
                                          rows: inout [String: [String: LibraryPlanItem]],
                                          dated when: Date, redating: Bool = false,
                                          in context: ModelContext) -> Bool {
        var held = rows[eventID] ?? [:]
        var changed = false
        for item in items {
            let id = item.id.uuidString
            let target: LibraryPlanItem
            if let row = held[id] {
                target = row
            } else {
                target = LibraryPlanItem(eventID: eventID, itemID: id, kind: Item.rowKind)
                context.insert(target)
                held[id] = target
            }
            if target.write(item, dated: when) {
                changed = true
            } else if redating, when.toTheMillisecond > target.modified.toTheMillisecond {
                target.modified = when.toTheMillisecond
                changed = true
            }
        }
        let wanted = Set(items.map(\.id.uuidString))
        for (id, target) in held where !wanted.contains(id) && target.item(as: Item.self) != nil {
            changed = target.write(Item?.none, dated: when) || changed
        }
        rows[eventID] = held
        return changed
    }

    /// Takes out every row of an event's plan, of whatever kind and whether
    /// this build can read it or not — a removal of the event, or Delete All,
    /// which empty the whole record. Not saved; the caller saves.
    @discardableResult
    static func clearPlan(for eventID: String, rows: [String: [String: LibraryPlanItem]],
                          dated when: Date) -> Bool {
        guard let held = rows[eventID] else { return false }
        var changed = false
        for target in held.values {
            changed = target.write(EventReminder?.none, dated: when) || changed
        }
        return changed
    }

    /// Deletes the Following reads of events that have been — the tab no
    /// longer lists them, and nothing will read them again. By the event
    /// rather than by the stamp, so every device drops the same marks; a few
    /// days' grace covers a device whose clock or zone disagrees with the
    /// hall's.
    @discardableResult
    static func pruneReads(in context: ModelContext, asOf now: Date = .now) throws -> Bool {
        let over = now.addingTimeInterval(-3 * 24 * 60 * 60)
        let gone = try context.fetch(FetchDescriptor<FollowingReadMark>(predicate: #Predicate { $0.day <= over }))
        guard !gone.isEmpty else { return false }
        for mark in gone { context.delete(mark) }
        try context.save()
        return true
    }

    /// Takes what the builds before ``LibraryEntry`` kept — whether an event
    /// was in the library (in a ``LibraryMembership``, or on the event's own
    /// row before that), the heart and the tracking record on the row, and
    /// the Following read on the row before ``FollowingReadMark`` — into the
    /// records this build keeps, wherever there is none yet.
    ///
    /// Run every time the store opens and after every import, not once per
    /// device: what an older build left in iCloud reaches a device reinstalled
    /// or newly set up only after the store has first opened, empty. Never
    /// over an entry or a mark already there — those are this build's answers
    /// — so after the first run it usually finds nothing to do. Each device
    /// takes in its own copy, so the entries two of them make for one event
    /// meet in ``deduplicate(in:)``.
    @discardableResult
    static func adoptLegacyRecords(in context: ModelContext) throws -> Bool {
        // Asked of the file for the rows an older build wrote, which on a
        // library begun since is none: this runs at every open and every
        // import from iCloud, on the main actor, and reading every event to
        // find that out was most of what either cost.
        let written = try context.fetch(FetchDescriptor<LibraryEvent>(predicate: #Predicate {
            $0.inLibraryChanged != nil || $0.favoriteChanged != nil || $0.trackingChanged != nil || $0.readChanged != nil
        }))
        let decided = try context.fetch(FetchDescriptor<LibraryMembership>(predicate: #Predicate { $0.changed != nil }))
        guard !written.isEmpty || !decided.isEmpty else { return false }
        let entries = Set(try context.fetch(FetchDescriptor<LibraryEntry>()).map(\.eventID))
        let marks = Set(try context.fetch(FetchDescriptor<FollowingReadMark>()).map(\.eventID))
        // Only rows something here does not already answer for.
        let rows = written.filter { row in
            (!entries.contains(row.eventID)
                && (row.inLibraryChanged != nil || row.favoriteChanged != nil || row.trackingChanged != nil))
                || (!marks.contains(row.eventID) && row.readChanged != nil)
        }
        let memberships = decided.compactMap { membership in
            membership.changed.flatMap { changed -> LibraryArchive? in
                guard !entries.contains(membership.eventID) else { return nil }
                var slice = LibraryArchive()
                slice.membership[membership.eventID] = Stamped(membership.inLibrary, at: changed)
                return slice
            }
        }
        guard !rows.isEmpty || !memberships.isEmpty else { return false }
        // Folded in one pass: a merge per row copies the whole archive.
        let legacy = LibraryArchive().merging(records: rows.map(\.legacyRecords) + memberships)
        // No facts: those are on the rows already, and every row written here
        // would be sent again for nothing. An entry takes its copy of the
        // event from its row (``apply(_:to:)``).
        var adopted = LibraryArchive()
        for id in Set(legacy.membership.keys).union(legacy.favorites.keys).union(legacy.tracking.keys)
        where !entries.contains(id) {
            // A removal with nothing else on it needs no entry, and
            // ``apply(_:to:)`` makes none — so taken in, it was found
            // unanswered again on every open and every import, for good.
            guard legacy.membership[id]?.value == true || legacy.favorites[id]?.value == true
                    || legacy.tracking[id].map({ !$0.value.isEmpty }) == true
            else { continue }
            adopted.membership[id] = legacy.membership[id]
            adopted.favorites[id] = legacy.favorites[id]
            adopted.tracking[id] = legacy.tracking[id]
        }
        adopted.followingReads = legacy.followingReads?.filter { !marks.contains($0.key) }
        // Nor the reads of events that have been, which would only be deleted
        // again by ``pruneReads(in:asOf:)``.
        adopted = adopted.pruned()
        guard !adopted.membership.isEmpty || !adopted.favorites.isEmpty || !adopted.tracking.isEmpty
                || !(adopted.followingReads ?? [:]).isEmpty
        else { return false }
        try apply(adopted, to: context)
        try context.save()
        log.notice("Took what an older build kept into \(adopted.membership.count) entries.")
        return true
    }

    // MARK: - The library as one archive

    /// ``archive(in:)`` in a context of its own, off the main actor: what the
    /// file holds, so an edit not yet saved is not in it.
    @concurrent nonisolated static func archive(of container: ModelContainer) async throws -> LibraryArchive {
        try archive(in: ModelContext(container))
    }

    /// The whole store as one archive — for a backup, a restore, and the
    /// files and zones older builds left, all of which are settled by
    /// ``LibraryArchive``'s rules. Each of an entry's three records carries
    /// its own part's date (``LibraryEntry/changed(_:)``).
    nonisolated static func archive(in context: ModelContext) throws -> LibraryArchive {
        var archive = LibraryArchive()
        let held = LibraryIndex(try LibraryRows(in: context))
        for (id, row) in held.rows {
            if let facts = row.facts { archive.events[id] = facts }
        }
        for (id, entry) in held.entries {
            archive.membership[id] = Stamped(entry.inLibrary, at: entry.changed(.inLibrary))
            archive.favorites[id] = Stamped(entry.isFavorite, at: entry.changed(.favorite))
            // A pass in the record of every event it is for, as each reads
            // it: written back, it is one row again (``writeRounds``).
            archive.tracking[id] = stampedTracking(of: entry, rows: held.lotteries[id], plan: held.plans[id],
                                                   shared: held.shared[id], on: id)
            if archive.events[id] == nil { archive.events[id] = entry.kept }
        }
        archive.followingReads = held.marks.compactMapValues(\.read)
        archive.follows = Dictionary(uniqueKeysWithValues: held.performers.compactMap { id, row in
            row.follow.map { (String(id), $0) }
        })
        archive.followedPerformers = Dictionary(uniqueKeysWithValues: held.performers.compactMap { id, row in
            row.profile.map { (String(id), $0) }
        })
        archive.stars = Dictionary(uniqueKeysWithValues: held.performers.compactMap { id, row in
            row.star.map { (String(id), $0) }
        })
        archive.followOrder = held.arrangement?.order
        let recents = Recents(held.recents, settings: held.settings)
        archive.recentSearches = recents.searches
        archive.lastRefreshed = recents.lastRefreshed
        archive.lastImported = recents.lastImported
        if let settings = held.settings {
            if settings.saleRoundsChanged != .distantPast { archive.saleRounds = settings.rounds }
            if settings.performerGroupsChanged != .distantPast { archive.performerGroups = settings.groups }
            archive.eventernoteAccount = settings.eventernoteAccount
            archive.eventernoteProfile = recents.profile
        }
        return archive.pruned()
    }

    /// An event's record as an archive carries it: dated as its entry dates
    /// its tracking, each list kept in rows as its newest row — the record as
    /// new as the newest of them, the other answers dated older within it. A
    /// kind of the plan with no row says nothing (``Tracking/unsaid``): no
    /// reminder here is not another device's reminder taken out, and a removal
    /// is a row of its own.
    nonisolated static func stampedTracking(of entry: LibraryEntry, rows: [String: LibraryLottery]?,
                                plan: [String: LibraryPlanItem]? = nil,
                                shared: [String: LibraryLottery]? = nil,
                                on eventID: String? = nil) -> Stamped<Tracking> {
        var record = tracking(of: entry, rows: rows, plan: plan, shared: shared, on: eventID)
        let part = entry.changed(.tracking).toTheMillisecond
        var listed: [Tracking.Field: Date] = [:]
        listed[.lotteries] = lotteriesChanged(in: rows, shared: shared)?.toTheMillisecond
        listed[.reminders] = planChanged(EventReminder.self, in: plan)?.toTheMillisecond ?? Tracking.unsaid
        listed[.queueTickets] = planChanged(QueueTicket.self, in: plan)?.toTheMillisecond ?? Tracking.unsaid
        listed[.setLists] = planChanged(SetList.self, in: plan)?.toTheMillisecond ?? Tracking.unsaid
        listed[.goodsNotices] = planChanged(GoodsNotice.self, in: plan)?.toTheMillisecond ?? Tracking.unsaid
        let newest = listed.values.reduce(part, max)
        for field in Tracking.Field.allCases {
            let written = listed[field] ?? part
            if written != newest { record.edits[field] = written }
        }
        return Stamped(record, at: newest)
    }

    /// One kind of an event's plan as an archive gives it, over what its rows
    /// hold: written where the list moved, and dated again where it raises an
    /// unchanged list past what its rows say, as a restore does.
    private static func applyPlan<Item: PlanItem & Hashable>(
        _ list: [Item], heldAs held: [Item], dated when: Date, for id: String,
        rows: inout [String: [String: LibraryPlanItem]], in context: ModelContext
    ) -> Bool {
        let newest = planChanged(Item.self, in: rows[id])?.toTheMillisecond
        let raises = when.toTheMillisecond > (newest ?? .distantPast)
        guard Set(list) != Set(held) || (raises && newest != nil) else { return false }
        return writePlan(list, for: id, rows: &rows, dated: when, redating: raises, in: context)
    }

    /// Writes what `archive` holds into the rows, touching only those whose
    /// answer, or the date of it, moves. Additive: a row the archive says
    /// nothing about is left alone, since every caller hands in the library
    /// merged with what it is taking in — a restore adds, it never erases.
    ///
    /// Each part of an entry written here takes its own record's date, and
    /// the entry the newest of them, so what a restore raises as of now
    /// outranks every device's older copy.
    ///
    /// Not saved; the caller saves.
    @discardableResult
    static func apply(_ archive: LibraryArchive, to context: ModelContext) throws -> Bool {
        let index = LibraryIndex(try LibraryRows(in: context))
        let entries = index.entries, marks = index.marks, performers = index.performers
        var rows = index.rows, lotteries = index.lotteries, shared = index.shared, plans = index.plans
        var changed = false

        for (id, event) in archive.events where rows[id]?.facts != event {
            let row = rows[id] ?? LibraryEvent(eventID: id)
            if rows[id] == nil {
                context.insert(row)
                rows[id] = row
            }
            row.write(event)
            changed = true
        }

        let ids = Set(archive.membership.keys).union(archive.favorites.keys).union(archive.tracking.keys)
        for id in ids.sorted() {
            let held = entries[id]
            // Only what the archive holds is taken: an answer it has no record
            // of stays as this device has it.
            var heldAnswers = held?.answers ?? LibraryEntry.Answers()
            heldAnswers.tracking = tracking(of: held, rows: lotteries[id], plan: plans[id], shared: shared[id],
                                            on: id)
            var answers = heldAnswers
            if let membership = archive.membership[id] { answers.inLibrary = membership.value }
            if let favorite = archive.favorites[id] { answers.isFavorite = favorite.value }
            if let tracking = archive.tracking[id] {
                answers.tracking = tracking.value
                answers.tracking.edits = [:]
                // The lotteries are rows of their own, dated as the archive
                // dates the list — and dated again where it raises an
                // unchanged list past what its rows say, as a restore does.
                // Only there: the store's own archive dates each list by its
                // newest row, and merged back as it stands it would carry
                // every older round up to that date and send it again.
                let listed = answers.tracking.lotteries
                let listedDate = tracking.value.edits[.lotteries] ?? tracking.modified
                let raises = listedDate.toTheMillisecond
                    > (lotteriesChanged(in: lotteries[id], shared: shared[id])?.toTheMillisecond ?? .distantPast)
                if listed != heldAnswers.tracking.lotteries
                    || (raises && (lotteries[id] != nil || shared[id] != nil)) {
                    changed = writeRounds(listed, for: id, rows: &lotteries, shared: &shared, entry: held,
                                          dated: listedDate, redating: raises, in: context) || changed
                }
                // The plan the same way, each kind dated as the archive dates
                // its list, and left as it stands where the archive says
                // nothing of it: what an older build left is applied with no
                // merge when the plan's rows land before the entry's.
                func takePlan<Item: PlanItem & Hashable>(_ list: WritableKeyPath<Tracking, [Item]>, _ field: Tracking.Field) {
                    let held = heldAnswers.tracking[keyPath: list]
                    guard tracking.value.says(field) else {
                        answers.tracking[keyPath: list] = held
                        return
                    }
                    changed = applyPlan(answers.tracking[keyPath: list], heldAs: held,
                                        dated: tracking.value.edits[field] ?? tracking.modified,
                                        for: id, rows: &plans, in: context) || changed
                }
                takePlan(\.reminders, .reminders)
                takePlan(\.queueTickets, .queueTickets)
                takePlan(\.setLists, .setLists)
                takePlan(\.goodsNotices, .goodsNotices)
                // An event's own round order, where the archive says it: one
                // an older build wrote says nothing of it.
                if !tracking.value.says(.saleOrder) {
                    answers.tracking.saleOrder = heldAnswers.tracking.saleOrder
                }
            }
            // Whether there is anything to say, the lotteries included; the
            // entry's own parts are settled with them set aside.
            let saysNothing = answers.isEmpty
            for list in Tracking.Field.lists { answers.tracking.take(list, from: heldAnswers.tracking) }
            // The entry's tracking is dated by its own answers, not by the
            // list beside it: dated by a newer list, it would outrank another
            // device's newer note in the fold (``LibraryEntry/absorb(_:)``).
            let answered = archive.tracking[id].map { record in
                [Tracking.Field.seat, .seatClass, .cost, .note, .saleOrder]
                    .filter(record.value.says)
                    .map { record.value.edits[$0] ?? record.modified }.max() ?? record.modified
            }
            let records: [LibraryEntry.Part: Date?] = [.inLibrary: archive.membership[id]?.modified,
                                                       .favorite: archive.favorites[id]?.modified,
                                                       .tracking: answered]
            // A new entry is dated by every record the archive holds for it —
            // a removal is an answer too — and one already here by the parts
            // that move, and by those that stay but were given again later
            // than this entry says. The date is what a second entry for the
            // event is settled against (``LibraryEntry/absorb(_:)``): left at
            // the older one, a copy given in between would outrank the answer
            // the archive just carried in.
            let moved = Set(answers.parts(differingFrom: heldAnswers))
            let dates = records.compactMapValues { $0 }.filter { part, when in
                guard let held else { return true }
                return moved.contains(part) || when.toTheMillisecond > held.changed(part).toTheMillisecond
            }
            // An event nobody said anything about needs no entry to say so.
            guard held == nil ? !saysNothing : !dates.isEmpty else { continue }
            let entry = held ?? LibraryEntry(eventID: id)
            if held == nil { context.insert(entry) }
            entry.give(answers, dated: dates)
            let written = dates.values.max() ?? .now
            // Never older than it was, or another device's older copy would
            // outrank it in the fold.
            entry.modified = max(entry.modified, written.toTheMillisecond)
            if let event = rows[id]?.facts ?? archive.events[id] { entry.kept = event }
            changed = true
        }

        for (id, read) in archive.followingReads ?? [:] where marks[id]?.read != read {
            let mark = marks[id] ?? FollowingReadMark(eventID: id)
            if marks[id] == nil { context.insert(mark) }
            mark.read = read
            changed = true
        }

        for (key, follow) in archive.follows ?? [:] {
            guard let actorID = Int(key) else {
                log.error("A follow under \(key, privacy: .public) is no actor id; left out.")
                continue
            }
            let profile = archive.followedPerformers?[key]
            let row = performers[actorID]
            // Only a star given later: an archive from before them says
            // nothing of one.
            let star = archive.stars?[key].flatMap { theirs in
                theirs.modified > (row?.starChanged ?? .distantPast) ? theirs : nil
            }
            guard row?.follow != follow || (profile != nil && row?.profile != profile) || star != nil
            else { continue }
            let written = row ?? FollowedPerformer(actorID: actorID)
            if row == nil { context.insert(written) }
            written.follow = follow
            if let profile { written.profile = profile } else if !follow.value { written.profile = nil }
            if let star { written.star = star }
            changed = true
        }

        // Only an order given later, as a star is.
        if let order = archive.followOrder,
           order.modified > (index.arrangement?.changed ?? .distantPast) {
            let arrangement = index.arrangement ?? FollowArrangement()
            if index.arrangement == nil { context.insert(arrangement) }
            arrangement.order = order
            changed = true
        }

        let held = index.settings
        // The rounds only where the archive's are newer: an archive from
        // before them says nothing of them, and goes over a list it never
        // knew of only by being written later.
        let rounds = archive.saleRounds.flatMap { theirs in
            theirs.modified > (held?.saleRoundsChanged ?? .distantPast) ? theirs : nil
        }
        // The groups the same way, for the same reason.
        let groups = archive.performerGroups.flatMap { theirs in
            theirs.modified > (held?.performerGroupsChanged ?? .distantPast) ? theirs : nil
        }
        let linksAccount = archive.eventernoteAccount != nil
            && held?.eventernoteAccount != archive.eventernoteAccount
        var settings = held
        if linksAccount || rounds != nil || groups != nil {
            let written = held ?? LibrarySettings()
            if held == nil { context.insert(written) }
            if let rounds { written.rounds = rounds }
            if let groups { written.groups = groups }
            if linksAccount {
                if written.account != archive.eventernoteAccount?.value {
                    written.lastRefreshed = nil
                    written.lastImported = nil
                }
                written.eventernoteAccount = archive.eventernoteAccount
                written.eventernoteProfile = archive.eventernoteProfile
            }
            settings = written
            changed = true
        }

        // Only what the archive has later, each by itself — and of the
        // account, once the one the archive links is linked.
        let recents = Recents(index.recents, settings: settings)
        let searches = archive.recentSearches.modified > recents.searches.modified ? archive.recentSearches : nil
        let handle = settings?.account
        let isRead = handle != nil && handle == archive.eventernoteAccount?.value
        let profile = isRead && recents.profile != archive.eventernoteProfile ? archive.eventernoteProfile : nil
        let refreshed = isRead ? archive.lastRefreshed.flatMap { $0 > (recents.lastRefreshed ?? .distantPast) ? $0 : nil } : nil
        let imported = isRead ? archive.lastImported.flatMap { $0 > (recents.lastImported ?? .distantPast) ? $0 : nil } : nil
        if searches != nil || profile != nil || refreshed != nil || imported != nil {
            let row = index.recents ?? LibraryRecents()
            if index.recents == nil { context.insert(row) }
            if let searches { row.searches = searches }
            if let handle, profile != nil || refreshed != nil || imported != nil {
                row.turn(to: handle)
                if let profile { row.profile = profile }
                if let refreshed { row.lastRefreshed = refreshed }
                if let imported { row.lastImported = imported }
            }
            changed = true
        }
        return changed
    }

    // MARK: - The library file this replaced

    /// Folds what the JSON library file still holds into the store, and moves
    /// the file aside once the store has it.
    ///
    /// Run every launch: the first time it moves the whole library in; after
    /// that there is no file, and it only folds back a copy an older build set
    /// aside unread (``LibraryFile/load()``). A merge rather than a copy, so a
    /// store that already holds records — synced in from another device —
    /// keeps whichever copy of each is newer.
    ///
    /// Answers what the read found, or nil while the file will not open.
    @discardableResult
    func moveIn(from file: LibraryFile) -> LibraryFile.Contents? {
        guard !isBlocked else { return nil }
        let contents = file.load()
        if !contents.archive.holdsNothing {
            forgetSettledRows()
            do {
                let held = try Self.archive(in: context)
                try Self.apply(held.merging(contents.archive), to: context)
                try context.save()
            } catch {
                Self.log.error("Library file could not be moved in: \(error.localizedDescription, privacy: .public)")
                return contents
            }
            Self.log.notice("Moved the library file into the store.")
        }
        if !contents.isBlocked { file.retire() }
        file.discard(contents.recoveredCopies)
        Self.discardSyncEngineMemory()
        return contents
    }

    /// What the CloudKit sync this replaced kept between launches, which
    /// nothing reads any more.
    private static func discardSyncEngineMemory() {
        let url = URL.applicationSupportDirectory.appending(path: "Eventrail/cloudkit.json")
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// Whether the library's file has been written, noted on whichever thread
/// wrote it.
private nonisolated final class FileWrites: Sendable {
    private let isNoted = Atomic(false)

    func note() { isNoted.store(true, ordering: .releasing) }

    /// Whether it has been since this was last asked.
    func take() -> Bool { isNoted.exchange(false, ordering: .acquiringAndReleasing) }
}

/// Every row of the library, each kind read once.
nonisolated struct LibraryRows {
    let events: [LibraryEvent]
    let entries: [LibraryEntry]
    let lotteries: [LibraryLottery]
    let plan: [LibraryPlanItem]
    var marks: [FollowingReadMark]
    let performers: [FollowedPerformer]
    let arrangements: [FollowArrangement]
    let settings: [LibrarySettings]
    let recents: [LibraryRecents]

    init(in context: ModelContext) throws {
        events = try context.fetch(FetchDescriptor())
        entries = try context.fetch(FetchDescriptor())
        lotteries = try context.fetch(FetchDescriptor())
        plan = try context.fetch(FetchDescriptor())
        marks = try context.fetch(FetchDescriptor())
        performers = try context.fetch(FetchDescriptor())
        arrangements = try context.fetch(FetchDescriptor())
        settings = try context.fetch(FetchDescriptor())
        recents = try context.fetch(FetchDescriptor())
    }
}

/// The row every screen and every write should use for each thing, by what it
/// is about — the one ``LibraryDatabase/deduplicate(in:)`` keeps.
nonisolated struct LibraryIndex {
    var rows: [Event.ID: LibraryEvent] = [:]
    var entries: [Event.ID: LibraryEntry] = [:]
    /// By event and then by round.
    var lotteries: [Event.ID: [String: LibraryLottery]] = [:]
    /// The passes, by each event they are for and then by round.
    var shared: [Event.ID: [String: LibraryLottery]] = [:]
    /// By event and then by item.
    var plans: [Event.ID: [String: LibraryPlanItem]] = [:]
    var marks: [Event.ID: FollowingReadMark] = [:]
    var performers: [Int: FollowedPerformer] = [:]
    var arrangement: FollowArrangement?
    var settings: LibrarySettings?
    var recents: LibraryRecents?

    init() {}

    init(_ held: LibraryRows) {
        rows = LibraryDatabase.index(held.events, by: \.eventID, preferring: LibraryEvent.isPreferred)
        entries = LibraryDatabase.index(held.entries, by: \.eventID, preferring: LibraryEntry.isPreferred)
        lotteries = LibraryDatabase.lotteryIndex(held.lotteries)
        shared = LibraryDatabase.sharedIndex(lotteries)
        plans = LibraryDatabase.planIndex(held.plan)
        marks = LibraryDatabase.index(held.marks, by: \.eventID, preferring: FollowingReadMark.isPreferred)
        performers = LibraryDatabase.index(held.performers, by: \.actorID, preferring: FollowedPerformer.isPreferred)
        arrangement = held.arrangements.sorted(by: FollowArrangement.isPreferred).first
        settings = held.settings.sorted(by: LibrarySettings.isPreferred).first
        recents = held.recents.sorted(by: LibraryRecents.isPreferred).first
    }
}
