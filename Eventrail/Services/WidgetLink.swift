import Foundation
import OSLog
import WidgetKit

/// Keeps the widgets' copy of the library in step with the store, and writes
/// down the lottery results given from them.
///
/// The widgets have no store of their own: they draw the ``WidgetLibrary``
/// this leaves in the App Group's container — the next few events, the
/// lottery rounds waiting on a result, the payments due, the events gone to —
/// and work out
/// everything that moves with the clock from it as they draw. So it is
/// written the way ``WatchLink`` sends: from ``RootView``, a second after the
/// library last changed, as the app opens and as it comes back, and only
/// where what is in it changed, since every widget asked to draw again costs
/// it some of the system's daily allowance.
///
/// The Lotteries widget's Won and Lost run in the extension, which must not
/// write to the store, so they leave their answer beside the copy
/// (``WidgetAnswer``) and this takes it in.
///
/// **The Mac has none**: the extension is the iPhone's and the iPad's alone,
/// so there this writes nothing, takes in nothing, and never reaches the App
/// Group's container.
@MainActor
final class WidgetLink {
    static let shared = WidgetLink()

    private static let log = Logger(subsystem: "moe.shawn.Eventrail", category: "widgets")

    /// What was last written — read back from the file the first time, so a
    /// launch that finds the library as it left it asks no widget to draw.
    private var written: WidgetLibrary?
    /// The answers written down whose files are still there — see
    /// ``takeAnswers(into:)``.
    private var taken: Set<URL> = []
    private let sending = AfterBurst()

    private init() {}

    /// Writes the library as `store` holds it a moment from now. A burst of
    /// edits — a note typed, a key at a time — reads the library once, after
    /// the last of them.
    func send(from store: EventStore) {
        guard !isMac else { return }
        sending.run { [weak self, weak store] in
            guard let self, let store else { return }
            // The answers this copy carries: one taken in while it is being
            // written waits for the next.
            await write(WidgetLibrary(store, display: .stored), carrying: taken)
        }
    }

    private func write(_ library: WidgetLibrary, carrying answers: Set<URL>) async {
        guard let folder = WidgetLibrary.folder, let file = WidgetLibrary.file else { return }
        let before = written ?? WidgetLibrary.read()
        guard library != before else {
            written = library
            if letGo(of: answers) { WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.lotteries) }
            return
        }
        do {
            try await Self.save(library, to: file, in: folder)
            written = library
        } catch {
            Self.log.error("The widgets' copy could not be written: \(error.localizedDescription, privacy: .public)")
            return
        }
        // Only the widgets whose part changed: a note typed on a past event
        // moves On This Day and nothing else.
        if library.upcoming != before?.upcoming { WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.nextEvent) }
        if letGo(of: answers) || library.rounds != before?.rounds || library.payments != before?.payments {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.lotteries)
        }
        if library.memories != before?.memories { WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.onThisDay) }
    }

    /// Every memory of a library of years is in the copy, so it is spelled
    /// out and written off the main actor.
    @concurrent
    private nonisolated static func save(_ library: WidgetLibrary, to file: URL, in folder: URL) async throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try encoder.encode(library).write(to: file, options: .atomic)
    }

    /// Throws away the answers the copy just written carries, and says
    /// whether there were any: the widget left their rounds out until now,
    /// and whatever the library says of them from here on is what it draws.
    private func letGo(of answers: Set<URL>) -> Bool {
        guard !answers.isEmpty else { return false }
        for file in answers { try? FileManager.default.removeItem(at: file) }
        taken.subtract(answers)
        return true
    }

    /// Writes down every result given from the Lotteries widget since the app
    /// last ran. Each is let go of once the widgets' copy carries it
    /// (``send(from:)``): let go of here, the widget drew the copy from before
    /// and asked Won or Lost again about a round just answered. Until then it
    /// is not written down a second time.
    ///
    /// Only where the round is still waiting and its results day has come:
    /// the widget offered Won and Lost only then, and a result written since
    /// — on another device, or here — is the reader's later word. A win is
    /// given to the choice the widget named, or the round's only one; where
    /// the round has since come to apply with several, it is left for the
    /// reader to give here.
    func takeAnswers(into store: EventStore) {
        // Not while the library is held in memory for a file that will not
        // open yet: every answer would find no event there, and be thrown
        // away. Left for the next time the app comes back.
        guard !isMac, !store.libraryFileIsBlocked else { return }
        let waiting = WidgetAnswer.waiting()
        guard !waiting.isEmpty else { return }
        for (file, answer) in waiting.sorted(by: { $0.answer.given < $1.answer.given }) where !taken.contains(file) {
            give(answer, in: store)
            taken.insert(file)
        }
    }

    /// One answer written down, where the rules above allow.
    func give(_ answer: WidgetAnswer, in store: EventStore) {
        guard let event = store.event(id: answer.eventID), store.isInLibrary(event) else { return }
        let before = store.tracking(for: event)
        guard let entry = before.lotteries.first(where: { $0.id == answer.entryID }),
              entry.isLottery, entry.isPending, entry.canBeDrawn(in: event.timeZone)
        else { return }
        let result: LotteryResult
        if !answer.won {
            result = .lost
        } else if let choice = answer.choiceID, entry.choices.contains(where: { $0.id == choice }) {
            result = .won(choice)
        } else if entry.choices.count <= 1 {
            result = .won(entry.choices.first?.id)
        } else {
            return
        }
        // From waiting, a result can only give a ticket, never take one away,
        // so there is no seat or cost to ask about as the Lotteries list asks.
        store.setTracking(before.givingResult(result, toLottery: entry.id), for: event)
    }
}

extension WidgetLibrary {
    /// The library as `store` holds it, its days and times printed on the
    /// clock Settings › Time Zone names, as a Live Activity prints them.
    init(_ store: EventStore, display: TimeDisplay) {
        let upcoming = store.upcoming
        let rounds = LotteryList(events: upcoming) { store.tracking(for: $0) }.next
        let payments = TicketTodoList(events: upcoming) { store.tracking(for: $0) }.open
            .compactMap { WidgetPayment($0, display: display) }
        self.init(
            upcoming: upcoming.prefix(Self.upcomingLimit).map {
                WidgetEvent($0, tracking: store.tracking(for: $0), display: display)
            },
            rounds: rounds.prefix(Self.roundLimit).map(WidgetRound.init),
            memories: store.attended.map { WidgetMemory($0, tracking: store.tracking(for: $0)) },
            payments: Array(payments.prefix(Self.paymentLimit))
        )
    }
}

extension WidgetEvent {
    init(_ event: Event, tracking: Tracking, display: TimeDisplay) {
        let times = Event.inOrder(event.doorsOpen, event.startsAt, event.endsAt)
        let runsTo = times.starts.map { times.ends ?? $0.addingTimeInterval(Event.assumedLength) }
        let shown = event.shown(on: display)
        self.init(
            id: event.id,
            title: event.title,
            venue: event.venue,
            link: event.sourceURL,
            flyer: event.imageURL,
            day: CalendarDay(event.date, in: .gregorian(in: event.timeZone)),
            shownDay: shown.date,
            timeZone: shown.timeZone,
            doors: times.doors,
            starts: times.starts,
            ends: times.ends,
            runsTo: runsTo,
            leaves: runsTo ?? event.dayEnds,
            hasTicket: tracking.hasTicket,
            seat: tracking.seat.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}

private extension LotteryEntry {
    /// The round as the Lotteries widget names it.
    var widgetName: String {
        round.isEmpty
            ? String(localized: "Lottery", comment: "A lottery round with no round named, as the Lotteries widget lists it.")
            : LotteryRound.label(of: round)
    }
}

extension WidgetRound {
    init(_ row: LotteryRow) {
        let entry = row.entry
        self.init(
            eventID: row.event.id,
            entryID: entry.id,
            title: row.event.title,
            link: row.event.sourceURL,
            round: entry.widgetName,
            applications: entry.applications,
            day: entry.day,
            announced: entry.resultsDate(in: row.event.timeZone),
            choices: entry.choices.count,
            onlyChoice: entry.choices.count == 1 ? entry.choices[0].id : nil,
            eventEnds: row.event.dayEnds
        )
    }
}

extension WidgetPayment {
    /// `todo`'s payment, where it is the step waited on and its deadline is
    /// written; printed on `display`'s clock.
    init?(_ todo: TicketTodo, display: TimeDisplay) {
        guard todo.current == .payment, let due = todo.due else { return nil }
        let event = todo.event
        self.init(
            eventID: event.id,
            entryID: todo.entry.id,
            title: event.title,
            link: event.sourceURL,
            round: todo.entry.widgetName,
            amount: todo.total?.formatted,
            due: due,
            timeZone: display == .local ? .current : event.timeZone,
            eventEnds: event.dayEnds
        )
    }
}

extension WidgetMemory {
    init(_ event: Event, tracking: Tracking) {
        let note = tracking.note
            .split(whereSeparator: \.isNewline).first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        self.init(
            id: event.id,
            title: event.title,
            venue: event.venue,
            link: event.sourceURL,
            flyer: event.imageURL,
            day: CalendarDay(event.date, in: .gregorian(in: event.timeZone)),
            sortDate: event.sortDate,
            note: String(note.prefix(160))
        )
    }
}
