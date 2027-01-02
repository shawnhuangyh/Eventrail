import Foundation

/// What the phone tells the watch: the library's events still to come,
/// soonest first, each with the reader's ticket — everything the watch app
/// draws, and nothing it does not.
///
/// Sent whole as WatchConnectivity's application context (`WatchLink` on the
/// phone, `WatchLibraryStore` on the watch), which keeps only the latest and
/// hands it over whenever the watch app next runs. The watch reads nothing
/// else: no SwiftData, no iCloud, no Eventernote page — only the flyers, from
/// the host the phone already reads them from.
///
/// The watch app keeps it in the watch's own App Group container
/// (``file``), where its complications read it.
///
/// Compiled into the app, the watch app, its complications and — being in
/// `Shared` — the iPhone's widget extension, which has no use for it.
nonisolated struct WatchLibrary: Codable, Equatable, Sendable {
    var events: [WatchEvent]
    /// Whether days and times are printed on the reader's own clock rather
    /// than each hall's — Settings › Show Event Times In, as the phone has it.
    var showsLocalTime: Bool
    /// When the phone sent it: nil in a copy from a phone on a build from
    /// before the complications. See ``isNewer(than:asOf:)``.
    var sent: Date? = nil

    /// The one key it travels under.
    static let contextKey = "library"

    /// How many events are sent: the context has a ceiling, and the watch is
    /// for the next few rather than the season.
    static let limit = 60
}

/// One event in the library, as the watch draws it.
nonisolated struct WatchEvent: Codable, Hashable, Identifiable, Sendable {
    /// The Eventernote event id.
    let id: String
    let title: String
    let venue: String
    /// The event's Eventernote page — what the Live Activity opens the app
    /// with, and so what the watch app is opened with from the Smart Stack.
    let link: URL
    let flyer: URL?
    /// Midnight, on the hall's clock, of the day the event is published on.
    let day: Date
    /// Doors, start and end in the order the event runs (`Event.inOrder`).
    /// Nil wherever the page has published none.
    let doors: Date?
    let starts: Date?
    let ends: Date?
    /// The hall's clock.
    let timeZone: TimeZone

    let hasTicket: Bool
    /// As the ticket prints it — see `Tracking`. Empty where not written down.
    let seat: String
    let seatClass: String
    /// In ``currency``; nil is "not written down". A copy the watch kept
    /// from before costs had currencies holds whole yen, which reads the same.
    let cost: Decimal?
    /// The ISO 4217 code ``cost`` is in. Nil where no cost is written, and in
    /// a copy kept from before costs had currencies, which was yen.
    let currency: String?
    /// How many lotteries were entered; nil is "not written down".
    let lotteryEntries: Int?
    /// Where those lotteries stand, as ``LotteryStanding``'s raw value. Text
    /// rather than the case, so a standing a later phone sends reads as none
    /// rather than failing the whole library; nil where none is written down,
    /// and in a copy kept from before lotteries had results.
    let lottery: String?
}

/// Where the reader's lotteries for one event stand taken together — see
/// `Tracking.lotteryStanding`.
nonisolated enum LotteryStanding: String, Sendable {
    /// At least one was won.
    case won
    /// None was won, and at least one is still to be announced.
    case pending
    /// Every one was lost.
    case lost
}

// MARK: - The copy on the watch

nonisolated extension WatchLibrary {
    /// Where the watch app keeps the copy it was last sent, for itself and
    /// its complications. Nil where the build is not signed for the group.
    static var file: URL? {
        AppGroup.container?
            .appending(path: "Watch", directoryHint: .isDirectory)
            .appending(path: "library.json", directoryHint: .notDirectory)
    }

    /// The copy the watch app last kept; nil where it has kept none, or none
    /// this build can read.
    static func read() -> WatchLibrary? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WatchLibrary.self, from: data)
    }

    /// Whether this copy is to be taken over the one `held`.
    ///
    /// A copy comes two ways (`WatchLink`): as the application context, which
    /// is only ever the latest, and for a complication as a user info, which
    /// waits its turn in a queue and can come in behind a context sent after
    /// it. So the later sent stands. A copy that does not say when it was sent
    /// is from a phone that only ever sends contexts, and is taken; and a held
    /// one dated ahead of the watch's own clock was sent while the phone's was
    /// wrong, and holds nothing back.
    func isNewer(than held: WatchLibrary?, asOf now: Date = .now) -> Bool {
        guard let sent, let before = held?.sent, before <= now else { return true }
        return sent >= before
    }
}

// MARK: - Reading a copy from another build

/// Read one key at a time, for the reason `Tracking` is: the phone and the
/// watch app are updated apart — a TestFlight build can leave the watch on
/// the last one for days — and a synthesized decoder treats a key it lacks as
/// a corrupt copy, so a field a later phone adds, or one an earlier phone
/// never sent, would leave the watch on whatever it last read. Any field
/// added here is decoded with `decodeIfPresent`.
nonisolated extension WatchLibrary {
    init(from decoder: any Decoder) throws {
        let copy = try decoder.container(keyedBy: CodingKeys.self)
        // An event this build cannot read is left out rather than taking the
        // rest of the library with it.
        events = try copy.decodeIfPresent([Readable<WatchEvent>].self, forKey: .events)?
            .compactMap(\.value) ?? []
        showsLocalTime = try copy.decodeIfPresent(Bool.self, forKey: .showsLocalTime) ?? false
        sent = try copy.decodeIfPresent(Date.self, forKey: .sent)
    }
}

nonisolated extension WatchEvent {
    /// Only what says which event it is and when is insisted on; everything
    /// else falls back to "not written down".
    init(from decoder: any Decoder) throws {
        let event = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try event.decode(String.self, forKey: .id),
            title: try event.decode(String.self, forKey: .title),
            venue: try event.decodeIfPresent(String.self, forKey: .venue) ?? "",
            link: try event.decode(URL.self, forKey: .link),
            flyer: try event.decodeIfPresent(URL.self, forKey: .flyer),
            day: try event.decode(Date.self, forKey: .day),
            doors: try event.decodeIfPresent(Date.self, forKey: .doors),
            starts: try event.decodeIfPresent(Date.self, forKey: .starts),
            ends: try event.decodeIfPresent(Date.self, forKey: .ends),
            // Where every import starts — see `Event.publishedZone`.
            timeZone: try event.decodeIfPresent(TimeZone.self, forKey: .timeZone)
                ?? TimeZone(identifier: "Asia/Tokyo")!,
            hasTicket: try event.decodeIfPresent(Bool.self, forKey: .hasTicket) ?? false,
            seat: try event.decodeIfPresent(String.self, forKey: .seat) ?? "",
            seatClass: try event.decodeIfPresent(String.self, forKey: .seatClass) ?? "",
            cost: try event.decodeIfPresent(Decimal.self, forKey: .cost),
            currency: try event.decodeIfPresent(String.self, forKey: .currency),
            lotteryEntries: try event.decodeIfPresent(Int.self, forKey: .lotteryEntries),
            lottery: try event.decodeIfPresent(String.self, forKey: .lottery)
        )
    }
}

/// One element of a list, or nil where it could not be read — so one element
/// a build cannot read is left out rather than the list. The widgets' copy
/// (``WidgetLibrary``) is read the same way.
nonisolated struct Readable<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}
