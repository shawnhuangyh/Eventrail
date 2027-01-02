import Foundation
import OSLog
import SwiftData
import SwiftUI

/// Which slice of the library the Events tab shows.
enum LibraryFilter: String, CaseIterable, Identifiable, Hashable {
    case upcoming, past

    var id: Self { self }

    var label: LocalizedStringKey {
        switch self {
        case .upcoming: "Upcoming"
        case .past: "Past"
        }
    }

    /// This half of a list, in the order this half is read in: what is coming
    /// runs towards the reader, what has happened runs away from them.
    ///
    /// Lives on the filter rather than on the store because it is a fact about
    /// the two halves rather than about the library — a performer's listing is
    /// split the same way, and used to be split by a second copy of this.
    func rows(of events: some Sequence<Event>) -> [Event] {
        switch self {
        case .upcoming:
            events.filter(\.isUpcoming).sortedIndirectly { $0.sortDate < $1.sortDate }
        case .past:
            events.filter { !$0.isUpcoming }.sortedIndirectly { $0.sortDate > $1.sortDate }
        }
    }
}

/// How the Events tab breaks the list into sections.
///
/// By date means by month: the library reads as a run of months, and an
/// ungrouped list of everything was the same thing with its signposts taken
/// away. By performer is under the first name billed (`Event.artist`), named
/// Performer as Following's is (Shawn) — it was Artist.
enum Grouping: String, CaseIterable, Identifiable, Hashable {
    case date, performer

    var id: Self { self }

    var label: LocalizedStringKey {
        switch self {
        case .date: "Date"
        case .performer: "Performer"
        }
    }

    /// The glyph beside the option in the Sort menu at the foot of an event
    /// list.
    var symbol: String {
        switch self {
        case .date: "calendar"
        case .performer: "music.mic"
        }
    }
}

/// Which of Eventernote's three searches the Search tab is running.
enum SearchScope: String, CaseIterable, Identifiable, Hashable {
    case events, performers, venues

    var id: Self { self }

    var label: LocalizedStringKey {
        switch self {
        case .events: "Events"
        case .performers: "Performers"
        case .venues: "Venues"
        }
    }
}

/// One section of the Events list.
struct EventGroup: Identifiable {
    let id: String
    /// Imported names (artists) and formatted dates, so not a localizable key.
    let label: String
    let events: [Event]
    /// What the index down the list's edge prints for this section — set on
    /// the first section of each of its rows, nil on the rest and on a list
    /// with no index. See ``byPerformer(_:performer:)``.
    var indexLabel: String?

    /// A date-ordered run of events broken into the months it spans.
    ///
    /// The caller has already put the events in the order the reader will read
    /// them, so first appearance sets section order — which is what keeps the
    /// past running backwards and the future forwards without this having to
    /// know which it was handed.
    ///
    /// The library groups its months with it and so does the Following tab,
    /// which used to hold a second copy of the same loop, comment included.
    static func byMonth(_ events: [Event]) -> [EventGroup] {
        var order: [String] = []
        var buckets: [String: [Event]] = [:]
        var labels = MonthGroupLabels()
        for event in events {
            let key = labels.label(of: event)
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(event)
        }
        return order.map { EventGroup(id: $0, label: $0, events: buckets[$0] ?? []) }
    }

    /// Following's dates broken up by whom they are followed for — its Sort
    /// By Performer.
    ///
    /// Each date once, under `performer(event)`: the name its caption leads
    /// with, the first followed performer billed on it or the group they are
    /// billed beside (``FollowedDates/credited(on:among:groups:order:)``). Listed
    /// under each, a date shared by two would be two rows to pick and two
    /// sections adding up to more than the list holds. A date nobody followed
    /// is found on (none should be) stands under its own artist rather than
    /// dropping out.
    ///
    /// Within each, the order the dates came in, soonest first; the
    /// performers ``filedByName(_:order:)``, each by the reading the site
    /// prints beside the name where there is one.
    static func byPerformer(_ events: [Event], order: FollowOrder = .none,
                            performer: (Event) -> PerformerLink?) -> [EventGroup] {
        var names: [String: (name: String, reading: String?)] = [:]
        var buckets: [String: [Event]] = [:]
        for event in events {
            let key: String
            switch performer(event) {
            case .profile(let performer):
                key = "performer/\(performer.id)"
                names[key] = (performer.name, performer.reading)
            case .billed(let name):
                key = "billed/\(name)"
                names[key] = (name, nil)
            case nil:
                key = "artist/\(event.artist)"
                names[key] = (event.artist, nil)
            }
            buckets[key, default: []].append(event)
        }
        return filedByName(buckets.map { key, events in
            let (name, reading) = names[key] ?? ("", nil)
            return (EventGroup(id: key, label: name, events: events), reading)
        }, order: order)
    }

    /// Sections named for performers, put in the order Contacts files names
    /// in Japanese, as a prefecture's halls are (``VenueIndex``): under the
    /// kana row each is read from — by `reading` where one is given, else its
    /// label as the device reads it — then A–Z, then #, in reading order. So
    /// the index down the list's edge runs as the list does, its row set on
    /// the first section filed under it (`indexLabel`). My Events' and
    /// Following's Sort By Performer alike.
    ///
    /// The names `order` stars come before them all, in the same order among
    /// themselves, under a row of their own (``starredRow``). Names the reader
    /// arranged stand as they were put, with no index: its rows would run in
    /// no order.
    static func filedByName(_ groups: [(group: EventGroup, reading: String?)],
                            order: FollowOrder = .none) -> [EventGroup] {
        let names = groups.map { entry in
            entry.reading.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? entry.group.label
        }
        let filings = filings(of: names)
        let filed = zip(groups, names).map { entry, name in
            let filing = filings[name] ?? VenueIndex.Filing(label: VenueIndex.elsewhere, key: name)
            return (group: entry.group, filing: filing, isStarred: order.starred.contains(entry.group.label),
                    place: order.places.map { $0[entry.group.label] ?? .max } ?? 0,
                    row: VenueIndex.position(ofRow: filing.label))
        }
        .sorted { a, b in
            if a.isStarred != b.isStarred { return a.isStarred }
            if a.place != b.place { return a.place < b.place }
            if a.row != b.row { return a.row < b.row }
            // The id last, so two performers of one name keep their places.
            return VenueIndex.precedes(a.filing.key, b.filing.key)
                ?? ((a.group.label, a.group.id) < (b.group.label, b.group.id))
        }
        guard order.places == nil else { return filed.map(\.group) }
        var indexed: Set<String> = []
        return filed.map { entry in
            var group = entry.group
            let label = entry.isStarred ? starredRow : entry.filing.label
            if indexed.insert(label).inserted { group.indexLabel = label }
            return group
        }
    }

    /// What the index prints for the starred performers' sections.
    static let starredRow = "★"

    /// How each of `names` is filed (``VenueIndex/Reader/filings(of:)``),
    /// read once for each name and kept: a name led by kanji is read by the
    /// device's dictionary and written out in kana, and the list is filed
    /// again at every redraw while it is sorted by performer. A name is filed
    /// the same way however often it is asked.
    private static func filings(of names: [String]) -> [String: VenueIndex.Filing] {
        let unread = Array(Set(names.filter { filed[$0] == nil }))
        if !unread.isEmpty {
            for (name, filing) in zip(unread, reader.filings(of: unread)) { filed[name] = filing }
        }
        return filed
    }

    private static var filed: [String: VenueIndex.Filing] = [:]
    private static let reader = VenueIndex.Reader()
}

/// How Following's dates are put in order, under Sort By in its filter sheet:
/// soonest first by month, or under each followed performer. Not a
/// narrowing, so Reset leaves it; not remembered, as My Events' is not.
enum FollowingOrder: CaseIterable, Hashable {
    case date, performer

    var label: LocalizedStringKey {
        switch self {
        case .date: "Date"
        case .performer: "Performer"
        }
    }
}

/// Every write to the reader's library.
///
/// The library itself is ``LibraryDatabase``: one SwiftData row per record,
/// which SwiftData syncs when the reader has iCloud Sync on. This is where it
/// is written, and what the screens read it through. What the reader decides
/// about an event goes into its ``LibraryEntry`` and nowhere else, and only
/// when they decide it — a removal is `inLibrary` false rather than a deleted
/// row, and an import of their account adds what it still lists. What
/// Eventernote says about it goes into its ``LibraryEvent``, which any read
/// of its page may rewrite, and which never says whether the reader kept it.
@Observable
@MainActor
final class EventStore {
    private static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "library")

    /// Where the library is kept.
    let database: LibraryDatabase

    /// Every event's facts, by event id — how anything holding an event finds
    /// the freshest copy of it without a query of its own. Rebuilt whenever
    /// the rows may have changed underneath: a launch, another device's
    /// changes, a restore, the store opened again. Where two rows are about
    /// one event, it holds the one ``LibraryDatabase/deduplicate(in:)`` keeps.
    private var rows: [Event.ID: LibraryEvent] = [:]
    /// What the reader has said about each event, by event id, kept the same
    /// way.
    private var entries: [Event.ID: LibraryEntry] = [:]
    /// The lottery rounds the reader entered, by event id and then by round,
    /// kept the same way — see ``LibraryLottery``.
    private var lotteryRows: [Event.ID: [String: LibraryLottery]] = [:]
    /// The passes, by each event they are for and then by round — read from
    /// ``lotteryRows``' shared rows (``LibraryDatabase/sharedIndex(_:)``) and
    /// read again as one is written.
    private var sharedRows: [Event.ID: [String: LibraryLottery]] = [:]
    /// The reminders and queue tickets, by event id and then by item, kept the
    /// same way — see ``LibraryPlanItem``.
    private var planRows: [Event.ID: [String: LibraryPlanItem]] = [:]
    /// Every Following date's read, by event id, kept the same way.
    private var readMarks: [Event.ID: FollowingReadMark] = [:]
    /// The library by day, as ``upcoming(onDayOf:)`` last made it — by the
    /// day each hall prints, which no clock moves (``writtenDay(of:)``).
    @ObservationIgnored private var libraryByDay: (revision: Int, days: [CalendarDay: [Event]])?
    /// What ``unread(_:)`` last answered for each event — see there.
    @ObservationIgnored private var unreadAnswers: [Event.ID: (event: Event, read: FollowingRead?, answer: FollowingUnread?)] = [:]
    /// The copy each Updated date had been read as, for the dates the reader
    /// has read again since launch — see ``changesRead(in:)``.
    private var readBefore: [Event.ID: ListingCopy] = [:]
    /// The 概要 each event's sheet had shown before the one it shows now, for
    /// the events whose 概要 was found rewritten since launch — see
    /// ``summaryEdits(in:)``.
    private var summaryBefore: [Event.ID: String] = [:]
    /// What ``summaryEdits(in:)`` last worked out for each event, and from
    /// what: a sheet is drawn again every second on the event's day.
    @ObservationIgnored private var summaryAnswers: [Event.ID: (was: String, now: String, edits: SummaryEdits?)] = [:]
    private var performerRows: [Int: FollowedPerformer] = [:]
    private var arrangementRow: FollowArrangement?
    private var settingsRow: LibrarySettings?
    private var recentsRow: LibraryRecents?
    /// Moved by ``reindex()`` alone. **Whatever answers a screen straight from
    /// a row reads it** (``settings``, ``isInLibrary(_:)``): a row another
    /// device changed is the same object with other columns, so neither it nor
    /// the index it is put back in says anything has moved, and a screen that
    /// had read only the row went on showing what it used to say. Not
    /// ``revision``, which every write here moves — those the row says itself.
    private var landings = 0

    private var settings: LibrarySettings? {
        _ = landings
        return settingsRow
    }

    /// The searches, and what the last read of the account said.
    private var recents: Recents {
        _ = landings
        return Recents(recentsRow, settings: settingsRow)
    }

    /// The followed performers' actor ids as the reader arranged them, empty
    /// for no order of theirs.
    private var arranged: [PerformerProfile.ID] {
        _ = landings
        return arrangementRow?.actorIDs ?? []
    }

    private(set) var isRefreshing = false
    /// Why the last import stopped short, if it did. A failed import keeps the
    /// previous snapshot and the timestamp that goes with it.
    private(set) var refreshFailure: String?

    /// How syncing stands — see ``LibraryDatabase/SyncStatus``.
    var syncStatus: LibraryDatabase.SyncStatus? { database.syncStatus }
    var lastFetched: Date? { database.lastFetched }

    /// What a refresh is doing at this moment. Reading a nine-page history and
    /// re-reading nine hundred event pages take very different amounts of time,
    /// so the screen says which one it is waiting on rather than just spinning.
    private(set) var refreshStage: RefreshStage?
    /// What the last refresh imported from the linked account, kept only for as
    /// long as the screen shows it.
    private(set) var importSummary: ImportSummary?

    enum RefreshStage: Hashable {
        /// Paging the linked account's own list. `total` is 0 until the site
        /// has said how long the list is.
        case readingHistory(read: Int, total: Int)
        case reimporting(read: Int, total: Int)
    }

    /// What one import changed.
    ///
    /// Read and added are different numbers because the account lists events
    /// the library already holds: an import that read ninety and added none is
    /// a library already in step rather than an import that failed.
    ///
    /// A summary and a ``refreshFailure`` can both be set: a history that read
    /// six pages of nine still adopted those six.
    struct ImportSummary: Hashable {
        var read: Int
        var added: Int
        /// Performers newly followed from the account's own favourites, which
        /// come off the member page rather than out of the history.
        var followed: Int = 0
    }

    /// Whether this device mirrors the library to iCloud. A per-device choice,
    /// so it deliberately does not sync: turning sync off on a phone should not
    /// turn it off on the iPad.
    ///
    /// Off until the reader turns it on, like ``calendarSyncEnabled``. Copying
    /// what they have written into their iCloud is theirs to say yes to — the
    /// Welcome screen asks, and Settings carries the same row — and a switch
    /// found already on is not an answer anybody gave.
    var iCloudSyncEnabled: Bool {
        didSet {
            guard iCloudSyncEnabled != oldValue else { return }
            UserDefaults.standard.set(iCloudSyncEnabled, forKey: Self.syncPreferenceKey)
            // Written out first: the store is about to be opened again the
            // other way, and the rows held here belong to the old container.
            // The rows are read again as it opens (``LibraryDatabase/onReopened``).
            saveNow()
            database.setSyncing(iCloudSyncEnabled)
        }
    }

    private static let syncPreferenceKey = "iCloudSyncEnabled"

    /// Whether this device asks OpenStreetMap which building at the published
    /// address is the hall — see ``VenueBuildings``.
    ///
    /// Held here rather than read straight off ``VenuePlaces`` so that a
    /// switch on a screen redraws when it is thrown; the preference itself
    /// lives there, per device, along with the answers it produces.
    var preciseVenuesEnabled: Bool {
        didSet {
            guard preciseVenuesEnabled != oldValue else { return }
            venues?.usesOpenStreetMap = preciseVenuesEnabled
        }
    }

    /// Whether this device copies ticketed events into the reader's calendar.
    ///
    /// Per-device for the same reason ``iCloudSyncEnabled`` is, and then some:
    /// the calendar Eventrail writes to is this device's, and the permission
    /// behind it was granted on this device alone.
    ///
    /// Off by default, and off is quiet: until the reader turns this on, the
    /// app never reaches EventKit at all. Only two calls ask for calendar
    /// permission — ``CalendarSync/mirror(_:)``, which ``mirrorCalendar()``
    /// reaches only while this is true, and ``CalendarSync/stop()``, which
    /// returns before asking unless a calendar of the app's own was actually
    /// made. So the system's permission sheet is the answer to this switch and
    /// to nothing else. Writing to someone's calendar is not something to
    /// start doing on their behalf, and asking for the right to is not either.
    var calendarSyncEnabled: Bool {
        didSet {
            guard calendarSyncEnabled != oldValue else { return }
            UserDefaults.standard.set(calendarSyncEnabled, forKey: Self.calendarPreferenceKey)
            Task { await mirrorCalendar() }
        }
    }

    private static let calendarPreferenceKey = "calendarSyncEnabled"

    /// What the last mirror to the calendar did, or why it could not. Nil until
    /// one has run.
    private(set) var calendarStatus: CalendarSync.Outcome?

    /// How many library files an older build set aside unread and this one
    /// cannot read either — see ``LibraryFile/load()``. Settings says so,
    /// since the library on screen is missing what they hold.
    private(set) var unreadableLibraryFiles = 0

    /// Whether the store would not open this launch, or the library file an
    /// older build kept would not open to be moved in — a device not yet
    /// unlocked since it started, most likely. Nothing is written over either
    /// meanwhile; coming back to the app tries again (``syncNow()``), and
    /// Settings says so while it lasts.
    private(set) var libraryFileIsBlocked = false

    /// Why the last save did not reach the file, while nothing has been saved
    /// since. The edits stay in the rows, and every screen shows them; they
    /// are written with the next save, and tried again on coming back to the
    /// app (``syncNow()``). Settings says so meanwhile, since an app closed
    /// now would lose them.
    private(set) var saveFailure: String?

    /// What a refresh of the venues is doing, or what the last one did. Nil
    /// until the reader asks for one.
    private(set) var venueStatus: VenuePlaces.Refresh?

    /// Whether one is running now. The button that starts it says so, and does
    /// not start a second.
    var isRefreshingVenues: Bool {
        if case .asking = venueStatus { return true }
        return false
    }

    /// Events met in search but never added. Transient: they are not the
    /// reader's, so they are neither saved nor synced until one is kept.
    private var seen: [Event.ID: Event] = [:] {
        didSet { clocksRevision += 1 }
    }

    /// The JSON library older builds kept, moved into ``database`` — see
    /// ``LibraryDatabase/moveIn(from:)``.
    private let libraryFile: LibraryFile?
    private let calendar: CalendarSync?
    private let venues: VenuePlaces?
    /// Which event pages this device has already read, so a refresh does not
    /// ask for them all again — see ``PageReads``.
    private let pageReads: PageReads?
    /// Every version of each event's page this device has read — see
    /// ``EditHistories``.
    private let editHistories: EditHistories?
    /// What the linked account listed at its last whole read — see
    /// ``AccountEvents``.
    private let accountEvents: AccountEvents?
    /// The copy of each date the reader read, so an Updated one can say what
    /// changed — see ``ReadCopies``.
    private let readCopies: ReadCopies?
    private let client: EventernoteClient
    private var pendingSave: Task<Void, Never>?
    private var venuePlacings: Task<Void, Never>?
    private var pendingMirror: Task<Void, Never>?
    /// Whether a write since the last save moved something a calendar entry
    /// is made of — an event in or out of the library, or an event's facts —
    /// so the save owes the calendar a mirror (``save()``). A note, a ticket,
    /// a heart, a Following date read or a search does not: a pass reads the
    /// whole calendar back, and opening a row of Following set one off.
    @ObservationIgnored private var owesMirror = false
    /// The halls an import brought in, being placed behind it.
    private var venuePlacement: Task<Void, Never>?
    /// Events the reader has just added by hand, waiting for their hall to be
    /// looked up — see ``placeAdded(_:)``.
    private var arrivals: [Event.ID] = []
    private(set) var arrivalPlacement: Task<Void, Never>?
    /// The page read going on now for each event, so a pull that lands while
    /// the sheet's own read is running — or a return to the foreground in the
    /// middle of one — waits for it rather than asking for the page again.
    private var detailReads: [Event.ID: Task<Event, any Error>] = [:]
    /// When this launch last read the account's lists by itself, and the read
    /// while it runs — see ``refreshAccountIfStale()`` and ``readAccountNow()``.
    private var accountReadTried: Date?
    /// When the app was opened, or last came back (``comesForward()``): what
    /// another device wrote before then is still on its way until an import
    /// has ended since — see ``importWait(syncing:fetched:status:opened:at:)``.
    @ObservationIgnored private var opened = Date.now
    private var accountRead: Task<Void, Never>?

    /// Told of each event the reader keeps, still to come, that a read found
    /// on another day, at another start or in another hall — see
    /// ``ChangeAlerts``. Only the reads nobody is looking at the event
    /// through: the account's history, and the pages Refresh reads again;
    /// not the event's own sheet, nor the first read of one just arrived.
    /// Set by ``Launch``; nil in previews and tests that do not ask.
    @ObservationIgnored var onMoved: ((EventMove) -> Void)?

    /// The default store opens the reader's own library, synced or not as
    /// they last said. Previews and tests hand in a database held in memory
    /// and leave the file, the calendar and the venues out, so nothing they
    /// do is written or synced anywhere.
    init(
        database: LibraryDatabase? = nil,
        libraryFile: LibraryFile? = .shared,
        calendar: CalendarSync? = .shared,
        venues: VenuePlaces? = .shared,
        pageReads: PageReads? = .shared,
        editHistories: EditHistories? = .shared,
        accountEvents: AccountEvents? = .shared,
        readCopies: ReadCopies? = .shared,
        client: EventernoteClient = .shared,
        library: [Event] = [],
        tracking: [Event.ID: Tracking] = [:],
        follows: [PerformerProfile] = []
    ) {
        // Off until the reader says otherwise, the same as the calendar. A
        // store handed its database never syncs.
        let syncing = database == nil && UserDefaults.standard.bool(forKey: Self.syncPreferenceKey)
        self.database = database ?? LibraryDatabase(syncing: syncing)
        // One made elsewhere may have been written to since it was opened.
        database?.forgetSettledRows()
        self.libraryFile = libraryFile
        self.calendar = calendar
        self.venues = venues
        self.pageReads = pageReads
        self.editHistories = editHistories
        self.accountEvents = accountEvents
        self.readCopies = readCopies
        self.client = client

        iCloudSyncEnabled = syncing
        calendarSyncEnabled = calendar != nil
            && UserDefaults.standard.bool(forKey: Self.calendarPreferenceKey)
        preciseVenuesEnabled = venues?.usesOpenStreetMap ?? false

        moveInLibraryFile()
        seed(library: library, tracking: tracking, follows: follows)
        self.database.onRemoteChanges = { [weak self] in self?.remoteChangesArrived() }
        self.database.onSyncStopped = { [weak self] in self?.iCloudSyncEnabled = false }
        self.database.onReopened = { [weak self] in self?.reindex(afresh: true) }

        // A hall being placed is owed a mirror whether or not this device syncs.
        observeVenuePlacings()

        // Written back rather than only held: what this corrects is an event
        // abroad imported before its hall was placed, and correcting it once a
        // launch would be correcting it forever.
        if retimeEvents() { save() }
    }

    isolated deinit {
        venuePlacings?.cancel()
        pendingMirror?.cancel()
        pendingSave?.cancel()
    }

    /// Moves the JSON library an older build kept into the store, and folds
    /// back any copy one set aside unread — see ``LibraryDatabase/moveIn(from:)``.
    /// Tried again while either would not open.
    private func moveInLibraryFile() {
        if database.isBlocked { database.reopen() }
        let contents = libraryFile.flatMap { database.moveIn(from: $0) }
        unreadableLibraryFiles = contents?.unreadable ?? 0
        libraryFileIsBlocked = database.isBlocked || contents?.isBlocked == true
        reindex()
    }

    /// What a preview is handed, written into its empty store.
    private func seed(library: [Event], tracking: [Event.ID: Tracking], follows: [PerformerProfile]) {
        if entries.isEmpty {
            for event in library {
                edit(event) { answers in
                    answers.inLibrary = true
                    answers.tracking = tracking[event.id] ?? Tracking()
                }
            }
        }
        if performerRows.isEmpty {
            for performer in follows {
                let row = makePerformerRow(for: performer.id)
                row.follow = Stamped(true)
                row.profile = performer
            }
        }
        // The lists were made as the empty store was read, before any of this.
        if !library.isEmpty || !follows.isEmpty { save() }
        commit()
    }

    // MARK: - Rows

    /// Reads every row into the index, after anything that may have changed
    /// them underneath.
    ///
    /// Where they cannot be read, the ones held stand until they can be: an
    /// empty index would show a library with nothing in it, and take every
    /// reminder and widget with it. They are read again after the next import
    /// and as the app comes back (``syncNow()``). Not `afresh`, where the
    /// store was opened on another container and the rows held are the old
    /// one's.
    private func reindex(afresh: Bool = false) {
        let read = try? database.takeRows()
        owesReading = read == nil
        guard afresh || read != nil else { return }
        let index = read.map(LibraryIndex.init) ?? LibraryIndex()
        rows = index.rows
        entries = index.entries
        lotteryRows = index.lotteries
        sharedRows = index.shared
        planRows = index.plans
        readMarks = index.marks
        performerRows = index.performers
        arrangementRow = index.arrangement
        settingsRow = index.settings
        recentsRow = index.recents
        SaleRounds.inForce = saleRounds.map(\.name)
        // Anything may have changed underneath, so no kept copy is trusted.
        stale = nil
        records.removeAll(keepingCapacity: true)
        landings += 1
        revision += 1
        factsRevision += 1
        marksRevision += 1
        clocksRevision += 1
        readAhead()
    }

    /// Whether the rows could not be read the last time they were to be.
    @ObservationIgnored private var owesReading = false

    /// Makes the lists every screen asks for, here rather than as the first of
    /// them is drawn. **A row read while a view is drawn is a row that view is
    /// drawn again for**, and SwiftData says a row has changed a second time
    /// as it is saved: each write drew the root and whichever tab had listed
    /// the library twice, the second time for nothing. Read here, a drawing
    /// finds the copies and follows ``revision`` alone.
    private func readAhead(_ written: Set<Event.ID> = []) {
        for id in written { _ = tracking(of: id) }
        _ = library
        _ = favorites
        _ = upcoming
        _ = followedProfiles
    }

    /// The events whose entry says `flag` — what ``library`` and ``favorites``
    /// are, in the order of their ids: every list puts them in an order of
    /// its own, and two it counts as equal keep their places from one
    /// drawing to the next.
    ///
    /// An event's facts come from its ``LibraryEvent``, or from the copy its
    /// entry carries where that has not arrived: an event the reader kept is
    /// always listed.
    ///
    /// Every row is read once and its copy kept: reading nine hundred rows'
    /// forty columns cost a tenth of a second each time. Every write here
    /// bumps ``revision`` and names the events it touched (``save()``), and
    /// every change that lands from elsewhere bumps it and forgets them all
    /// (``reindex()``), so a kept copy never outlives what its rows say.
    private func listing(where flag: KeyPath<Standing, Bool>) -> [Event] {
        forgetStaleCopies()
        return entries.keys.sorted().compactMap { id in
            guard let entry = entries[id], standing(of: id, in: entry)[keyPath: flag] else { return nil }
            if let kept = converted[id] { return kept }
            let event = rows[id]?.facts ?? entry.kept
            converted[id] = .some(event)
            return event
        }
    }

    /// Which lists an entry puts its event in, as last read from its columns.
    private struct Standing {
        let inLibrary: Bool
        let isFavorite: Bool
    }

    /// Kept as ``converted`` is, and forgotten with it: two columns of nine
    /// hundred rows were most of what listing them again after a write cost.
    @ObservationIgnored private var standings: [Event.ID: Standing] = [:]

    private func standing(of id: Event.ID, in entry: LibraryEntry) -> Standing {
        if let known = standings[id] { return known }
        let standing = Standing(inLibrary: entry.inLibrary, isFavorite: entry.isFavorite)
        standings[id] = standing
        return standing
    }

    /// Lets go of the kept copies a write since the last ask has made stale
    /// — see ``listing(where:)``.
    private func forgetStaleCopies() {
        guard convertedAt != revision else { return }
        if let stale {
            for id in stale {
                converted[id] = nil
                standings[id] = nil
            }
        } else {
            converted.removeAll(keepingCapacity: true)
            standings.removeAll(keepingCapacity: true)
        }
        stale = []
        convertedAt = revision
    }

    /// A row's facts, through the copies ``listing(where:)`` keeps — what
    /// a pass over every row reads them by, rather than building nine hundred
    /// events from their columns each time.
    ///
    /// Only a row's own: where it holds none, the copy kept for its event is
    /// the entry's (``LibraryEntry/kept``), which is not the row's to write.
    private func facts(ofRow id: Event.ID) -> Event? {
        guard let row = rows[id], holdsFacts(inRow: id) else { return nil }
        forgetStaleCopies()
        if let kept = converted[id], let kept { return kept }
        let facts = row.facts
        converted[id] = .some(facts)
        return facts
    }

    /// Whether an event has a row with anything in it — see ``facts(ofRow:)``.
    private func holdsFacts(inRow id: Event.ID) -> Bool {
        rows[id].map { $0.hasFacts || !$0.title.isEmpty } ?? false
    }

    /// The row an event's facts are written to, made where there is none.
    private func makeRow(for id: Event.ID) -> LibraryEvent {
        database.takeImport()
        if let row = rows[id] { return row }
        let row = LibraryEvent(eventID: id)
        database.context.insert(row)
        rows[id] = row
        return row
    }

    /// Writes what the reader has just said about an event into its entry.
    ///
    /// Nothing is written where nothing changed, so an entry is only ever sent
    /// with an answer somebody gave. Where something did, the entry takes the
    /// moment — which is what keeps it over an older copy — and the event as
    /// it now stands, so a device its facts have not reached can still list
    /// it.
    ///
    /// `keepingFacts` writes the event into its ``LibraryEvent`` too, for a
    /// change that is about the event as the reader sees it; a removal leaves
    /// the facts where they are.
    ///
    /// The lotteries are rows of their own (``LibraryLottery``), written
    /// apart from the entry: a change to them alone leaves the entry as it
    /// was, so it cannot carry an older note back over another device's.
    ///
    /// `clearing` is a change that empties the whole record — a removal —
    /// and takes out the rounds this build cannot read with the rest, which
    /// no list it reads holds (``LibraryDatabase/writeLotteries``).
    private func edit(_ event: Event, keepingFacts: Bool = true, clearing: Bool = false,
                      _ change: (inout LibraryEntry.Answers) -> Void) {
        database.takeDeletions()
        let held = entries[event.id]
        let heldAnswers = answers(of: event.id)
        var answers = heldAnswers
        change(&answers)
        answers.tracking.edits = [:]
        var listed = answers.tracking.lotteries
        // A removal leaves a pass to the events of it still kept: it goes
        // with the last of them.
        if clearing {
            listed += heldAnswers.tracking.lotteries.filter { pass in
                pass.spansShows && !listed.contains { $0.id == pass.id }
                    && pass.shows.contains { $0 != event.id && entries[$0]?.inLibrary == true }
            }
        }
        let listMoved = listed != heldAnswers.tracking.lotteries
            || (clearing && lotteryRows[event.id]?.values.contains(where: \.holdsUnreadableRound) == true)
        // The plan is its own rows, written the same way.
        let wanted = answers.tracking
        let planCleared = clearing && planRows[event.id]?.values.contains { !$0.isRemoved } == true
        let planMoved = planCleared
            || Tracking.Field.plan.contains { !wanted.sameAnswer(for: $0, as: heldAnswers.tracking) }
        // The entry's own parts, its lists set aside.
        for list in Tracking.Field.lists { answers.tracking.take(list, from: heldAnswers.tracking) }
        var given = answers.parts(differingFrom: heldAnswers)
        // An event first written down by a lottery still gets an entry.
        if held == nil, listMoved || planMoved, !given.contains(.tracking) { given.append(.tracking) }
        guard !given.isEmpty || listMoved || planMoved else { return }
        let now = Date.now
        if listMoved {
            LibraryDatabase.writeRounds(listed, for: event.id, rows: &lotteryRows, shared: &sharedRows,
                                        entry: held, dated: now, clearing: clearing, in: database.context)
            // A pass is in the record of every event it is, or was, for.
            for pass in listed + heldAnswers.tracking.lotteries where !pass.shows.isEmpty {
                for show in pass.shows { records[show] = nil }
            }
        }
        if planCleared {
            LibraryDatabase.clearPlan(for: event.id, rows: planRows, dated: now)
        } else if planMoved {
            let context = database.context
            LibraryDatabase.writePlan(wanted.reminders, for: event.id, rows: &planRows, dated: now, in: context)
            LibraryDatabase.writePlan(wanted.queueTickets, for: event.id, rows: &planRows, dated: now, in: context)
            LibraryDatabase.writePlan(wanted.setLists, for: event.id, rows: &planRows, dated: now, in: context)
            LibraryDatabase.writePlan(wanted.goodsNotices, for: event.id, rows: &planRows, dated: now, in: context)
        }
        records[event.id] = nil
        converted[event.id] = nil
        standings[event.id] = nil
        forgetKeptLists()
        guard !given.isEmpty else { return }
        if given.contains(.inLibrary) {
            owesMirror = true
            owesFactsRevision = true
        }
        if keepingFacts { keep(event, in: makeRow(for: event.id)) }
        let entry = held ?? LibraryEntry(eventID: event.id)
        if held == nil {
            database.context.insert(entry)
            entries[event.id] = entry
        }
        // Only the parts given now are dated now: an import adding the event
        // says nothing about a heart or a note another device's entry holds.
        entry.give(answers, dated: Dictionary(uniqueKeysWithValues: given.map { ($0, now) }))
        entry.modified = now.toTheMillisecond
        entry.kept = rows[event.id]?.facts ?? event
    }

    /// What the reader has said about an event, its lotteries read from its
    /// rows (``LibraryDatabase/tracking(of:rows:)``).
    private func answers(of id: Event.ID) -> LibraryEntry.Answers {
        var answers = entries[id]?.answers ?? LibraryEntry.Answers()
        answers.tracking = tracking(of: id)
        return answers
    }

    private func makeMark(for id: Event.ID) -> FollowingReadMark {
        database.takeImport()
        if let mark = readMarks[id] { return mark }
        let mark = FollowingReadMark(eventID: id)
        database.context.insert(mark)
        readMarks[id] = mark
        return mark
    }

    private func makePerformerRow(for id: Int) -> FollowedPerformer {
        database.takeImport()
        if let row = performerRows[id] { return row }
        let row = FollowedPerformer(actorID: id)
        database.context.insert(row)
        performerRows[id] = row
        return row
    }

    private func makeArrangementRow() -> FollowArrangement {
        database.takeImport()
        if let arrangementRow { return arrangementRow }
        let row = FollowArrangement()
        database.context.insert(row)
        arrangementRow = row
        return row
    }

    private func makeSettingsRow() -> LibrarySettings {
        database.takeImport()
        if let settingsRow { return settingsRow }
        let row = LibrarySettings()
        database.context.insert(row)
        settingsRow = row
        return row
    }

    private func makeRecentsRow() -> LibraryRecents {
        database.takeImport()
        if let recentsRow { return recentsRow }
        let row = LibraryRecents()
        database.context.insert(row)
        recentsRow = row
        return row
    }

    // MARK: - Reading

    // Two kinds of answer: the whole library as a list, which any write draws
    // again, and what is held about one event, one performer or the account,
    // read off its own row.

    /// The library: every event the reader keeps, on every screen that lists
    /// it and for the work done here — the calendar, the halls, a refresh, the
    /// watch, the reminders and Spotlight (``SpotlightIndex``).
    ///
    /// Kept for the ``revision`` it was made in: every write and every change
    /// from elsewhere moves it, and nothing else moves the entries. Reading
    /// `revision` here is also what draws a screen again as the library is
    /// written — **once a write, which is why no screen has a `@Query`**: each
    /// of those drew its screen again as the row changed and twice more as it
    /// was saved, on every tab the reader had opened, so a note typed redrew
    /// each of them five times.
    var library: [Event] {
        if let kept = keptLibrary, kept.revision == revision { return kept.events }
        let events = listing(where: \.inLibrary)
        keptLibrary = (revision, events)
        return events
    }

    @ObservationIgnored private var keptLibrary: (revision: Int, events: [Event])?

    /// Everything the reader has hearted, in the library or not, kept as
    /// ``library`` is.
    var favorites: [Event] {
        if let kept = keptFavorites, kept.revision == revision { return kept.events }
        let events = listing(where: \.isFavorite)
        keptFavorites = (revision, events)
        return events
    }

    @ObservationIgnored private var keptFavorites: (revision: Int, events: [Event])?

    /// The lists kept for this ``revision``, let go of as an event is written:
    /// an import reads the library back before the save that moves it.
    private func forgetKeptLists() {
        keptLibrary = nil
        keptFavorites = nil
    }

    /// The library's events still to come, soonest first.
    ///
    /// Kept for the ``revision`` it was made in until the first of them is
    /// over: the Me tab's badge, the Tickets card and the reminders each
    /// ask for it, and a write is the only other thing that changes it.
    var upcoming: [Event] {
        let now = Date.now
        if let kept = keptUpcoming, kept.revision == revision, now < kept.until { return kept.events }
        let events = library.filter { $0.isUpcoming(at: now) }.sortedIndirectly { $0.sortDate < $1.sortDate }
        keptUpcoming = (revision, events, events.lazy.map(\.dayEnds).min() ?? .distantFuture)
        return events
    }

    @ObservationIgnored private var keptUpcoming: (revision: Int, events: [Event], until: Date)?

    /// What the watch is sent (``WatchLink``): those still to come, and a show
    /// still running past the end of its day.
    var onTheWatch: [Event] {
        library.filter { $0.isOnTheWatch() }.sortedIndirectly { $0.sortDate < $1.sortDate }
    }

    /// The library's events on the day `event`'s hall prints it on
    /// (``Event/localDay``), still to come — what its Same Day card pairs it
    /// with (``SameDay/pairs(of:among:)``).
    ///
    /// From an index of the library by day, made once per ``revision``: the
    /// card is drawn with every redraw of an event's sheet, and finding the
    /// day of every event in the library each time was a calendar's work per
    /// event.
    ///
    /// Keyed by the written day rather than by ``Event/localDay``, which is
    /// that day's midnight on this device's clock: kept across a change of
    /// zone — travel, or Settings — every key was the old zone's midnight,
    /// no event found its day, and the card stood empty until the library
    /// was next written.
    func upcoming(onDayOf event: Event) -> [Event] {
        if libraryByDay?.revision != revision {
            libraryByDay = (revision, Dictionary(grouping: library, by: Self.writtenDay(of:)))
        }
        return libraryByDay?.days[Self.writtenDay(of: event)]?.filter(\.isUpcoming) ?? []
    }

    /// The day `event`'s hall prints it on, as a day of no clock: what
    /// ``Event/localDay`` names, without this device's midnight in it.
    private static func writtenDay(of event: Event) -> CalendarDay {
        CalendarDay(event.date, in: .gregorian(in: event.timeZone))
    }

    /// Every event in the library the reader went to (``hasAttended(_:)``),
    /// in no order — what the On This Day widget picks each day's from.
    var attended: [Event] {
        library.filter { hasAttended($0) }
    }

    /// When the linked account was last read: the later of Refresh and the
    /// app's own read (``refreshAccountIfStale()``), which moves only the
    /// second.
    var accountLastRead: Date? {
        let recents = recents
        return [recents.lastRefreshed, recents.lastImported].compactMap { $0 }.max()
    }

    /// What was last searched for, the latest first.
    var recentSearches: [String] { recents.searches.value }

    /// The Eventernote account the reader imports from, if they have named one.
    var eventernoteHandle: String? { settings?.account }

    /// How the linked account presents itself, as of the last page read from it.
    var eventernoteProfile: LinkedProfile? { recents.profile }

    /// Whether an account has been named. ``refresh()`` needs one — it is the
    /// list being refreshed from.
    var isLinked: Bool { eventernoteHandle != nil }

    func tracking(for event: Event) -> Tracking {
        tracking(of: event.id)
    }

    private func tracking(of id: Event.ID) -> Tracking {
        if let record = records[id] { return record }
        guard entries[id] != nil || lotteryRows[id] != nil || planRows[id] != nil || sharedRows[id] != nil
        else { return Tracking() }
        let record = LibraryDatabase.tracking(of: entries[id], rows: lotteryRows[id], plan: planRows[id],
                                              shared: sharedRows[id], on: id)
        records[id] = record
        return record
    }

    /// The seat classes the reader has typed rather than chosen — any the
    /// chips do not offer (``SeatClass``), named on a round or a ticket
    /// anywhere in the library — the most used first, for a lottery entry's
    /// page to offer again.
    func typedSeatClasses() -> [String] {
        var uses: [String: Int] = [:]
        for id in Set(entries.keys).union(lotteryRows.keys) {
            let record = tracking(of: id)
            let named = Set(record.lotteries.flatMap { $0.everyDraw.flatMap(\.choices).map(\.seatClass) } + [record.seatClass])
            for seatClass in named where !seatClass.isEmpty && SeatClass(rawValue: seatClass) == nil {
                uses[seatClass, default: 0] += 1
            }
        }
        return uses.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    /// The one badge a row wears, read from where the event stands.
    ///
    /// The ticket decides it (``Tracking/hasTicket``: a lottery won or a
    /// first-come round got): held, the event is ticketed until its day is
    /// over and attended after (``hasAttended(_:)``). Without one, a kept
    /// event is planned while it is ahead and has no ticket once it is past;
    /// an event nobody has kept and nobody holds a ticket for is untracked
    /// however its date reads.
    func status(for event: Event) -> TrackingStatus {
        let isKept = isInLibrary(event)
        if tracking(for: event).hasTicket { return event.isUpcoming ? .ticketed : .attended }
        guard isKept else { return .untracked }
        return event.isUpcoming ? .planned : .unticketed
    }

    /// Whether the reader went: a ticket in hand and the event's day over.
    ///
    /// The ticket is the one thing that says so. Keeping an event says the
    /// reader means to go, not that they got in — the library's past is every
    /// event they meant to go to, won or not — and an event they went to
    /// without a round recorded is one whose win has not been written down.
    func hasAttended(_ event: Event) -> Bool {
        !event.isUpcoming && tracking(for: event).hasTicket
    }

    /// Whether a past event is one ``TicketReviewView`` should offer: nothing
    /// written of its ticket or its lotteries at all — or a win whose payment nobody
    /// marked (``Tracking/winAwaitsPayment``).
    ///
    /// Not merely no ticket. A lottery written down, lost included, is the
    /// reader having already said how the event went for them, and asking
    /// them to pick it again as one they went to is asking twice — so is a
    /// seat, a cost or a note. A reminder is not: planning for the goods sale
    /// says nothing about whether the reader got in. A win still awaiting its
    /// payment once the event is over is the one question left open: it is
    /// no ticket, so not attended, and nothing else would ever ask (Shawn).
    func awaitsTicket(_ event: Event) -> Bool {
        guard !event.isUpcoming else { return false }
        let record = tracking(for: event)
        return record.isTicketBlank || record.winAwaitsPayment
    }

    /// The past events here with nothing written down that joined the
    /// library, or whose day ended, after `reviewed` — what My Events offers
    /// to go through once an import has brought them in
    /// (``TicketReviewView``) — and those with a win whose payment nobody
    /// marked, after `unpaidReviewed` (`reviewed` where not given): its own
    /// pass, since every such event from before this build is still to be
    /// asked about once.
    ///
    /// Read cheapest first: past every review but the first, the dates leave
    /// almost nothing for the record to be read for. Whether a day ended after
    /// a review is whether the event was still upcoming at it, which asks a
    /// calendar only about the days around it (``Event/isUpcoming(at:)``).
    func awaitingTickets(_ events: some Sequence<Event>, since reviewed: Date,
                         unpaidSince unpaidReviewed: Date? = nil) -> [Event] {
        let unpaidReviewed = unpaidReviewed ?? reviewed
        return events.filter { event in
            guard !event.isUpcoming else { return false }
            let blankIsNew = event.isUpcoming(at: reviewed) || added(event.id) > reviewed
            let unpaidIsNew = event.isUpcoming(at: unpaidReviewed) || added(event.id) > unpaidReviewed
            guard blankIsNew || unpaidIsNew else { return false }
            let record = tracking(for: event)
            return blankIsNew && record.isTicketBlank || unpaidIsNew && record.winAwaitsPayment
        }
    }

    /// When an event last joined the library, read once a revision: the
    /// entry's dates are its row's columns, a few microseconds a read, and
    /// My Events asks for every past event at every redraw.
    private func added(_ id: Event.ID) -> Date {
        if joined.revision != revision { joined = (revision, [:]) }
        if let known = joined.dates[id] { return known }
        let date = entries[id]?.changed(.inLibrary) ?? .distantPast
        joined.dates[id] = date
        return date
    }

    @ObservationIgnored private var joined: (revision: Int, dates: [Event.ID: Date]) = (-1, [:])

    func isInLibrary(_ event: Event) -> Bool {
        _ = landings
        return entries[event.id]?.inLibrary == true
    }

    func isFavorite(_ event: Event) -> Bool {
        _ = landings
        return entries[event.id]?.isFavorite == true
    }

    /// Whether emptying the library would still take anything.
    ///
    /// The library and the favorites are not the whole of it: a note or a
    /// ticket status outlives the event it was written on, so this stays true
    /// while either is still held.
    var hasRecordsToDelete: Bool {
        entries.keys.contains { !answers(of: $0).isEmpty }
            || lotteryRows.values.contains { $0.values.contains { !$0.isRemoved } }
            || eventernoteHandle != nil
            || performerRows.values.contains(where: \.isFollowing)
    }

    /// The freshest copy of an event this app holds, wherever it came from.
    ///
    /// Through the copies kept for the rows (``facts(ofRow:)``) rather than
    /// built from a row's columns each time: a selection of hundreds is
    /// turned into events this way at every redraw.
    func event(id: Event.ID) -> Event? {
        facts(ofRow: id) ?? factsOutsideRow(id)
    }

    /// The copy held of an event with no row of its own: its entry's where
    /// the reader keeps it, else what Search or its own page brought — which
    /// is where ``apply(_:asked:announcing:)`` puts a read of one taken out of
    /// the library, over the older copy its entry still carries.
    private func factsOutsideRow(_ id: Event.ID) -> Event? {
        guard let entry = entries[id], let kept = entry.kept else { return seen[id] }
        return entry.inLibrary || entry.isFavorite ? kept : seen[id] ?? kept
    }

    /// The clock the library's copy of an event keeps, read through the
    /// copies kept for its row (``facts(ofRow:)``) rather than built from its
    /// columns — what ``FollowedDates/hallZone`` asks of every Following date
    /// on every redraw.
    ///
    /// **Whatever moves an answer here moves ``clocksRevision``**, which is
    /// all a list of Following dates already merged asks.
    func keptTimeZone(of id: Event.ID) -> TimeZone? {
        (facts(ofRow: id) ?? factsOutsideRow(id))?.timeZone
    }

    /// Counts the changes that may move what ``keptTimeZone(of:)`` answers for
    /// any event: a row's first facts or its clock written, an entry that
    /// stands in for a row with none, what Search or an event's page brought,
    /// and whatever lands from elsewhere. Not a note, a ticket or a read.
    private(set) var clocksRevision = 0
    /// Whether a write since the last ``save()`` moved what ``clocksRevision``
    /// counts. Said where a row is written, not only found as it is saved: a
    /// refresh writes page after page before it saves, and a note typed
    /// meanwhile has the store saved with some of them already in it.
    @ObservationIgnored private var owesClocksRevision = false

    // MARK: - Writing

    // **Whatever writes a row takes in what iCloud has landed first**
    // (``LibraryDatabase/takeImport()``): where rows are made or edited, and
    // ahead of that where a write first looks at what is held.

    /// Keeps `tracking`, which the caller made from ``tracking(for:)`` just
    /// now — so from before what iCloud has landed since is taken in. Only
    /// what it changed is laid over that: kept whole, a round another device
    /// had just sent would be one taken out here, and go from every device.
    func setTracking(_ tracking: Tracking, for event: Event) {
        let drawn = self.tracking(for: event)
        database.takeDeletions()
        let before = self.tracking(for: event)
        let tracking = before == drawn ? tracking : before.applying(changesFrom: drawn, to: tracking)
        edit(event) { $0.tracking = tracking }
        keepShows(newlyIn: tracking, since: before, on: event)
        save()
    }

    /// Adds to the library each event a pass in `tracking` was given since
    /// `before` that is not in it (Shawn): a pass bought for DAY2 is the
    /// reader meaning to go to DAY2. Only an event named just now: one taken
    /// out of the library while a pass still names it stays out.
    private func keepShows(newlyIn tracking: Tracking, since before: Tracking, on event: Event) {
        let held = Dictionary(before.lotteries.map { ($0.id, Set($0.shows)) }) { first, _ in first }
        for pass in tracking.lotteries where pass.spansShows {
            for id in pass.shows where id != event.id && held[pass.id]?.contains(id) != true {
                guard entries[id]?.inLibrary != true, let show = self.event(id: id) else { continue }
                edit(show) { $0.inLibrary = true }
                placeAdded(show)
            }
        }
    }

    /// Writes `reminder` onto `event` as the one time of its kind of the
    /// goods sale: in its place where it is there already, as a new one where
    /// it is not, and the others an older build wrote for that kind taken out
    /// (``Tracking/settingGoodsReminder(_:)``).
    func setGoodsReminder(_ reminder: EventReminder, for event: Event) {
        edit(event) { $0.tracking = $0.tracking.settingGoodsReminder(reminder) }
        save()
    }

    /// Takes every time written for `kind` of the goods sale off `event`.
    func removeGoodsReminder(_ kind: ReminderKind, from event: Event) {
        edit(event) { $0.tracking = $0.tracking.removingGoodsReminder(kind) }
        save()
    }

    /// Adds a queue ticket for `link` to `event`, where it has none for it, and
    /// answers the ticket added.
    @discardableResult
    func addQueueTicket(_ link: URL, to event: Event) -> QueueTicket? {
        var added: QueueTicket?
        edit(event) { answers in
            guard !answers.tracking.queueTickets.contains(where: { $0.link == link }) else { return }
            let ticket = QueueTicket(link: link, added: .now)
            answers.tracking.queueTickets.append(ticket)
            added = ticket
        }
        save()
        return added
    }

    /// Writes what the reader typed as the number on one of `event`'s queue
    /// tickets; nothing typed takes the number off.
    func setQueueTicketNumber(_ typed: String, of id: QueueTicket.ID, on event: Event) {
        edit(event) { answers in
            guard let index = answers.tracking.queueTickets.firstIndex(where: { $0.id == id }) else { return }
            answers.tracking.queueTickets[index].number = QueueTicket.typedNumber(typed)
        }
        save()
    }

    func removeQueueTicket(_ id: QueueTicket.ID, from event: Event) {
        edit(event) { $0.tracking.queueTickets.removeAll { $0.id == id } }
        save()
    }

    /// Puts a queue ticket just deleted back on `event`, as it was.
    func putBack(_ ticket: QueueTicket, on event: Event) {
        restorePlan(of: event) { record in
            guard !record.queueTickets.contains(where: { $0.id == ticket.id || $0.link == ticket.link }) else { return }
            record.queueTickets = QueueTicket.inOrder(record.queueTickets + [ticket])
        }
    }

    /// Puts a set list just deleted back on `event`, where it stood.
    func putBack(_ setList: SetList, on event: Event) {
        restorePlan(of: event) { record in
            guard !record.setLists.contains(where: { $0.id == setList.id || $0.link == setList.link }) else { return }
            record.setLists = SetList.inOrder(record.setLists + [setList])
        }
    }

    /// Puts the goods sale's notice just deleted back on `event`, unless
    /// another has been written since.
    func putBack(_ notices: [GoodsNotice], on event: Event) {
        restorePlan(of: event) { record in
            if record.goodsNotices.isEmpty { record.goodsNotices = notices }
        }
    }

    /// Puts the goods sale's times just deleted back on `event`, unless
    /// another of their kind has been written since.
    func putBack(_ reminders: [EventReminder], on event: Event) {
        restorePlan(of: event) { record in
            let written = Set(record.reminders.compactMap(\.goodsKind))
            let back = reminders.filter { gone in
                !record.reminders.contains { $0.id == gone.id } && gone.goodsKind.map(written.contains) != true
            }
            record.reminders = EventReminder.inOrder(record.reminders + back)
        }
    }

    /// Puts a deadline just deleted back as the `stage` of the round it was
    /// written for, unless another has been written since.
    func putBack(_ moment: TicketMoment, as stage: TicketStage, of round: LotteryEntry.ID, on event: Event) {
        restorePlan(of: event) { record in
            record = record.updatingLottery(round) { if $0[stage] == nil { $0[stage] = moment } }
        }
    }

    /// Nothing goes back on an event taken out of the library meanwhile.
    private func restorePlan(of event: Event, _ change: (inout Tracking) -> Void) {
        guard isInLibrary(event) else { return }
        edit(event) { change(&$0.tracking) }
        save()
    }

    /// Adds a set list for `link` to `event`, where it has none for it.
    func addSetList(_ link: URL, to event: Event) {
        edit(event) { answers in
            guard !answers.tracking.setLists.contains(where: { $0.link == link }) else { return }
            answers.tracking.setLists.append(SetList(link: link, added: .now))
        }
        save()
    }

    func removeSetList(_ id: SetList.ID, from event: Event) {
        edit(event) { $0.tracking.setLists.removeAll { $0.id == id } }
        save()
    }

    /// Lists `event`'s set lists in the order the reader put them in.
    func arrangeSetLists(_ ids: [SetList.ID], on event: Event) {
        edit(event) { $0.tracking.setLists = SetList.arranged($0.tracking.setLists, by: ids) }
        save()
    }

    /// Writes `link` as where `event`'s goods sale is told of, in the place
    /// of the one before.
    func setGoodsNotice(_ link: URL, for event: Event) {
        edit(event) { $0.tracking = $0.tracking.settingGoodsNotice(link) }
        save()
    }

    /// Takes the goods sale's notice off `event`, with any another device
    /// wrote beside it.
    func removeGoodsNotice(from event: Event) {
        edit(event) { $0.tracking.goodsNotices = [] }
        save()
    }

    /// Writes down a ticket held for each of these that has none, its round
    /// left unwritten (``Tracking/recordTicket()``) — the reader saying they
    /// went to the lot, from My Events or from ``TicketReviewView``. One save
    /// for all of them.
    func recordTickets(for events: some Sequence<Event>) {
        database.takeImport()
        for event in events {
            var record = tracking(for: event)
            guard !record.hasTicket else { continue }
            record.recordTicket()
            edit(event) { $0.tracking = record }
        }
        save()
    }

    func toggleFavorite(_ event: Event) {
        // As the heart tapped showed it, whatever lands meanwhile.
        let isFavorite = !isFavorite(event)
        edit(event) { $0.isFavorite = isFavorite }
        save()
    }

    /// Copying an event found in search into the library is always explicit: an
    /// import never does it silently. Taking one back out is explicit too, and
    /// is a removal like any other — see ``remove(_:)``.
    func toggleLibraryMembership(_ event: Event) {
        guard !isInLibrary(event) else {
            remove(CollectionOfOne(event))
            return
        }
        // Nothing to write down: being in the library is what says the reader
        // means to go, which is what a tracking record used to be opened to
        // say for it.
        edit(event) { $0.inLibrary = true }
        placeAdded(event)
        save()
    }

    /// Takes events out of the library, and everything the reader wrote on
    /// them with them: the lotteries, the ticket, the seat, the cost and the
    /// note. Every screen asks first and says so.
    ///
    /// Each one's entry says so rather than going: the other device has to be
    /// told a removal happened, or it would hand all of them straight back —
    /// and its record is emptied rather than left, so it travels too. It
    /// answers for the reader's devices and not for Eventernote — an event
    /// still on the linked account is imported again by the next refresh,
    /// with nothing written on it.
    ///
    /// Favorites are left alone. Hearting an event says "keep this in front of
    /// me", which is a separate answer from whether it is in the library.
    func remove(_ events: some Sequence<Event>) {
        for event in events {
            edit(event, keepingFacts: false, clearing: true) {
                $0.inLibrary = false
                $0.tracking = Tracking()
            }
        }
        save()
    }

    /// Empties the library, and with it the favorites, everything the reader
    /// wrote on top of the events, everyone they follow and the linked
    /// Eventernote account — the account goes so the next refresh does not
    /// import everything straight back. The app's settings stay.
    ///
    /// Favorites go too here, unlike a removal of some events: a reader who
    /// asked for every event to go should not be left looking at a Favorites
    /// card that still lists a few. Tracking goes as it does with any removal —
    /// an import that restores the events would otherwise restore them wearing
    /// ticket badges the reader thought they had just deleted.
    ///
    /// Each record is emptied rather than dropped, for the same reason a removal
    /// is: a dropped record would let the other device's copy come straight back.
    func removeAllEvents() {
        database.takeImport()
        let now = Date.now
        // Read before the entries are emptied: a list an entry still keeps
        // from before rows is moved across as it is taken out. A round this
        // build cannot read is in no list it reads, so its row says it is held.
        let listed = Set(lotteryRows.keys).union(entries.keys).filter { id in
            !tracking(of: id).lotteries.isEmpty || lotteryRows[id]?.values.contains { !$0.isRemoved } == true
        }
        for (id, entry) in entries where !answers(of: id).isEmpty {
            if entry.inLibrary {
                owesMirror = true
                owesFactsRevision = true
            }
            // Every part, given or not: an answer another device gave before
            // this is one the reader asked to be rid of too.
            entry.give(LibraryEntry.Answers(),
                       dated: Dictionary(uniqueKeysWithValues: LibraryEntry.Part.allCases.map { ($0, now) }))
            entry.modified = now.toTheMillisecond
        }
        // Every round taken out too, each as a record that says so.
        for id in listed {
            LibraryDatabase.writeLotteries([], for: id, rows: &lotteryRows, entry: entries[id],
                                           dated: now, clearing: true, in: database.context)
        }
        // And the plan.
        for id in planRows.keys {
            LibraryDatabase.clearPlan(for: id, rows: planRows, dated: now)
        }
        // The passes went with the shared rows, which no entry names.
        sharedRows = LibraryDatabase.sharedIndex(lotteryRows)
        records.removeAll(keepingCapacity: true)
        // Every Following date back to unread, on every device: written as a
        // record with no fingerprint rather than dropped, or the other
        // device's copy of each read would come straight back.
        for mark in readMarks.values {
            if let read = mark.read, read.value.fingerprint != nil {
                mark.read = Stamped(FollowingRead(fingerprint: nil, day: read.value.day), at: now)
            }
        }
        // And what was read, which no mark speaks for now.
        readCopies?.clear()
        editHistories?.clear()
        readBefore = [:]
        summaryBefore = [:]
        // Everyone followed goes too, as tombstones so the other device's
        // follows do not come back, and with them who they were.
        for row in performerRows.values {
            if row.isFollowing { row.follow = Stamped(false, at: now) }
            if row.isStarred { row.star = Stamped(false, at: now) }
            row.profile = nil
        }
        if !arranged.isEmpty { arrangementRow?.order = Stamped([], at: now) }
        // And the account, so the next refresh does not import it all back.
        unlinkAccount()
        save()
    }

    // MARK: - What the reader has looked at on Following and My Events

    /// Whether this copy of a Following row is one the reader has not seen —
    /// see ``FollowingRead``. My Events reads the same record for its
    /// upcoming rows, so a date read on one tab is read on the other.
    func isUnread(_ event: Event) -> Bool { unread(event) != nil }

    /// Why a Following row is unread — new, or changed since it was read —
    /// or nil where it is read.
    ///
    /// Kept for each event with the copy and the mark it was worked out from,
    /// and worked out again only where either has moved: every row of
    /// Following and My Events, and the tab's badge over all of them, ask on
    /// every redraw, and each answer hashes the row.
    ///
    /// An Updated date says what changed where this device holds the copy
    /// that was read (``ReadCopies``) — and a copy found to be the one read
    /// is held here, so the day the listing changes there is something to
    /// say it changed from.
    func unread(_ event: Event) -> FollowingUnread? {
        let read = read(of: event.id)
        if let known = unreadAnswers[event.id], known.read == read, known.event == event {
            return known.answer
        }
        let fingerprint = read?.fingerprint
        let answer = FollowingRead.unread(
            event, read: read,
            copy: fingerprint.flatMap { readCopies?.copy(of: event.id, markedAs: $0) })
        if answer == nil, let fingerprint { readCopies?.keep(event, markedAs: fingerprint) }
        unreadAnswers[event.id] = (event, read, answer)
        return answer
    }


    /// What has changed in `event` since the copy it had been read as before
    /// the reader read it again — opened, swiped or marked in a batch — for
    /// its sheet's What Changed card.
    ///
    /// Worked out against `event` as it stands, not kept as the row said it:
    /// the sheet reads its page as it opens, another device's copy lands, a
    /// hall is placed abroad and the event moves to its clock, and a card
    /// kept whole went on saying 19:00 under a timeline already saying 20:00.
    /// The copy is held until the app quits and written nowhere — the mark
    /// read over it took its place.
    func changesRead(in event: Event) -> ListingChanges? {
        readBefore[event.id].flatMap { ListingChanges(from: $0, to: event) }
    }

    /// How the 概要 was rewritten since the reader last had the event's sheet
    /// open, for its What Changed card: from what the sheet showed then to
    /// what it shows now. Held until the app quits, as ``changesRead(in:)``
    /// is, and written nowhere — the copy kept moved on to the 概要 shown now.
    ///
    /// No listing row carries a 概要, so it makes no date Updated; only a
    /// sheet that has the page can say it changed (``sawSummary(of:)``).
    func summaryEdits(in event: Event) -> SummaryEdits? {
        guard let was = summaryBefore[event.id], event.isFullyDetailed else { return nil }
        let now = event.summary ?? ""
        if let known = summaryAnswers[event.id], known.was == was, known.now == now { return known.edits }
        let edits = SummaryEdits(from: was, to: now)
        summaryAnswers[event.id] = (was, now, edits)
        return edits
    }

    /// Takes the 概要 `event`'s sheet shows as read: the copy this device
    /// keeps (``ReadCopies``) moves on to it, and where that copy said
    /// otherwise, it is what ``summaryEdits(in:)`` compares against.
    ///
    /// Only a page read and fresh: a copy held from before (a listing row has
    /// no 概要 at all; a page read hours ago is read again as the sheet
    /// opens) would be taken as read just before the page brought the
    /// rewrite, and the card would compare the copy the reader barely saw
    /// with the one it showed a moment later. A sheet whose read failed takes
    /// nothing as read, so the next one still compares with the last it did.
    func sawSummary(of event: Event) {
        guard let readCopies, event.isFullyDetailed, !isStale(event) else { return }
        let now = event.summary ?? ""
        let seen = readCopies.summary(of: event.id)
        guard seen != now else { return }
        if let seen, SummaryEdits(from: seen, to: now) != nil { summaryBefore[event.id] = seen }
        readCopies.keep(summary: now, of: event)
    }

    /// Every version of `event`'s page this device has read, or nil where it
    /// has read none: what the Edit History in its sheet's menu lists.
    func editHistory(of event: Event) -> EditHistory? {
        editHistories?.history(of: event.id)
    }

    /// Marks these rows read as the listing prints them now, or unread again.
    /// One write for the lot, however many there are — Select All then Mark
    /// is hundreds of them.
    ///
    /// Written to each date's ``FollowingReadMark`` and never to the event's
    /// own row, so opening an event on a device that has not yet heard it was
    /// removed does not send it back into the library.
    func markRead(_ events: some Sequence<Event>, read: Bool) {
        database.takeImport()
        let now = Date.now
        var changed = false
        for event in events where isUnread(event) == read {
            // Taken before the mark moves on from it: the copy an Updated date
            // was read as (a New one has none).
            let before = read ? copyRead(of: event) : nil
            if readBefore[event.id] != before { readBefore[event.id] = before }
            let fingerprint = read ? event.listingFingerprint : nil
            let mark = FollowingRead(fingerprint: fingerprint, day: event.date)
            makeMark(for: event.id).read = Stamped(mark, at: now)
            // Said at once, for a date that comes round again before the save
            // below moves the marks' revision on.
            if reads.revision == marksRevision { reads.marks[event.id] = .some(mark) }
            if let fingerprint { readCopies?.keep(event, markedAs: fingerprint) }
            changed = true
        }
        guard changed else { return }
        save()
    }

    /// Marks `event` read as a change alert opens it (``ChangeAlerts``), its
    /// sheet's What Changed card saying what moved: since the copy the reader
    /// last read, where this device holds it, as a row opened does — else
    /// since `before`, the copy the alert said it moved from, which a date
    /// never read, or read on another device, has nothing else to go by.
    func markRead(_ event: Event, changedFrom before: ListingCopy?) {
        markRead([event], read: true)
        if readBefore[event.id] == nil, let before, ListingChanges(from: before, to: event) != nil {
            readBefore[event.id] = before
        }
    }

    /// The copy of `event` the reader last read, where this device holds it
    /// (``ReadCopies``) — nil for a date never read, or marked unread.
    func copyRead(of event: Event) -> ListingCopy? {
        read(of: event.id)?.fingerprint.flatMap { readCopies?.copy(of: event.id, markedAs: $0) }
    }

    /// The read a date's mark holds, or nil where it has none — read off the
    /// mark once for each ``marksRevision``. Every row of Following and My
    /// Events, the subtitle and the tab's badge ask for every date at every
    /// redraw, and the mark's columns cost a microsecond a read.
    private func read(of id: Event.ID) -> FollowingRead? {
        if reads.revision != marksRevision { reads = (marksRevision, [:]) }
        if let known = reads.marks[id] { return known }
        let read = readMarks[id]?.read?.value
        reads.marks[id] = .some(read)
        return read
    }

    @ObservationIgnored private var reads: (revision: Int, marks: [Event.ID: FollowingRead?]) = (-1, [:])

    /// Counts the writes to the read marks — here, through ``save()``, and
    /// from elsewhere, through ``reindex()`` — which ``read(of:)`` is kept
    /// for. Reading it is what draws a screen again when a date is read.
    private(set) var marksRevision = 0

    /// Hands ``onMoved`` an event the reader keeps, still to come, that a
    /// read has put on another day, at another start or in another hall than
    /// `held` — see ``EventMove/kinds(in:from:)`` for what counts.
    private func noticeMove(from held: Event, to read: Event) {
        guard let onMoved, read.isUpcoming, isInLibrary(read) else { return }
        let found = ListingCopy(held)
        guard !EventMove.kinds(from: found, to: read).isEmpty else { return }
        onMoved(EventMove(eventID: read.id, found: found))
    }

    /// Holds on to what a search turned up, without adding any of it.
    ///
    /// Folded under a copy read from the event's own page rather than laid
    /// over it: a listing hands in every row it has read, the ones before
    /// among them, each time another page arrives, and a bare row over the
    /// page took the times, the 概要 and the links off a sheet open beside
    /// the list, and had the next one read the page again. A row that has
    /// moved since (``EventMove/kinds(in:from:)``) does take its place: the
    /// page's times would be another day's, and it is owed a fresh read.
    func remember(_ events: [Event]) {
        var held = seen
        var changed = false
        for event in events where facts(ofRow: event.id) == nil {
            let copy = held[event.id].map { Self.remembering(event, over: $0) } ?? event
            guard held[event.id] != copy else { continue }
            held[event.id] = copy
            changed = true
        }
        // Once for the lot, and only where something came of it: each write
        // draws again whatever is reading one of them.
        if changed { seen = held }
    }

    private static func remembering(_ row: Event, over held: Event) -> Event {
        guard held.isDetailed, !row.isDetailed else { return row }
        let folded = held.merging(row)
        return EventMove.kinds(from: ListingCopy(held), to: folded).isEmpty ? folded : row
    }

    /// Reads the next page of a listing once the reader has scrolled close
    /// enough to the end of the one in hand, and holds on to what it brings.
    ///
    /// Three screens page a listing of events this way — search results, a
    /// performer's page, and the screen behind its See All — and all three have
    /// to remember what arrives, or a row tapped after paging would open a
    /// sheet with nothing behind it. Written out at each of them, the remember
    /// was one edit away from being dropped at one and kept at the other two.
    func pageOn(_ feed: Feed<Event>, after event: Event) async {
        guard feed.isNearEnd(event) else { return }
        await feed.loadMore()
        remember(feed.items)
    }

    func remember(search term: String) {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        database.takeImport()
        var searches = recentSearches
        searches.removeAll { $0.caseInsensitiveCompare(term) == .orderedSame }
        searches.insert(term, at: 0)
        keepSearches(Array(searches.prefix(8)))
        save()
    }

    /// The rounds a sale runs through as the reader keeps them, in that
    /// order: the six, then their own (Settings › Ticket Rounds)
    /// (``SaleRounds``), synced with the library.
    var saleRounds: [SaleRound] {
        let text = settings?.saleRounds ?? ""
        if let keptRounds, keptRounds.text == text { return keptRounds.rounds }
        let rounds = SaleRounds.whole(SaleRounds.rounds(inText: text))
        keptRounds = (text, rounds)
        return rounds
    }

    /// ``saleRounds`` as last read from its column: a round's page asks it
    /// with every drawing, and the column is JSON.
    @ObservationIgnored private var keptRounds: (text: String, rounds: [SaleRound])?

    /// Keeps `rounds` as the reader's rounds, in that order — and as the
    /// order every list of rounds reads from now on (``SaleRounds/inForce``).
    /// Entries keep the round and the rule they were written with
    /// (``LotteryEntry/firstCome``): a round taken out here stays on them.
    ///
    /// As ``setTracking(_:for:)`` does, only what `rounds` changed in the list
    /// it was made from is laid over one iCloud has just landed.
    func setSaleRounds(_ rounds: [SaleRound]) {
        let drawn = saleRounds
        database.takeImport()
        let held = saleRounds
        let rounds = SaleRounds.whole(held == drawn ? rounds : Tracking.list(held, changedFrom: drawn, to: rounds))
        guard rounds != saleRounds else { return }
        makeSettingsRow().rounds = Stamped(rounds)
        SaleRounds.inForce = rounds.map(\.name)
        save()
    }

    /// Adds a round the reader named at the end of the list, after the six
    /// and their own before it, where Ticket Rounds lets them move it among
    /// their own, and hands it back; nil where the name is
    /// empty or taken (``SaleRounds/isTaken(_:among:)``).
    @discardableResult
    func addSaleRound(named name: String, isFirstCome: Bool) -> SaleRound? {
        guard let name = SaleRound.typedName(name), !SaleRounds.isTaken(name, among: saleRounds) else { return nil }
        let round = SaleRound(name: name, isFirstCome: isFirstCome)
        setSaleRounds(saleRounds + [round])
        return round
    }

    /// Who is in each group the reader has said so of (``PerformerGroup``),
    /// synced with the library — what every count of performers reads a bill
    /// through (``PerformerCounting``).
    var performerGroups: PerformerGroups {
        let text = settings?.performerGroups ?? ""
        if let keptGroups, keptGroups.text == text { return keptGroups.groups }
        let groups = PerformerGroups(PerformerGroupText.groups(inText: text))
        keptGroups = (text, groups)
        return groups
    }

    /// ``performerGroups`` as last read from its column: every event the
    /// Passport counts asks it, and the column is JSON.
    @ObservationIgnored private var keptGroups: (text: String, groups: PerformerGroups)?

    /// Keeps `members` as who is in `group` — and `group` as no group at all
    /// where nobody is, not suggested again (``PerformerGroups/dismissed``).
    func setMembers(_ members: [String], of group: String) {
        changeGroups { PerformerGroups.setting(members, of: group, in: $0) }
    }

    /// Takes back that `name` is no group (``PerformerGroups/dismissed``).
    func suggestGroup(_ name: String) {
        changeGroups { PerformerGroups.suggesting(name, in: $0) }
    }

    private func changeGroups(_ change: ([PerformerGroup]) -> [PerformerGroup]) {
        database.takeImport()
        let kept = performerGroups.kept
        let groups = change(kept)
        guard groups != kept else { return }
        makeSettingsRow().groups = Stamped(groups)
        save()
    }

    func clearRecentSearches() {
        keepSearches([])
        save()
    }

    /// Dated no earlier than what is listed, which an older build may have
    /// left on the settings by a clock that ran ahead: the list there would
    /// go on answering over this one.
    private func keepSearches(_ searches: [String]) {
        let row = makeRecentsRow()
        row.searches = Stamped(searches, at: max(.now, recents.searches.modified))
    }

    /// Writes an event's facts into its row, which is what makes them worth
    /// saving and syncing.
    ///
    /// A copy read from the page before the row's own was is folded under
    /// the row rather than over it: a screen hands in the copy it holds — a
    /// round's page left open while the page was read again, or another
    /// device's newer read synced in — and folded over, its older times and
    /// read went back into the row with every heart or ticket saved from it.
    ///
    /// `isFresh` where the copy was read off the site just now, as an import's
    /// is, and so says more than a listing row held; a screen's own copy may be
    /// the older of the two.
    private func keep(_ event: Event, in row: LibraryEvent, isFresh: Bool = false) {
        let known = row.facts
        write(known.map { known in
            if event.isDetailed, let held = known.readAt, (event.readAt ?? .distantPast) < held {
                return event.merging(known)
            }
            return isFresh || known.isDetailed || event.isDetailed ? known.merging(event) : event.merging(known)
        } ?? event, into: row)
    }

    /// The one way an event's facts are put into its row.
    private func write(_ facts: Event, into row: LibraryEvent) {
        // Every note writes its event's facts again, and most leave the clock
        // as it was.
        if !holdsFacts(inRow: row.eventID) || row.timeZoneID != facts.timeZone.identifier {
            owesClocksRevision = true
        }
        row.write(facts)
        // Before the save that would say so: an import reads the library
        // back (``needsReading``) between taking the events in and saving.
        converted[row.eventID] = nil
        forgetKeptLists()
    }

    /// Folds a freshly imported copy of an event back in, wherever it is held.
    ///
    /// Every read of an event's own page arrives here, so this is also where
    /// the read is written down — see ``isStale(_:)`` for what that decides —
    /// and where a page that says something new is a version of its Edit
    /// History (``editHistory(of:)``).
    /// `asked` is when the page was asked for, so a read the cache was
    /// cleared under is not stamped fresh on its way in.
    ///
    /// A read that found nothing new leaves the row alone — see
    /// ``Event/isSameRead(as:)`` — and is still written down as a read.
    ///
    /// Folded into the row as it stands, not the copy the read began from:
    /// a placing that put the hall on its own clock while the page was being
    /// read would otherwise be undone by it, the event back on Tokyo time.
    ///
    /// `announcing` where nobody is looking at the event as it lands —
    /// Refresh's pass over every page — so a kept event found moved is said
    /// (``onMoved``). Not from its own sheet, which is showing it.
    func apply(_ imported: Event, asked: Date, announcing: Bool = false) {
        database.takeImport()
        pageReads?.record(imported.id, asked: asked)
        editHistories?.record(imported)
        if let row = rows[imported.id], let held = row.facts {
            let read = held.merging(imported)
            guard !read.isSameRead(as: held) else { return }
            write(read, into: row)
            if announcing { noticeMove(from: held, to: read) }
        } else if let entry = entries[imported.id], entry.inLibrary || entry.isFavorite {
            // Kept, its facts not here yet (``LibraryEntry/kept``): they are
            // now. Held with the searches instead, the read was never shown —
            // the entry's own copy is asked first — nor kept, so every
            // refresh read the page again. The row still on its way is a
            // second about one event, folded as any two are.
            let held = entry.kept
            let read = held?.merging(imported) ?? imported
            write(read, into: makeRow(for: imported.id))
            if announcing, let held { noticeMove(from: held, to: read) }
        } else {
            seen[imported.id] = seen[imported.id]?.merging(imported) ?? imported
        }
    }

    // MARK: - Importing

    /// Imports one event's own page: the times, billing and head count a
    /// search row does not carry — its hall's page read once for the run
    /// `halls` is of, where it is one of a run. Throws where Eventernote did
    /// not answer, for the run to tell a refusal from a page that failed
    /// (``placeAdded(_:)``).
    ///
    /// One read per event at a time: a second caller joins the one running and
    /// is told what it came to, the way a pull on Following joins
    /// ``FollowedDates``' read — two answers landing over each other would be
    /// two requests for one page and a race over which copy is kept. An
    /// arrival and the sheet opened on it are two such callers.
    func loadDetail(for event: Event, halls: EventernoteClient.HallPages? = nil) async throws -> Event {
        if let running = detailReads[event.id] { return try await running.value }
        let client = client
        let task = Task { () -> Event in
            let asked = Date.now
            let imported = try await client.detail(for: event, halls: halls)
            apply(imported, asked: asked)
            save()
            return imported
        }
        detailReads[event.id] = task
        defer { detailReads[event.id] = nil }
        return try await task.value
    }

    /// Reads an event known only by its id — a link pasted into Search — and
    /// holds on to it as a search result is held, the read written down, so
    /// its sheet opens on it without asking the site again.
    func readEvent(id: Event.ID) async throws -> Event {
        let asked = Date.now
        let imported = try await client.event(id: id)
        apply(imported, asked: asked)
        save()
        return event(id: id) ?? imported
    }

    /// Whether an event's own page is worth reading again by itself — which is
    /// what an event's sheet asks as it opens.
    ///
    /// Stale once this device's last read of it is more than
    /// ``PageReads/freshness`` old, or when there is no read written down at
    /// all, which is every event imported before this build kept them. Only
    /// the app's own reading asks this: a refresh the reader asked for reads
    /// regardless.
    func isStale(_ event: Event) -> Bool {
        guard let pageReads else { return false }
        return !pageReads.isFresh(event.id)
    }

    /// When the event's page was last read from Eventernote, for the line
    /// under Refresh in its sheet's menu.
    ///
    /// The later of this device's last read and the copy's own ``Event/readAt``.
    /// Neither alone: `readAt` moves only when a read finds something new — a
    /// read that finds the page unchanged writes nothing — so a page just
    /// refreshed would still say days; and this device's stamps are kept a
    /// week and gone after Clear Cache, where the copy may have been read on
    /// another device since.
    func lastRead(of event: Event) -> Date? {
        [pageReads?.lastRead(event.id), event.readAt].compactMap(\.self).max()
    }

    /// How one read of an event's page ended, for the sheet that asked.
    enum PageRead {
        case updated
        case failed(String)
    }

    /// Reads one event's own page again for a sheet that is open on it.
    ///
    /// The copy already held stays whatever happens — the sheet goes on showing
    /// it, with the reason underneath.
    ///
    /// **The request runs as a task of its own, out of reach of the caller's
    /// cancellation.** A pull on the sheet runs inside `.refreshable`, and
    /// SwiftUI cancels that action when the screen under it changes while it
    /// is running — which this sheet does the moment a read starts, since its
    /// footnote says so. The cancellation reached the request, URLSession
    /// dropped it, and the pull ended in neither an answer nor an error: the
    /// reader saw nothing happen at all. ``FollowedDates`` reads the same way,
    /// for its own reasons, which is why its pull never went quiet. A read
    /// that outlives its sheet still lands in the library and is still
    /// reported, which is true either way (``loadDetail(for:halls:)``).
    func reloadDetail(for event: Event) async -> PageRead {
        do {
            _ = try await loadDetail(for: event)
            return .updated
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Brings the library up to date — the one thing this screen asks for.
    ///
    /// It takes two passes, in this order: the linked account's own list first,
    /// so whatever it adds is in the library, and then each event's own page for
    /// the times, billing and head count a listing row never carries.
    ///
    /// A linked account is required. Without one there is no list to read, and
    /// the second pass alone is not what the reader is asking for when they tap
    /// Refresh; an event they added from Search still fills its own page in when
    /// they open it, through ``reloadDetail(for:)``.
    ///
    /// Only imported fields are replaced. On failure the previous snapshot and
    /// its timestamp are kept: the app reports when it last *succeeded*, never
    /// that what it holds is current. A pass the site refused for being asked
    /// too often is the last: the next would be refused too, and asking only
    /// lengthens it.
    ///
    /// Answers whether it ran at all — a tap while one is already going, or
    /// with no account to read, is not a refresh worth a notice.
    @discardableResult
    func refresh() async -> Bool {
        // A read the app started by itself is let finish first, so an account
        // linked while it ran is read whole after it rather than not at all.
        await accountRead?.value
        guard !isRefreshing, let handle = eventernoteHandle else { return false }
        isRefreshing = true
        refreshFailure = nil
        importSummary = nil
        defer {
            isRefreshing = false
            refreshStage = nil
        }

        let (followed, accountRefused) = await refreshAccount(restoring: true)

        // A history that failed still leaves events worth re-reading, so the
        // second pass runs either way and the first failure is the one
        // reported — unless what failed it was the site asking for quiet.
        var landed = false
        var isRefused = accountRefused
        if !isRefused {
            let history = await importHistory(restoring: true)
            isRefused = history.isRefused
            if let taken = history.taken {
                // An account with nothing on it yet was read all the same.
                landed = true
                if taken.read > 0 {
                    importSummary = ImportSummary(read: taken.read, added: taken.added.count)
                }
            }
        }
        if !isRefused, await reimportDetails() { landed = true }

        // The summary is the history's, written only where it read something.
        // Follows adopted beside a history that reached nothing still have
        // something to report, so they are folded in either way.
        if followed > 0 {
            landed = true
            var summary = importSummary ?? ImportSummary(read: 0, added: 0)
            summary.followed = followed
            importSummary = summary
        }

        // The timestamp moves only when something actually arrived, so a run
        // that reached nothing cannot pass itself off as a successful refresh.
        // Saved either way, for the history's own stamp.
        if landed, let row = recentsRow(of: handle) { row.lastRefreshed = .now }
        save()
        guard landed else { return true }
        placeArrivedVenues()
        return true
    }

    /// Sends the import's new halls off to Maps, and does not wait for them.
    ///
    /// Behind the import rather than inside it, for two reasons. The reader is
    /// watching a Refresh button, and a hall a second is not what they are
    /// waiting on — the events are already in their library, and the map under
    /// one of them is the only thing still missing. And an import that reached
    /// Eventernote has done what it said it would; a Maps run that fails
    /// afterwards is not a failed import and must not be reported as one.
    ///
    /// Only what has no answer yet, which is what makes it safe to do without
    /// being asked — see ``VenuePlaces/placeUnplaced(_:onProgress:)``. The
    /// second import of a library that has not moved asks Maps nothing, says
    /// nothing, and mirrors nothing.
    private func placeArrivedVenues() {
        let previous = venuePlacement
        previous?.cancel()
        venuePlacement = Task { [weak self] in
            // The run this replaces is let stop first: it says it is asking
            // until it has, and asked beside it this one took that for a
            // refresh already going and placed nothing.
            await previous?.value
            guard let self, venues != nil, !Task.isCancelled, !isRefreshingVenues else { return }
            let outcome = await venues?.placeUnplaced(placeableEvents) { progress in
                self.venueStatus = progress
            }
            // Before the report and its early return: a run that placed
            // nothing new may still have settled which clock a hall abroad
            // keeps, and the events there are owed that.
            if retimeEvents() { save() }
            // Replaced: what came of it is the next run's to say and mirror.
            guard !Task.isCancelled else {
                venueStatus = nil
                return
            }
            // Nothing to ask about is nothing to report: a status here would
            // put "Placed 0 of 0 venues" under a Settings row that had done
            // no work, where nil correctly leaves it saying what it would do.
            guard let outcome, outcome != .refreshed(found: 0, of: 0) else {
                venueStatus = nil
                return
            }
            venueStatus = outcome
            // The one mirror the whole run gets, for the reason a refresh from
            // Settings mirrors once at the end rather than per hall.
            await mirrorCalendar()
        }
    }

    /// Finds the hall of an event the reader has just put in their library,
    /// without being asked and without holding anything up.
    ///
    /// An import places the halls it brings in — ``placeArrivedVenues()`` —
    /// and an event added by hand from Search was the one way into the library
    /// that placed nothing. It sat there unplaced: no dot on the Passport's
    /// map, and a calendar entry carrying the hall's name and no place, until
    /// the reader happened to open its sheet or asked Settings to go over
    /// every hall they hold. Adding an event is the reader saying they mean to
    /// go, which is the same standing an import's arrival has, so it is placed
    /// on the same terms.
    ///
    /// Two requests rather than one, because a search row carries no address:
    /// Eventernote publishes that on the event's own page, and nothing is
    /// placed without one. So the page is read first wherever the row never
    /// carried it — which is also what fills in the times the Passport adds
    /// up, and the billing its sheet lists.
    ///
    /// Queued and taken one at a time, because a reader can add a screenful of
    /// rows faster than either site answers and a burst of searches is exactly
    /// what gets this app throttled — with ``VenuePlaces/pace`` between them,
    /// since each is a run of one to Maps. Once Eventernote refuses a page, no
    /// other is asked for in this run: an event still waiting is placed only
    /// where its address is held, and read as it is opened. Never upgraded from
    /// the block to the building, for the reason an import's run never is: that
    /// one is the sheet's to ask, for the hall in front of the reader.
    private func placeAdded(_ event: Event) {
        guard venues != nil, !arrivals.contains(event.id) else { return }
        arrivals.append(event.id)
        // One runner, whatever it is handed. A second would be two bursts
        // rather than one queue.
        guard arrivalPlacement == nil else { return }
        arrivalPlacement = Task { [weak self] in
            let halls = EventernoteClient.HallPages()
            var isRefused = false
            while let next = self?.arrivals.first {
                self?.arrivals.removeFirst()
                await self?.placeArrival(next, halls: halls, isRefused: &isRefused)
                if self?.arrivals.isEmpty == false { try? await Task.sleep(for: VenuePlaces.pace) }
            }
            self?.arrivalPlacement = nil
        }
    }

    /// One arrival: its own page wherever the row it came from carried no
    /// address, and then its hall.
    ///
    /// Read afresh rather than taken as handed in, because the reader may have
    /// taken it back out again while the queue was working — and an event no
    /// longer theirs is not one to go asking about.
    private func placeArrival(_ id: Event.ID, halls: EventernoteClient.HallPages, isRefused: inout Bool) async {
        guard var event = event(id: id), isInLibrary(event) else { return }
        if event.publishedAddress == nil {
            guard !isRefused else { return }
            do {
                event = try await loadDetail(for: event, halls: halls)
            } catch {
                isRefused = EventernoteClient.Failure.isRefusal(error)
                return
            }
        }
        guard event.publishedAddress != nil else { return }

        let outcome = await venues?.placeUnplaced([event]) { _ in }
        // `placeUnplaced` deliberately says nothing on ``VenuePlaces/placings``
        // — a run of hundreds would ask for hundreds of mirrors — so the entry
        // this has just given a place to is mirrored from here. Only where
        // something was actually placed: a hall already known is no news, and
        // neither is a hall nobody can find.
        if case .refreshed(let found, _) = outcome, found > 0 {
            if retimeEvents() { save() }
            mirrorSoon()
        }
    }

    /// Re-reads the linked account's own page: the name and picture the Me
    /// screen captions it with, and the performers the account lists as
    /// favourites.
    ///
    /// One request, against a history that takes several — and it is what fills
    /// the name and picture in for an account linked before the app kept them,
    /// without asking the reader to link it again. A page that will not load
    /// leaves what is already held and is not reported: a refresh is about the
    /// library, and failing it over a portrait would be the wrong thing to tell
    /// the reader. A refusal is, since it ends the read.
    ///
    /// Returns how many performers this pass newly followed — `restoring`
    /// the ones the reader unfollowed only where they asked for the read (see
    /// ``adoptFollows(_:restoring:)``) — and whether the site refused it for
    /// being asked too often.
    private func refreshAccount(restoring: Bool) async -> (followed: Int, isRefused: Bool) {
        guard let handle = eventernoteHandle else { return (0, false) }
        let read: EventernoteProfile
        do {
            read = try await client.profile(forUser: handle)
        } catch {
            guard EventernoteClient.Failure.isRefusal(error) else { return (0, false) }
            refreshFailure = error.localizedDescription
            return (0, true)
        }
        // Let go of, or another linked, while the page was on its way — see
        // ``importHistory(restoring:)``.
        guard let row = recentsRow(of: handle) else { return (0, false) }

        let profile = LinkedProfile(name: read.name, avatarURL: read.avatarURL)
        let changedProfile = profile != recents.profile
        if changedProfile { row.profile = profile }

        let follows = adoptFollows(read.favoritePerformers, restoring: restoring)
        if changedProfile || follows.changed { save() }
        return (follows.added, false)
    }

    /// Follows the performers the linked account has favourited on Eventernote.
    ///
    /// The two lists stay distinct — the account's favourites are Eventernote's
    /// and this app only ever reads them; following is the reader's own record,
    /// kept here. What this does is bring the second in line with the first:
    ///
    /// - The favourites are taken as they stand. Somebody unfollowed here comes
    ///   back if the account still favourites them, because the account is what
    ///   the reader is asking to be followed when they tap Refresh — and it is
    ///   the only way back for somebody they took out and then wanted again.
    ///   Unfollowing for good means unfavouriting them on the site too. Only
    ///   where the reader asked, though (`restoring`): a read the app made by
    ///   itself (``refreshAccountIfStale()``) leaves them unfollowed, for the
    ///   reason ``adopt(_:restoring:)`` leaves an event out.
    /// - An import still only ever adds. A performer dropped from the
    ///   favourites on the site is not unfollowed here: that would also reach
    ///   everyone the reader followed in Eventrail alone, since the site never
    ///   lists those.
    ///
    /// The favourites block prints no kana reading, so a profile already held —
    /// which came from performer search and carries one — is left alone rather
    /// than overwritten with the thinner copy.
    ///
    /// Returns how many this pass followed, and whether anything at all
    /// changed — naming somebody the archive was already following but could not
    /// name is a write with nothing to announce.
    func adoptFollows(
        _ performers: [PerformerProfile], restoring: Bool
    ) -> (added: Int, changed: Bool) {
        guard !performers.isEmpty else { return (0, false) }
        database.takeImport()
        let now = Date.now
        var added = 0
        var changed = false

        for performer in performers {
            if !restoring, performerRows[performer.id]?.follow?.value == false { continue }
            let row = makePerformerRow(for: performer.id)
            // Anything but an existing `true` is written: a missing record is
            // the first read of them, and a tombstone is undone by the same act
            // that would have to undo it — asking Eventernote again.
            if row.follow?.value != true {
                beginFollow(row, at: now)
                added += 1
                changed = true
            }
            guard row.profile == nil else { continue }
            // Also reaches a follow recorded before the app kept profiles, which
            // until now had an actor id and no way to name it.
            row.profile = performer
            changed = true
        }

        return changed ? (added, true) : (0, false)
    }

    /// The events whose own page is worth asking for.
    ///
    /// An upcoming event can still change — Eventernote announces times and
    /// venues late — so those are always re-read. A past event that has already
    /// been read is settled, and re-reading nine hundred of them on every
    /// refresh would be a great many requests for facts that cannot move.
    /// One never read is fetched whenever it falls, which is what fills in a
    /// freshly imported history; a page that fails stays undetailed and is
    /// picked up again by the next refresh. So is one the account's list says
    /// has moved, whose page was not read again before its day went by
    /// (``Event/isOwedRead``).
    ///
    /// Not held to ``PageReads/freshness``, however recently a page was read:
    /// this is the reader tapping Refresh, and a refresh they asked for reads
    /// what they asked it to. The window governs only what the app reads by
    /// itself — see ``isStale(_:)``.
    private var needsReading: [Event] {
        library.filter { $0.isUpcoming || !$0.isDetailed || $0.isOwedRead }
    }

    /// Reads those pages a few at a time, reporting whether any of them
    /// arrived — none where there was none to read, so a run that failed to
    /// reach the history is not called a success by a library with nothing
    /// upcoming in it. An event whose page failed keeps the copy already held.
    ///
    /// Stops handing out pages the moment the site says it is being asked too
    /// often. The four already in flight are let finish, and everything not
    /// reached keeps what it had — the next refresh picks it up, and carrying
    /// on would only have been refused for longer.
    private func reimportDetails() async -> Bool {
        let events = needsReading
        guard !events.isEmpty else { return false }
        refreshStage = .reimporting(read: 0, total: events.count)

        let client = client
        // Each hall's page read once for the run — see ``EventernoteClient/HallPages``.
        let halls = EventernoteClient.HallPages()
        let asked = Date.now
        let inFlight = 4
        var read = 0
        var landed = 0
        var throttled = false

        await withTaskGroup(of: (event: Event?, throttled: Bool).self) { group in
            var next = events.startIndex
            func addTask() {
                guard next < events.endIndex else { return }
                let event = events[next]
                next = events.index(after: next)
                group.addTask {
                    do {
                        return (try await client.detail(for: event, halls: halls), false)
                    } catch {
                        return (nil, EventernoteClient.Failure.isRefusal(error))
                    }
                }
            }

            for _ in 0 ..< min(inFlight, events.count) { addTask() }
            for await result in group {
                read += 1
                if let event = result.event {
                    apply(event, asked: asked, announcing: true)
                    landed += 1
                }
                if result.throttled { throttled = true }
                refreshStage = .reimporting(read: read, total: events.count)
                if !throttled { addTask() }
            }
        }

        if throttled, refreshFailure == nil {
            refreshFailure = Self.refusedPartway
        }

        guard landed > 0 else {
            if refreshFailure == nil {
                refreshFailure = String(localized: "Could not reach Eventernote. Showing the last import.")
            }
            return false
        }
        // Some pages landed and some did not. "Updated" would say every event
        // on screen is current, when the ones that failed are still showing
        // their last read.
        let missed = events.count - landed
        if missed > 0, refreshFailure == nil {
            refreshFailure = String(localized: "\(missed) of \(events.count) event pages could not be read. Those events keep what was read before.")
        }
        return true
    }

    /// Said where the site refused a run for asking too often once some of it
    /// had arrived.
    private static var refusedPartway: String {
        String(localized: "Eventernote is asking the app to slow down. What did arrive was kept; try again in a few minutes.")
    }

    // MARK: - The linked Eventernote account

    /// Confirms a handle names a real account, without recording anything.
    ///
    /// The reader sees who they are about to link before the app commits to it —
    /// handles are short and easy to mistype, and a wrong one would otherwise
    /// import a stranger's history into their library.
    func lookUpAccount(_ typed: String) async throws -> EventernoteProfile {
        guard let handle = EventernoteClient.Account.normalized(typed) else {
            throw EventernoteClient.Failure.unreadable
        }
        return try await client.profile(forUser: handle)
    }

    func link(_ profile: EventernoteProfile) {
        database.takeImport()
        let shown = LinkedProfile(name: profile.name, avatarURL: profile.avatarURL)
        if profile.handle != eventernoteHandle {
            let settings = makeSettingsRow()
            settings.eventernoteAccount = Stamped<String?>(profile.handle)
            settings.eventernoteProfile = shown
            forgetLastRead(on: settings)
            importSummary = nil
            refreshFailure = nil
        }
        // Re-linking the same account is not a reason to import it again, but the
        // reader has just looked at a fresh copy of their page — it is the newest
        // the app will have until the next refresh, so it is kept either way.
        let row = makeRecentsRow()
        row.turn(to: profile.handle)
        row.profile = shown
        save()
    }

    /// Forgets the account. What it already imported stays: those events are in
    /// the library now, and unlinking is about where the app looks next, not
    /// about undoing what the reader has collected.
    func unlinkAccount() {
        database.takeImport()
        guard eventernoteHandle != nil, let settings = settingsRow else { return }
        // A nil inside the stamp rather than a dropped record, so the unlink
        // reaches the other device instead of being merged away.
        settings.eventernoteAccount = Stamped<String?>(nil)
        settings.eventernoteProfile = nil
        forgetLastRead(on: settings)
        recentsRow?.turn(to: "")
        importSummary = nil
        refreshFailure = nil
        accountEvents?.clear()
        save()
    }

    /// What an older build dated here was of the account let go of.
    private func forgetLastRead(on settings: LibrarySettings) {
        if settings.lastRefreshed != nil { settings.lastRefreshed = nil }
        if settings.lastImported != nil { settings.lastImported = nil }
    }

    /// The row a read of `handle` is written down on — or nil where that
    /// account was let go of, or another linked, while the read was on its
    /// way: here, or on another device whose word iCloud has landed and
    /// nothing has read yet.
    private func recentsRow(of handle: String) -> LibraryRecents? {
        database.takeImport()
        guard eventernoteHandle == handle else { return nil }
        let row = makeRecentsRow()
        row.turn(to: handle)
        return row
    }

    /// The events among `library` that the linked account did not list when
    /// this device last read its history whole — what to mark on Eventernote
    /// for the account to carry them too, since nothing here writes to it. Nil
    /// where there is no such read to go by: no account linked, or none read
    /// to its end on this device yet.
    func notOnAccount(_ library: [Event]) -> [Event]? {
        guard let handle = eventernoteHandle,
              let listed = accountEvents?.listing(for: handle)?.events
        else { return nil }
        return library.filter { !listed.contains($0.id) }
    }

    /// Whether this event is kept here and was not on the linked account at
    /// its last whole read — see ``notOnAccount(_:)``.
    func isNotOnAccount(_ event: Event) -> Bool {
        guard isInLibrary(event) else { return false }
        return notOnAccount([event])?.isEmpty == false
    }

    /// When the account was last read whole on this device, which is how
    /// current ``notOnAccount(_:)`` is.
    var accountListingRead: Date? {
        eventernoteHandle.flatMap { accountEvents?.listing(for: $0)?.read }
    }

    /// Imports every event the linked account is listed as attending.
    ///
    /// Two rules keep this from talking over the reader:
    ///
    /// - An event they removed is imported again, because the account still
    ///   lists it and the account is what they asked to be read. What a removal
    ///   settles is their own devices, through the tombstone a merge honours;
    ///   nothing here has ever claimed it settles Eventernote too.
    /// - A page that fails does not discard the pages that worked. The import
    ///   adopts what it read and says it stopped short.
    ///
    /// What the reader wrote — a note, a ticket status — is never written by an
    /// import at all. Nor is anything else: an import used to rule on the
    /// tracking they had left blank, and there is nothing left for it to rule
    /// on, because putting the event in the library is the whole of what the
    /// account evidences.
    ///
    /// `restoring` is ``adopt(_:restoring:)``'s.
    private func importHistory(restoring: Bool) async -> HistoryRead {
        guard let handle = eventernoteHandle else { return HistoryRead() }
        refreshStage = .readingHistory(read: 0, total: 0)

        var imported: [Event] = []
        var page = 1
        var reached = false
        /// Whether the run reached the history's last page, rather than
        /// stopping at a page that failed.
        var whole = false
        var isRefused = false

        while eventernoteHandle == handle {
            let read: EventernotePage<Event>
            do {
                read = try await client.events(forUser: handle, page: page)
            } catch {
                isRefused = EventernoteClient.Failure.isRefusal(error)
                refreshFailure = switch (page == 1, isRefused) {
                case (true, true): error.localizedDescription
                case (true, false): String(localized: "Could not reach Eventernote. Nothing was imported.")
                case (false, true): Self.refusedPartway
                case (false, false):
                    String(localized: "Eventernote stopped answering partway through. What did arrive was imported.")
                }
                break
            }
            reached = true
            imported += read.items
            refreshStage = .readingHistory(read: imported.count, total: max(read.total, imported.count))
            // An empty page ends the run even if the site's own count disagrees,
            // so a miscounted total cannot spin this forever.
            guard read.hasMore, !read.items.isEmpty else {
                whole = true
                break
            }
            page += 1
            try? await Task.sleep(for: ListingCache.pace)
        }

        // Stamped whenever the site answered, an empty history included:
        // it is when the account was last read, which is what
        // ``refreshAccountIfStale()`` goes by, and an account with nothing on
        // it would otherwise be read again at every chance.
        //
        // Not where the account was let go of, or another linked, while the
        // pages were on their way: Delete All unlinks it so that nothing
        // comes straight back, and a read already under way — the app's own,
        // every few hours — would have put the account's events back after
        // it, a Refresh every one of them.
        guard reached, let row = recentsRow(of: handle) else { return HistoryRead(isRefused: isRefused) }
        row.lastImported = .now
        // The site lists the odd event twice, on two adjacent rows of the same
        // page. Adopting it twice is harmless, but counting it twice would
        // overstate what arrived.
        var seen: Set<Event.ID> = []
        let distinct = imported.filter { seen.insert($0.id).inserted }
        // Only whole: a history cut short would have Not on Your Account name
        // what the account does list.
        if whole { accountEvents?.record(seen, for: handle) }
        return HistoryRead(taken: (distinct.count, adopt(distinct, restoring: restoring)), isRefused: isRefused)
    }

    /// What a read of the account's history came to.
    private struct HistoryRead {
        /// How many events it read and which of them it added, so
        /// ``refresh()`` knows whether the pass is worth stamping — nil where
        /// the site could not be reached at all.
        var taken: (read: Int, added: [Event])?
        /// Whether the site refused a page for being asked too often, after
        /// which nothing more is asked of it.
        var isRefused = false
    }

    /// Folds an imported history into the archive under the rules above, and
    /// answers the events it grew the library by.
    ///
    /// Nothing but membership and the event's own facts is written. An import
    /// used to fill in the tracking the reader had left blank — how interested
    /// they were, whether they turned up — and there is nothing left to fill:
    /// putting the event in the library is the whole of what the account
    /// evidences, and the badge is read from that. What the reader wrote
    /// themselves was never an import's to touch and still is not.
    ///
    /// A removal is not permanent. The account's history is what the reader is
    /// asking for when they tap Refresh, so an event they took out comes back
    /// if Eventernote still lists it (`restoring`) — the same rule the
    /// favourites follow. Taking one out for good means taking it off the
    /// account, and an event that was never on it stays gone. A read the app
    /// made by itself (``refreshAccountIfStale()``) restores nothing: only an
    /// event this device has no removal of (``departedEvents``) is added. Read
    /// every few hours, it would otherwise put back within the day every
    /// event the reader took out of a list the account still carried, on
    /// every device — the reader not having asked for anything.
    @discardableResult
    func adopt(_ imported: [Event], restoring: Bool) -> [Event] {
        database.takeImport()
        let departed = restoring ? [] : departedEvents
        var added: [Event] = []

        for event in imported {
            // Only an event kept before this read can have moved: one that
            // arrives with it is no news. Read only where somebody listens,
            // and only for what is still to come — a history is hundreds.
            let held = onMoved != nil && event.isUpcoming && isInLibrary(event) ? rows[event.id]?.facts : nil
            keep(event, in: makeRow(for: event.id), isFresh: true)
            if let held, let read = rows[event.id]?.facts { noticeMove(from: held, to: read) }
            guard !isInLibrary(event), !departed.contains(event.id) else { continue }
            edit(event) { $0.inLibrary = true }
            added.append(event)
        }
        return added
    }

    // MARK: - Reading the account by itself

    /// Reads the linked account's lists again by itself — the events it is
    /// listed as attending and the performers it favourites — once they were
    /// last read more than ``Freshness/window`` ago: as the app opens and
    /// comes back (``RootView``), so what the reader marked on Eventernote
    /// meanwhile arrives without a trip to the Me card's Refresh.
    ///
    /// Lighter than ``refresh()``, which the reader asks for: the account's
    /// page and its history, and the pages of what arrived — a few, one at a
    /// time, as an event added from Search has its own read (``placeAdded(_:)``)
    /// — and not every upcoming event's page again, which each sheet reads
    /// again as it opens once stale (``isStale(_:)``). Past the few, an event
    /// that arrived is read as it is opened, or by Refresh.
    ///
    /// It only adds — see ``adopt(_:restoring:)`` — and, where this device
    /// syncs, not before it has heard from iCloud once (``awaitsFirstFetch(syncing:fetched:status:)``):
    /// a device set up afresh hears of the account before it hears of the
    /// removals, and every event it then added would be newer than the
    /// removal on every device. ``RootView`` asks again as iCloud answers. A read
    /// that did not get through is tried again no sooner than
    /// ``accountRetryPatience`` on, so a phone offline is not told so on every
    /// return to the app.
    ///
    /// Each time the app opens, it gives iCloud a moment first
    /// (``importWait(syncing:fetched:status:opened:at:)``): an event the
    /// account lists and this device only has hearted is written as added, and
    /// CloudKit keeps whichever whole entry arrives last, so one written
    /// before this device had heard of the seat typed on another put the
    /// entry back without it.
    ///
    /// Answers whether it ran.
    @discardableResult
    func refreshAccountIfStale() async -> Bool {
        guard owesAccountRead else { return false }
        while let wait = Self.importWait(syncing: iCloudSyncEnabled, fetched: lastFetched, status: syncStatus,
                                         opened: opened) {
            // An import meanwhile has ``RootView`` ask again, and that ask
            // finds nothing to wait for; this one then finds nothing owed.
            // Left for the background, coming back asks again too.
            guard (try? await Task.sleep(for: .seconds(wait))) != nil,
                  UIApplication.shared.applicationState != .background
            else { return false }
        }
        guard owesAccountRead else { return false }
        await readAccount()
        return true
    }

    private var owesAccountRead: Bool {
        !isRefreshing && eventernoteHandle != nil
            && Self.owesAccountRead(lastImported: recents.lastImported, lastTried: accountReadTried,
                                    waitsOnCloud: Self.awaitsFirstFetch(syncing: iCloudSyncEnabled,
                                                                        fetched: lastFetched,
                                                                        status: syncStatus))
    }

    /// The same read, asked for by the reader — Not on Your Account's
    /// Refresh, once they have marked events on the site — so held to no
    /// window.
    ///
    /// Still the lighter read rather than ``refresh()``, and it still only
    /// adds: putting back what the reader took out is Refresh's alone. Asked
    /// while the app's own read is going, it waits for that one and ends with
    /// it.
    ///
    /// Answers whether it ran.
    @discardableResult
    func readAccountNow() async -> Bool {
        if let accountRead {
            await accountRead.value
            return true
        }
        guard !isRefreshing, eventernoteHandle != nil else { return false }
        await readAccount()
        return true
    }

    private func readAccount() async {
        accountReadTried = .now
        // Before the task starts, so a second ask in the same moment — the
        // launch and the first return to the app both ask — finds it running.
        isRefreshing = true
        refreshFailure = nil
        // A task of its own, which ``refresh()`` waits on.
        let read = Task { await readAccountLists() }
        accountRead = read
        await read.value
        accountRead = nil
    }

    /// Whether the account's lists are owed a read the app makes by itself:
    /// never read, or not within ``Freshness/window`` — unless one was
    /// tried less than ``accountRetryPatience`` ago, or this device has yet to
    /// hear from iCloud.
    ///
    /// A read dated at a time still to come, by a clock that ran ahead, is
    /// owed another, and that one's own date may not take its place: the later
    /// of two rows' is kept. So this device's last try stands in for it, or
    /// the account would be read all day.
    nonisolated static func owesAccountRead(
        lastImported: Date?, lastTried: Date?, waitsOnCloud: Bool, at now: Date = .now
    ) -> Bool {
        guard !waitsOnCloud else { return false }
        if let lastTried, Freshness.holds(lastTried, within: accountRetryPatience, at: now) { return false }
        guard let lastImported else { return true }
        guard let read = lastImported > now ? lastTried : lastImported else { return true }
        return !Freshness.holds(read, at: now)
    }

    /// Whether this device is still to hear from iCloud for the first time:
    /// its switch on and nothing fetched — unless iCloud has said nothing will
    /// come (``LibraryDatabase/SyncStatus/mayStillImport``). Waiting on a
    /// device signed out of iCloud, as a simulator is, would wait for good.
    static func awaitsFirstFetch(syncing: Bool, fetched: Date?, status: LibraryDatabase.SyncStatus?) -> Bool {
        guard syncing, fetched == nil else { return false }
        return status?.mayStillImport ?? true
    }

    /// How much longer a read of the account the app makes by itself is put
    /// off for what iCloud may be about to bring — nil once an import has
    /// ended since the app was `opened`, where none will, and after
    /// ``importPatience``: offline, or with iCloud slow, the account is read
    /// all the same.
    static func importWait(syncing: Bool, fetched: Date?, status: LibraryDatabase.SyncStatus?,
                           opened: Date, at now: Date = .now) -> TimeInterval? {
        guard syncing, status?.mayStillImport ?? true, (fetched ?? .distantPast) < opened else { return nil }
        let waited = now.timeIntervalSince(opened)
        // Before it only where the clock was set back.
        guard waited >= 0, waited < importPatience else { return nil }
        return importPatience - waited
    }

    /// The longest iCloud is waited on. An import usually ends within a few
    /// seconds of the app opening.
    nonisolated static let importPatience: TimeInterval = 20

    /// How long after a read of the account the app made by itself it tries
    /// again — after one that did not get through, since one that did is not
    /// owed another for ``Freshness/window``.
    nonisolated static let accountRetryPatience: TimeInterval = 30 * 60

    /// How many of the events a read by itself brought in have their own page
    /// read straight away: the ones still to come first, soonest first, then
    /// the latest gone — a history arriving whole, on a device that never read
    /// it, is not hundreds of pages read unasked.
    private static let arrivalPagesRead = 20

    private func readAccountLists() async {
        defer {
            isRefreshing = false
            refreshStage = nil
        }

        let (followed, accountRefused) = await refreshAccount(restoring: false)
        let history = accountRefused ? HistoryRead(isRefused: true) : await importHistory(restoring: false)
        let added = history.taken?.added ?? []
        // Said on the Me card only where something arrived: a read that found
        // the library as it was leaves the card saying when it was refreshed.
        if !added.isEmpty || followed > 0 {
            importSummary = ImportSummary(read: history.taken?.read ?? 0, added: added.count, followed: followed)
        }
        save()

        // Refused, the pages of what did arrive wait to be opened, or for Refresh.
        guard !history.isRefused else { return }
        let upcoming = added.filter(\.isUpcoming).sortedIndirectly { $0.date < $1.date }
        let past = added.filter { !$0.isUpcoming }.sortedIndirectly { $0.date > $1.date }
        for event in (upcoming + past).prefix(Self.arrivalPagesRead) { placeAdded(event) }
    }

    // MARK: - Syncing

    /// The app is on its way back from the background. Said before anything
    /// held up there goes on (``RootView``): a read of the account waiting on
    /// iCloud as the app was left wakes before the scene is active, and by
    /// the old date would find its wait long over.
    func comesForward() { opened = .now }

    /// Catches up on coming back to the app: tries the store again if it
    /// would not open, starts syncing if the account could not be checked
    /// before, and brings the calendar into line.
    ///
    /// Once syncing, iCloud needs nothing from here — SwiftData imports what
    /// another device wrote and sends what this one has, by itself, and
    /// ``remoteChangesArrived()`` picks up what lands.
    func syncNow() async {
        comesForward()
        // A ticket bought on the other device is a calendar entry owed on this
        // one, so the mirror runs whether or not iCloud is in the picture.
        defer { Task { await mirrorCalendar() } }
        if libraryFileIsBlocked { moveInLibraryFile() }
        if saveFailure != nil { commit() }
        if owesReading { remoteChangesArrived() }
        database.resumeSyncing()
    }

    /// Flushes a pending write immediately.
    ///
    /// Edits are written after a short pause; the app leaving the foreground
    /// cuts that pause short, so the last one is committed here rather than lost.
    /// The calendar owed that edit is brought into line here too: only the
    /// pause cut short would have done it, and an event added just before a
    /// glance at Notification Center had no entry until some later edit.
    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        commit()
        guard owesMirror else { return }
        owesMirror = false
        Task { await mirrorCalendar() }
    }

    /// Another device's changes have landed and been folded in — see
    /// ``LibraryDatabase/onRemoteChanges``.
    private func remoteChangesArrived() {
        reindex()
        if retimeEvents() { save() }
        mirrorSoon()
    }

    /// The events a calendar entry is owed: everything in the library, upcoming
    /// and past alike.
    ///
    /// Adding an event to the library is already the reader saying it is theirs,
    /// and that is the whole of the rule — the mirror does not go on to second-
    /// guess it by tracking field. A past event is mirrored whether or not a
    /// ticket was recorded for it, though only a ticket says the reader went
    /// (``hasAttended(_:)``): kept on Shawn's word once attendance became a
    /// ticket, so the diary holds every event the reader meant to go to and
    /// an entry never disappears the day after for want of a ticket not yet
    /// written down.
    var calendarEvents: [Event] { library }

    /// Brings the calendar into line with the library, or clears it out when
    /// the reader has turned the mirror off.
    ///
    /// Safe to call after any edit: with the mirror off and nothing ever
    /// written, it does nothing at all — in particular it never asks for
    /// calendar permission on its own.
    func mirrorCalendar() async {
        guard let calendar else { return }
        guard calendarSyncEnabled else {
            calendarStatus = await calendar.stop()
            return
        }
        let events = calendarEvents
        // Whatever the sheets have placed, as plain values the mirror can be
        // handed off the main actor — see ``CalendarSync/Place``.
        let places = (venues?.mapItems(for: events) ?? [:]).mapValues { CalendarSync.Place($0) }
        calendarStatus = await calendar.mirror(events, departed: departedEvents, places: places,
                                               color: UIColor(Color.brandTint).cgColor)
    }

    /// The events this device knows have left the library — taken out here,
    /// by Delete All, or on another device and synced in — whose calendar
    /// entries the mirror takes out. Only a removal written down as one: an
    /// entry the reader only hearted, or one an older build left undated,
    /// says nothing about whether the event was ever in the library. See
    /// ``CalendarSync/goes(_:library:departed:)``.
    var departedEvents: Set<Event.ID> {
        Set(entries.compactMap { id, entry in
            !entry.inLibrary && entry.inLibraryChanged != nil ? id : nil
        })
    }

    /// Every event whose hall is worth asking about: the library and the
    /// favorites, which need not be in it — an event favorited out of Search
    /// draws the same map on its own sheet.
    private var placeableEvents: [Event] {
        var seen: Set<Event.ID> = []
        return (library + favorites).filter { seen.insert($0.id).inserted }
    }

    /// Whether there is any hall to ask about. A library of events the site
    /// has not booked a venue for yet is nothing to send Maps after.
    var hasVenuesToPlace: Bool {
        placeableEvents.contains { !$0.venue.isEmpty || $0.publishedAddress != nil }
    }

    /// How the halls the reader holds were placed, and how many are not yet —
    /// what Venue Locations counts beside each of the three answers.
    var venueBreakdown: VenuePlaces.Breakdown {
        venues?.breakdown(for: placeableEvents) ?? .init()
    }

    /// Asks Maps again about every hall the reader holds, and then writes what
    /// comes back into their calendar.
    ///
    /// The one place anything looks up halls in bulk — see ``VenuePlaces`` for
    /// why that is otherwise avoided, and why this takes minutes rather than
    /// seconds. The mirror afterwards is the point as much as the lookup is:
    /// entries written while a hall was still unplaced carry its name and no
    /// map, and nothing else goes back to correct them.
    ///
    /// `includingMaps` is the switch beside the button: off, the halls Maps
    /// already placed are left as they are — see ``VenuePlaces/refresh(_:includingMaps:onProgress:)``.
    func refreshVenues(includingMaps: Bool) async {
        guard let venues, !isRefreshingVenues else { return }
        // Nothing counted yet: how many halls there are is the refresh's own
        // answer, once it has sorted the events into the halls they share.
        venueStatus = .asking(done: 0, of: 0)
        venueStatus = await venues.refresh(placeableEvents, includingMaps: includingMaps) { progress in
            self.venueStatus = progress
        }
        if retimeEvents() { save() }
        await mirrorCalendar()
    }

    // MARK: - What this device has read

    /// Forgets which pages this device has read, so every sheet opened next
    /// reads its page again.
    ///
    /// Nothing the reader owns goes with it: what was read from those pages is
    /// in the library already, and this is only the note saying not to ask for
    /// them again yet.
    func forgetReadPages() {
        pageReads?.clear()
    }

    /// Reads every event held here on its hall's own clock, and says whether
    /// any of them moved.
    ///
    /// The other half of ``Event/published(in:)``. An import reads every page
    /// on Tokyo time because that is all the page says — Eventernote prints a
    /// clock and never a zone — and an event in Taipei or Shanghai is published
    /// in the hall's clock like every other. So the correction waits on the one
    /// thing that knows where the hall stands, which is the placing, and is
    /// applied here whenever a placing lands.
    ///
    /// Reads what ``VenuePlaces`` has already written down and asks nothing: a
    /// pass over the whole archive must not become a run of searches, which is
    /// the rule the calendar mirror is built on as well.
    ///
    /// Written into the archive rather than worked out where the times are
    /// read, because it is the instant that is wrong rather than the way it is
    /// shown — the library's order, whether an event has passed, the calendar
    /// entry and its alert are all made of it, and none of them should have to
    /// know about zones.
    @discardableResult
    private func retimeEvents() -> Bool {
        guard let venues else { return false }
        database.takeImport()
        var moved = false
        let held = rows.keys.compactMap(facts(ofRow:))
        let zones = venues.timeZones(for: held + Array(seen.values))
        for (id, zone) in zones {
            if let row = rows[id], let event = facts(ofRow: id), event.timeZone != zone {
                write(event.published(in: zone), into: row)
                moved = true
            }
            // An event met in Search and not kept is held here and nowhere
            // else, and its sheet is the one place the hall was looked up
            // from. Nothing to persist — it is not the reader's yet — so this
            // deliberately does not count as a move.
            if let event = seen[id], event.timeZone != zone {
                seen[id] = event.published(in: zone)
            }
        }
        return moved
    }

    /// A hall has been placed that was not placed before, so whatever was
    /// written into the calendar about it is now out of date.
    ///
    /// The mirror only ever writes what ``VenuePlaces`` already knows — it
    /// never goes looking for a hall itself — so an event at a hall nothing
    /// had looked up became an entry with the hall's name and no map. Opening
    /// that event is what finally asks Maps, and this is what then goes back
    /// and corrects the entry. Without it the reader would be left with an
    /// entry Calendar cannot draw a map for or work out a journey to, and
    /// nothing short of an edit to the library would ever mend it.
    private func observeVenuePlacings() {
        guard let venues, calendar != nil else { return }
        venuePlacings = Task { [weak self] in
            for await _ in venues.placings {
                // A hall that has just been placed is also a hall whose clock
                // has just been settled, and an event at it may owe its
                // calendar entry a different hour as well as a map.
                if self?.retimeEvents() == true { self?.save() }
                self?.mirrorSoon()
                // Where Spotlight says the events held there are.
                self?.factsRevision += 1
            }
        }
    }

    /// Mirrors once the halls stop arriving.
    ///
    /// Coalesced the way ``save()`` coalesces a burst of edits, and for the
    /// same reason: a reader flicking through four events in a row places four
    /// halls, and that is one mirror's worth of work rather than four. The
    /// wait is long enough to cover reading a screen and short enough that the
    /// calendar is right by the time they look at it.
    private func mirrorSoon() {
        guard calendarSyncEnabled else { return }
        pendingMirror?.cancel()
        pendingMirror = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await self?.mirrorCalendar()
        }
    }

    // MARK: - Saving

    /// Saves a moment from now, coalescing the writes a burst of edits
    /// produces — typing in a note field should not reach the disk, or
    /// iCloud, on every keystroke. The rows themselves change at once, so
    /// every screen already shows the edit.
    private func save() {
        // A note writes on every keystroke: only the rows written go stale,
        // not the nine hundred beside them.
        let context = database.context
        var marksMoved = false
        for model in context.changedModelsArray + context.insertedModelsArray {
            if let row = model as? LibraryEvent {
                stale?.insert(row.eventID)
                // An event's facts are what its entry is written from.
                owesMirror = true
                owesFactsRevision = true
            }
            if let entry = model as? LibraryEntry {
                stale?.insert(entry.eventID)
                records[entry.eventID] = nil
                // Its own copy of the event is read where the row has none.
                if !holdsFacts(inRow: entry.eventID) { owesClocksRevision = true }
            }
            if model is FollowedPerformer { owesFactsRevision = true }
            if model is FollowingReadMark { marksMoved = true }
        }
        // A mark pruned is a mark moved too.
        if marksMoved || context.deletedModelsArray.contains(where: { $0 is FollowingReadMark }) {
            marksRevision += 1
        }
        if owesClocksRevision {
            owesClocksRevision = false
            clocksRevision += 1
        }
        let written = stale ?? []
        revision += 1
        readAhead(written)
        if owesFactsRevision {
            owesFactsRevision = false
            factsRevision += 1
        }
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            commit()
            // The calendar follows the same pause as the save: a ticket
            // toggled twice while deciding should reach EventKit once — and
            // only where the save moved something an entry is made of.
            guard owesMirror else { return }
            owesMirror = false
            await mirrorCalendar()
        }
    }

    /// Writes whatever the rows hold that the store does not.
    private func commit() {
        let context = database.context
        // Cleared only where it was set: every assignment redraws whatever
        // reads it, and this runs after every edit.
        guard context.hasChanges else {
            if saveFailure != nil { saveFailure = nil }
            return
        }
        do {
            try context.save()
            if saveFailure != nil { saveFailure = nil }
        } catch {
            Self.log.error("Library could not be saved: \(error.localizedDescription, privacy: .public)")
            saveFailure = error.localizedDescription
        }
    }

    // MARK: - Backups

    /// Everything the reader owns, as one file they can keep outside the app.
    ///
    /// Read out of the store each time it is asked for, off the main actor:
    /// the whole library takes longer than a screen's opening has, and
    /// Settings, which wants the file ready, opens on it. So an edit still
    /// waiting to be saved is saved first; only where that fails is the
    /// library read from here, which alone holds it then. Writing it out is
    /// the caller's to do.
    ///
    /// Throws where the store cannot be read. It once stood in an empty
    /// library there, and a backup of nothing looks like any other file —
    /// found out only on the day it is restored.
    func backup() async throws -> LibraryBackup {
        saveNow()
        guard !database.context.hasChanges else {
            return LibraryBackup(archive: try LibraryDatabase.archive(in: database.context))
        }
        return LibraryBackup(archive: try await LibraryDatabase.archive(of: database.container))
    }

    /// Counts every write made to the library this launch, from here or from
    /// another device.
    ///
    /// A screen holding something derived from the whole library — the export
    /// file, which has to exist before the share sheet can preview it — watches
    /// this rather than trying to spot the change itself. Counting records
    /// would not do: a removal leaves a tombstone behind and an emptied note
    /// keeps its record, so the library can change without changing size.
    private(set) var revision = 0
    /// Counts the writes that may move what the library shows anyone, rather
    /// than the reader's own record: what is in it, an event's facts, who is
    /// followed, where a hall stands — and everything that lands from
    /// elsewhere, which may be any of those.
    ///
    /// What Spotlight follows (``SpotlightIndex``), which indexes public facts
    /// only. Following ``revision``, it built every item again on the main
    /// actor after a note was typed or a Following date read, only to find
    /// that none of them had moved.
    private(set) var factsRevision = 0
    /// Whether a write since the last save moved what ``factsRevision`` counts.
    @ObservationIgnored private var owesFactsRevision = false
    @ObservationIgnored private var converted: [Event.ID: Event?] = [:]
    /// Each event's record as last read from its entry (``tracking(for:)``).
    /// Every row a screen badges and every event the Passport adds up asks
    /// for its record, several times a redraw, and reading an entry's ten
    /// columns each time cost the Passport tens of milliseconds a redraw on a
    /// library of nine hundred. Forgotten for an event as it is written
    /// (``edit(_:keepingFacts:_:)``, ``save()``), and for every event when the
    /// rows are read again (``reindex()``).
    @ObservationIgnored private var records: [Event.ID: Tracking] = [:]
    @ObservationIgnored private var convertedAt = -1
    /// The events written since the kept copies were last checked, or nil
    /// where every one of them is to be read again.
    @ObservationIgnored private var stale: Set<Event.ID>? = nil

    /// What a restore put back, in the two numbers worth stating: what was
    /// missing and came back, and what was already here.
    ///
    /// Counted from the library on either side of the merge rather than from
    /// the file, so it reports what actually changed instead of what the backup
    /// happened to contain.
    struct RestoreSummary: Hashable {
        var events: Int
        var follows: Int
        /// Events with something the reader wrote brought back: a round, a
        /// price, a note.
        var records: Int

        var isEmpty: Bool { events == 0 && follows == 0 && records == 0 }
    }

    /// Reads a backup the reader picked and folds it in.
    ///
    /// Additive by design — see ``LibraryArchive/restoring(_:)``. Restoring a
    /// file brings back what this device no longer has; it never takes away
    /// what the file was written before.
    @discardableResult
    func restore(from url: URL) throws -> RestoreSummary {
        let backup = try LibraryBackup.read(at: url)
        if database.isBlocked { moveInLibraryFile() }
        database.takeImport()
        let context = database.context
        // Thrown rather than taken as empty: the merge would then have nothing
        // of this device's to weigh the file against, and an older note in the
        // file would be written over the one typed since.
        let before = try LibraryDatabase.archive(in: context)
        let after = before.restoring(backup.archive)
        // An edit still waiting goes first, so that taking a failed restore
        // back takes nothing else with it.
        if context.hasChanges { try context.save() }
        do {
            try LibraryDatabase.apply(after, to: context)
            try context.save()
        } catch {
            // Left in the context, what was applied would have gone in with
            // the next save, after the reader was told nothing was restored.
            context.rollback()
            reindex()
            throw error
        }
        reindex()
        if retimeEvents() { save() }
        mirrorSoon()
        let held = Self.held(in: after)
        let was = Self.held(in: before)
        return RestoreSummary(events: held.events - was.events,
                              follows: held.follows - was.follows,
                              records: after.tracking.count { id, record in
                                  let old = before.tracking[id]?.value ?? Tracking()
                                  return !Tracking.Field.allCases.allSatisfy { record.value.sameAnswer(for: $0, as: old) }
                              })
    }

    /// How much of each kind an archive holds, for either side of a restore.
    private static func held(in archive: LibraryArchive) -> (events: Int, follows: Int) {
        (archive.membership.values.count { $0.value }, (archive.follows ?? [:]).values.count { $0.value })
    }

    // MARK: - Followed performers

    func isFollowing(_ performer: PerformerProfile) -> Bool {
        _ = landings
        return performerRows[performer.id]?.isFollowing == true
    }

    /// Everyone followed whom the app can name: whoever is starred first
    /// (Shawn), and in each half as the reader arranged them
    /// (``arrangeFollowed(_:)``), or else by name — as anybody followed since
    /// they did stands after the rest. A follow with no profile is left out
    /// rather than shown as a blank row: an id is not a person.
    ///
    /// Kept for the ``revision`` it was made in, as ``library`` is: the root
    /// asks for it at every redraw, for the Following tab's badge.
    var followedProfiles: [PerformerProfile] { follows.profiles }

    /// The followed performers the reader starred.
    var starredPerformers: Set<PerformerProfile.ID> { follows.starred }

    /// Whether the reader has put the followed performers in an order of
    /// their own.
    var isFollowedArranged: Bool { follows.isArranged }

    /// The order Following names performers in.
    var followOrder: FollowOrder { follows.order }

    private struct Follows {
        let revision: Int
        let profiles: [PerformerProfile]
        let starred: Set<PerformerProfile.ID>
        let isArranged: Bool
        let order: FollowOrder
    }

    private var follows: Follows {
        if let kept = keptFollows, kept.revision == revision { return kept }
        let rows = performerRows.values.filter(\.isFollowing)
        let starred = Set(rows.filter(\.isStarred).map(\.actorID))
        let arranged = arranged
        let places = Dictionary(arranged.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
        let profiles = rows.compactMap(\.profile).sorted { one, other in
            let isFirst = starred.contains(one.id)
            if isFirst != starred.contains(other.id) { return isFirst }
            let place = places[one.id] ?? .max, otherPlace = places[other.id] ?? .max
            if place != otherPlace { return place < otherPlace }
            return one.name.localizedStandardCompare(other.name) == .orderedAscending
        }
        let follows = Follows(revision: revision, profiles: profiles, starred: starred,
                              isArranged: !arranged.isEmpty,
                              order: FollowOrder(profiles, starred: starred, isArranged: !arranged.isEmpty,
                                                 groups: performerGroups))
        keptFollows = follows
        return follows
    }

    @ObservationIgnored private var keptFollows: Follows?

    /// Follows a performer, or stops following them.
    ///
    /// The reader's own list, kept beside their library. The favourite list
    /// their Eventernote account holds is theirs to edit on Eventernote — this
    /// app only ever reads from there.
    ///
    /// Who they are is recorded alongside the decision: the Following tab has
    /// to name them and ask the site for their dates, and neither is possible
    /// from an actor id alone.
    func toggleFollow(_ performer: PerformerProfile) {
        let following = !isFollowing(performer)
        let row = makePerformerRow(for: performer.id)
        if following { beginFollow(row) } else { row.follow = Stamped(false) }
        // Unfollowing leaves a tombstone but no profile, which is what keeps
        // the store from carrying people it no longer follows all the way to
        // iCloud.
        row.profile = following ? performer : nil
        // A star is of the follow, and goes with it.
        if !following, row.isStarred { row.star = Stamped(false) }
        save()
    }

    /// Follows whoever `row` is, with no star left from a follow before: two
    /// rows folded into one can leave one on a performer unfollowed since
    /// (``FollowedPerformer/absorb(_:)``).
    private func beginFollow(_ row: FollowedPerformer, at now: Date = .now) {
        row.follow = Stamped(true, at: now)
        if row.isStarred { row.star = Stamped(false, at: now) }
    }

    func isStarred(_ performer: PerformerProfile) -> Bool { starredPerformers.contains(performer.id) }

    /// Puts a followed performer first on Following, or back among the rest.
    /// Nothing for anybody not followed, who is not there to put first.
    func toggleStar(_ performer: PerformerProfile) {
        guard isFollowing(performer) else { return }
        // As the star tapped showed it, whatever lands meanwhile.
        let isStarred = !isStarred(performer)
        makePerformerRow(for: performer.id).star = Stamped(isStarred)
        save()
    }

    /// Keeps the order the reader put the followed performers in, by actor id
    /// — or gives it up, for none. One order over both halves, which a star
    /// moves a performer between: they keep their place among whoever is in
    /// the half they come to.
    func arrangeFollowed(_ ids: [PerformerProfile.ID]) {
        guard ids != arranged else { return }
        makeArrangementRow().order = Stamped(ids)
        save()
    }

    /// Stops following someone from a list that shows them, where the profile
    /// is the only handle on who they are.
    func unfollow(_ performer: PerformerProfile) {
        guard isFollowing(performer) else { return }
        toggleFollow(performer)
    }
}
