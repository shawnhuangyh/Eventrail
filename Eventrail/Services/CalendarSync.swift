import EventKit
import MapKit
import os

/// Mirrors the reader's library into their calendar.
///
/// Everything written goes into one calendar Eventrail creates and owns. A
/// calendar the reader made is never touched: the mirror is one-way and
/// self-contained, so turning it off is a single deletion rather than a hunt
/// through a diary the app does not own.
///
/// Past events belong here as much as upcoming ones — a calendar is a diary as
/// well as a plan. Which events qualify is ``EventStore/calendarEvents``; this
/// type mirrors whatever it is handed.
///
/// Every entry also carries one alert, set for the moment the doors open,
/// wherever Eventernote has published a door time — past events included, so
/// the diary records the hour the reader had to be there. No switch governs it:
/// the door time is the event's own fact rather than a preference, and a
/// reader who has asked for their events in their calendar has asked to be
/// somewhere on time. Calendar's own per-entry alert remains theirs to change.
///
/// An actor, so the mirror runs off the main actor: a pass reads the whole
/// calendar back — ten searches of four years each — and compares every event
/// in the library against it. It is handed plain values (``Place``, not the
/// map item) and builds what EventKit wants of them here.
actor CalendarSync {
    static let shared = CalendarSync()

    /// What the last mirror did, or why it could not.
    ///
    /// `denied` is kept apart from `failed` because it is the one case the
    /// reader can do something about, and the Settings screen says so.
    nonisolated enum Outcome: Hashable, Sendable {
        case mirrored(Int)
        case denied
        case failed(String)
    }

    /// Where a hall has been placed, as plain values the mirror can be handed
    /// across actors — what ``VenuePlaces/Placing`` holds, less the map item,
    /// which is built again here from the same coordinate, name and address.
    nonisolated struct Place: Hashable, Sendable {
        let name: String?
        let address: String?
        let latitude: CLLocationDegrees
        let longitude: CLLocationDegrees
        /// How far the coordinate might be from the hall's door — see
        /// ``VenuePlaces/Placing``.
        let uncertainty: CLLocationDistance
        /// Where a device on the other map provider draws the same answer —
        /// see ``VenuePlaces/Placing/otherDrawing``. An entry already at
        /// either spot is left where it is.
        var otherLatitude: CLLocationDegrees?
        var otherLongitude: CLLocationDegrees?
        /// Whether Apple Maps placed the hall, whose placing no other answer
        /// writes over — see ``CalendarSync/keepsLocation(_:over:found:)``.
        var isFromMaps = false

        /// What the entry carries as its radius: how sure the coordinate is,
        /// and at least ``notMapsRadius`` for an answer that is not Apple
        /// Maps', so every device reading the entry can tell Maps' placing
        /// from the rest. Nothing else in a structured location can say so.
        var radius: CLLocationDistance {
            isFromMaps ? uncertainty : max(uncertainty, Self.notMapsRadius)
        }

        /// A metre — OpenStreetMap's building is otherwise as sure as Maps'
        /// own, at zero — which nothing reads as anything but the building.
        static let notMapsRadius: CLLocationDistance = 1

        var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }

        var item: MKMapItem {
            let item = MKMapItem(location: location,
                                 address: address.flatMap { MKAddress(fullAddress: $0, shortAddress: nil) })
            item.name = name
            return item
        }
    }

    private let store = EKEventStore()

    /// What the last mirror wrote, in enough detail to tell an entry that
    /// carries a place from one that carries only a line of text.
    private static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "calendar")

    /// The calendar Eventrail made, remembered per device: a calendar
    /// identifier belongs to this device's calendar database and means nothing
    /// on another one, so it is deliberately not part of the synced archive.
    ///
    /// It is a cache rather than the answer. The calendar itself usually lives
    /// on the reader's iCloud account and so *is* shared between their devices
    /// — see ``adoptableCalendar()`` for what happens when this says nothing
    /// and one is already there.
    private static let calendarKey = "calendarSyncIdentifier"

    private var savedCalendarID: String? {
        get { UserDefaults.standard.string(forKey: Self.calendarKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.calendarKey) }
    }

    /// EventKit refuses a search window longer than four years, so a wider
    /// range is read in chunks of this size.
    private static let window: TimeInterval = 4 * 365 * 24 * 60 * 60

    /// How far either side of today the app's own calendar is swept for
    /// entries to correct or remove.
    ///
    /// Deliberately not measured from the library. An entry whose event has
    /// left the library is not in the library to be measured, so a range that
    /// began at the earliest event still held could never reach it: a reader
    /// who removes the oldest event of a ten-year history — or empties the
    /// whole library — would leave everything before the cut-off sitting in
    /// their diary with nothing left that would ever remove it. A fixed sweep
    /// costs ten predicates against one calendar this app owns, and finds
    /// them.
    private static let sweepBack: TimeInterval = 30 * 365 * 24 * 60 * 60
    private static let sweepAhead: TimeInterval = 10 * 365 * 24 * 60 * 60

    /// Whether this device has taken out the entries the builds before every
    /// day was counted on the Gregorian calendar left outside the sweep —
    /// see ``strays(in:)``. Per device, like ``calendarKey``.
    private static let straysSweptKey = "calendarStraysSwept"

    // MARK: - Mirroring

    /// Brings the calendar into line with `events`, adding what is missing,
    /// correcting what moved, and deleting what `departed` says has left the
    /// library — see ``goes(_:library:departed:)`` for what is left alone.
    ///
    /// `places` is whatever has been looked up already. The mirror never
    /// searches for a hall itself — see ``VenuePlaces`` — so an event at a
    /// hall the reader has not opened yet gets its name and waits for a later
    /// mirror. `color` is what a calendar made here is drawn in.
    ///
    /// Matching is by the Eventernote page URL rather than by title: a title
    /// can be re-published, and an entry the reader dragged elsewhere is still
    /// the same event.
    func mirror(_ events: [Event], departed: Set<Event.ID>, places: [Event.ID: Place],
                color: CGColor?) async -> Outcome {
        guard await requestAccess() else { return .denied }
        do {
            let calendar = try calendar(color: color)
            var wanted = Dictionary(
                events.map { ($0.sourceURL, $0) },
                uniquingKeysWith: { first, _ in first }
            )

            // Never an event's: no day of the library falls there.
            let sweepsStrays = !UserDefaults.standard.bool(forKey: Self.straysSweptKey)
            if sweepsStrays {
                for stray in strays(in: calendar) where Self.isOurs(stray) {
                    try store.remove(stray, span: .thisEvent, commit: false)
                }
            }

            let library = Set(wanted.keys)
            for entry in entries(in: calendar, covering: events) {
                if let url = entry.url, let event = wanted.removeValue(forKey: url) {
                    if apply(event, to: entry, places: places) {
                        try store.save(entry, span: .thisEvent, commit: false)
                    }
                } else if Self.goes(entry.url, library: library, departed: departed) {
                    try store.remove(entry, span: .thisEvent, commit: false)
                }
            }

            for event in wanted.values {
                let entry = EKEvent(eventStore: store)
                entry.calendar = calendar
                _ = apply(event, to: entry, places: places)
                try store.save(entry, span: .thisEvent, commit: false)
            }

            try store.commit()
            if sweepsStrays { UserDefaults.standard.set(true, forKey: Self.straysSweptKey) }
            let located = events.filter { places[$0.id] != nil }.count
            Self.log.info("mirrored \(events.count, privacy: .public) events, \(located, privacy: .public) with a place on the map")
            return .mirrored(events.count)
        } catch {
            // What was saved before the failure is still waiting in the store
            // and would go in with the next mirror's commit, which reads the
            // calendar as it stands and writes the same entries again beside
            // it.
            store.reset()
            return .failed(error.localizedDescription)
        }
    }

    /// Whether an entry that is not the library's copy of an event is taken
    /// out: a second entry for an event already written, the entry of an
    /// event this device knows has left the library (`departed`), or one that
    /// points at no event page. **The entry of an event this device has never
    /// held stays**: another of the reader's devices put it there.
    ///
    /// The calendar is usually the reader's iCloud account's, so every device
    /// that mirrors writes to the same one, each from the library as it holds
    /// it. Taking out whatever this device's library lacked, as the mirror
    /// once did, emptied the calendar on every device the moment a device set
    /// up afresh turned Calendar Sync on, its library not yet arrived from
    /// iCloud — and two devices mirroring without iCloud Sync took each
    /// other's entries out on every pass. A removal is written down as one
    /// (``LibraryEntry/inLibrary`` false, dated) and synced like any other
    /// answer, so the devices that hear of it take its entry out.
    nonisolated static func goes(_ url: URL?, library: Set<URL>, departed: Set<Event.ID>) -> Bool {
        guard let url, let id = eventID(onPage: url) else { return true }
        return library.contains(url) || departed.contains(id)
    }

    /// The event an Eventernote event page is about — what every entry this
    /// mirror writes points at.
    nonisolated static func eventID(onPage url: URL) -> Event.ID? {
        guard url.host() == EventernoteClient.site.host() else { return nil }
        let path = url.pathComponents
        guard path.count == 3, path[1] == "events", !path[2].isEmpty else { return nil }
        return path[2]
    }

    /// Takes the whole calendar back out again.
    ///
    /// Deleting the calendar rather than emptying it is what makes "off" mean
    /// off: nothing of Eventrail's is left in the reader's diary, not even an
    /// empty calendar they would have to tidy up themselves.
    ///
    /// A calendar on an iCloud account is one object rather than one per
    /// device, so switching the mirror off on the phone takes it off the iPad
    /// too — until the iPad's next mirror, which makes it again, because that
    /// device's switch is still on and per-device. A momentary flap that
    /// settles itself is the price of the alternative being two calendars of
    /// one name, each holding the whole library; see ``adoptableCalendar()``.
    ///
    /// Answers only when the calendar may still be there and could not be
    /// removed — access taken back in Settings since it was made, or the
    /// removal itself refused. The identifier is kept then, so the next call —
    /// any edit, or the switch turned again — tries once more rather than
    /// forgetting a calendar the reader believes is gone.
    func stop() async -> Outcome? {
        guard let id = savedCalendarID else { return nil }
        guard await requestAccess() else { return .denied }
        guard let calendar = store.calendar(withIdentifier: id) else {
            savedCalendarID = nil
            return nil
        }
        do {
            try store.removeCalendar(calendar, commit: true)
            savedCalendarID = nil
            return nil
        } catch {
            Self.log.error("could not remove the calendar: \(error.localizedDescription, privacy: .public)")
            return .failed(String(localized: "The Eventrail calendar could not be removed: \(error.localizedDescription)"))
        }
    }

    // MARK: - Access

    /// Full access, not write-only: the mirror has to read back what it wrote
    /// to correct and remove it, and write-only permission cannot do that. It
    /// reads nothing outside the one calendar this app created.
    private func requestAccess() async -> Bool {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            return true
        case .denied, .restricted:
            return false
        default:
            return (try? await store.requestFullAccessToEvents()) ?? false
        }
    }

    // MARK: - The app's own calendar

    private func calendar(color: CGColor?) throws -> EKCalendar {
        let kept: EKCalendar
        if let id = savedCalendarID, let existing = store.calendar(withIdentifier: id) {
            kept = existing
        } else if let adopted = adoptableCalendar() {
            savedCalendarID = adopted.calendarIdentifier
            kept = adopted
        } else {
            // Each account in turn, until one takes it: the one the reader's
            // new events go to may not let an app add a calendar — Exchange
            // and some others do not — and tried alone, every mirror failed.
            var refusal: (any Error)?
            for source in preferredSources() {
                let calendar = EKCalendar(for: .event, eventStore: store)
                calendar.title = String(localized: "Eventrail")
                if let color { calendar.cgColor = color }
                calendar.source = source
                do {
                    try store.saveCalendar(calendar, commit: true)
                } catch {
                    refusal = error
                    continue
                }
                savedCalendarID = calendar.calendarIdentifier
                // Nothing to tidy behind a calendar that did not exist a moment ago.
                return calendar
            }
            throw refusal ?? CalendarSyncError.noCalendarSource
        }
        discardDuplicates(of: kept)
        return kept
    }

    /// Takes out any second calendar of this app's own.
    ///
    /// Adopting stops another one from being made; it does not clear up the
    /// ones already made, and a reader whose phone and iPad each wrote their
    /// own has two of everything until something does. Only a calendar that
    /// passes the same test adoption uses is removed — this app's name, and
    /// nothing in it but entries pointing back at Eventernote — so what goes
    /// is a copy of what is being kept, never a diary of the reader's own.
    ///
    /// The other device notices in the ordinary way: its saved identifier
    /// stops resolving, so its next mirror adopts the survivor, and the two
    /// converge on one calendar without either having to be told.
    private func discardDuplicates(of kept: EKCalendar) {
        for calendar in store.calendars(for: .event)
        where calendar.calendarIdentifier != kept.calendarIdentifier && isAdoptable(calendar) {
            // Not the reader's to hear about: the entries went to the calendar
            // being kept either way, and the next mirror tries this again.
            do {
                try store.removeCalendar(calendar, commit: true)
            } catch {
                Self.log.error("could not remove a duplicate calendar: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Where the calendar may go, best first: wherever the reader's own new
    /// events go, so Eventrail's calendar lands beside them and follows them
    /// to their other devices; then iCloud, then this device alone, then any.
    private func preferredSources() -> [EKSource] {
        let candidates = [store.defaultCalendarForNewEvents?.source,
                          store.sources.first { $0.sourceType == .calDAV && $0.title == "iCloud" },
                          store.sources.first { $0.sourceType == .local }].compactMap { $0 }
            + store.sources
        var seen: Set<String> = []
        return candidates.filter { seen.insert($0.sourceIdentifier).inserted }
    }

    /// The calendar this app made and then lost track of.
    ///
    /// Going by ``savedCalendarID`` alone is right about where it is kept and
    /// wrong about what it proves. The identifier is this device's, but the
    /// calendar it names is usually the reader's iCloud account's, and that
    /// syncs: an iPad with nothing in `UserDefaults` would make a second
    /// "Eventrail" beside the one the phone had already sent it, each device
    /// mirroring the whole library into its own, and the reader would see
    /// every event twice under one name. The same gap opens on a single
    /// device whenever the identifier stops resolving — a restore, or iCloud
    /// handing the calendar back under a new one — and there the entries
    /// already written are not even reachable to be corrected, since every
    /// search here is scoped to the calendar it was handed.
    ///
    /// So a calendar is adopted rather than remade when it is one this app
    /// could have written: named as this app names its own, writable, and
    /// holding nothing but entries that point back at Eventernote. **The last
    /// test is the one that matters.** This mirror removes whatever it finds
    /// that no longer answers to an event in the library, so adopting a
    /// calendar of the reader's own that happened to share the name would
    /// empty it.
    private func adoptableCalendar() -> EKCalendar? {
        store.calendars(for: .event).first(where: isAdoptable)
    }

    /// Whether this is a calendar this app could have written: named as this
    /// app names its own, writable, and holding nothing but entries pointing
    /// back at Eventernote. An empty one passes — that is a calendar made on
    /// another device and synced here before it had anything in it.
    private func isAdoptable(_ calendar: EKCalendar) -> Bool {
        Self.ownTitles.contains(calendar.title)
            && calendar.allowsContentModifications
            && entries(in: calendar, covering: []).allSatisfy(Self.isOurs)
    }

    /// What this app calls its own calendar. The title is localized, so the
    /// English name is kept beside whatever this device would write: a
    /// calendar made on a device in another language is still ours, and so is
    /// one made before a translation existed.
    private static var ownTitles: Set<String> {
        [String(localized: "Eventrail"), "Eventrail"]
    }

    /// An entry only this mirror would have written: one pointing back at the
    /// Eventernote page it was made from. The reader may have moved it, renamed
    /// it or hung their own alerts on it — none of that changes whose it is.
    private nonisolated static func isOurs(_ entry: EKEvent) -> Bool {
        entry.url?.host() == EventernoteClient.site.host()
    }

    /// Everything already in the app's calendar: the fixed sweep either side of
    /// today, widened to anything the library holds outside it.
    ///
    /// Wide on purpose — the entries worth finding are the ones whose events
    /// have *left* the library, and nothing in `events` can point at those. See
    /// ``sweepBack``.
    private func entries(in calendar: EKCalendar, covering events: [Event]) -> [EKEvent] {
        let now = Date.now
        let dates = events.map(\.sortDate)
        let start = min(dates.min() ?? now, now.addingTimeInterval(-Self.sweepBack))
        let end = max(dates.max() ?? now, now.addingTimeInterval(Self.sweepAhead))
        return entries(in: calendar, from: start, to: end)
    }

    /// The entries the builds before every day was counted on the Gregorian
    /// calendar wrote for an untimed event on a phone set to the Japanese or
    /// the Buddhist calendar: its year read as Reiwa's, 2018 years on, or as
    /// the Buddhist Era's, 543 years back — 4044 or 1483 for 2026. Outside
    /// the sweep, so never found again, and written afresh by every mirror
    /// after. The fixed sweep, moved by each of those, finds them; taken out
    /// once per device, since nothing writes there any more.
    private func strays(in calendar: EKCalendar) -> [EKEvent] {
        let now = Date.now
        let counted = Calendar.gregorian()
        return [2018, -543].flatMap { years -> [EKEvent] in
            guard let start = counted.date(byAdding: .year, value: years, to: now.addingTimeInterval(-Self.sweepBack)),
                  let end = counted.date(byAdding: .year, value: years, to: now.addingTimeInterval(Self.sweepAhead))
            else { return [] }
            return entries(in: calendar, from: start, to: end)
        }
    }

    /// Everything in the app's calendar between two moments, read in chunks of
    /// ``window``.
    ///
    /// Each entry once: one running over the line between two chunks answers
    /// to both, and read twice, its second copy found its event already
    /// answered for and was taken out — the entry with it, and the reader's
    /// own alerts on it (``mirror(_:departed:places:color:)``).
    private func entries(in calendar: EKCalendar, from start: Date, to end: Date) -> [EKEvent] {
        var start = start
        var found: [EKEvent] = []
        var read: Set<Occurrence> = []
        while start < end {
            let chunk = min(start.addingTimeInterval(Self.window), end)
            let predicate = store.predicateForEvents(withStart: start, end: chunk, calendars: [calendar])
            found += store.events(matching: predicate).filter {
                read.insert(Occurrence(item: $0.calendarItemIdentifier, start: $0.startDate)).inserted
            }
            start = chunk
        }
        return found
    }

    /// One entry as a read finds it: an entry the reader made repeat is one
    /// item with a start for each time it comes round.
    private struct Occurrence: Hashable {
        let item: String
        let start: Date?
    }

    // MARK: - One entry

    /// Writes the event onto the calendar entry, and says whether anything
    /// actually changed — an unchanged entry is not saved, so a mirror that
    /// finds nothing to do touches the reader's calendar not at all.
    private func apply(_ event: Event, to entry: EKEvent, places: [Event.ID: Place]) -> Bool {
        // Eventernote announces plenty of events months before it publishes a
        // time. Those land as all-day entries rather than at an invented hour.
        let isAllDay = event.startsAt == nil
        let (start, end) = Self.span(of: event)
        // An all-day entry has no zone: Calendar draws it on its day wherever
        // the diary is read, and reads its dates back as this device's
        // midnight and last second of that day. So it is written floating and
        // compared by the day, or every mirror would find it moved.
        let zone = isAllDay ? nil : event.timeZone

        var changed = false
        if entry.title != event.title {
            entry.title = event.title
            changed = true
        }
        // A place rather than a line of text: given the map item, Calendar
        // draws the venue on a map and can work out when to leave for it.
        let found = places[event.id]
        let place = Self.place(for: event, found: found)
        if !Self.keepsLocation(entry.structuredLocation, over: place, found: found) {
            entry.structuredLocation = place
            changed = true
        }
        if entry.isAllDay != isAllDay {
            entry.isAllDay = isAllDay
            changed = true
        }
        if isAllDay ? !Self.isDate(entry.startDate, inSameDayAs: start) : entry.startDate != start {
            entry.startDate = start
            changed = true
        }
        if isAllDay ? !Self.isDate(entry.endDate, inSameDayAs: end) : entry.endDate != end {
            entry.endDate = end
            changed = true
        }
        if entry.timeZone != zone {
            entry.timeZone = zone
            changed = true
        }
        // An alert when the doors open — see ``doorOffset(of:)``. Only where
        // one is owed: where no door time is published, an alert the reader
        // hung on the entry themselves is theirs, and was taken off it.
        if let doors = Self.doorOffset(of: event), doorOffset(of: entry) != doors {
            entry.alarms = [EKAlarm(relativeOffset: doors)]
            changed = true
        }
        // The URL is how the next mirror recognises this entry again, so it is
        // written whether or not anything else moved.
        if entry.url != event.sourceURL {
            entry.url = event.sourceURL
            changed = true
        }
        return changed
    }

    /// When the event's entry starts and ends: ``Event/assumedLength`` after
    /// the start where no end is published, and on its day alone where no
    /// start is, whatever end is printed.
    ///
    /// Never an end before the start, which a copy stored by an older build
    /// can hold: an end past midnight kept on the evening's own day, or one
    /// left behind on the day the event moved from. EventKit refuses such an
    /// entry, and one refusal ends the whole mirror: nothing in the calendar
    /// was written again until that event left the library.
    nonisolated static func span(of event: Event, in calendar: Calendar = .current) -> (start: Date, end: Date) {
        guard let start = event.startsAt else {
            let day = floatingDay(of: event, in: calendar)
            return (day, day)
        }
        if let end = Event.inOrder(nil, start, event.endsAt).ends, end > start { return (start, end) }
        return (start, start.addingTimeInterval(Event.assumedLength))
    }

    /// Whether an entry's date falls on `day`, on this device's clock.
    ///
    /// Taken as an optional on purpose. EventKit declares an entry's dates
    /// `Date!`, and a new entry's are nil until written: handed straight to
    /// `Calendar.isDate(_:inSameDayAs:)`, which takes a `Date`, the first
    /// untimed event added with the mirror on unwrapped nil and crashed the
    /// app — and every mirror after it, since the entry was never saved.
    nonisolated static func isDate(_ date: Date?, inSameDayAs day: Date, in calendar: Calendar = .current) -> Bool {
        guard let date else { return false }
        return calendar.asGregorian.isDate(date, inSameDayAs: day)
    }

    /// The event's day as its hall names it, at this device's midnight.
    ///
    /// ``Event/date`` is midnight on the hall's clock — Tokyo's, for most —
    /// and handed to an all-day entry as it stands it lands wherever that
    /// instant falls here: the evening before, on a phone in Shanghai. The
    /// day is the hall's answer, so it is carried across as a day.
    ///
    /// Gregorian on both sides, whatever `calendar` counts in — only its
    /// clock is read. Handed to the reader's own calendar on a phone set to
    /// the Japanese one, the year 2026 was Reiwa's and the entry landed in
    /// 4044, outside the sweep: never found again, and written afresh by every
    /// mirror after (``strays(in:)``).
    nonisolated static func floatingDay(of event: Event, in calendar: Calendar = .current) -> Date {
        let day = Calendar.gregorian(in: event.timeZone).dateComponents([.year, .month, .day], from: event.date)
        return calendar.asGregorian.date(from: day) ?? event.date
    }

    // MARK: - When to set off

    /// How far before the performance the doors open, as the offset an alert
    /// is hung on — negative, because it fires before the entry starts.
    ///
    /// Doors rather than the curtain because doors are the time the reader has
    /// to act on: a queue forms, goods sell out, and an alert that waits for
    /// the performance to start is an alert about something already missed.
    /// The Calendar app's own travel time would be the other half of this, but
    /// EventKit publishes no way to write it, so the alert is the whole answer
    /// rather than a second one beside it.
    ///
    /// Written for past events as much as upcoming ones, so an entry carries
    /// the door time whether the event is ahead or behind — a diary that
    /// records when the reader had to be at the hall reads the same either
    /// way, and an alert that appears on this year's entries but not last
    /// year's is a difference the reader would have to explain to themselves.
    /// The alert on a past entry is a note rather than a notification: its
    /// moment is gone, so there is nothing left for the calendar to deliver.
    ///
    /// Nil only where the site published one of the two times without the
    /// other — an event announced before its schedule was — or has them the
    /// wrong way round.
    private static func doorOffset(of event: Event) -> TimeInterval? {
        guard let doors = event.doorsOpen, let start = event.startsAt, doors < start else { return nil }
        return doors.timeIntervalSince(start)
    }

    /// The offset of the alert already on the entry, so an entry that is right
    /// is left alone and the diary stays quiet.
    ///
    /// One alarm and no absolute date, which is what this mirror writes.
    /// Anything else reads as nil, so an entry the reader has hung their own
    /// alerts on is corrected only when a door alert is owed — where none is,
    /// what they added is left where they put it.
    private func doorOffset(of entry: EKEvent) -> TimeInterval? {
        guard let alarms = entry.alarms, alarms.count == 1,
              let alarm = alarms.first, alarm.absoluteDate == nil else { return nil }
        return alarm.relativeOffset
    }

    // MARK: - Where the event is

    /// The entry's place.
    ///
    /// Built from the map item wherever Maps knew the hall, because that is
    /// what the Calendar app wants: an entry made from a map item shows the
    /// same map beside it as one the reader picked out of Calendar's own
    /// location field, and can be given a travel time. Where Maps had nothing,
    /// the hall goes on as text and the next mirror tries again for it. Nil
    /// only where there is no venue at all — Eventernote announces plenty of
    /// events before it has booked a hall.
    ///
    /// An entry reads as the hall's name alone. The coordinate is what says
    /// where the place is, and an address in the title only repeats the map
    /// back at the reader in a line the Calendar app has to truncate — and
    /// where Maps has not placed the hall yet, a name is still the thing
    /// Calendar can resolve for itself, which a street address elided at the
    /// third word is not. The address is the title only where the site has
    /// named no hall at all and it is the one thing left to go on.
    ///
    /// The name is always Eventernote's, never the one Maps came back with. A
    /// hall the site calls Kアリーナ横浜 is that in the reader's calendar even
    /// where Maps files it under something shorter or in another language: the
    /// map item is being asked where the place is, not what to call it.
    private static func place(for event: Event, found: Place?) -> EKStructuredLocation? {
        guard let title = event.venue.isEmpty ? event.locationTitle : event.venue else { return nil }
        guard let found else { return EKStructuredLocation(title: title) }
        let place = EKStructuredLocation(mapItem: found.item)
        place.title = title
        // How sure the coordinate is, which EKStructuredLocation keeps a field
        // for. A hall placed by its address rather than by its own listing
        // sits at the middle of its block, and saying so is the difference
        // between a location and a claim — see ``VenuePlaces/Placing``. It
        // also says whether Apple Maps placed it (``Place/radius``).
        place.radius = found.radius
        // Built from the map item, so the entry carries whatever else Calendar
        // wants of a place — but the coordinate is what makes it a point on the
        // map rather than a line of text, and an item rebuilt from the kept
        // answer has no placemark for `init(mapItem:)` to read it out of. So it
        // is set here rather than assumed.
        if place.geoLocation == nil {
            place.geoLocation = found.location
        }
        return place
    }

    /// Whether the entry's location stays as it is rather than becoming
    /// `wanted`, this device's placing of the hall (`found`, nil where it has
    /// none). Worth asking, because an entry written before Maps had been
    /// asked should be corrected once, and then left alone.
    ///
    /// It stays where it already says what this device would write: the same
    /// hall, at the same spot — or where a device on the other map provider
    /// draws the same answer (`found`'s other drawing) — with the same radius.
    ///
    /// **And it stays where it is Apple Maps' placing of the hall and this
    /// device's is not: Maps' placing always wins**, on Shawn's word (October
    /// 2026). A phone on the mainland provider cannot ask Maps about a hall
    /// in Japan or one abroad, and places it by the register or OpenStreetMap,
    /// while the reader's other device placed the same hall by Maps; an iCloud
    /// calendar is one entry for both, and each put its own back on every
    /// mirror. So a device holding Maps' answer writes it over anything else,
    /// and a device without one — placed otherwise, or not placed at all —
    /// leaves Maps' alone. Told apart by the radius (``Place/radius``): Maps'
    /// is zero, and every other answer's at least a metre. An entry an older
    /// build wrote for an OpenStreetMap building carries zero too, and is
    /// taken for Maps' — a building either way.
    nonisolated static func keepsLocation(
        _ existing: EKStructuredLocation?, over wanted: EKStructuredLocation?, found: Place?
    ) -> Bool {
        guard existing?.title == wanted?.title else { return false }
        if isSameSpot(existing, wanted, orDrawnAs: found) { return true }
        guard found?.isFromMaps != true, let existing else { return false }
        return isMapsPlacing(existing)
    }

    /// Whether the entry's location is Apple Maps' placing of its hall —
    /// a coordinate, with Maps' radius of zero.
    private nonisolated static func isMapsPlacing(_ location: EKStructuredLocation) -> Bool {
        location.geoLocation != nil && location.radius < Place.notMapsRadius / 2
    }

    /// Two locations in the same spot: both with no coordinate, or both at
    /// one — this device's drawing or the other provider's — with the same
    /// radius. Within about a metre, which no placing moves a hall by, so a
    /// coordinate that comes back from the calendar's server short of its
    /// last binary digit is not taken for a move.
    private nonisolated static func isSameSpot(
        _ lhs: EKStructuredLocation?, _ rhs: EKStructuredLocation?, orDrawnAs found: Place?
    ) -> Bool {
        switch (lhs?.geoLocation?.coordinate, rhs?.geoLocation?.coordinate) {
        case (nil, nil): return true
        case let (left?, right?):
            guard abs((lhs?.radius ?? 0) - (rhs?.radius ?? 0)) < Place.notMapsRadius / 2 else { return false }
            if isNear(left, right) { return true }
            guard let latitude = found?.otherLatitude, let longitude = found?.otherLongitude else { return false }
            return isNear(left, CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        default: return false
        }
    }

    private nonisolated static func isNear(_ one: CLLocationCoordinate2D, _ other: CLLocationCoordinate2D) -> Bool {
        abs(one.latitude - other.latitude) < 0.00001 && abs(one.longitude - other.longitude) < 0.00001
    }
}

extension CalendarSync.Place {
    /// What a placing says, as plain values — read on the main actor, where
    /// the placing's map item is.
    @MainActor init(_ placing: VenuePlaces.Placing) {
        let coordinate = placing.item.location.coordinate
        self.init(name: placing.item.name, address: placing.item.address?.fullAddress,
                  latitude: coordinate.latitude, longitude: coordinate.longitude,
                  uncertainty: placing.uncertainty,
                  otherLatitude: placing.otherDrawing?.latitude,
                  otherLongitude: placing.otherDrawing?.longitude,
                  isFromMaps: placing.isFromMaps)
    }
}

nonisolated enum CalendarSyncError: LocalizedError {
    case noCalendarSource

    var errorDescription: String? {
        switch self {
        case .noCalendarSource:
            String(localized: "This device has no calendar account to add Eventrail's calendar to")
        }
    }
}
