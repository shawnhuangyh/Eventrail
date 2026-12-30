import Foundation
import MapKit
import os

/// Where an event's venue actually is, as Maps knows it.
///
/// Eventernote publishes a hall's name and its address and no coordinate, and
/// both of those are facts the site has already established. So the hall is
/// asked for by name, and the address is what says whether Maps answered with
/// the right one: a place is the hall when the address Maps publishes for it
/// is the address Eventernote published. Nothing here tries to judge an answer
/// by reading its name, which is hopeless — the hall the site calls
/// Kアリーナ横浜 is "K-Arena Yokohama" on an English phone, and a search for
/// メルセデス・ベンツアリーナ comes back with a Mercedes dealer in Nara.
///
/// Two screens want the answer, and neither is the other's business: the event
/// sheet draws a map under the venue whether or not the reader syncs anything,
/// and the calendar mirror needs a place rather than a line of text for the
/// Calendar app to draw its own map beside an entry. So the lookup lives here
/// rather than in either of them.
///
/// **Only the sheet does the asking**, unless the reader asks for all of it.
/// A hall is looked up when the reader opens an event at it: one question,
/// asked because somebody is waiting for the answer. The mirror reads what has
/// been found and searches for nothing itself — it is handed the whole library
/// at once, and a run of hundreds of searches is what got the app throttled
/// into placing nothing at all. ``refresh(_:onProgress:)`` is the one way to
/// ask about everything, from a button in Settings, and it is paced for
/// exactly that reason.
///
/// The answers are kept, because a hall does not move.
final class VenuePlaces {
    static let shared = VenuePlaces()

    /// How a refresh of every hall the reader holds is going, or how it ended.
    ///
    /// `asking` is the only one anything waits on: a run of hundreds of halls
    /// takes minutes, and a screen that said nothing until it finished would
    /// be indistinguishable from one that had hung.
    enum Refresh: Hashable {
        case asking(done: Int, of: Int)
        case refreshed(found: Int, of: Int)
        case failed(String)
    }

    /// Says what happened to each lookup. A silent fallback to plain text is
    /// indistinguishable from a broken search, and this is the only place that
    /// can tell the difference.
    private static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "venues")

    /// What Eventernote knows about where an event is. Two events at the same
    /// hall ask the same question and are looked up once, which is why this and
    /// not the event is what a lookup is keyed by.
    private struct Venue: Hashable {
        let name: String
        let address: String?

        /// Nil where there is no hall to ask about — neither a name nor an
        /// address is something Maps can be asked for, and a placeholder the
        /// site files streams and undisclosed rooms under (see
        /// ``Event/isAtHall``) is not a place at all.
        init?(name: String, address: String?, countryHint: String? = nil) {
            // The Passport's own test, so a hall it counts is one this asks
            // about and a placeholder it leaves out is not — however the name
            // is padded. A hall with no name and an address is still a hall.
            let unnamed = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard Event.namesHall(name) || (unnamed && address != nil) else { return nil }
            self.name = name
            self.address = address
            self.countryHint = countryHint
        }

        /// Nil where the site has not named a hall yet — it announces plenty of
        /// events before it has booked one.
        init?(_ event: Event) {
            let address = event.publishedAddress
            let hint = (address ?? "").isEmpty ? VenueCountries.country(of: event.title) : nil
            self.init(name: event.venue, address: address, countryHint: hint)
        }

        /// Where a hall with no published address is, as the event's own title
        /// names it — 林鼓子2026香港粉絲見面會 at a 歷山酒店 whose page
        /// Eventernote's members left empty. The last resort, and only ever
        /// used to keep a name search inside one country or city: see
        /// ``VenuePlaces/search(_:mayAskOpenStreetMap:)``. Not part of ``key``,
        /// since it is not something the hall's page says.
        let countryHint: String?

        /// The hall's name without the alias Eventernote is apt to append in
        /// brackets — "ワールド記念ホール(神戸ポートアイランドホール)". Maps
        /// files a hall under one name, and the whole string finds nothing.
        var plainName: String {
            let plain = VenuePlaces.withoutBrackets(name)
            return plain.isEmpty ? name : plain
        }

        /// What the name carries in brackets — for a hall abroad, often its
        /// own local name, which OpenStreetMap is asked for once the name
        /// outside them finds nothing (``VenueBuildings/queries(named:aliases:)``).
        var aliases: [String] {
            VenuePlaces.inBrackets(name)
        }

        /// The cache's key. Both parts, so a re-import that finally supplies an
        /// address is a new question rather than an old answer.
        var key: String { "\(name)\n\(address ?? "")" }
    }

    /// What Maps said about one venue, in plain fields rather than an archived
    /// `MKMapItem`: a coordinate, a name and an address survive any amount of
    /// OS churn, and they are all a calendar entry needs.
    private nonisolated struct Answer: Codable, Sendable {
        var name: String?
        var address: String?
        var latitude: Double?
        var longitude: Double?
        /// When Maps was asked. Kept so that "no such place" can be tried
        /// again one day — see ``VenuePlaces/patience``.
        var asked: Date
        /// When anything last wanted this answer: a sheet drawing it, the
        /// library's clocks read at launch, the calendar mirror, the Passport.
        /// Nil on an answer just asked, and on every answer written before
        /// there was one; both count from ``asked``. See
        /// ``VenuePlaces/hasLapsed(asked:used:now:)``.
        var used: Date?
        /// Which reading of Maps' answers produced this one. Optional because
        /// an answer written before there were any carries none.
        var ruleset: Int?
        /// Who answered — ``Source``'s raw value, and nil where nobody did.
        /// Kept as a string so a source added later reads back as an unknown
        /// one rather than taking the whole cache down with it.
        var source: String?
        /// Which clock the hall keeps, as Maps files it. An identifier rather
        /// than a `TimeZone` for the reason the source is a string: a zone the
        /// system later drops reads back as nothing rather than as an error.
        ///
        /// Nil where nobody was asked, and nil where Maps had no zone to give
        /// — ``askedZone`` is what tells those two apart.
        var timeZone: String?
        /// Whether anything ever asked which clock this hall keeps. False on
        /// every answer written before there was a question, which is what
        /// sends a hall abroad back to Maps exactly once.
        var askedZone: Bool?
        /// Whether OpenStreetMap has already been asked which building at
        /// this block is the hall, and had none to offer. A block it turned
        /// down stays a block rather than being asked about on every sheet.
        var triedBuilding: Bool?
        /// The ISO code of the country the answer placed the hall in, as the
        /// source filed it — OpenStreetMap's `cn` for Hong Kong included. Nil
        /// from Maps, and on every answer written before there was one.
        var country: String?

        var wasFound: Bool { latitude != nil && longitude != nil }

        /// Found, and found in Japan.
        var isInJapan: Bool {
            guard let latitude, let longitude else { return false }
            return JapanAddresses.isInJapan(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        }

        /// Which clock the hall keeps, as far as this answer settles it.
        ///
        /// Japan is one zone, so a hall the answer places inside it is on Tokyo
        /// time whatever Maps did or did not say — and that is nearly every
        /// hall Eventernote publishes. Only a hall abroad needs Maps' own
        /// answer, and only there can this be nil.
        var zone: TimeZone? {
            guard let latitude, let longitude else { return nil }
            if JapanAddresses.isInJapan(CLLocationCoordinate2D(latitude: latitude, longitude: longitude)) {
                return Event.publishedZone
            }
            return timeZone.flatMap(TimeZone.init(identifier:))
        }

        /// Whether this hall is worth one more search for the sake of its
        /// clock: found, found outside Japan, and never asked.
        ///
        /// The narrowest question that can be asked here. Every hall in Japan
        /// answers itself, so the halls this sends back to Maps are the handful
        /// a reader has abroad — where a whole-cache re-reading would be
        /// hundreds of searches for an answer only these few need.
        var needsZone: Bool {
            askedZone != true && wasFound && zone == nil
        }

        /// On the main actor, like the two initialisers below: they read what
        /// this launch learnt about Maps. The rest of an answer is plain data,
        /// written to disk off the main actor.
        @MainActor var placing: Placing? {
            guard let latitude, let longitude else { return nil }
            let source = self.source.flatMap(Source.init(rawValue:))
            // Kept in WGS-84 and shifted only as drawn, on the one provider
            // that needs it — see ``MainlandOffset``. Maps' own answers there
            // are shifted already.
            let kept = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            var coordinate = kept
            var otherDrawing: CLLocationCoordinate2D?
            // By the country the answer came back in wherever it carries one,
            // so a hall on the mainland that the address reading missed is
            // shifted as well; by where it stands on answers older than that.
            if source == .openStreetMap || source == .openStreetMapAddress,
               country.map(MainlandOffset.applies(toCountry:)) ?? MainlandOffset.applies(at: kept) {
                let shifted = MainlandOffset.shifted(kept)
                if VenuePlaces.mapsIsMainland {
                    coordinate = shifted
                    otherDrawing = kept
                } else {
                    otherDrawing = shifted
                }
            }
            let item = MKMapItem(
                location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude),
                address: address.flatMap { MKAddress(fullAddress: $0, shortAddress: nil) }
            )
            item.name = name
            // An answer written before there were sources reads as the blunt
            // one, which is the safe way round: it widens a frame that did not
            // need widening, rather than claiming a precision it may not have.
            return Placing(item: item, uncertainty: (source ?? .register).uncertainty, timeZone: zone,
                           otherDrawing: otherDrawing, isFromMaps: source == .maps)
        }

        @MainActor init(_ found: Found?) {
            self.init(found?.item, from: found?.source)
            country = found?.country
        }

        @MainActor init(_ found: MKMapItem?, from source: Source?) {
            name = found?.name
            address = found?.address?.fullAddress
            latitude = found?.location.coordinate.latitude
            longitude = found?.location.coordinate.longitude
            asked = .now
            ruleset = VenuePlaces.ruleset
            self.source = source?.rawValue
            // Maps carries the zone with the place, so a hall abroad is placed
            // and dated in one search. The register and OpenStreetMap answer
            // only about Japan, where ``zone`` needs nobody's help.
            timeZone = found?.timeZone?.identifier
            askedZone = true
        }
    }

    /// Which of the two answers placed a hall.
    ///
    /// Written down because a silent fallback is indistinguishable from a
    /// working search, and because the two are not the same kind of answer:
    /// Maps places the building, the register places the block it stands on.
    /// The log says which, and so does the kept answer.
    private enum Source: String {
        case maps
        case register
        case openStreetMap = "osm"
        /// OpenStreetMap placing a hall abroad by its address alone, having
        /// found no building of that name near it — the abroad counterpart of
        /// the register's block.
        case openStreetMapAddress = "osm-address"

        /// How far the coordinate might be from the hall's door.
        ///
        /// Zero where the answer names the building; the width of a 丁目 where
        /// it names the block the building stands on. Carried so that neither
        /// screen draws a block-level answer as though it were a doorstep —
        /// see ``VenuePlaces/Placing``.
        var uncertainty: CLLocationDistance {
            switch self {
            case .maps, .openStreetMap: 0
            case .register, .openStreetMapAddress: 300
            }
        }
    }

    /// A hall, and how precisely it is placed.
    ///
    /// The second half matters because the three answers are not equally
    /// sharp, and a sharp pin on a blunt answer is a claim this app has not
    /// earned. The map under the venue widens its frame for one, and the
    /// calendar entry carries it as the radius EventKit keeps for exactly this.
    struct Placing: Sendable {
        let item: MKMapItem
        let uncertainty: CLLocationDistance
        /// Which clock the hall keeps — see ``Answer/zone``. Carried because a
        /// placing is the only thing that establishes it, and a screen showing
        /// the hall's times has to be able to tell a clock it knows from the
        /// one an import assumed.
        let timeZone: TimeZone?
        /// Where the other kind of phone draws the same answer — kept, where
        /// this one shifts it, and shifted, where this one does not — or nil
        /// where nobody shifts it (see ``MainlandOffset``). For the calendar
        /// mirror: an iCloud calendar is one entry for every device, and two
        /// devices on different providers each found the other's pin moved and
        /// wrote their own back, every mirror.
        let otherDrawing: CLLocationCoordinate2D?
        /// Whether Apple Maps placed it — the one answer the calendar mirror
        /// never writes another over (see ``CalendarSync/keepsLocation(_:over:found:)``).
        let isFromMaps: Bool
    }

    /// How a screen's question about one hall came out.
    ///
    /// More than the placing or nothing, because the map under a hall is drawn
    /// differently for each of the ways there is no placing: an empty panel
    /// read the same whether the answer was still on its way, every source had
    /// been asked and had nothing, or the search had not got through at all.
    enum Lookup: Sendable {
        case placed(Placing)
        /// Everything this device may ask was asked, now or before, and none
        /// of it has the hall — or the one source that might is OpenStreetMap
        /// and the reader has it switched off. Written down, and asked again
        /// only once ``patience`` is up.
        case unplaced
        /// The search did not get through — offline, or refused. Nothing was
        /// written down, so asking again may yet place it.
        case failed
        /// Nothing to ask about: no hall named yet, or one of the site's
        /// placeholders for a stream or an undisclosed room (``Event/isAtHall``).
        case noHall

        var placing: Placing? {
            if case .placed(let placing) = self { placing } else { nil }
        }
    }

    /// Whether this device may ask OpenStreetMap anything — which building at
    /// the block is the hall, and, on a phone whose Maps is the mainland
    /// provider, where a hall outside Japan and the mainland is. Off, a hall
    /// in Japan stays at the register's block and one of those abroad stays
    /// unplaced. See ``VenueBuildings``.
    ///
    /// Per-device, like every other preference here, and off until the reader
    /// turns it on (Shawn): the service is donated and its policy is a real
    /// constraint, and it is one more host told which halls are looked at.
    /// Pins it already gave stand with it off (``carrying(_:from:)``).
    var usesOpenStreetMap: Bool {
        get {
            UserDefaults.standard.bool(forKey: Self.buildingsKey)
        }
        set {
            guard newValue != usesOpenStreetMap else { return }
            UserDefaults.standard.set(newValue, forKey: Self.buildingsKey)
        }
    }

    private static let buildingsKey = "venueBuildings"

    /// Which reading of Maps' answers the kept ones were made under. Raised
    /// whenever that reading changes, and everything older is simply asked
    /// again — now that an answer is kept only where Maps files it at the
    /// address Eventernote published rather than argued out of its name, now
    /// that a hall outside Japan is looked for at all, and now that a hall
    /// Maps had nothing for is asked of the register before being given up on.
    /// That last one is why every "no such place" already written down has to
    /// be asked again: most of them were never about the hall.
    ///
    /// Raised again now that a hall the site places in Japan is only ever
    /// answered with somewhere in Japan. What that reading turns down is
    /// already written down on the phones it was wrong on, and a pin on the
    /// mainland for a hall in 此花区 does not correct itself.
    ///
    /// And again now that, on a phone whose Maps is the mainland provider, a
    /// hall abroad and off the mainland is never taken from Maps at all — see
    /// ``search(_:mayAskOpenStreetMap:)``. Only answers outside Japan are
    /// asked again for that one (``isWorthAskingAgain(_:)``): the Seoul arena
    /// pinned on the mainland is what it corrects, and nothing about a hall
    /// placed in Japan changed.
    ///
    /// And again for halls with no published address, which a title naming
    /// their city now lets OpenStreetMap place: every one of them was written
    /// down as "no such place" and would otherwise stay that way for a month.
    ///
    /// And again once a hall's name is tried without its first word: the arena
    /// on a Seoul campus had been written down as the campus. And once more
    /// now that a Korean address written in kanji is read as Korea: KINTEX
    /// had been written down as nowhere.
    ///
    /// And again now that a hall abroad OpenStreetMap has nothing for by its
    /// name is asked for by what the name carries in brackets — the hotel
    /// behind ドーセット・ツェンワン香港（香港荃灣帝盛酒店） had been written
    /// down as nowhere. Only "no such place" is asked again for that one
    /// (``foundRuleset``): the brackets are tried only once everything before
    /// them has found nothing.
    nonisolated static let ruleset = 13

    /// The last ruleset whose reading changed an answer *inside Japan*: one
    /// made under it or any later one still stands there.
    nonisolated private static let japanRuleset = 8

    /// The ruleset from which an answer that *found* the hall still stands,
    /// anywhere and by whichever source — made under it or any later one.
    ///
    /// A hall abroad placed by its address alone stands too, though the
    /// brackets might now find its building: an answer due to be asked again
    /// is passed over by everything reading the kept answers — the calendar
    /// mirror, the clocks — until a sheet or a refresh gets to it, and a pin
    /// and a clock gone meanwhile cost more than a building found sooner.
    nonisolated private static let foundRuleset = 12

    /// Whether `answer` was settled under a reading of Maps' answers that
    /// still holds for it: this one, or an older one whose change could not
    /// have moved it.
    private static func stillStands(_ answer: Answer) -> Bool {
        stillStands(madeUnder: answer.ruleset, found: answer.wasFound, inJapan: answer.isInJapan)
    }

    /// ``stillStands(_:)`` for an answer made under `made`.
    ///
    /// From a ruleset on, never at it alone: compared for equality, every
    /// raise of ``ruleset`` sent back every hall in Japan placed under the
    /// one before — the calendar's pins and the Passport's dots gone until a
    /// sheet or a refresh asked each again — unless the thresholds were moved
    /// by hand with it. A later build's answer stands too: this one cannot
    /// know what that reading changed, and asking again would only write the
    /// older reading over it.
    nonisolated static func stillStands(madeUnder made: Int?, found: Bool, inJapan: Bool) -> Bool {
        guard let made else { return false }
        return made >= ruleset
            || (made >= japanRuleset && inJapan)
            || (made >= foundRuleset && found)
    }

    /// How long "Maps has never heard of this hall" is believed for.
    ///
    /// Not forever, which is the point: a search can come back empty because
    /// the device was offline, or because Maps had not got round to the venue
    /// yet, and a permanent no would leave that event without a map for good.
    /// A month is long enough that nothing is asked repeatedly.
    private static let patience: TimeInterval = 30 * 24 * 60 * 60

    /// How long a refresh waits between halls.
    ///
    /// The reason this file says only a sheet does the asking: Maps throttles,
    /// and the run of searches a whole library makes at once is what once got
    /// every lookup refused until the app was restarted. A refresh asks for
    /// one hall at a time with a gap between them, which is slow — a few
    /// hundred halls is a couple of minutes — and is the price of getting an
    /// answer for all of them rather than for the first few.
    ///
    /// Events arriving one by one are each a run of their own here, so
    /// ``EventStore`` waits this long between them itself.
    static let pace: Duration = .milliseconds(500)

    /// How many halls in a row may fail before a refresh gives up.
    ///
    /// A single failure is an ordinary hiccup and the hall keeps whatever
    /// answer it had. Three in a row is Maps refusing to talk to this device,
    /// and carrying on would only be asking to be refused for longer.
    private static let givesUpAfter = 3

    /// How long an answer is kept once nothing has wanted it.
    ///
    /// Counted from the last time anything read it, not from when it was
    /// asked: every hall the library holds is read as the app launches (see
    /// ``timeZones(for:)``), so none of them ever lapses, and a hall the reader
    /// met once in Search and never kept stops taking up room. Counted from
    /// the asking, as it once was, every hall a first import placed would have
    /// gone on one day a year later — the Passport's pins, the calendar's
    /// places, the halls' clocks and OpenStreetMap's "asked once" with them —
    /// and the next refresh would have asked Maps about all of them at once.
    private static let keep: TimeInterval = 365 * 24 * 60 * 60

    /// Whether nothing has wanted an answer for ``keep``.
    static func hasLapsed(asked: Date, used: Date?, now: Date = .now) -> Bool {
        now.timeIntervalSince(max(asked, used ?? asked)) > keep
    }

    /// Whether reading an answer now is worth writing down. At most once a
    /// ``patience``: a read is every launch and every mirror, and writing the
    /// file for each would be writing the whole cache over and over to move a
    /// date a year away by a day.
    static func isWorthNoting(asked: Date, used: Date?, now: Date = .now) -> Bool {
        now.timeIntervalSince(max(asked, used ?? asked)) > patience
    }

    /// Where a search looks first. Eventernote is a Japanese site publishing
    /// Japanese venues — the same assumption ``Event/publishedZone`` makes.
    ///
    /// A hint rather than a filter, but a strong one: pointed at Japan, Maps
    /// will not offer Shanghai at all. So it is only where a search looks
    /// *first*, and a hall it does not find there is asked for again with no
    /// hint — see ``search(_:mayAskOpenStreetMap:)``.
    private static let japan = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 36.2, longitude: 138.25),
        span: MKCoordinateSpan(latitudeDelta: 14, longitudeDelta: 18)
    )

    /// Halls that have just been placed, for anything holding a copy of where
    /// the reader's events are.
    ///
    /// The calendar mirror writes what is known when it runs, and a hall
    /// nothing has looked up yet goes in as a line of text — see
    /// ``mapItems(for:)``. When the reader opens that event and Maps answers,
    /// the entry already in their calendar is the stale one: a name and no
    /// map. Nothing would ever go back for it, because the mirror runs on the
    /// reader's own edits and opening an event is not one.
    ///
    /// So a hall that has just been placed says so here, and ``EventStore``
    /// mirrors again. Only *newly* placed halls: a hall Maps still has nothing
    /// for changes no entry, and neither does one that came back where it
    /// already was.
    ///
    /// A refresh deliberately says nothing here, though it places halls by the
    /// hundred — it is started from a screen that mirrors the calendar itself
    /// once the whole run is done, which is one mirror rather than hundreds.
    var placings: AsyncStream<Void> { placed.stream }

    /// Buffering the newest alone, because these are a nudge rather than a
    /// list: a consumer that was busy needs to know that *something* moved,
    /// and a queue of them would only make it mirror twice.
    private let placed = AsyncStream<Void>.makeStream(
        of: Void.self, bufferingPolicy: .bufferingNewest(1)
    )

    /// Every answer, keyed by ``Venue/key``.
    ///
    /// Cached per device rather than in the archive: these are facts about the
    /// world, not records the reader owns, and every device can look them up
    /// for itself. In Application Support rather than Caches, because Clear
    /// Cache leaves it alone and a device short of room should too: it took a
    /// search or three per hall to gather.
    private var cache: [String: Answer]
    private let file: KeptFile<String, Answer>

    private init() {
        let file = KeptFile<String, Answer>(named: "venuePlaces.json", in: .applicationSupport, formerKey: "venuePlaces")
        self.file = file
        cache = file.read()

        // The two caches this one replaced, on a device that ran those builds.
        // Nothing reads them any more. Safe to drop once no such device is left.
        UserDefaults.standard.removeObject(forKey: "venueCoordinates")
        UserDefaults.standard.removeObject(forKey: "venueMapItems")
    }

    // MARK: - What is already known

    /// Where each of `events` is, as far as anything has already found out.
    ///
    /// Nothing is searched for here, which is why it asks nothing of the
    /// network and answers at once: it is the calendar mirror's view of what
    /// the sheets have looked up. An event at a hall nobody has opened yet is
    /// simply absent, and its entry carries the hall's name and no map until a
    /// later mirror, after the reader has opened it.
    ///
    /// Each hall's placing made once, however many of the events are held
    /// there: a placing carries a map item, and nine hundred of them made
    /// for a library's worth of a few dozen halls was most of a Spotlight
    /// pass.
    func mapItems(for events: [Event]) -> [Event.ID: Placing] {
        let cache = cache
        var byHall: [String: Placing?] = [:]
        let placed: [Event.ID: Placing] = events.reduce(into: [:]) { placed, event in
            guard let venue = Venue(event) else { return }
            let placing: Placing?
            if let made = byHall[venue.key] {
                placing = made
            } else {
                // Read under the same rule a sheet reads it under, so an
                // answer settled by a reading since found wrong is not still
                // being written into the reader's calendar.
                placing = cache[venue.key].flatMap { Self.isWorthAskingAgain($0) ? nil : $0.placing }
                byHall[venue.key] = .some(placing)
            }
            if let placing { placed[event.id] = placing }
        }
        note(byHall.compactMap { $0.value == nil ? nil : $0.key })
        return placed
    }

    /// Which clock each of `events` is kept on, as far as anything has already
    /// found out — the venue's own, wherever the hall has been placed.
    ///
    /// Read from what the placings already wrote down rather than asked for,
    /// exactly as ``mapItems(for:)`` is, and for the same reason: this is
    /// handed the whole library at once. An event at a hall nothing has looked
    /// up yet is simply absent, and goes on being read on Tokyo time — which
    /// is right for every hall in Japan and is where an import starts every
    /// hall off. See ``Event/published(in:)``.
    ///
    /// Every hall it is handed is noted as wanted, placed or not — this is
    /// what reads the whole library as the app launches, and what keeps
    /// every hall in it from lapsing (see ``keep``).
    func timeZones(for events: [Event]) -> [Event.ID: TimeZone] {
        let cache = cache
        var read: [String] = []
        let zones: [Event.ID: TimeZone] = events.reduce(into: [:]) { zones, event in
            guard let venue = Venue(event), let answer = cache[venue.key] else { return }
            read.append(venue.key)
            guard !Self.isWorthAskingAgain(answer), let zone = answer.zone else { return }
            zones[event.id] = zone
        }
        note(read)
        return zones
    }

    /// Which clock a hall keeps, asked by its name alone — for a Following
    /// row, whose listing prints the name and no address, and so cannot ask
    /// the way an event of the library does.
    ///
    /// Answered from whatever placing of that hall is written down, under any
    /// address: the reader opening the event puts one there, since the sheet
    /// reads the page and places the hall. Nil where no placing settled a
    /// clock, and nil where two halls of that name keep different ones — a
    /// name shared across countries says nothing about which of them a row
    /// means, and a row with no clock waits out its day everywhere instead.
    /// Nothing is asked for.
    func timeZone(ofHallNamed name: String) -> TimeZone? {
        if zonesByName == nil {
            zonesByName = Self.zonesByName(cache.compactMap { key, answer in
                guard !Self.isWorthAskingAgain(answer), let zone = answer.zone else { return nil }
                return (Self.hall(inKey: key), zone)
            })
        }
        let name = Self.hallName(name)
        guard let zone = zonesByName?[name] else { return nil }
        // A Following row is read by its hall's name alone, and that clock is
        // worth keeping for as long as the row is there to read. Once a
        // launch per name, since this is asked per row as a list draws.
        if namesNoted.insert(name).inserted {
            note(cache.keys.filter { Self.hallName(Self.hall(inKey: $0)) == name })
        }
        return zone
    }

    /// The hall's name, as the key of its answer holds it — see ``Venue/key``.
    private static func hall(inKey key: String) -> String {
        String(key.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
    }

    /// Names ``timeZone(ofHallNamed:)`` has already noted as wanted this launch.
    private var namesNoted: Set<String> = []

    /// Which clock each hall name keeps, from every placing of it: dropped
    /// where two placings of one name keep different clocks.
    nonisolated static func zonesByName(_ placings: [(name: String, zone: TimeZone)]) -> [String: TimeZone] {
        var zones: [String: TimeZone?] = [:]
        for (name, zone) in placings {
            let name = hallName(name)
            switch zones[name] {
            case nil: zones[name] = zone
            case let kept? where !(kept.map { keepsTheSameClock($0, zone) } ?? false): zones[name] = .some(nil)
            default: break
            }
        }
        return zones.compactMapValues(\.self)
    }

    /// Whether two zones read every clock the same way: the same offset now
    /// and in the depths of both halves of the year. Today's offset alone
    /// would call London and Accra one clock all winter, and a summer date
    /// read on the wrong one ends an hour out. Shanghai and Taipei, which no
    /// transition ever parts, stay one.
    private nonisolated static func keepsTheSameClock(_ one: TimeZone, _ other: TimeZone) -> Bool {
        guard one.identifier != other.identifier else { return true }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let year = calendar.component(.year, from: .now)
        let instants = [Date.now] + [1, 7].compactMap {
            calendar.date(from: DateComponents(year: year, month: $0, day: 15))
        }
        return instants.allSatisfy { one.secondsFromGMT(for: $0) == other.secondsFromGMT(for: $0) }
    }

    /// A hall's name as the index keys it, however a page padded it.
    private nonisolated static func hallName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// ``timeZone(ofHallNamed:)``'s index, built once from the kept answers
    /// and dropped whenever one is written: it is read per row as a list
    /// draws, and the cache behind it is decoded afresh on every read.
    private var zonesByName: [String: TimeZone]?

    /// Counts the answers written, any of which may move what
    /// ``timeZone(ofHallNamed:)`` says — what ``FollowedDates/clocksRevision``
    /// goes by.
    private(set) var clocksRevision = 0

    /// How many of the halls behind `events` each answer placed, for the
    /// screen that explains the three of them.
    ///
    /// Counted per hall rather than per event, since that is what is asked
    /// about, and only over halls with a published address — a hall without
    /// one is never asked about at all. Read from what is written down, like
    /// ``mapItems(for:)``, so it asks nothing of anyone.
    func breakdown(for events: [Event]) -> Breakdown {
        let cache = cache
        var breakdown = Breakdown()
        for venue in questions(in: events, include: { _ in true }) {
            guard let answer = cache[venue.key], !Self.isWorthAskingAgain(answer), answer.wasFound else {
                breakdown.unplaced += 1
                continue
            }
            switch answer.source.flatMap(Source.init(rawValue:)) ?? .register {
            case .maps: breakdown.maps += 1
            case .register: breakdown.register += 1
            case .openStreetMap, .openStreetMapAddress: breakdown.openStreetMap += 1
            }
        }
        return breakdown
    }

    /// Halls by who placed them — see ``breakdown(for:)``.
    struct Breakdown: Equatable {
        var maps = 0
        var register = 0
        var openStreetMap = 0
        /// Not asked yet, or asked and not found.
        var unplaced = 0
    }

    // MARK: - Asking

    /// Where one event is, for a screen showing it now — the first time the
    /// reader opens an event at a hall nothing has looked up yet, this is what
    /// goes and finds it and writes the answer down for everything after, the
    /// calendar mirror included.
    func lookUp(_ event: Event) async -> Lookup {
        guard let venue = Venue(event) else { return .noHall }
        return await lookUp(venue)
    }

    /// The same question asked about a hall rather than about something held
    /// there, for ``VenueView`` — which knows the hall's own page and so knows
    /// its name and address without an event in front of it.
    ///
    /// Keyed on exactly what an event's lookup is keyed on, so a hall the
    /// reader has already opened an event at is answered from what that
    /// lookup wrote down rather than asked about again.
    func lookUp(venue name: String, address: String?) async -> Lookup {
        guard let venue = Venue(name: name, address: address) else { return .noHall }
        return await lookUp(venue)
    }

    private func lookUp(_ venue: Venue) async -> Lookup {
        // A hall abroad that nothing has asked the clock of is asked again,
        // though it is placed perfectly well — see ``Answer/needsZone``. One
        // search settles it for good, and until it is settled every event held
        // there sits an hour or a day out in the reader's calendar.
        let known = cache[venue.key]
        // Which provider this phone has, before a kept answer is drawn — it
        // decides whether an OpenStreetMap pin is shifted. Once a launch, and
        // a failure only leaves the last launch's answer standing.
        if seesJapan == nil { _ = try? await mapsSeesJapan() }
        if let known, !Self.isWorthAskingAgain(known), !known.needsZone {
            // Settled already — but a block settled by an import, which may
            // not ask OpenStreetMap, or while the switch was off, is narrowed
            // to its building here, the first time somebody opens it.
            let answer = await narrowed(known, for: venue)
            if answer.triedBuilding != known.triedBuilding {
                settle(answer, for: venue.key)
            }
            note([venue.key])
            if answer.latitude != known.latitude || answer.longitude != known.longitude {
                placed.continuation.yield()
            }
            return answer.placing.map(Lookup.placed) ?? .unplaced
        }
        do {
            let found = try await search(venue, mayAskOpenStreetMap: true)
            Self.log.info("venue \(venue.key, privacy: .public) → \(Self.describe(found), privacy: .public)")
            // The one caller that may upgrade a block to a building: somebody
            // is looking at this hall, and it is one hall. See ``VenueBuildings``.
            let answer = await narrowed(
                Self.carrying(Answer(found), from: cache[venue.key]), for: venue)
            settle(answer, for: venue.key)
            // A hall that has just arrived somewhere it was not before. The
            // calendar entry written while it was nowhere is now wrong, and
            // this is what sends anything holding one back to correct it.
            if answer.wasFound,
               answer.latitude != known?.latitude || answer.longitude != known?.longitude {
                placed.continuation.yield()
            }
            return answer.placing.map(Lookup.placed) ?? .unplaced
        } catch is Deferred {
            // Only OpenStreetMap could place it, and it may not be asked —
            // which leaves a pin held for it, due to be asked again, standing.
            return known?.placing.map(Lookup.placed) ?? .unplaced
        } catch {
            // Not written down, so the next screen to ask tries again. A pin
            // held for it meanwhile is still the hall's: shown rather than
            // "couldn't load the venue's location".
            Self.log.error("venue \(venue.key, privacy: .public) → search failed: \(error, privacy: .public)")
            return known?.placing.map(Lookup.placed) ?? .failed
        }
    }

    /// `answer`, narrowed from the block the register placed to the building
    /// OpenStreetMap says carries the hall's name — where the reader allows
    /// that, and where it has not been asked about this hall already.
    ///
    /// Apart from the search rather than inside it, because a block is not
    /// always settled by a sheet: an import places halls by the hundred and
    /// never asks OpenStreetMap, so a block it wrote down is narrowed only
    /// when the reader later opens an event there. Kept inside the search,
    /// that never happened — the sheet found the block already written down
    /// and took it as it was.
    ///
    /// A throw is OpenStreetMap failing or refusing, and the answer is then
    /// left as it was and unmarked, so the next ask tries again; only a
    /// building OpenStreetMap does not have is written down as tried.
    private func narrow(_ answer: Answer, for venue: Venue) async throws -> Answer {
        guard usesOpenStreetMap, answer.source == Source.register.rawValue,
              answer.triedBuilding != true, !venue.plainName.isEmpty,
              let latitude = answer.latitude, let longitude = answer.longitude
        else { return answer }
        var narrowed = answer
        if let building = try await VenueBuildings.shared.building(
            named: venue.plainName,
            near: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)) {
            narrowed.latitude = building.coordinate.latitude
            narrowed.longitude = building.coordinate.longitude
            narrowed.source = Source.openStreetMap.rawValue
            Self.log.info("venue \(venue.key, privacy: .public) → narrowed to its building by osm")
        }
        narrowed.triedBuilding = true
        return narrowed
    }

    /// ``narrow(_:for:)`` for a sheet, where a failure is the hall staying a
    /// block this once rather than anything to report.
    private func narrowed(_ answer: Answer, for venue: Venue) async -> Answer {
        do {
            return try await narrow(answer, for: venue)
        } catch {
            Self.log.error("venue \(venue.key, privacy: .public) → building search failed: \(error, privacy: .public)")
            return answer
        }
    }

    /// A fresh block from the register, carrying over what OpenStreetMap
    /// already said about it.
    ///
    /// The key is the hall's name and address, so a hall asked about again
    /// stands at the same block, and OpenStreetMap's answer about that block
    /// still holds: the building it found is kept rather than asked for
    /// again, and a building it did not have is not asked for again either.
    /// Without this, every refresh would ask about every building afresh.
    ///
    /// And Maps' own placing — the building, held against the published
    /// address — is never written over by a lesser answer while it stands, as
    /// the calendar mirror holds (``CalendarSync``): a phone on the mainland
    /// provider, which cannot ask Maps about a hall in Japan, refreshed every
    /// hall Maps had placed back to the register's block, or to nothing where
    /// the register graded the address below its bar.
    ///
    /// Nor does finding nothing take away a place found: a block or a building
    /// another source gave is still where the hall stands when Maps and the
    /// register come back empty.
    private static func carrying(_ fresh: Answer, from known: Answer?) -> Answer {
        if let known, known.wasFound, stillStands(known), fresh.source != Source.maps.rawValue,
           known.source == Source.maps.rawValue || !fresh.wasFound {
            var kept = known
            kept.asked = fresh.asked
            return kept
        }
        guard fresh.source == Source.register.rawValue, let known, stillStands(known)
        else { return fresh }
        if known.source == Source.openStreetMap.rawValue {
            var kept = known
            kept.asked = fresh.asked
            return kept
        }
        var fresh = fresh
        if known.triedBuilding == true { fresh.triedBuilding = true }
        return fresh
    }

    /// Writes down `answer` unless it would take a building back to a block.
    ///
    /// A sheet and a refresh can both be working on one hall, and asking
    /// OpenStreetMap takes seconds: whichever writes second would otherwise
    /// write over the first, and a request that failed on one side would put
    /// the block back over the building the other side just found. So the
    /// answer is held against what is written down *now*, by the same rule
    /// ``carrying(_:from:)`` applies before asking.
    private func settle(_ answer: Answer, for key: String) {
        remember(Self.carrying(answer, from: cache[key]), for: key)
    }

    /// Asks Maps again about every hall in `events`, whatever is already
    /// known about them, and writes down what comes back.
    ///
    /// The one thing in this file that goes looking for halls nobody is
    /// waiting on, and it exists because the alternative is worse: an answer
    /// settled when a hall was too new for Maps to have it, or before this app
    /// knew to check an answer against the published address, stays wrong
    /// until the reader happens to open that event again. A refresh is the
    /// reader saying "ask about all of them now".
    ///
    /// Asked one at a time, with ``pace`` between them, and abandoned after
    /// ``givesUpAfter`` failures in a row — see those for why. `onProgress` is
    /// called after each hall, because this takes long enough that a screen
    /// has to be able to say where it has got to.
    ///
    /// A hall the site published no address for is skipped rather than asked
    /// about: nothing here places a hall by name alone, so the answer would be
    /// "no such place" and it would not be true.
    ///
    /// With `includingMaps` false, a hall Maps itself placed is left alone:
    /// that answer is the building, checked against the published address,
    /// and asking again is minutes of searches for the same pin. What is
    /// left is the halls worth another try — a block, a building from
    /// OpenStreetMap, nothing at all — which is what a reader in mainland
    /// China refreshing for the sake of the switch above wants.
    func refresh(_ events: [Event], includingMaps: Bool, onProgress: (Refresh) -> Void) async -> Refresh {
        let cache = cache
        let venues = questions(in: events) { venue in
            guard !includingMaps, let answer = cache[venue.key],
                  !Self.isWorthAskingAgain(answer), !answer.needsZone
            else { return true }
            return answer.source != Source.maps.rawValue
        }
        Self.log.info("refreshing \(venues.count, privacy: .public) venues\(includingMaps ? "" : " not placed by maps", privacy: .public)")
        return await ask(venues, narrowing: true, onProgress: onProgress)
    }

    /// Asks Maps about the halls nothing has an answer for yet, and leaves
    /// every hall it already knows alone.
    ///
    /// What an import owes the reader, and the reason it can be done without
    /// their asking where ``refresh(_:onProgress:)`` cannot: the work is the
    /// size of what has just arrived rather than the size of the library, so
    /// a re-import of a library that has not moved asks Maps nothing at all.
    /// A first import of a hundred halls is still a hundred questions, paced
    /// the same way and for the same reason, which is why it runs on its own
    /// behind the import rather than holding it open.
    ///
    /// Unlike a refresh and a sheet, it never upgrades a block to a
    /// building: nobody asked for this run, and OpenStreetMap asks that apps
    /// not geocode in bulk on their own account. The block stands
    /// until the reader opens the event. See ``VenueBuildings``.
    func placeUnplaced(_ events: [Event], onProgress: (Refresh) -> Void) async -> Refresh {
        let cache = cache
        let venues = questions(in: events) { venue in
            guard let answer = cache[venue.key] else { return true }
            return Self.isWorthAskingAgain(answer) || answer.needsZone
        }
        Self.log.info("placing \(venues.count, privacy: .public) venues nothing had yet")
        return await ask(venues, narrowing: false, onProgress: onProgress)
    }

    /// One question per hall, in the order the halls are first met, keeping
    /// only those `include` wants asked about.
    ///
    /// Keyed by the hall rather than the event for the reason ``Venue`` gives:
    /// two events in the same building are one question.
    private func questions(in events: [Event], include: (Venue) -> Bool) -> [Venue] {
        var venues: [Venue] = []
        var asked: Set<String> = []
        for event in events {
            guard let venue = Venue(event), venue.address?.isEmpty == false || venue.countryHint != nil,
                  asked.insert(venue.key).inserted, include(venue)
            else { continue }
            venues.append(venue)
        }
        return venues
    }

    /// The paced run itself, shared by the two ways of starting one.
    ///
    /// `narrowing` is whether a block may be narrowed to its building as the
    /// run goes — true for a refresh the reader asked for, false for an
    /// import. OpenStreetMap's policy tolerates a small one-off run from one
    /// device, one request at a time and cached; the pace is kept by
    /// ``VenueBuildings``, each hall is asked about once for good (see
    /// ``carrying(_:from:)``), and the first refusal ends its part of the run.
    private func ask(_ venues: [Venue], narrowing: Bool, onProgress: (Refresh) -> Void) async -> Refresh {
        guard !venues.isEmpty else { return .refreshed(found: 0, of: 0) }
        // The count before the first answer, so a screen watching this has
        // something truthful to show for the minutes that follow.
        onProgress(.asking(done: 0, of: venues.count))

        var found = 0
        var failures = 0
        var narrowing = narrowing
        for (index, venue) in venues.enumerated() {
            if index > 0 {
                try? await Task.sleep(for: Self.pace)
            }
            // Not an error to report: the app is going away, and every answer
            // written so far is already kept.
            guard !Task.isCancelled else { return .refreshed(found: found, of: index) }
            do {
                let placed = try await search(venue, mayAskOpenStreetMap: narrowing)
                Self.log.info("venue \(venue.key, privacy: .public) → \(Self.describe(placed), privacy: .public)")
                // Read now rather than when the run began: it takes minutes,
                // and a sheet opened meanwhile may have narrowed this hall.
                var answer = Self.carrying(Answer(placed), from: cache[venue.key])
                if narrowing {
                    do {
                        answer = try await narrow(answer, for: venue)
                    } catch {
                        // The block stands, and so does every block after it:
                        // a service that refused once will refuse the next.
                        narrowing = false
                        Self.log.error("venue \(venue.key, privacy: .public) → building search failed, narrowing stopped: \(error, privacy: .public)")
                    }
                }
                settle(answer, for: venue.key)
                if placed != nil { found += 1 }
                failures = 0
            } catch is Deferred {
                // Left for a sheet or a refresh — see ``Deferred``.
            } catch {
                // OpenStreetMap turning away the search for a hall abroad ends
                // what the run asks of it, as a refusal while narrowing does:
                // counted only as a failure, the next hall Maps placed reset
                // the count, and the run went on asking a service that had
                // said no.
                if VenueBuildings.turnedAway(error) { narrowing = false }
                // The hall keeps whatever answer it had; only a run of these
                // ends the refresh.
                failures += 1
                Self.log.error("venue \(venue.key, privacy: .public) → search failed: \(error, privacy: .public)")
                if failures >= Self.givesUpAfter {
                    return .failed(error.localizedDescription)
                }
            }
            onProgress(.asking(done: index + 1, of: venues.count))
        }
        return .refreshed(found: found, of: venues.count)
    }

    /// What a search found: the place, who found it, and the country it filed
    /// the place under where it said.
    private typealias Found = (item: MKMapItem, source: Source, country: String?)

    /// The hall, as Maps has it. A throw is the search itself failing —
    /// offline, or throttled; a hall Maps does not have returns nil.
    ///
    /// Maps is asked for the hall by name, and every answer is held against
    /// the address Eventernote published: the hall is whichever of them Maps
    /// files at that address. That is one question in the ordinary case, and
    /// it is the address rather than any reading of the name that settles it.
    ///
    /// Where no hall Maps knows stands at the address — a hall too new or too
    /// small to be listed — the address itself is asked for, and the pin is
    /// the right block rather than the hall's own listing. That is the whole
    /// of what a map under the venue and a place on a calendar entry need.
    ///
    /// A hall abroad is asked for twice: once pointed at Japan, where nearly
    /// every hall is, and then with no hint at all. Dropping the hint is the
    /// whole of what such a hall needs — there is no switching maps to be
    /// done: the phone's own Maps has 梅赛德斯-奔驰文化中心 and answers with it
    /// as soon as it is not being told to look in Japan. The second pass costs
    /// a request only on a hall the first one missed.
    ///
    /// **A hall whose address opens with a Japanese prefecture is asked for
    /// once, and only ever answered with somewhere in Japan.** The hint is a
    /// bias and not a filter, which only shows on a phone served by the map
    /// provider for mainland China: that provider has no Japanese venue to
    /// offer, so it answers a Japanese hall with whichever of its own places
    /// happens to share a number with the address — Zepp Osaka Bayside, whose
    /// 桜島1丁目1-61 needs a 1 or a 61 from anywhere to match, came back
    /// pinned on the mainland. So the answer is held against the country the
    /// address names as well as against the address itself, and a hall in
    /// Japan that Maps cannot place in Japan is left to the register below,
    /// which answers the same on every phone. A hall abroad keeps both passes
    /// and both maps, and is unaffected.
    ///
    /// Nothing is placed without an address to check it against. An event
    /// opened straight from a search row has only the name until its own page
    /// is imported, and it is worth the wait: a name on its own is how a
    /// concert in Shanghai came to be pinned to a Mercedes showroom in Nara.
    private func search(
        _ venue: Venue, mayAskOpenStreetMap: Bool
    ) async throws -> Found? {
        guard let address = venue.address, !address.isEmpty else {
            // **The one place a hall is looked for by name alone**, and only
            // where the event's title names the city it is in: the hall's page
            // published no address, and a name searched for everywhere is how
            // a concert in Shanghai came to be pinned to a Mercedes showroom in
            // Nara. Held to that one country or city, a namesake elsewhere is
            // never offered. On every provider, since Maps would be asked the
            // same unanchored question.
            guard let country = venue.countryHint, !venue.plainName.isEmpty else { return nil }
            guard mayAskOpenStreetMap, usesOpenStreetMap else { throw Deferred() }
            return try await openStreetMap(venue, at: nil, country: country)
        }

        // The country the site itself published, read the way every other
        // screen reads it. A hall it places in Japan is asked for with the
        // hint on and nowhere else; a hall it places nowhere — abroad, or an
        // address too odd to name a prefecture — is asked for both ways.
        let inJapan = Region.containing(address: address) != nil
        var regions: [MKCoordinateRegion?] = inJapan ? [Self.japan] : [Self.japan, nil]

        // **On a phone whose Maps is the mainland provider, Maps is asked only
        // about the mainland.** It has no Japanese venues, and about a hall in
        // Seoul or Hong Kong it offers whichever of its own places shares a
        // number with the address — 안암로 145 came back pinned on the
        // mainland, dated GMT+8. So a hall in Japan goes straight to the
        // register, a hall on the mainland is asked of Maps with no hint, and
        // every other hall abroad is asked of OpenStreetMap — while the
        // reader's switch allows it, and otherwise left unplaced.
        if try await !mapsSeesJapan() {
            if inJapan {
                regions = []
            } else if VenueCountries.isMainlandChina(address) {
                regions = [nil]
            } else {
                guard mayAskOpenStreetMap, usesOpenStreetMap else { throw Deferred() }
                return try await openStreetMap(venue, at: address,
                                               country: VenueCountries.country(of: address))
            }
        }

        for region in regions {
            if !venue.plainName.isEmpty {
                let halls = try await results(for: venue.plainName, kinds: [.pointOfInterest], in: region)
                if let hall = halls.first(where: { Self.answers($0, for: address, inJapan: inJapan) }) {
                    return (hall, .maps, nil)
                }
            }
            let places = try await results(for: address, kinds: [.pointOfInterest, .address], in: region)
            if let place = places.first(where: { Self.answers($0, for: address, inJapan: inJapan) }) {
                return (place, .maps, nil)
            }
        }

        // Only Japan is in the register, and a hall abroad Maps had nothing
        // for is left unplaced rather than asked of it.
        guard inJapan else { return nil }

        // Maps had nothing, which is where the register is asked — see
        // ``JapanAddresses``. Second rather than first because Maps' answer is
        // the better one wherever there is one: it places the building and
        // names it in the reader's language, and this places the block. A
        // reader whose phone can see Japan never reaches this line.
        guard let block = try await JapanAddresses.shared.place(at: address) else { return nil }

        // The block is the answer. Where somebody is waiting on this hall,
        // ``narrowed(_:for:)`` may then ask which building at it is the hall.
        return (Self.item(at: block, called: venue.plainName), .register, "jp")
    }

    /// A hall abroad, placed by OpenStreetMap — see ``VenueBuildings/place(named:at:country:)``.
    ///
    /// Dated by its country, since OpenStreetMap carries no zone and Maps is
    /// the one that does: a country keeping one clock settles it, and one
    /// spanning several leaves the hall on the clock its members wrote.
    private func openStreetMap(
        _ venue: Venue, at address: String?, country: String?
    ) async throws -> Found? {
        guard let place = try await VenueBuildings.shared.place(
            named: venue.plainName, aliases: venue.aliases, at: address, country: country)
        else { return nil }
        let item = MKMapItem(
            location: CLLocation(latitude: place.coordinate.latitude, longitude: place.coordinate.longitude),
            address: address.flatMap { MKAddress(fullAddress: $0, shortAddress: nil) }
        )
        item.name = venue.plainName.isEmpty ? address : venue.plainName
        item.timeZone = place.country.flatMap(VenueCountries.timeZone(forCountry:))
        return (item, place.isBuilding ? .openStreetMap : .openStreetMapAddress, place.country)
    }

    /// A hall that could be placed only by asking OpenStreetMap, met where it
    /// may not be asked: by an import, which never may, or anywhere while the
    /// reader has Refine with OpenStreetMap off. Not a failure and not an
    /// answer: nothing is written down, so the hall stays unplaced and is
    /// asked about again once a sheet or a refresh may ask — including the
    /// first one after the switch is turned on.
    private struct Deferred: Error {}

    /// Whether this phone's Maps can see Japan at all — false where it is
    /// served by the provider for mainland China.
    ///
    /// Asked of Maps itself rather than read off the locale or the region
    /// setting, because the provider follows where the phone *is*: one search
    /// for Tokyo Station, and an answer in Japan says yes. Remembered for the
    /// launch, which is as long as a phone stays in one place for this
    /// purpose; a throw is the search failing and is not remembered.
    private func mapsSeesJapan() async throws -> Bool {
        if let seesJapan { return seesJapan }
        let answers = try await results(for: "東京駅", kinds: [.pointOfInterest], in: Self.japan)
        let sees = answers.contains { JapanAddresses.isInJapan($0.location.coordinate) }
        Self.log.info("maps \(sees ? "sees" : "does not see", privacy: .public) Japan")
        seesJapan = sees
        UserDefaults.standard.set(!sees, forKey: Self.mainlandKey)
        return sees
    }

    private var seesJapan: Bool?

    /// Whether the last look at this phone's Maps found the mainland provider
    /// behind it — kept across launches, because a pin is drawn from what is
    /// written down, often before this launch has searched for anything.
    static var mapsIsMainland: Bool {
        UserDefaults.standard.bool(forKey: mainlandKey)
    }

    private static let mainlandKey = "venueMapsIsMainland"

    /// The register's block as a map item, so that everything downstream —
    /// the kept answer, the map under the venue, the calendar entry — handles
    /// it exactly as it handles one of Maps' own.
    ///
    /// The hall keeps Eventernote's name for it. There is no name in the
    /// register's answer to take instead, and the site's is the one the reader
    /// knows: it is already what the calendar entry reads, and it is what Maps
    /// drops a pin under when the reader taps through.
    private static func item(at block: JapanAddresses.Place, called name: String) -> MKMapItem {
        let item = MKMapItem(
            location: CLLocation(latitude: block.coordinate.latitude, longitude: block.coordinate.longitude),
            address: MKAddress(fullAddress: block.title, shortAddress: nil)
        )
        item.name = name.isEmpty ? block.title : name
        return item
    }

    /// One search. A hall Maps has never heard of is an empty list, not a
    /// failure: it is an answer, and it is worth writing down.
    ///
    /// A nil region leaves the hint off altogether, which is how Maps is
    /// asked about somewhere it has no reason to think of.
    private func results(
        for query: String,
        kinds: MKLocalSearch.ResultType,
        in region: MKCoordinateRegion?
    ) async throws -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let region {
            request.region = region
            request.regionPriority = .default
        }
        request.resultTypes = kinds
        do {
            return try await MKLocalSearch(request: request).start().mapItems
        } catch let error as MKError where error.code == .placemarkNotFound {
            return []
        }
    }

    /// Whether Maps' answer is one this app may keep for `address`.
    ///
    /// Two questions rather than one. The address settles which place it is,
    /// and the country settles whether it can be a place at all: a hall
    /// Eventernote files in Japan is not on the mainland, however many numbers
    /// the two addresses turn out to share. The second question only ever has
    /// anything to say on a phone whose Maps cannot see Japan — see
    /// ``search(_:mayAskOpenStreetMap:)`` — and a hall it turns down is not left
    /// unplaced but handed to the register, which can.
    private static func answers(_ item: MKMapItem, for address: String, inJapan: Bool) -> Bool {
        guard stands(item, at: address) else { return false }
        return !inJapan || JapanAddresses.isInJapan(item.location.coordinate)
    }

    /// Whether Maps files this place at the address Eventernote published.
    ///
    /// Compared by the numbers in the two addresses, because nothing else in
    /// them survives the crossing: Maps answers in the reader's language and
    /// its own order — 才野1622-125 for 才野1622番地125, "2-14, Minatomirai
    /// 6-Chōme" for みなとみらい6-2-14 — while the block and building numbers
    /// stay exactly what they were. A place that shares none of them is not at
    /// that address, whatever it is called: it is the Mercedes dealer Maps
    /// offers for メルセデス・ベンツアリーナ, or the street in Gilbert,
    /// Arizona it once offered for 世博大道1200号.
    private static func stands(_ item: MKMapItem, at address: String) -> Bool {
        let published = numbers(in: address)
        guard !published.isEmpty else { return true }
        // An address Maps answers with as a place of its own carries it as its
        // name and leaves the address field empty — 上海市浦东新区世博大道
        // 1200号 comes back exactly so, and it is the best answer there is for
        // that hall.
        guard let found = (item.address?.fullAddress).flatMap({ $0.isEmpty ? nil : $0 }) ?? item.name
        else { return false }
        return !published.isDisjoint(with: numbers(in: found))
    }

    /// Every run of digits in a line of text, full-width ones read as the
    /// digits they are and leading zeroes dropped, so a postcode written 0012
    /// and a block written 12 are the same number.
    private static func numbers(in text: String) -> Set<Int> {
        let halfwidth = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
        return Set(halfwidth.split { !$0.isASCII || !$0.isNumber }.compactMap { Int($0) })
    }

    // MARK: - Keeping the answers

    /// Writes one answer down, and drops whatever nothing has wanted for a
    /// year.
    private func remember(_ answer: Answer, for key: String) {
        cache = cache.filter { !Self.hasLapsed(asked: $0.value.asked, used: $0.value.used) }
        cache[key] = answer
        file.write(&cache)
        zonesByName = nil
        clocksRevision += 1
    }

    /// Notes that the answers under `keys` were wanted just now, so ``keep``
    /// counts from today — written down only where ``isWorthNoting(asked:used:now:)``.
    /// Moves nothing a placing is read from, so ``zonesByName`` stands.
    private func note(_ keys: some Sequence<String>) {
        let now = Date.now
        var noted = false
        for key in keys {
            guard var answer = cache[key],
                  Self.isWorthNoting(asked: answer.asked, used: answer.used, now: now)
            else { continue }
            answer.used = now
            cache[key] = answer
            noted = true
        }
        if noted { file.write(&cache) }
    }

    /// A place found stays found. A place Maps did not have is asked about
    /// again once the month is up, and anything settled under an older reading
    /// of Maps' answers is asked again now.
    private static func isWorthAskingAgain(_ answer: Answer) -> Bool {
        guard stillStands(answer) else { return true }
        return !answer.wasFound && answer.asked.timeIntervalSinceNow < -patience
    }

    /// What the log says a lookup came back with, and who said it.
    ///
    /// The source is in the line because the two answers are not
    /// interchangeable: `maps` placed the building, `register` placed the
    /// block the address names, and a run of the second where the first used
    /// to answer is this device having lost sight of Japan rather than the
    /// halls having moved.
    private static func describe(_ found: Found?) -> String {
        guard let found else { return "nobody has such a place" }
        let coordinate = found.item.location.coordinate
        let kind = found.item.pointOfInterestCategory.map { "\($0.rawValue)" } ?? "the address"
        return "[\(found.source.rawValue)] \(found.item.name ?? "?") (\(kind)) at \(coordinate.latitude),\(coordinate.longitude)"
    }

    /// Drops anything in brackets, nesting included, and what is left of the whitespace around it.
    private static func withoutBrackets(_ text: String) -> String {
        var kept = ""
        var depth = 0
        for character in text {
            if "（(【[".contains(character) {
                depth += 1
            } else if "）)】]".contains(character) {
                depth = max(0, depth - 1)
            } else if depth == 0 {
                kept.append(character)
            }
        }
        return kept.trimmingCharacters(in: .whitespaces)
    }

    /// Each part of `text` in brackets, the outermost whole — what
    /// ``withoutBrackets(_:)`` leaves out. 香港荃灣帝盛酒店 from
    /// ドーセット・ツェンワン香港（香港荃灣帝盛酒店）.
    nonisolated static func inBrackets(_ text: String) -> [String] {
        var parts: [String] = []
        var part = ""
        var depth = 0
        for character in text {
            if "（(【[".contains(character) {
                if depth > 0 { part.append(character) }
                depth += 1
            } else if "）)】]".contains(character) {
                guard depth > 0 else { continue }
                depth -= 1
                if depth > 0 {
                    part.append(character)
                } else {
                    let whole = part.trimmingCharacters(in: .whitespaces)
                    if !whole.isEmpty { parts.append(whole) }
                    part = ""
                }
            } else if depth > 0 {
                part.append(character)
            }
        }
        return parts
    }
}

nonisolated extension Event {
    /// The venue's address, wherever it survived.
    ///
    /// Its own field on an event imported since there was one, and otherwise
    /// out of the line the sheet prints, where it was kept before that — most
    /// of a library that predates the field, which is exactly the library that
    /// needs the address most: it is the only thing a hall is placed by.
    var publishedAddress: String? {
        if let venueAddress, !venueAddress.isEmpty { return venueAddress }
        return venueDetail.flatMap(EventernotePages.address(inDetail:))
    }

    /// The event's place in one line, as the app itself would write it.
    ///
    /// The address goes first, as Japanese addresses are written and as
    /// Eventernote itself prints them, with the hall's name after it — unless
    /// the published address already ends in that name, which it often does.
    /// Nil where the site has not named a hall yet.
    var locationTitle: String? {
        guard let address = publishedAddress, !address.isEmpty else {
            return venue.isEmpty ? nil : venue
        }
        guard !venue.isEmpty, !address.contains(venue) else { return address }
        return "\(address) \(venue)"
    }
}
