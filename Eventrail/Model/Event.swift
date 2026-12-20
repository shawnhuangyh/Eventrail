import Foundation

/// Someone billed on an event's public Eventernote page.
///
/// The site bills performers by name only; it publishes no instrument or role,
/// so there is none to show here.
nonisolated struct Performer: Identifiable, Hashable, Codable, Sendable {
    let name: String
    /// Eventernote's own identifier, when the page linked the name to a profile.
    let actorID: Int?

    var id: String { actorID.map(String.init) ?? name }

    init(name: String, actorID: Int? = nil) {
        self.name = name
        self.actorID = actorID
    }
}

/// A hashtag an event's page publishes, and the timeline the site points it at.
///
/// Both halves are carried because the site publishes both: the tag as it is
/// written, and the search it links to. Composing the second from the first
/// would mean guessing at a host, and Eventernote still writes its links
/// against `mobile.twitter.com`.
nonisolated struct Hashtag: Identifiable, Hashable, Codable, Sendable {
    /// As printed, with the "#".
    let tag: String
    /// The timeline for the tag, as the page links it.
    let searchURL: URL

    var id: String { tag }
}

/// An event as imported from a public Eventernote page.
///
/// Everything here is publicly published information displayed verbatim: titles,
/// venues and performer names stay in the language Eventernote published them in
/// and are never translated. The reader's own record lives in ``Tracking``.
///
/// A search result carries only what a list row prints, so times, performers and
/// the listed head count are optional until ``isDetailed`` is true and the
/// event's own page has been imported.
nonisolated struct Event: Identifiable, Hashable, Codable, Sendable {
    /// Eventernote's event id, as it appears in the page's path.
    let id: String
    let title: String
    /// The first name billed, used when grouping the library by artist.
    let artist: String
    let venue: String
    /// Address and capacity, as printed on the venue's page.
    var venueDetail: String?
    /// The address alone, without the capacity beside it. Kept apart from
    /// ``venueDetail`` because a calendar entry needs something a map can
    /// resolve, and "10,000人" is not part of any address.
    var venueAddress: String?
    /// The venue's Eventernote id, so its page can be imported on demand.
    let placeID: Int?
    /// Midnight in the venue's zone on the day of the event. Eventernote always
    /// publishes the day; it often has no times yet for an announced event.
    ///
    /// Kept as an instant, and so re-readable: what the site printed is a wall
    /// clock, and ``published(in:)`` is how these four are read again once the
    /// hall turns out to keep a different one.
    var date: Date
    var doorsOpen: Date?
    var startsAt: Date?
    var endsAt: Date?
    /// The venue's time zone. Door and start times are shown in it: an event at
    /// 17:00 in Tokyo reads 17:00 wherever the reader happens to be.
    ///
    /// ``publishedZone`` until something says otherwise, because the page
    /// prints a clock and never a zone; the hall's own once ``VenuePlaces`` has
    /// placed it outside Japan — see ``published(in:)``.
    var timeZone: TimeZone
    /// How many people list this event on Eventernote — imported, never edited here.
    let listedAttendees: Int?
    let performers: [Performer]
    /// 概要, as the page's own members wrote it.
    ///
    /// The one free-written field on an Eventernote event, and so where
    /// everything the site has no box for ends up: ticket prices and seat
    /// types, the on-sale date, which tour the event belongs to, who is on
    /// which stage. Kept with its line breaks, because most of them are
    /// written as a list rather than as a paragraph.
    var summary: String? = nil
    /// 関連リンク: where the announcement was made — the promoter's page, the
    /// ticket agency, the post that broke the news.
    ///
    /// Nil where no import has asked for them, empty where the page carries
    /// none, and the difference matters to ``merging(_:)``: a list row has no
    /// links and must not blank out what the event's own page supplied.
    var relatedLinks: [URL]? = nil
    /// Twitterハッシュタグ: what to follow the event under.
    var hashtags: [Hashtag]? = nil
    /// Who last edited the page, as the site's edit history names them.
    ///
    /// Eventernote's pages are written by its members rather than by the
    /// promoter, so how recently one was touched is part of reading it: an
    /// upcoming date last edited two years ago has times nobody has checked
    /// since.
    var editedBy: String? = nil
    /// When that edit was, from the "127日前" the history prints beside it.
    /// Turned into a date at import, so it does not go on saying "127 days"
    /// for as long as the copy is held.
    var editedAt: Date? = nil
    /// The flyer Eventernote hosts for the event.
    let imageURL: URL?
    /// The original page. Account actions happen there, not in this app.
    let sourceURL: URL
    /// Whether the event's own page has been imported, or only a list row.
    let isDetailed: Bool
    /// Which ``currentDetailFormat`` that import read. Nil for a copy imported
    /// before the app numbered them.
    var detailFormat: Int? = nil
    /// When the event's own page was last read, by whichever device read it.
    ///
    /// Synced with the event, unlike ``PageReads``, because it is what settles
    /// two devices' copies of one page: the later read is the truer one, and
    /// without a date the merge could only prefer whichever copy it was handed,
    /// so an iPad that had just read a moved start time took the phone's older
    /// one back and sent it on. Nil for a list row and for a copy read before
    /// this was kept.
    var readAt: Date? = nil

    /// The zone an event's times are read in until its hall says otherwise.
    ///
    /// Eventernote is a Japanese site and nearly every event it publishes is in
    /// Japan, which is one zone from 与那国 to 稚内. It carries the odd event
    /// abroad as well — a dome in Taipei, a hall in Shanghai — and its members
    /// write those in the hall's own clock, with nothing on the page to say so.
    /// So this is where every import starts, and ``published(in:)`` is what
    /// reads it again once ``VenuePlaces`` has placed the hall somewhere that
    /// keeps a different one.
    static let publishedZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt

    /// How much of an event's own page an import reads, as a number that goes
    /// up whenever it starts reading more.
    ///
    /// 1: the description, the related links, the hashtags and the edit history.
    static let currentDetailFormat = 1

    /// Whether this copy holds everything the event's page publishes *as this
    /// build reads it*.
    ///
    /// ``isDetailed`` answers the older question — whether the page was read at
    /// all — and cannot answer this one. A library imported before the
    /// description was read carries it true and no description, and nothing
    /// would ever go back for the rest. So a sheet opened on one of those reads
    /// the page once more; a bulk refresh deliberately does not, since that
    /// would be nine hundred requests for pages nobody is looking at.
    var isFullyDetailed: Bool {
        isDetailed && (detailFormat ?? 0) >= Event.currentDetailFormat
    }

    /// What ``detailFormat`` is on a copy read from the page that a listing
    /// row has since moved. Below every format an import reads.
    private static let movedDetailFormat = 0

    /// Whether the page behind this copy is owed another read whenever the
    /// event falls: a listing row moved it to another day or hall
    /// (``merging(_:)``), and only its page says the rest. Its sheet reads
    /// the page as it opens, however lately this device last did.
    var isOwedRead: Bool { isDetailed && detailFormat == Event.movedDetailFormat }

    /// Orders the library. A day with no published start time sorts to its
    /// own morning rather than to whatever the reader's zone calls midnight.
    var sortDate: Date { startsAt ?? date }

    /// Upcoming until its day is over: an event announced without a start time
    /// should not drop into Past at the stroke of midnight.
    var isUpcoming: Bool { isUpcoming(at: .now) }

    /// Whether ``dayEnds`` is still to come at `now`. Its calendar is asked
    /// only about a day that may be ending: every list in the app asks this of
    /// the whole library, several times a drawing, and nine hundred days'
    /// ends are half a millisecond each time. No day is two days long.
    func isUpcoming(at now: Date) -> Bool {
        let age = now.timeIntervalSince(date)
        if age < 0 { return true }
        if age >= 48 * 60 * 60 { return false }
        return dayEnds > now
    }

    /// Upcoming until its day is over everywhere on Earth — the last hour
    /// anywhere, twelve behind Greenwich, still on it.
    ///
    /// For a date whose hall's clock is not known: it is read on Tokyo time,
    /// and Tokyo's midnight is the morning of the same day in Los Angeles, so
    /// ``isUpcoming`` would drop an event there before its doors opened. Kept
    /// too long rather than taken away too soon.
    var isUpcomingAnywhere: Bool { isUpcomingAnywhere(asOf: .now) }

    func isUpcomingAnywhere(asOf now: Date) -> Bool {
        guard let end = dayEndsEverywhere else { return isUpcoming }
        return end > now
    }

    /// When ``isUpcoming`` turns false: the end of its day on its own clock.
    var dayEnds: Date {
        calendar.date(byAdding: .day, value: 1, to: date) ?? date
    }

    /// Whether its day has come at `now`, on its own clock: the other end of
    /// the day ``dayEnds`` closes.
    func dayHasCome(at now: Date = .now) -> Bool {
        date <= now
    }

    /// Whether the watch lists it at `now`: until its day is over, and for as
    /// long as the show runs past that. The line the watch draws on the copy it
    /// is sent (`EventMoment.isListed`), so a copy left out here would be gone
    /// from the wrist in the middle of an overnight show.
    func isOnTheWatch(at now: Date = .now) -> Bool {
        if dayEnds > now { return true }
        let times = Event.inOrder(doorsOpen, startsAt, endsAt)
        guard let starts = times.starts else { return false }
        let ends = times.ends.flatMap { $0 > starts ? $0 : nil }
        return (ends ?? starts.addingTimeInterval(Event.assumedLength)) > now
    }

    /// When ``isUpcomingAnywhere`` turns false: the end of its day twelve
    /// hours behind Greenwich.
    ///
    /// The day is carried across as a Gregorian year, month and day on both
    /// sides (``Foundation/Calendar/gregorian(in:)``): read off the reader's
    /// calendar on a phone set to the Japanese one, it was the year 8, and
    /// every date of the Following tab whose clock was not known went at once.
    var dayEndsEverywhere: Date? {
        let westernmost = Calendar.gregorian(in: TimeZone(secondsFromGMT: -12 * 60 * 60) ?? .gmt)
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        guard let start = westernmost.date(from: day) else { return nil }
        return westernmost.date(byAdding: .day, value: 1, to: start)
    }

    /// Whether the page's published end time has already gone by. False where
    /// it published none — most events — since nothing then says when it is
    /// over, and the day's end is the one line ``isUpcoming`` can draw.
    ///
    /// An end earlier than the start is the next morning — see
    /// ``EventernotePages``, which now reads it so; this covers copies read
    /// before it did.
    ///
    /// Only as right as the zone the times were read in. A Following row is on
    /// Tokyo time whatever its hall, so ``FollowedDates`` trusts this only for
    /// a hall it knows to be in Japan.
    var hasEnded: Bool {
        guard let end = Event.inOrder(doorsOpen, startsAt, endsAt).ends else { return false }
        return end <= .now
    }

    /// How long a performance runs when Eventernote has published a start but
    /// no end. Gives the calendar entry a length and the sheet's timeline
    /// somewhere to run to; no screen prints an end time made from it. The
    /// watch reads the same figure (``EventActivityStage/assumedLength``).
    static let assumedLength = EventActivityStage.assumedLength

    /// Doors, start and end, each moved to the next day wherever it is earlier
    /// than the one before it — how an event that runs past midnight has to be
    /// read, since the page prints a clock and no date. What
    /// ``EventernotePages`` stores, and what ``hasEnded`` reads older copies
    /// as.
    static func inOrder(
        _ doors: Date?, _ starts: Date?, _ ends: Date?
    ) -> (doors: Date?, starts: Date?, ends: Date?) {
        var previous: Date?
        func after(_ time: Date?) -> Date? {
            guard var time else { return nil }
            if let previous, time < previous { time = time.addingTimeInterval(24 * 60 * 60) }
            previous = time
            return time
        }
        let doors = after(doors)
        let starts = after(starts)
        return (doors, starts, after(ends))
    }

    /// How many whole days from today to the event itself — 0 on the day, 1
    /// for tomorrow — and nil once it has been.
    ///
    /// Counted as *written dates* rather than as an interval, for the reason
    /// ``localDay`` gives: the hall publishes a day and the reader reads it on
    /// their own calendar, so an event that opens at 18:00 tomorrow is one day
    /// away all through today rather than turning into two some time this
    /// evening. A hall abroad is counted on the day its own clock calls it,
    /// which is the day printed on the row beside this.
    var daysAway: Int? {
        let reader = Calendar.gregorian()
        let days = reader.dateComponents(
            [.day],
            from: reader.startOfDay(for: .now),
            to: reader.startOfDay(for: localDay)
        ).day
        guard let days, days >= 0 else { return nil }
        return days
    }
}

nonisolated extension Event {
    /// The venue's clock, for counting its days. Gregorian whatever calendar
    /// the reader's phone is set to — see ``Foundation/Calendar/gregorian(in:)``;
    /// dates and times are still printed on the reader's own, by the format
    /// styles below.
    private var calendar: Calendar { .gregorian(in: timeZone) }

    private func formatted(_ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// "Sun, Oct 12, 2025" in US English, "2025年10月12日(日)" in Japanese —
    /// formatted for the reader's locale, and always carrying the year.
    ///
    /// The year on every row rather than only on the rows that need one. Most
    /// of what these rows are is history: the Passport is nothing else, My
    /// Events keeps every event that has been alongside the ones ahead, a
    /// performer's listing runs from next spring back to whenever the site
    /// first carried them, and the Following tab is as likely to be showing
    /// next year as this one. A row that printed only a day and a month left
    /// the reader to work the year out from whatever card or header the row
    /// happened to sit under, and the cards that group nothing by month —
    /// every one on the Passport — gave them nothing to work it out from.
    ///
    /// Printing it only where it differs from this year would be the tidier
    /// rule and the worse one: a bare row would then mean something, and the
    /// reader would have to know it did.
    var dayLine: String {
        formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }

    /// Nil whenever Eventernote has not published the time yet.
    var timeLine: String? { startsAt.map(time(of:)) }
    var doorsLine: String? { doorsOpen.map(time(of:)) }
    var endsLine: String? { endsAt.map(time(of:)) }

    private func time(of date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// "GMT+9" — what `zone` is set to on the day of this event.
    ///
    /// The offset and no place beside it, though Foundation will gladly name
    /// one. **A zone identifier is the map provider's reading of where the
    /// hall stands, and the provider is chosen by where the *reader* stands:**
    /// a phone served from mainland China files a hall in Taipei under
    /// `Asia/Shanghai`, which Foundation then names "China mainland Time"
    /// under a Taipei address on the same screen. Seoul reads GMT+9 and is not
    /// "Japan Time" either. The offset is the part this app is actually sure
    /// of, and it is the part that moves the times.
    ///
    /// Read at the event itself rather than at today, so a summer date abroad
    /// says the offset that date keeps rather than the one it keeps now.
    func offsetLine(in zone: TimeZone) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .omitted)
        style.timeZone = zone
        return sortDate.formatted(style.timeZone(.localizedGMT(.short)))
    }

    /// "Saturday, October 3, 2026" — the detail sheet's fuller form.
    var longDateLine: String {
        formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }

    /// "OCTOBER 2026" for the group header.
    ///
    /// A month and a year printed alone, so on the Gregorian calendar the
    /// events are grouped by, in the reader's language: on the reader's own
    /// calendar a phone set to the Japanese one headed October with the year
    /// 8, a Buddhist one with 2569, and a Chinese one with a lunar month —
    /// while Tickets' Done, headed by when a round finished, said 2026.
    var monthGroupLabel: String {
        formatted(Self.monthGroupStyle).localizedUppercase
    }

    fileprivate static let monthGroupStyle = Date.FormatStyle.gregorian().month(.wide).year()

    /// The written date this is published on, as an instant the reader's own
    /// calendar puts on that day.
    ///
    /// The reader's calendar counts days and Eventernote publishes in the
    /// venue's, so the two are compared as *written dates* rather than as
    /// instants: midnight in Kobe is the evening before in London, and handing
    /// either one the other's midnight puts a show on the wrong day.
    ///
    /// Both sides Gregorian: a year handed from one calendar to another is
    /// not the same year, and on a phone set to the Japanese calendar an
    /// event of Heisei 30 came back as Reiwa 30 — 2048, and a countdown of
    /// some eight thousand days on a row of My Events' past.
    var localDay: Date {
        let fields = calendar.dateComponents([.year, .month, .day], from: date)
        return Calendar.gregorian().date(from: fields) ?? date
    }

}

nonisolated extension Event {
    /// The same published day and times, read on `zone`'s clock instead of on
    /// the one this copy carries.
    ///
    /// An Eventernote page prints a wall clock and no zone: 開演 18:00 is
    /// 18:00 at the hall, and a hall in Taipei means 18:00 in Taipei. The
    /// instants here are that clock read in a zone, so an event abroad is not a
    /// different fact to import but the same one read again — which is all
    /// this does, once ``VenuePlaces`` has said which clock the hall keeps.
    ///
    /// Nothing the reader sees moves: every line on a screen is formatted in
    /// the event's own zone, so the sheet goes on saying 18:00. What moves is
    /// the instant behind it, which is what the calendar entry, its alert and
    /// the ordering of the library are all made of.
    func published(in zone: TimeZone) -> Event {
        guard zone != timeZone else { return self }

        var printed = Calendar(identifier: .gregorian)
        printed.timeZone = timeZone
        var there = printed
        there.timeZone = zone

        /// The clock this instant reads on the page, read again at the hall.
        func reread(_ instant: Date?) -> Date? {
            guard let instant else { return nil }
            let clock = printed.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: instant)
            // A clock the zone does not have — the hour a country skips going
            // into summer time — leaves the instant where it was rather than
            // dropping a time the site did publish.
            return there.date(from: clock) ?? instant
        }

        var event = self
        event.timeZone = zone
        event.date = reread(date) ?? date
        event.doorsOpen = reread(doorsOpen)
        event.startsAt = reread(startsAt)
        event.endsAt = reread(endsAt)
        return event
    }

    /// Replaces the imported fields with a freshly imported copy, keeping this
    /// event's identity. The reader's ``Tracking`` lives outside the event and
    /// is untouched by any import.
    ///
    /// What a copy leaves empty means one of two things. A listing row
    /// publishes no times, no 概要 and no links at all, so its gaps are filled
    /// from what this copy already holds. A read of the event's own page — at
    /// least as thorough as the one behind this copy — publishes all of them,
    /// so its gaps are answers: a start time or a 概要 taken off the page is
    /// gone from it, and keeping the old one would show it forever. The
    /// hall's address and capacity are the exception either way, since they
    /// come from a second page whose failure the import shrugs off.
    ///
    /// A gap is filled only from what is still true of the copy printing it.
    /// A row that has moved the event keeps the clocks on its new day — the
    /// old day's start was what My Events, the calendar entry and every
    /// countdown went by until the page was next read — and one in another
    /// hall keeps nothing of the old hall's: its address placed the new hall
    /// on the map, and its id opened the old one's page. Either way the page
    /// is owed a read (``isOwedRead``).
    func merging(_ imported: Event) -> Event {
        // Which zone the clock on the page is read in is this device's answer
        // rather than the site's — every import reads ``publishedZone`` and
        // knows no better — so a re-import must not quietly put a hall abroad
        // back on Tokyo time between one placing and the next.
        let imported = imported.timeZone == Event.publishedZone && timeZone != Event.publishedZone
            ? imported.published(in: timeZone)
            : imported
        let isWholePage = imported.isDetailed && (imported.detailFormat ?? 0) >= (detailFormat ?? 0)
        func page<Value>(_ new: Value?, _ old: Value?) -> Value? {
            isWholePage ? new : new ?? old
        }
        let staysPut = isInTheHall(of: imported)
        let days = isWholePage ? 0 : daysMoved(to: imported)
        let held = moved(byDays: days)
        let hasMoved = isDetailed && !isWholePage && (!staysPut || days != 0)

        return Event(
            id: id,
            title: imported.title,
            artist: imported.artist,
            venue: imported.venue,
            // A list row has no venue detail; a re-import of one must not blank
            // out what the venue's page already supplied.
            venueDetail: imported.venueDetail ?? (staysPut ? venueDetail : nil),
            venueAddress: imported.venueAddress ?? (staysPut ? venueAddress : nil),
            placeID: page(imported.placeID, staysPut ? placeID : nil),
            date: imported.date,
            doorsOpen: page(imported.doorsOpen, held.doorsOpen),
            startsAt: page(imported.startsAt, held.startsAt),
            endsAt: page(imported.endsAt, held.endsAt),
            timeZone: imported.timeZone,
            listedAttendees: page(imported.listedAttendees, listedAttendees),
            // A list row bills its names alone, where the page links each to
            // the performer's profile, and shows the flyer as its own list
            // does: over a copy read from the page, the page's stand, or every
            // refresh of the account wrote the row twice, and an event past
            // its day — never read again — lost every link for good.
            performers: isWholePage || (!isDetailed && !imported.performers.isEmpty) || performers.isEmpty
                ? imported.performers : performers,
            summary: page(imported.summary, summary),
            relatedLinks: page(imported.relatedLinks, relatedLinks),
            hashtags: page(imported.hashtags, hashtags),
            editedBy: page(imported.editedBy, editedBy),
            editedAt: page(imported.editedAt, editedAt),
            imageURL: isWholePage || !isDetailed ? page(imported.imageURL, imageURL) : imageURL ?? imported.imageURL,
            sourceURL: imported.sourceURL,
            isDetailed: imported.isDetailed || isDetailed,
            detailFormat: hasMoved ? Event.movedDetailFormat : imported.detailFormat ?? detailFormat,
            readAt: imported.readAt ?? readAt
        )
    }

    /// Whether `other` is held in the hall this copy is: by the site's own id
    /// for it where both carry one, else by the name, however it is spaced.
    ///
    /// An event that is over has moved nowhere: another name for its hall is
    /// the hall renamed, which the site prints on every event it ever held.
    /// Taken for a move, a history of them lost its halls' addresses, and no
    /// refresh reads a past event's page again.
    private func isInTheHall(of other: Event) -> Bool {
        if let placeID, let there = other.placeID { return placeID == there }
        return EventMove.sameHall(venue, other.venue) || !other.isUpcoming
    }

    /// How many days after this copy's `other` puts the event, as each hall's
    /// clock names the day — counted on one calendar, so a zone between the
    /// two moves nothing by itself.
    private func daysMoved(to other: Event) -> Int {
        guard date != other.date || timeZone != other.timeZone else { return 0 }
        let calendar = calendar
        let was = CalendarDay(date, in: calendar), now = CalendarDay(other.date, in: other.calendar)
        return calendar.dateComponents([.day], from: was.date(in: calendar), to: now.date(in: calendar)).day ?? 0
    }

    /// This copy with its times `days` later: the same clocks at the hall, an
    /// end past midnight still the morning after.
    private func moved(byDays days: Int) -> Event {
        guard days != 0 else { return self }
        func later(_ time: Date?) -> Date? {
            time.flatMap { calendar.date(byAdding: .day, value: days, to: $0) }
        }
        var event = self
        event.doorsOpen = later(doorsOpen)
        event.startsAt = later(startsAt)
        event.endsAt = later(endsAt)
        return event
    }

    /// Whether another read of the page found nothing this copy does not
    /// already say, the moment each was read aside.
    ///
    /// Such a read is not written into the library. Every row written is a
    /// record iCloud sends on whole, so opening an event on a device that had
    /// not yet heard of its removal sent it back into the library everywhere,
    /// until the device that removed it put the removal back. The edit date is
    /// compared by the day, since a copy read before it was dated by the day
    /// carries the hour of that read.
    func isSameRead(as other: Event) -> Bool {
        var mine = self
        var theirs = other
        mine.readAt = nil
        theirs.readAt = nil
        mine.editedAt = mine.editedAt.map(Event.siteDay(of:))
        theirs.editedAt = theirs.editedAt.map(Event.siteDay(of:))
        return mine == theirs
    }

    /// The calendar the site counts days on.
    static var siteCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = publishedZone
        return calendar
    }

    /// The start of the day a moment falls on, on the site's clock.
    static func siteDay(of date: Date) -> Date {
        siteCalendar.startOfDay(for: date)
    }
}

nonisolated extension Event {
    /// Whether the venue names a hall rather than standing in for one.
    ///
    /// Eventernote files an event with no hall of its own under a placeholder
    /// venue whose name opens with `!_`: `!_東京都内某所` for an undisclosed
    /// room, `!_国内外各所 (ライブビューイング等)` for a stream or a screening,
    /// `!_海外某所・各所` for somewhere abroad. None of them is a place anybody
    /// stood in, so the Passport does not count them as halls and nothing asks
    /// a map where they are. A row that prints no venue at all is the same.
    var isAtHall: Bool {
        Self.namesHall(venue)
    }

    static func namesHall(_ venue: String) -> Bool {
        let name = venue.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && !name.hasPrefix("!_")
    }
}

/// Names events' months as ``Event/monthGroupLabel`` does, formatting each
/// month once: a list grouped by month named every event's month at every
/// redraw, and formatting a date costs several times reading its month.
///
/// Read on the calendar the label is formatted on, in each event's zone, so
/// two events share a label exactly where their labels would read the same.
nonisolated struct MonthGroupLabels {
    private var calendar = Event.monthGroupStyle.calendar
    private var known: [Month: String] = [:]

    private struct Month: Hashable {
        let era: Int
        let year: Int
        let month: Int
    }

    mutating func label(of event: Event) -> String {
        if calendar.timeZone != event.timeZone { calendar.timeZone = event.timeZone }
        let parts = calendar.dateComponents([.era, .year, .month], from: event.date)
        guard let year = parts.year, let month = parts.month else { return event.monthGroupLabel }
        let key = Month(era: parts.era ?? 0, year: year, month: month)
        if let label = known[key] { return label }
        let label = event.monthGroupLabel
        known[key] = label
        return label
    }
}
