import Foundation
import os
import Synchronization

/// Every date Eventernote has published for the performers the reader follows.
///
/// Following is only a name in the archive; the dates behind it live on the
/// site and have to be read. This holds the result of that reading — in memory
/// while the app is open, so the Following tab and the Me card show the same
/// numbers without asking for the same pages twice, and on this device between
/// launches, so a reader who opens the app four times in an afternoon pays for
/// one read rather than four.
///
/// **Opening a screen reads a listing again only once it is stale; the reader
/// asking reads it regardless.** Every followed performer being read afresh on
/// every launch is a request per person before a single row is drawn, and a
/// reader following twenty people was asking Eventernote for twenty listings
/// every time they opened the app — which is what gets a site that publishes
/// no API to refuse this one. So an answer stands for ``freshness`` as far as
/// the app's own reading goes, and pulling the list down asks about everybody
/// on the spot, because that is the reader saying so.
///
/// **A read that fails never costs what was already held.** The cached dates
/// stay on screen, ``failure`` says why they were not replaced, and the
/// Following tab puts that under the list rather than instead of it.
///
/// Kept per device rather than in the archive, the choice ``VenuePlaces`` and
/// ``VenueRegions`` make for the same reason: these are Eventernote's facts
/// about who is playing where, not records the reader owns, so they have no
/// business travelling to their other devices, into a merge, or into a backup.
/// The file sits in Caches, where the system may throw it away when the device
/// is short of room — which is exactly the right thing to do to it.
///
/// Nothing here is written to the library. A followed performer's listing is
/// Eventernote's, not the reader's — an event only joins the library when the
/// reader adds it.
@Observable
final class FollowedDates {
    /// The upcoming dates read for each followed performer, keyed by actor id.
    /// A missing key has not been read yet; an empty one has, and the site
    /// published nothing.
    private(set) var dates: [PerformerProfile.ID: [Event]] = [:] {
        didSet {
            listedFor = nil
            merged = [:]
        }
    }
    private(set) var isLoading = false
    /// Why the last read stopped short, if it did. What was read before it
    /// stopped is kept: half a listing still tells the reader something.
    private(set) var failure: String?

    /// When each performer's listing was last read, which is what decides
    /// whether it is asked for again. Only a read that landed is written down:
    /// a listing that failed is stale, and the next screen that asks for it
    /// tries again.
    private var readAt: [PerformerProfile.ID: Date] = [:]

    /// Which generation of the cache the dates in hand were read under.
    ///
    /// Clearing the cache from Settings empties an object two live screens are
    /// watching, and neither would go back for what it lost — a `.task(id:)`
    /// keyed on who is followed has no reason to run again when nobody has
    /// been followed or unfollowed. So the identity a screen loads under
    /// carries this too: see ``loadKey(for:)``.
    private(set) var generation = 0

    @ObservationIgnored private let client: EventernoteClient

    /// Which clock a row's hall keeps, where anything has established it —
    /// Tokyo's for a hall in Japan, the hall's own for one abroad.
    ///
    /// A listing row is read on Tokyo time whatever its hall, the way every
    /// import starts (see ``Event/published(in:)``), and a listing says
    /// nothing about where the hall is: read as it came, a 21:00 finish in
    /// Taipei is an hour early and one in Los Angeles is the morning before
    /// the show. So a row whose hall's clock is known is re-read on it before
    /// it is shown or judged over — which also puts Local Time right for it —
    /// and a row whose clock is not stays as it came and leaves only when its
    /// day is over everywhere (``Event/isUpcomingAnywhere``). Handed in by
    /// ``RootView``; nil until then, the safe answer.
    @ObservationIgnored var hallZone: (Event) -> TimeZone? = { _ in nil }
    /// A number that moves whenever ``hallZone`` may answer differently for
    /// any row, so ``events(for:)`` asks it of every row again only then —
    /// nil where nothing counts that, and every ask goes over the rows.
    /// Counted too often, it costs a pass over them; a change not counted
    /// leaves a row on the clock it was last read on.
    @ObservationIgnored var clocksRevision: () -> Int? = { nil }
    /// Previews are handed their dates, and neither read this device's cache
    /// nor write to it.
    @ObservationIgnored private let persists: Bool
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    /// The read going on now, so a second caller can wait for it rather than
    /// start another — see ``reload(for:)``.
    @ObservationIgnored private var running: Task<Outcome?, Never>?

    private static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "following")

    /// A performer's listing runs from the furthest published date backwards,
    /// so the upcoming half sits at the front and is almost always the first
    /// page. This is the guard against the rare performer with hundreds of
    /// announced dates, not the usual path.
    private static let pageLimit = 10

    /// How old a listing may be before opening a screen reads it again by
    /// itself.
    ///
    /// Only the app's own reading is held to it. Long enough that switching to
    /// the Following tab repeatedly in a day asks Eventernote nothing, short
    /// enough that a date announced this morning is on the screen by this
    /// evening without the reader doing anything. Pulling the list down is
    /// never held to it.
    static let freshness = Freshness.window

    /// How long between one performer's listing and the next.
    ///
    /// The listings are read one at a time already; this is the gap between
    /// them. A first read of a long Following list is still a request per
    /// person, and firing them off as fast as they answer is the shape of
    /// traffic that gets refused — ``VenuePlaces`` paces its own run for the
    /// same reason, learned against Maps. It costs a fifth of a second per
    /// person on a read that only happens when something is actually stale.
    private static let pace: Duration = .milliseconds(200)

    /// Previews pass the dates in, exactly as they pass a library to
    /// ``EventStore``, so a preview neither reaches Eventernote nor sits
    /// spinning while it waits for something that will never answer. The
    /// default reads whatever this device already had, `kept` where that was
    /// begun earlier (``startReading()``).
    init(client: EventernoteClient = .shared, dates: [PerformerProfile.ID: [Event]]? = nil, kept: KeptRead? = nil) {
        self.client = client
        if let dates {
            self.dates = dates
            persists = false
        } else {
            let cached = (kept ?? Self.startReading()).finished()
            self.dates = cached.dates
            readAt = cached.readAt
            persists = true
        }
    }

    deinit { pendingSave?.cancel() }

    /// How one read went: how many listings it asked for, how many came back,
    /// and why it fell short if it did — what the notice after a refresh says.
    struct Outcome {
        let asked: Int
        let read: Int
        let failure: String?
    }

    /// Reads whichever followed performers have nothing in hand or nothing
    /// recent, and forgets anyone no longer followed.
    ///
    /// Safe to call from more than one screen: the second caller returns while
    /// the first is still reading, and both are watching the same object, so
    /// the rows appear on both either way.
    ///
    /// Nil when nothing was read — everybody was fresh, another screen was
    /// already reading, or the screen went away first — so a notice is only
    /// ever posted about a read that happened.
    @discardableResult
    func load(for performers: [PerformerProfile]) async -> Outcome? {
        dropFinished()
        forget(everyoneBut: performers)
        let stale = performers.filter { !isFresh($0.id) }
        guard !stale.isEmpty, running == nil else { return nil }
        return await run(stale)
    }

    /// Re-reads every followed performer, however recently — what pulling the
    /// list down asks for.
    ///
    /// Over the top of what is held rather than after emptying it: each
    /// listing is replaced as its fresh copy lands, and one the site will not
    /// give back keeps the copy it had. A refresh that was refused should leave
    /// the reader looking at yesterday's dates and a line saying why, not at a
    /// blank tab.
    ///
    /// A pull that lands while a read is already going — the one opening the
    /// tab started, most often, since a long list takes several seconds —
    /// waits for that read and reports it, rather than returning at once with
    /// nothing to say. That read is already asking for everybody who was
    /// stale; starting a second beside it would ask the site for the same
    /// pages twice.
    @discardableResult
    func reload(for performers: [PerformerProfile]) async -> Outcome? {
        // First, and without asking anybody: the end times are already here.
        dropFinished()
        if let running { return await running.value }
        forget(everyoneBut: performers)
        return await run(performers)
    }

    /// Reads, from a background refresh, whichever followed performers are
    /// stale — the one read longest ago first — for no longer than `budget`,
    /// and returns once what it read is on disk.
    ///
    /// Not ``load(for:)``, whose read is a task of its own so that a screen
    /// going away cannot cancel it. The system ends a background refresh by
    /// cancelling it, and may suspend the app the moment it returns; so this
    /// read stops at that, or at `budget`, keeping whatever landed before.
    /// Whoever it did not reach is still stale, and read first next time.
    ///
    /// On disk before it returns: a read the system suspended before its
    /// write would be found again by the next one, and announced twice
    /// (``NewDateAlerts``).
    func loadInBackground(for performers: [PerformerProfile], within budget: Duration) async {
        dropFinished()
        forget(everyoneBut: performers)
        let stale = performers.filter { !isFresh($0.id) }
            .sorted { (readAt[$0.id] ?? .distantPast) < (readAt[$1.id] ?? .distantPast) }
        if !stale.isEmpty, running == nil {
            let task = Task { await self.read(stale) }
            running = task
            let deadline = Task {
                guard (try? await Task.sleep(for: budget)) != nil else { return }
                task.cancel()
            }
            _ = await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
            deadline.cancel()
            if running == task { running = nil }
        }
        await settled()
    }

    /// When the first of `performers`' listings goes stale — long ago, for
    /// one never read — or nil where there is nobody to read.
    func staleAt(for performers: [PerformerProfile]) -> Date? {
        performers.map { readAt[$0.id].map { $0.addingTimeInterval(Self.freshness) } ?? .distantPast }.min()
    }

    /// Waits until what is held is written down.
    func settled() async {
        while let saving = pendingSave {
            await saving.value
            if pendingSave == saving { return }
        }
    }

    /// Reads as a task of its own rather than as part of whichever screen
    /// asked, so a second caller can wait on it — and so leaving the tab
    /// halfway does not throw away a read the site has already been asked for.
    /// What it reads is cached either way; the screen that comes back finds it
    /// there.
    private func run(_ performers: [PerformerProfile]) async -> Outcome? {
        let task = Task { await self.read(performers) }
        running = task
        let outcome = await task.value
        // Only this run's own marker: a clear in the meantime lets the next
        // run start at once, and that one's is not this one's to drop.
        if running == task { running = nil }
        return outcome
    }

    /// Throws away what this device has read and holds, so the next screen
    /// that asks reads it from Eventernote again.
    ///
    /// The dates in memory go with the file. What is on screen is what was
    /// cached; leaving it there would be a cleared cache that still showed its
    /// contents, and the screens watching this go back for it themselves —
    /// see ``generation``.
    func clear() {
        // A read still going would write what it finds back into the cache
        // just emptied. Cancelled, it reports nothing, so no notice claims a
        // refresh the reader has just thrown away.
        // And let go of at once rather than when it winds down: the screens
        // go back for what they lost the moment ``generation`` moves, and
        // a marker still held would turn every one of them away.
        running?.cancel()
        running = nil
        isLoading = false
        dates = [:]
        readAt = [:]
        readOnClock = [:]
        failure = nil
        generation += 1
        let writing = pendingSave
        writing?.cancel()
        pendingSave = nil
        guard persists else { return }
        let url = Self.cacheURL
        try? FileManager.default.removeItem(at: url)
        // A write already under way goes on past the cancel, and landed after
        // the removal: the next launch read the cleared dates back as fresh.
        // So the file is taken away again once that write is down — and before
        // the next one, which waits for this as for any.
        if let writing {
            pendingSave = Task {
                await writing.value
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// What a screen's read of these performers is identified by: who they
    /// are, and which generation of the cache they were read under.
    ///
    /// Handed to `.task(id:)`, so following somebody new re-reads — and so
    /// does clearing the cache out from under a screen that is already open.
    /// Whatever order they come in: a star or a drag moves somebody among
    /// them, and is no reason to ask the site again.
    func loadKey(for performers: [PerformerProfile]) -> [String] {
        performers.map(\.id).sorted().map(String.init) + ["generation \(generation)"]
    }

    /// Whether this performer's dates are in hand and recent enough to stand.
    private func isFresh(_ id: PerformerProfile.ID) -> Bool {
        guard dates[id] != nil, let read = readAt[id] else { return false }
        return Freshness.holds(read, within: Self.freshness)
    }

    /// Takes out of the cache every date that is over — its day gone, or its
    /// published end — before anything is asked of Eventernote.
    ///
    /// The end time is in the cache already, so there is nothing to wait for:
    /// a pull clears a finished event from the list the moment it starts, and
    /// the listing it then reads would leave it out only because its day had
    /// not finished. ``events(for:)`` checks the same thing as it is read, for
    /// the redraws in between.
    func dropFinished() {
        let kept = dates.mapValues { $0.filter { !isOver(onHallClock($0)) } }
        let dropped = dates.values.map(\.count).reduce(0, +) - kept.values.map(\.count).reduce(0, +)
        guard dropped > 0 else { return }
        dates = kept
        forgetReadings()
        save()
    }

    /// The row re-read on its hall's clock, or as it came where that clock is
    /// not known — see ``hallZone``. What is shown and judged; the cache keeps
    /// the row as the listing printed it, so the next read replaces like with
    /// like.
    ///
    /// Kept for each row with the row and the clock it was read on, and read
    /// again only where either has moved: every screen showing the dates asks
    /// for every row on every redraw, and the re-reading builds calendars. And
    /// the clock is asked once, said with the row, with the moment the row is
    /// over (``OnClock/overAt``) — ``isOver(_:at:)`` and the wake set for the
    /// soonest end each worked it out again.
    private func onHallClock(_ listed: Event) -> OnClock {
        let zone = hallZone(listed)
        if let kept = readOnClock[listed.id], kept.zone == zone, kept.listed == listed {
            return kept.row
        }
        let row = OnClock(event: zone.map(listed.published(in:)) ?? listed, zone: zone)
        readOnClock[listed.id] = (listed, zone, row)
        return row
    }

    /// A row as ``onHallClock(_:)`` reads it.
    private struct OnClock {
        let event: Event
        /// Its hall's clock, nil where it is not known and the row is read on
        /// Tokyo's because nothing says otherwise.
        let zone: TimeZone?
        /// The moment it is over (``isOver(_:at:)``), worked out once with the
        /// row: every screen showing the dates asks whether each is over on
        /// every redraw, and the answer is a day's end on the hall's
        /// calendar.
        let overAt: Date

        init(event: Event, zone: TimeZone?) {
            self.event = event
            self.zone = zone
            if zone != nil {
                // Its day gone, or its published end gone by.
                let ends = Event.inOrder(event.doorsOpen, event.startsAt, event.endsAt).ends
                overAt = ends.map { min($0, event.dayEnds) } ?? event.dayEnds
            } else {
                // Its day over everywhere — see ``Event/isUpcomingAnywhere``.
                overAt = event.dayEndsEverywhere ?? event.dayEnds
            }
        }
    }

    /// What ``onHallClock(_:)`` last read each row as — see there.
    @ObservationIgnored private var readOnClock: [Event.ID: (listed: Event, zone: TimeZone?, row: OnClock)] = [:]

    /// Lets go of what ``onHallClock(_:)`` read for a row no listing holds
    /// any more — over, taken off its performer's listing, or of somebody
    /// no longer followed — as ``dates`` loses it. Kept, every row drawn in
    /// a session stayed until Clear Cache.
    private func forgetReadings() {
        guard !readOnClock.isEmpty else { return }
        let held = Set(dates.values.joined().map(\.id))
        readOnClock = readOnClock.filter { held.contains($0.key) }
    }

    /// Whether a date is over: on a row whose hall's clock is known, its day
    /// gone or its published end gone by. A row on an assumed clock waits for
    /// its day to be over everywhere, since read on Tokyo time its end — and
    /// its day's — could be hours out either way: a Los Angeles event would
    /// go the morning it opens.
    private func isOver(_ row: OnClock, at now: Date = .now) -> Bool {
        row.overAt <= now
    }

    /// Bumped as the soonest date on screen goes over. Read by
    /// ``events(for:)``, so every screen listing the dates redraws then and
    /// the event leaves while the reader is looking at it — nothing else
    /// changes at that moment to prompt a redraw.
    private var clockTick = 0
    @ObservationIgnored private var pendingTick: (at: Date, task: Task<Void, Never>)?

    /// Wakes at `soonest`, the first date on screen to go over, unless a
    /// wake is already set for sooner. One set too soon — its row unfollowed
    /// meanwhile — only redraws early and sets the next.
    private func tick(at soonest: Date?, now: Date) {
        guard let soonest, soonest > now, soonest < .distantFuture else { return }
        if let pendingTick, pendingTick.at > now, pendingTick.at <= soonest { return }
        pendingTick?.task.cancel()
        pendingTick = (soonest, Task { [weak self] in
            // A second's margin: an end that is now is over (``isOver(_:at:)``).
            try? await Task.sleep(for: .seconds(soonest.timeIntervalSinceNow + 1))
            guard !Task.isCancelled, let self else { return }
            self.pendingTick = nil
            self.clockTick += 1
        })
    }

    /// Drops whoever is no longer followed, so their dates stop being counted
    /// and stop being kept.
    private func forget(everyoneBut performers: [PerformerProfile]) {
        let followed = Set(performers.map(\.id))
        guard dates.contains(where: { !followed.contains($0.key) }) else { return }
        dates = dates.filter { followed.contains($0.key) }
        readAt = readAt.filter { followed.contains($0.key) }
        forgetReadings()
        save()
    }

    private func read(_ performers: [PerformerProfile]) async -> Outcome? {
        var landed = 0
        var missing: [String] = []
        var reason = ""
        // A run the cache was cleared under writes nothing more, and leaves
        // the state alone for whichever run replaced it.
        let generation = generation
        isLoading = true
        if failure != nil { failure = nil }
        // Whatever the run got through is worth keeping, including when it was
        // cancelled partway or the site stopped answering.
        defer {
            if generation == self.generation {
                isLoading = false
                save()
            }
        }

        // One performer at a time, and each one published as it arrives: the
        // list fills from the top rather than staying blank until the slowest
        // listing answers, and the site is asked for one page at a time.
        for (index, performer) in performers.enumerated() {
            guard !Task.isCancelled else { return nil }
            if index > 0 {
                guard (try? await Task.sleep(for: Self.pace)) != nil else { return nil }
            }
            do {
                let upcoming = try await upcoming(for: performer)
                guard generation == self.generation else { return nil }
                // Only where the listing moved: every screen showing the
                // dates is drawn again as they change, and a read of forty
                // people's that found nothing new drew them forty times.
                if dates[performer.id] != upcoming {
                    dates[performer.id] = upcoming
                    forgetReadings()
                }
                readAt[performer.id] = .now
                landed += 1
            } catch is CancellationError {
                return nil
            } catch {
                guard !Task.isCancelled, generation == self.generation else { return nil }
                // Refused for asking too often: the rest of the list would be
                // refused too, and asking anyway only lengthens the refusal.
                // Everybody not reached keeps what was cached for them.
                if EventernoteClient.Failure.isRefusal(error) {
                    failure = error.localizedDescription
                    return Outcome(asked: performers.count, read: landed, failure: failure)
                }
                // Named, because "could not be reached" about a list of four
                // people does not say which four are missing — every one of
                // them, not only the last to fail.
                missing.append(performer.name)
                reason = error.localizedDescription
                // Said as the first is missed, for a screen with nothing else
                // to show, and again once everyone has been asked: a line
                // rewritten for each of forty names drew the list as often.
                if missing.count == 1 { failure = Self.failure(of: missing, reason) }
            }
        }
        if missing.count > 1 { failure = Self.failure(of: missing, reason) }
        return Outcome(asked: performers.count, read: landed, failure: failure)
    }

    private static func failure(of missing: [String], _ reason: String) -> String {
        "\(missing.formatted(.list(type: .and))): \(reason)"
    }

    /// Pages one performer's listing until the first past date shows up.
    ///
    /// The listing is ordered from the furthest published date backwards, so
    /// one past row proves every upcoming one is already in hand — the same
    /// thing ``PerformerView`` relies on for its Upcoming count.
    private func upcoming(for performer: PerformerProfile) async throws -> [Event] {
        var collected: [Event] = []
        var known: Set<Event.ID> = []

        for page in 1...Self.pageLimit {
            if page > 1 { try await Task.sleep(for: Self.pace) }
            let result = try await client.events(forPerformer: performer, page: page)
            // Not an event already over, though the page lists it: its end is
            // published and gone by. Paging still stops on the day, below.
            for event in result.items where !isOver(onHallClock(event)) {
                guard known.insert(event.id).inserted else { continue }
                collected.append(event)
            }
            if result.items.isEmpty || !result.hasMore { break }
            if result.items.contains(where: { !$0.isUpcoming }) { break }
        }

        return collected.sortedIndirectly { $0.sortDate < $1.sortDate }
    }

    // MARK: - Reading what was read

    /// How many dates are published for one performer, or nil while their
    /// listing has not been read. Nil rather than zero: "none yet" and "not
    /// asked yet" are different things to say to the reader.
    func count(for performer: PerformerProfile) -> Int? {
        let now = Date.now
        return dates[performer.id]?.count { !isOver(onHallClock($0), at: now) }
    }

    /// How many of one performer's dates are among `ids` — what a search and
    /// a filter left of everyone's dates — or nil while their listing has not
    /// been read. A pass over their listing alone, where narrowing it again
    /// would retime and sort it: the filter sheet counts every performer it
    /// names this way at every redraw.
    func count(for performer: PerformerProfile, among ids: Set<Event.ID>) -> Int? {
        dates[performer.id]?.count { ids.contains($0.id) }
    }

    /// What one performer has among some of the dates: how many, the soonest,
    /// and whether any is unread.
    struct Ahead {
        var count = 0
        var next: Event?
        var hasUnread = false
    }

    /// What each performer has among `events`, soonest first — everyone's
    /// dates, or what a search and a filter left of them — with nothing for
    /// someone whose listing has not been read. One pass over the dates for
    /// all of them: Following's pills are drawn from it at every redraw.
    func ahead(in events: [Event], isUnread: (Event) -> Bool) -> [PerformerProfile.ID: Ahead] {
        var ahead = dates.mapValues { _ in Ahead() }
        for event in events {
            let listed = listings(of: event.id) ?? []
            guard !listed.isEmpty else { continue }
            let unread = isUnread(event)
            for id in listed {
                ahead[id]?.count += 1
                if ahead[id]?.next == nil { ahead[id]?.next = event }
                if unread { ahead[id]?.hasUnread = true }
            }
        }
        return ahead
    }

    /// `performers` as Following's pills stand until the reader arranges them:
    /// whoever is starred first, then whoever has the next date. `ahead` is
    /// what each has among everyone's dates (``ahead(in:isUnread:)``).
    func pillOrder(of performers: [PerformerProfile], starred: Set<PerformerProfile.ID>,
                   ahead: [PerformerProfile.ID: Ahead]) -> [PerformerProfile] {
        performers.sortedIndirectly {
            let isFirst = starred.contains($0.id)
            if isFirst != starred.contains($1.id) { return isFirst }
            return (ahead[$0.id]?.next?.sortDate ?? .distantFuture) < (ahead[$1.id]?.next?.sortDate ?? .distantFuture)
        }
    }

    /// Every date published for the given performers, soonest first and each
    /// event once however many of them share the bill.
    ///
    /// Kept until ``dates`` changes, a date on it goes over, or a hall's
    /// clock comes to be known (``clocksRevision``): the Following tab and
    /// the Me card ask at every redraw and the tab's badge at every write,
    /// and merging a thousand dates again each time was most of what a
    /// redraw cost — then asking each of them its clock was.
    ///
    /// Kept for each list of performers asked for, a few at a time: the tab's
    /// badge asks for everyone in the store's order, the tab in its query's,
    /// and again for whoever is picked — kept for the last list alone, each
    /// redraw merged everything two or three times over.
    func events(for performers: [PerformerProfile]) -> [Event] {
        _ = clockTick
        // Read though what is kept needs none of it: a screen handed that is
        // drawn again as a listing moves only for having read them.
        _ = dates
        let now = Date.now
        let ids = performers.map(\.id)
        let clocks = clocksRevision()
        if let kept = merged[ids], now < kept.until {
            let isCurrent = clocks != nil && kept.clocks == clocks
            if isCurrent || holdsClocks(kept.zones, of: ids) {
                if !isCurrent { merged[ids]?.clocks = clocks }
                tick(at: kept.until, now: now)
                return kept.events
            }
        }
        var rows: [OnClock] = []
        var zones: [TimeZone?] = []
        var known: Set<Event.ID> = []
        for id in ids {
            // An event whose published end has gone by is over, though its day
            // is not: kept in the cache until the day ends, like every other
            // date, and left out of what the tab shows once it finishes.
            // Checked as the tab reads rather than when the listing was read,
            // so it goes at the tab's next redraw rather than its next read —
            // and ``tick(at:now:)`` makes one at the moment it ends.
            for listed in dates[id] ?? [] {
                let row = onHallClock(listed)
                zones.append(row.zone)
                guard !isOver(row, at: now), known.insert(listed.id).inserted else { continue }
                rows.append(row)
            }
        }
        let until = rows.lazy.map(\.overAt).filter { $0 > now }.min()
        tick(at: until, now: now)
        let events = rows.map(\.event).sortedIndirectly { $0.sortDate < $1.sortDate }
        if merged[ids] == nil, merged.count >= Self.mergesKept { merged.removeAll(keepingCapacity: true) }
        merged[ids] = Merged(zones: zones, clocks: clocks, until: until ?? .distantFuture, events: events)
        return events
    }

    /// Which of ``events(for:)`` the reader has not read, by id — what the
    /// tab's badge and its subtitle count.
    ///
    /// Kept with the dates until a mark moves (``EventStore/marksRevision``):
    /// a date is weighed against its mark by its every field, and the badge
    /// asks for all of them at every write to the library.
    func unread(for performers: [PerformerProfile], in store: EventStore) -> Set<Event.ID> {
        let events = events(for: performers)
        let ids = performers.map(\.id)
        let marks = store.marksRevision
        if let kept = merged[ids]?.unread, kept.marks == marks { return kept.ids }
        let unread = Set(events.lazy.filter(store.isUnread).map(\.id))
        merged[ids]?.unread = (marks, unread)
        return unread
    }

    /// What ``events(for:)`` last merged for each list of performers, by
    /// their ids in the order asked: the clock each row of theirs was read
    /// on, when the first of the dates goes over, and the dates.
    @ObservationIgnored private var merged: [[PerformerProfile.ID]: Merged] = [:]

    private struct Merged {
        let zones: [TimeZone?]
        /// ``clocksRevision`` as `zones` were last found to hold.
        var clocks: Int?
        let until: Date
        let events: [Event]
        /// Which of `events` are unread, and the marks that says so by — see
        /// ``unread(for:in:)``.
        var unread: (marks: Int, ids: Set<Event.ID>)?
    }

    /// How many lists ``merged`` holds before it starts again — more than
    /// the screens ask for at once.
    private static let mergesKept = 8

    /// Whether every row listed for `ids` is still read on the clock it was
    /// when their entry in ``merged`` was made.
    private func holdsClocks(_ zones: [TimeZone?], of ids: [PerformerProfile.ID]) -> Bool {
        var index = 0
        for id in ids {
            for listed in dates[id] ?? [] {
                guard index < zones.count, hallZone(listed) == zones[index] else { return false }
                index += 1
            }
        }
        return index == zones.count
    }

    /// A date read for anyone followed, by its id, on its hall's clock — what
    /// a Following date found in Spotlight, or picked in Shortcuts, opens.
    func event(id: Event.ID) -> Event? {
        for listing in dates.values {
            if let listed = listing.first(where: { $0.id == id }) { return onHallClock(listed).event }
        }
        return nil
    }

    /// Which of the followed performers are billed on an event — what a row
    /// shows to say whose date it is.
    ///
    /// Through an index of who lists each date, made once per change to
    /// ``dates``: asked for every row drawn, and for every date when the tab
    /// is sorted by performer, a pass over each performer's listing for each
    /// was most of what that sort cost.
    func billed(on event: Event, among performers: [PerformerProfile]) -> [PerformerProfile] {
        guard let listing = listings(of: event.id) else { return [] }
        return performers.filter { listing.contains($0.id) }
    }

    /// Whose date an event is, as Following says it: the followed performers
    /// billed on it, with a group standing for every member of it billed
    /// beside it, followed itself or not, and the groups first (Shawn). A band
    /// and its five, all followed, were six names on a row that holds two.
    ///
    /// A group among `performers` is the one followed, and any other is
    /// opened by the name it is billed under.
    ///
    /// Then in `order` (``EventStore/followOrder``): the starred before the
    /// rest, and the groups first only until the reader arranges them.
    func credited(on event: Event, among performers: [PerformerProfile], groups: PerformerGroups,
                  order: FollowOrder = .none) -> [PerformerLink] {
        order.sorted(grouped(on: event, among: performers, groups: groups))
    }

    /// ``credited(on:among:groups:order:)`` before the reader's order.
    private func grouped(on event: Event, among performers: [PerformerProfile],
                         groups: PerformerGroups) -> [PerformerLink] {
        let billed = billed(on: event, among: performers)
        guard !groups.isEmpty else { return billed.map { .profile($0) } }
        let holders = groups.holders(on: event)
        var leading: [PerformerLink] = []
        var others: [PerformerLink] = []
        var named = Set<String>()
        for performer in billed {
            if let group = holders[performer.name] {
                guard named.insert(group).inserted else { continue }
                leading.append(performers.first { $0.name == group }.map { .profile($0) } ?? .billed(name: group))
            } else if groups.group(named: performer.name) != nil {
                if named.insert(performer.name).inserted { leading.append(.profile(performer)) }
            } else {
                others.append(.profile(performer))
            }
        }
        return leading + others
    }

    /// Who lists each date, made from ``dates`` as ``billed(on:among:)``
    /// first asks after a change — see there.
    @ObservationIgnored private var listedFor: [Event.ID: Set<PerformerProfile.ID>]?

    /// The performers whose listings hold the date with this id. Reads
    /// ``dates`` every time, so a screen asking is drawn again when it moves.
    private func listings(of id: Event.ID) -> Set<PerformerProfile.ID>? {
        let dates = self.dates
        if let listedFor { return listedFor[id] }
        var index: [Event.ID: Set<PerformerProfile.ID>] = [:]
        for (performer, listing) in dates {
            for event in listing { index[event.id, default: []].insert(performer) }
        }
        listedFor = index
        return index[id]
    }

    // MARK: - Where the answers are kept

    /// One listing as it is written down: what was read, and when.
    ///
    /// `nonisolated`, because the encoding it is handed to happens off the
    /// main actor — a conformance isolated to this class could not be used
    /// there.
    nonisolated struct Cache: Codable, Sendable {
        var dates: [PerformerProfile.ID: [Event]] = [:]
        var readAt: [PerformerProfile.ID: Date] = [:]
    }

    /// In Caches rather than Application Support, where the venue answers
    /// live: it is all re-readable, and a device short of room is welcome to
    /// take it back. Its own file rather than a ``KeptFile``, because it is
    /// two dictionaries written as one.
    private static let cacheURL: URL = {
        let directory = URL.cachesDirectory.appending(path: "Eventrail", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "followedDates.json")
    }()

    /// Starts reading what this device kept, aside from the main thread.
    ///
    /// A long Following list is close to a megabyte, and decoding it held the
    /// launch up for as long as it took. ``Launch`` starts it before it opens
    /// the library, which takes the main thread longer than this takes
    /// another, so it is there by the time it is asked for — and nothing ever
    /// sees this object without its dates.
    static func startReading() -> KeptRead { KeptRead(at: cacheURL) }

    /// One read of the kept listings, started as it is made.
    nonisolated final class KeptRead: Sendable {
        private let cache = Mutex(Cache())
        private let reading = DispatchGroup()

        init(at url: URL) {
            reading.enter()
            // As urgent as the launch that waits for it.
            DispatchQueue.global(qos: .userInteractive).async { [self] in
                if let data = try? Data(contentsOf: url),
                   var read = try? JSONDecoder().decode(Cache.self, from: data) {
                    // A listing holds what was upcoming when it was read, and
                    // a date that has since passed is not a date the Following
                    // tab shows. Over everywhere, since no hall's clock is
                    // known yet: the rest is ``dropFinished()``'s, once it is.
                    read.dates = read.dates.mapValues { $0.filter(\.isUpcomingAnywhere) }
                    cache.withLock { $0 = read }
                }
                reading.leave()
            }
        }

        /// What was kept, waited for where it is not read yet. Nothing where
        /// there is no file, or none this build can read.
        func finished() -> Cache {
            reading.wait()
            return cache.withLock { $0 }
        }
    }

    /// Writes after a pause, and off the main actor.
    ///
    /// A run publishes each listing as it lands, so writing on every one of
    /// them would re-encode the whole cache once per performer. The pause
    /// coalesces those into one write, the way ``EventStore/persist()``
    /// coalesces a burst of edits.
    ///
    /// One write at a time: one already under way goes on past the cancel, and
    /// ending after the next it left the older listings in the file.
    private func save() {
        guard persists else { return }
        let previous = pendingSave
        previous?.cancel()
        let cache = Cache(dates: dates, readAt: readAt)
        let url = Self.cacheURL
        pendingSave = Task {
            await previous?.value
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let failure = await Task.detached(priority: .utility) { () -> String? in
                do {
                    try JSONEncoder().encode(cache).write(to: url, options: .atomic)
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }.value
            if let failure {
                Self.log.error("Followed dates could not be cached: \(failure, privacy: .public)")
            }
        }
    }
}
