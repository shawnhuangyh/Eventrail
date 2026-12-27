import SwiftUI
import Synchronization

/// One round of a ticket sale the reader tried for: which round it was, how
/// many times they applied in it, the day its results come out, what they
/// asked for in order of preference, and how it went.
///
/// Most rounds are lotteries, and in most of those one person can apply more
/// than once — every CD or Blu-ray carrying a 申込券 is another application
/// in the 最速先行抽選 — so an entry carries how many (``applications``). The
/// last rounds of a sale are first come, first served (一般発売, 見切れ席):
/// nothing is applied for and nothing is announced, and the reader writes one
/// down only for a seat they got — so an entry for one keeps the seat alone,
/// and is got by being written (``isFirstCome``, ``outcome``).
///
/// What ``Tracking`` kept as a bare count before. A count said how hard the
/// reader tried and nothing about how it went; an entry says both, and the
/// count is the applications added up (``Tracking/lotteryApplications``).
///
/// Decoded one key at a time, for the reason ``Tracking`` is: a key a later
/// build adds must not make every record before it unreadable.
nonisolated struct LotteryEntry: Hashable, Identifiable, Sendable {
    var id = UUID()
    /// One of ``LotteryRound``'s, written as the site prints it — 最速先行抽選 —
    /// or one the reader named themselves (``SaleRound``), and empty where
    /// none was chosen, as on an entry carried over from a count. Text rather
    /// than the case, so a round a later build adds reads back as itself.
    var round: String = ""
    /// Whether a round the reader named themselves sells first come, first
    /// served (``SaleRound/isFirstCome``), written as the round is chosen so
    /// the entry says it wherever it is read — the Passport's figures
    /// included — whatever the reader's list of rounds says later. Written
    /// for リセール too, which a build from before it takes for one of the
    /// reader's own. Nil for the other built-in rounds, which say it
    /// themselves, and for a lottery.
    var firstCome: Bool?
    /// How many times the reader applied in this round — one for every 申込券
    /// or serial code they put in — up to ``mostApplications``. Zero is "not
    /// written down", as an emptied field and a ticket carried over from
    /// before entries say it (``Tracking/foldLegacyTicket()``), and adds
    /// nothing to any count. Meaningless for a round that is first come,
    /// first served, where it stays as it was.
    var applications: Int = 1
    /// The day the results are announced; nil where not written down. A
    /// first-come round asks for none and shows none, but keeps one written
    /// while it was a lottery, so moving it back gives it back.
    var day: CalendarDay?
    /// The time on ``day`` the results come out, in minutes past midnight on
    /// the hall's clock, as a play guide prints it (18:00頃) — nil where only
    /// the day was written, and meaningless without one. Read through
    /// ``resultsDate(in:)``.
    var minute: Int?
    /// When the round starts taking applications (受付開始), or a first-come
    /// round goes on sale (発売開始) — what a notification comes ahead of
    /// (``LotteryOpeningAlert``). Nil where none was written. **A first-come
    /// round with one is a plan rather than a seat got**: waiting until the
    /// reader says how it went (``outcome``).
    var opens: SaleOpening?
    /// When the round stops taking applications — for one more 申込券
    /// before it closes. Nil where none was written. A first-come round
    /// keeps one written while it was a lottery, as it keeps ``day``.
    var deadline: LotteryDeadline?
    /// The codes it is applied for with, in the order they were added, each
    /// with the shows it goes in for and those it has (``SerialCode``). Empty
    /// where none were written, as in most rounds. While there are any, they
    /// say how many times the reader applied (``applications``).
    var codes: [SerialCode] = []
    /// The page the round is applied for on, or a first-come round's seats
    /// are bought on (申請ページ, 販売ページ), as the reader pasted it or read it
    /// off a QR code — a play guide's, which opens in their browser and is
    /// never read by the app. Nil where none was written. What the
    /// notifications ahead of ``opens`` and ``deadline`` open with a button
    /// (``AlertPage``), and a card on Tickets while the round can still be
    /// tried for (``TicketRound/page``). The order's own page, once it
    /// is won, is its payment's (``TicketMoment/link``).
    var link: URL?
    /// For a round won, when it has to be paid for (入金締切), and from when
    /// its ticket can be issued (発券開始) — the steps between a win and a
    /// ticket in hand that Ticket To-Dos follows (``TicketTodo``). Asked on
    /// the round's page once it is won; kept, as ``day`` is, should its
    /// result change back.
    var payment: TicketMoment?
    var pickup: TicketMoment?
    /// What was applied for, the most wanted first.
    var choices: [LotteryChoice] = []
    /// How a lottery went, as the reader gave it. Read through ``outcome``,
    /// which a first-come round answers for itself; kept as it was when the
    /// round is changed to one, so changing it back gives it back.
    var result: LotteryResult = .pending
    /// The events the round is for, where it is for more than one, by
    /// Eventernote's ids, the event it was first written on first: applied
    /// for on one page, with the same codes. Empty for a round of the one
    /// event it is written on, as every round was before (``spansShows``).
    ///
    /// Such a round is one row in the store whichever of its events it is
    /// opened from (``LibraryLottery/sharedEventID``), and every one of them
    /// has it in its record, whole. **What an event reads of it is the groups
    /// for it, and a pass's** (``draws``): each as a round of its own.
    var shows: [String] = []
    /// What the round was applied for, one group for each thing it was
    /// (``LotteryGroup``): DAY1 S席, DAY1 一般席, DAY2 S席, a pass — in the
    /// order they were added, and by date once the page is left. Always some
    /// on a round for several shows. Empty for a round of one event with one
    /// group, which is the round itself (``applications``, ``choices``,
    /// ``result``, ``payment``, ``pickup``); with any here, those say nothing.
    var groups: [LotteryGroup] = []
    /// What one ticket of the round's pass cost, as the reader typed it —
    /// digits with a point, as ``TicketMoment/amount`` keeps an amount — in
    /// ``currency``. A pass is paid for once, so its price is the round's and
    /// none of its events' own (Shawn). Read through ``price``. Nil with no
    /// pass: a ticket for one event costs what the event says
    /// (``Tracking/cost``).
    var cost: String?
    /// ISO 4217, beside ``cost``.
    var currency: String?
    /// What applying in the round cost, all told — the CDs and Blu-rays the
    /// 申込券 came in, an entry's fee — whichever of its shows and groups they
    /// went in for, won or lost. Read through ``extraCost``, and shared evenly
    /// among its shows (``extraCostPerShow``).
    var lotteryCost: Money?
    /// What a ticket bought second-hand was over the price it prints —
    /// negative for one that went under it — asked of a round that is
    /// ``isResale`` alone. Read and shared as ``lotteryCost`` is.
    var markup: Money?
    /// The event this copy of the round is read on, where it was read from
    /// the store (``LibraryDatabase/tracking(of:rows:plan:shared:on:)``):
    /// whose draw of a round for several shows it reads (``draws``). No
    /// answer of the reader's, so no part of the round's equality or its JSON.
    var readOn: String? {
        get { reading.value }
        set { reading.value = newValue }
    }
    private var reading = Aside<String?>(value: nil)
    /// Which group of which round this is, where it was taken out of one
    /// (``draw(of:)``); nil for a round as it is written.
    var part: DrawnFrom? {
        get { drawn.value }
        set { drawn.value = newValue }
    }
    private var drawn = Aside<DrawnFrom?>(value: nil)

    /// A draw's place: its round, its group, what that is for
    /// (``LotteryGroup/show``), and whether it lost to another for the same
    /// (``isShutOut(_:)``).
    nonisolated struct DrawnFrom: Hashable, Sendable {
        let round: LotteryEntry.ID
        let group: LotteryGroup.ID
        let show: String
        let isShutOut: Bool
    }

    /// How many choices one application takes: most lotteries stop at a
    /// second or a third.
    static let mostChoices = 3

    /// Whether it is for several events rather than the one it is written on
    /// (``shows``): a round drawn apart, or a pass's draw taken out of one.
    var spansShows: Bool { shows.count > 1 }

    /// Whether its ticket is for every one of its shows: a pass's draw, or a
    /// round applied for with a pass alone. Paid for once, at its own price
    /// (``price``).
    var isPass: Bool {
        part?.show == LotteryGroup.pass || (hasPass && groups.allSatisfy(\.isPass))
    }

    /// Whether a pass is among what it was applied for.
    var hasPass: Bool { groups.contains(where: \.isPass) }

    /// The id of the round this is, or is a draw of.
    var roundID: ID { part?.round ?? id }

    /// What one ticket of a pass cost, and what in, or nil where nothing is
    /// written (``cost``).
    var price: Money? {
        get {
            cost.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
                .map { Money(amount: $0, currency: currency ?? Currencies.yen) }
        }
        set {
            cost = newValue.map { "\($0.amount)" }
            currency = newValue?.currency
        }
    }

    /// Four digits: past that the reader is leaning on a key rather than
    /// counting CDs.
    static let mostApplications = 9999

    /// Whether the round sells first come, first served rather than by
    /// lottery — as a built-in round says it (``LotteryRound/isFirstCome``),
    /// else as the entry was written (``firstCome``): so a round the reader
    /// named リセール and drew by lottery, before that was built in, stays one.
    var isFirstCome: Bool {
        guard let round = LotteryRound(rawValue: round), round != .resale else { return firstCome == true }
        return round.isFirstCome
    }

    /// Whether the ticket was bought second-hand (``LotteryRound/resale``),
    /// which alone can cost more or less than its price
    /// (``markup``).
    var isResale: Bool { round == LotteryRound.resale.rawValue && isFirstCome }

    /// The entry in `round`, with that round's rule written on it where the
    /// reader named the round (``firstCome``).
    mutating func choose(_ round: SaleRound) {
        self.round = round.name
        let saysItself = round.isBuiltIn && round.name != LotteryRound.resale.rawValue
        firstCome = !saysItself && round.isFirstCome ? true : nil
    }

    /// How it went: as the reader gave it for a lottery, and got — with its
    /// seat — for a first-come round, which nobody wrote down unless they got
    /// one. Everything that reads how a round went reads this.
    ///
    /// A first-come round written with the moment it goes on sale
    /// (``opens``) is a plan (Shawn): waiting until the reader says they got
    /// a seat — the one written, ``choices``' first — or didn't. Without
    /// one it is a seat got, as every first-come round written before
    /// there was a moment to write was.
    ///
    /// Of a round of several groups, whole: waiting while any of them is, else
    /// won where one was. How each went is its own (``draws``).
    var outcome: LotteryResult {
        guard groups.isEmpty else {
            let outcomes = everyDraw.map(\.outcome)
            if outcomes.contains(.pending) { return .pending }
            return outcomes.first(where: isGot) ?? .lost
        }
        guard isFirstCome else { return result }
        if opens != nil, !isGot(result) { return result }
        return .won(choices.first?.id)
    }

    private func isGot(_ result: LotteryResult) -> Bool {
        if case .won = result { return true }
        return false
    }

    /// Whether this is a first-come round still to go on sale, or on sale and
    /// not yet said of — a plan (``opens``).
    var isPlannedSale: Bool { isFirstCome && opens != nil && isPending }

    /// The choice the round was won with, where it was won with one still
    /// listed.
    var wonChoice: LotteryChoice? {
        guard case .won(let id) = outcome, let id else { return nil }
        return choices.first { $0.id == id }
    }

    var isWon: Bool {
        if case .won = outcome { return true }
        return false
    }

    /// Whether this round gives the reader a ticket: won — or got, first
    /// come — and, where a payment was written for it, paid (Shawn).
    ///
    /// A win still awaiting its payment, or one whose payment was given up
    /// (Didn't Pay in Time), is a win and no ticket: no Live Activity, no
    /// stub, and once its day is over not an event the reader went to. A
    /// win with no payment written has nothing to confirm — a first-come
    /// seat, a ticket recorded afterwards, a lottery nobody wrote a step
    /// for — and is the ticket as it was. Read as ``TicketTodo/State`` reads
    /// the steps: issued is paid, and a step missed lets the ticket go.
    ///
    /// How the round *went* is still ``isWon``: the result, the Passport's
    /// win rates and the Tickets screen read that.
    var holdsTicket: Bool {
        guard isWon, payment?.missed != true, pickup?.missed != true else { return false }
        guard let payment else { return true }
        return payment.done != nil || pickup?.done != nil
    }

    /// Whether this is a win kept from being the ticket only by a payment
    /// not marked yet: won, not given up, and not paid — the open to-do that
    /// marking it paid makes the ticket.
    var awaitsPayment: Bool {
        isWon && payment?.missed != true && pickup?.missed != true && !holdsTicket
    }

    var isPending: Bool { outcome == .pending }

    /// Whether nobody has said how any of its draws went. A first-come round
    /// with no day on it reads as got (``outcome``), and is not said of yet.
    var isUnanswered: Bool { everyDraw.allSatisfy { $0.result == .pending } }

    /// Whether this is a lottery the reader applied in, which every lottery
    /// figure counts: not a first-come round, and not a ticket carried over
    /// from before entries (``Tracking/foldLegacyTicket()``), which names no
    /// round and no applications — a seat held, not a draw anybody wrote
    /// down, and counted as one it would put a win into every win rate.
    var isLottery: Bool { !isFirstCome && !(round.isEmpty && applications == 0) }

    /// Whether this is a ticket held with nothing said of how it was got
    /// (``ticketHeld``), its round still to be named.
    var isBareTicket: Bool { !isFirstCome && round.isEmpty && everyDraw.allSatisfy { !$0.isLottery } }

    /// The moment the results come out, where a time is written beside the
    /// day: on `zone`'s clock — the hall's.
    func resultsDate(in zone: TimeZone) -> Date? {
        guard let day, let minute else { return nil }
        return day.date(at: minute, in: zone)
    }

    /// The day a result can first be given from: the results day, or for a
    /// first-come round the day it goes on sale (``opens``).
    var answerDay: CalendarDay? { isFirstCome ? opens?.day : day }

    /// The moment a result can first be given, where a time is written beside
    /// ``answerDay``: on `zone`'s clock — the hall's.
    func answerDate(in zone: TimeZone) -> Date? {
        guard isFirstCome else { return resultsDate(in: zone) }
        guard let opens, let minute = opens.minute else { return nil }
        return opens.day.date(at: minute, in: zone)
    }

    /// The last day its deadline can fall on: the day before the results
    /// come out, since applications close before anything is drawn. Nil
    /// with no results day.
    var lastDeadlineDay: CalendarDay? { day?.adding(days: -1) }

    /// The first day its results can come out on: the day after its
    /// applications close. Nil with no deadline.
    var firstResultsDay: CalendarDay? { deadline?.day.adding(days: 1) }

    /// The payment or the pickup.
    subscript(stage: TicketStage) -> TicketMoment? {
        get {
            switch stage {
            case .payment: payment
            case .pickup: pickup
            }
        }
        set {
            switch stage {
            case .payment: payment = newValue
            case .pickup: pickup = newValue
            }
        }
    }

    /// The moment `stage` falls on, on `zone`'s clock — the hall's.
    func date(of stage: TicketStage, in zone: TimeZone) -> Date? {
        self[stage].map { $0.day.date(at: $0.minute ?? stage.dayAloneMinute, in: zone) }
    }

    /// Takes one choice out, and the result with it where the lottery was
    /// won with that choice: a win with nothing left to say what was won is
    /// a result nobody gave.
    mutating func removeChoice(_ id: LotteryChoice.ID) {
        choices.removeAll { $0.id == id }
        if result == .won(id) { result = .pending }
    }
}

/// The last moment a lottery round takes an application (申込締切), as the
/// play guide's notice prints it: a day, and a time where one is given — a
/// wall clock at the hall, as every time written for an event is
/// (``EventReminder``), asked as the results day and its time are.
///
/// How long before it a notification comes is one answer for every round, in
/// Settings (``LotteryReminders/deadlineLead``), not the round's own
/// (``LotteryDeadlineAlert``).
///
/// The round's own, kept on its entry: it says when more can still be put
/// in. Nothing is marked done on it — the entry being written is the
/// application — so it is in no to-do (``TicketTodo`` follows a win's
/// payment and pickup).
nonisolated struct LotteryDeadline: Hashable, Sendable {
    /// The day on the hall's calendar.
    var day: CalendarDay
    /// Minutes past midnight on the hall's clock; nil where only the day was
    /// written, which closes at ``closingMinute``.
    var minute: Int?

    /// 23:59, where nearly every notice closes: what a day alone is read as,
    /// and what a time added to one opens on.
    static let closingMinute = 23 * 60 + 59

    /// The instant it falls on, on `zone`'s clock — the hall's.
    func date(in zone: TimeZone) -> Date {
        day.date(at: minute ?? Self.closingMinute, in: zone)
    }

    /// When a notification `lead` minutes ahead of it comes.
    func alertDate(in zone: TimeZone, lead: Int) -> Date {
        date(in: zone).addingTimeInterval(-Double(lead) * 60)
    }
}

/// When a round starts taking applications (受付開始), or a first-come round
/// goes on sale (発売開始), as the notice prints it: a day, and a time where
/// one is given — a wall clock at the hall — asked as the deadline is.
///
/// How long before it a notification comes is one answer for every round, in
/// Settings (``LotteryReminders/openingLead``).
nonisolated struct SaleOpening: Hashable, Sendable {
    /// The day on the hall's calendar.
    var day: CalendarDay
    /// Minutes past midnight on the hall's clock; nil where only the day was
    /// written, which opens at ``dayAloneMinute``.
    var minute: Int?

    /// 10:00, when nearly every sale opens: what a day alone is read as, and
    /// what a time added to one opens on.
    static let dayAloneMinute = 10 * 60

    /// The instant it falls on, on `zone`'s clock — the hall's.
    func date(in zone: TimeZone) -> Date {
        day.date(at: minute ?? Self.dayAloneMinute, in: zone)
    }

    /// When a notification `lead` minutes ahead of it comes.
    func alertDate(in zone: TimeZone, lead: Int) -> Date {
        date(in: zone).addingTimeInterval(-Double(lead) * 60)
    }
}

/// The two steps between a round won and its ticket in hand.
nonisolated enum TicketStage: String, CaseIterable, Hashable, Identifiable, Sendable {
    /// When it has to be paid for by (入金締切).
    case payment
    /// From when the ticket can be issued or picked up (発券開始).
    case pickup

    var id: Self { self }

    /// What a day written alone is read as: a payment closes at 23:59, as a
    /// deadline does; a pickup opens in the morning, when a play guide's
    /// issuing usually does.
    var dayAloneMinute: Int {
        switch self {
        case .payment: LotteryDeadline.closingMinute
        case .pickup: 10 * 60
        }
    }
}

/// When a step of a won round falls, as the play guide prints it — a day,
/// and a time where one is given, a wall clock at the hall — and what the
/// reader has said of it: reached, or given up, and for a payment what is
/// owed, where, and on which page (``TicketTodo``).
///
/// Nothing here is read or worked out: the reader copies it from the notice.
nonisolated struct TicketMoment: Hashable, Sendable {
    /// The day on the hall's calendar.
    var day: CalendarDay
    /// Minutes past midnight on the hall's clock; nil where only the day was
    /// written (``TicketStage/dayAloneMinute``).
    var minute: Int?
    /// When the reader said this step was reached — paid, issued — and nil
    /// while it is still to do. A step reached owes no notification.
    var done: Date?
    /// Whether ``done`` is the reader giving it up rather than doing it: a
    /// payment not made in time. Nil where it is not.
    var missed: Bool?
    /// What is to be paid, as the reader typed it — digits with a point, as
    /// ``LibraryEntry/price`` keeps a cost, since JSON's own numbers are read
    /// back through a `Double` — in ``currency``. Read through ``owed``.
    var amount: String?
    /// ISO 4217, beside ``amount``.
    var currency: String?
    /// Where it is paid, or the ticket issued, as the reader wrote it:
    /// セブン-イレブン, a card.
    var payAt: String?
    /// The page it is done on — a play guide's own page for the order — which
    /// opens in the reader's browser, as every other link does.
    var link: URL?

    init(day: CalendarDay, minute: Int? = nil) {
        self.day = day
        self.minute = minute
    }

    /// What is to be paid and what in, or nil where no amount is written.
    var owed: Money? {
        get {
            amount.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
                .map { Money(amount: $0, currency: currency ?? Currencies.yen) }
        }
        set {
            amount = newValue.map { "\($0.amount)" }
            currency = newValue?.currency
        }
    }

    /// As long as a place to pay is kept: a row has room for a line.
    static let longestPlace = 40

    /// A card, as Pay At's chip writes it.
    static let card = "クレジットカード"

    /// Whether it is paid by card (Shawn): charged as the round is won, or
    /// as the seat is got first come, so nothing is left to pay by a day and
    /// the win is the ticket. Read off Pay At as the chip writes it and as a
    /// card is typed — カード, credit card, 信用卡, 刷卡 — width folded.
    var isByCard: Bool {
        guard let payAt else { return false }
        let folded = payAt.precomposedStringWithCompatibilityMapping.lowercased()
        return Self.cardWords.contains { folded.contains($0) }
    }

    private static let cardWords = ["クレジット", "カード", "credit", "card", "信用卡", "刷卡"]

    /// A place to pay as it is kept: the ends trimmed, and nil where nothing
    /// is left.
    static func typedPlace(_ text: String) -> String? {
        let place = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return place.isEmpty ? nil : String(place.prefix(longestPlace))
    }
}

nonisolated extension CalendarDay {
    /// The day `days` on from this one, back for a negative count.
    func adding(days: Int) -> CalendarDay {
        let calendar = Calendar.gregorian(in: .gmt)
        return CalendarDay(calendar.date(byAdding: .day, value: days, to: date(in: calendar)) ?? date(in: calendar),
                           in: calendar)
    }

    /// `minute` past midnight on this day, on `zone`'s clock.
    func date(at minute: Int, in zone: TimeZone) -> Date {
        Calendar.gregorian(in: zone).date(from: DateComponents(year: year, month: month, day: day,
                                                               hour: minute / 60, minute: minute % 60))
            ?? .distantPast
    }
}

/// One line of an application: a class of seat, and how many.
nonisolated struct LotteryChoice: Hashable, Identifiable, Sendable {
    var id = UUID()
    /// As ``Tracking/seatClass`` is kept — S席, A席, 一般席 — and empty where
    /// the lottery sold one kind of seat and there was no class to choose.
    var seatClass: String = ""
    /// How many tickets, from one to ``most``.
    var quantity: Int = 1
    /// The show it is for, on the row of a round for several shows, as a
    /// build from before the groups reads and wrote it
    /// (``LotteryEntry/drawApart()``). Nil once read: the group it is in says.
    var show: String?

    /// Where a lottery's own ceiling nearly always sits; past it the reader
    /// is leaning on the button rather than recording an application.
    static let most = 8
}

/// How a lottery went.
nonisolated enum LotteryResult: Hashable, Sendable {
    case pending
    /// Won with the choice named — nil where the entry lists no choices, as
    /// one carried over from a lottery count does.
    case won(LotteryChoice.ID?)
    case lost
}

/// The rounds a sale runs through, in the order it runs through them, as
/// MyGO!!!!! 9th LIVE's page on bang-dream.com names them: the 最速先行抽選,
/// the ticket agencies' lottery (プレイガイド先行) and its second round
/// (プレイガイド二次先行), then 一般発売 and the 見切れ席, both first come,
/// first served.
///
/// An entry's round is one of these, chosen from a chip — written down as the
/// site prints it and shown in the reader's language, as ``SeatClass`` is, so
/// a round chosen on a phone set to English reads back as 一般発売 on an iPad
/// set to Japanese — or one the reader named themselves (``SaleRound``).
nonisolated enum LotteryRound: String, CaseIterable, Identifiable {
    /// The first lottery, applied for with the 申込券 packed in a single's or
    /// a Blu-ray's first pressing — one application per 申込券.
    case earliest = "最速先行抽選"
    /// The ticket agencies' lottery, e+ or ぴあ, after that.
    case first = "プレイガイド先行"
    /// Its second round, for what the first left.
    case second = "プレイガイド二次先行"
    /// What is left, first come, first served.
    case generalSale = "一般発売"
    /// The seats the stage or the rig hides part of, released last, first
    /// come, first served.
    case restrictedView = "見切れ席"
    /// No round of the sale's own: a ticket bought from somebody who had one,
    /// on an official リセール or second-hand (Shawn).
    case resale = "リセール"

    var id: String { rawValue }

    /// As the reader reads it: as the site prints it, but in English with
    /// Japanese Ticket Names off (``TicketNames``).
    var label: String { label(japanese: TicketNames.shared.isJapanese) }

    /// As the site prints it where `japanese`, else in the app's language.
    func label(japanese: Bool) -> String {
        if japanese { return rawValue }
        return switch self {
        case .earliest: String(localized: "Earliest Presale Lottery",
                               comment: "A ticket sale round: the first lottery, applied for with a code packed in a CD or Blu-ray, 最速先行抽選.")
        case .first: String(localized: "First Lottery",
                            comment: "A ticket sale round: the ticket agencies' lottery after the earliest one, プレイガイド先行.")
        case .second: String(localized: "Second Lottery",
                             comment: "A ticket sale round: the ticket agencies' second lottery, プレイガイド二次先行.")
        case .generalSale: String(localized: "General Sale",
                                  comment: "A ticket sale round: the general sale, first come first served, 一般発売.")
        case .restrictedView: String(localized: "Restricted-View Sale",
                                     comment: "A ticket sale round: seats with part of the stage hidden, sold last, first come first served, 見切れ席.")
        case .resale: String(localized: "Resale",
                             comment: "How a ticket was got, listed beside the rounds of its sale: bought second-hand, リセール.")
        }
    }

    /// Whether this round sells first come, first served.
    var isFirstCome: Bool {
        switch self {
        case .earliest, .first, .second: false
        case .generalSale, .restrictedView, .resale: true
        }
    }

    /// A round as the reader reads it: one of these in their language, and
    /// one a later build wrote as it was written.
    static func label(of round: String) -> String {
        LotteryRound(rawValue: round)?.label ?? round
    }

    /// Where a round falls in a sale: its place among the rounds as the
    /// library keeps them, the reader's own among these (``SaleRounds``), and
    /// after all of them for one it doesn't hold, or none at all.
    static func order(of round: String) -> Int {
        SaleRounds.order(of: round, in: SaleRounds.inForce)
    }
}

nonisolated extension LotteryChoice {
    /// A choice's place in the order as the reader's language counts it —
    /// 1st, 第1.
    static func ordinal(_ index: Int) -> String {
        let number = index + 1
        let key = "\(Locale.current.identifier)|\(number)"
        if let known = ordinals.withLock({ $0[key] }) { return known }
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        let ordinal = formatter.string(from: NSNumber(value: number)) ?? "\(number)"
        ordinals.withLock { $0[key] = ordinal }
        return ordinal
    }

    /// What ``ordinal(_:)`` printed, in each locale: a formatter for each of
    /// the three choices on every card of a list was most of drawing one.
    private static let ordinals = Mutex<[String: String]>([:])
}

nonisolated extension LotteryEntry {
    /// The entry a count from before entries stands for: one lottery, applied
    /// for that many times, with nothing else known about it — which is what
    /// the count said.
    ///
    /// Its id is fixed, so the same count reads back as the same entry every
    /// time it is read rather than as a new one.
    static func carriedOver(count: Int?) -> [LotteryEntry] {
        guard let count, count > 0 else { return [] }
        return [LotteryEntry(id: carriedOverID, applications: min(count, mostApplications))]
    }

    static let carriedOverID = UUID(uuidString: "00000000-0000-4000-8000-000000000000")!

    /// The id of the entry a ticket held before entries stands for, where no
    /// entry carried over could take it — see ``Tracking/foldLegacyTicket()``.
    static let carriedOverTicketID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!

    /// A ticket held with nothing else known: no round and no applications,
    /// so it counts in no lottery figure. What a ticket from before entries
    /// is folded into, and what the reader records for an event they went to
    /// without saying how the seat was got (``Tracking/recordTicket()``).
    ///
    /// Its id is fixed, so two devices recording the same event write the
    /// same list rather than two answers to settle between.
    static var ticketHeld: LotteryEntry {
        LotteryEntry(id: carriedOverTicketID, applications: 0, result: .won(nil))
    }
}

nonisolated extension Tracking {
    /// How many times the reader applied for the event across every lottery
    /// round — what the Passport's lottery figures and the watch count. A
    /// first-come round is not applied for, and adds nothing.
    var lotteryApplications: Int {
        draws.filter(\.isLottery).reduce(0) { $0 + $1.applications }
    }

    /// Every entry in the order the sale runs its rounds — 最速先行抽選,
    /// プレイガイド先行, プレイガイド二次先行, 一般発売, 見切れ席, リセール, with the
    /// reader's own among them (``LotteryRound/order(of:)``) — whatever order
    /// they were added in. An entry with no round, or one the library's list
    /// doesn't hold, comes after them, and
    /// two of one round keep the order they were written in. How the ticket
    /// sheet lists them; the list itself is kept as written, so reading it in
    /// order writes nothing.
    var lotteriesInOrder: [LotteryEntry] {
        let order = roundOrder
        return lotteries.enumerated()
            .sorted {
                (SaleRounds.order(of: $0.element.round, in: order), $0.offset)
                    < (SaleRounds.order(of: $1.element.round, in: order), $1.offset)
            }
            .map(\.element)
    }

    /// ``draws``, in the order the sale ran their rounds
    /// (``lotteriesInOrder``).
    var drawsInOrder: [LotteryEntry] { lotteriesInOrder.flatMap(\.draws) }

    /// The draws that were lotteries (``LotteryEntry/isLottery``), in the
    /// order the sale ran them (``drawsInOrder``). What the Passport reads
    /// how the reader's lotteries went from.
    var lotteryRounds: [LotteryEntry] {
        drawsInOrder.filter(\.isLottery)
    }

    /// The rounds that were drawn, as written and in the order the sale ran
    /// them: the event sheet's Lotteries card (``EventLotteriesCard``). One
    /// for several shows is one of them, whole. What the ticket came from is
    /// ``ticketSources``.
    var lotteriesDrawn: [LotteryEntry] {
        lotteriesInOrder.filter { $0.everyDraw.contains(where: \.isLottery) }
    }

    /// What the event sheet's Ticket card lists (``EventTicketCard``): every
    /// draw won, wherever it was won, and every first-come round whatever came
    /// of it — a sale still to come is a ticket to buy, not a lottery — with
    /// a ticket held with nothing said of how (``LotteryEntry/ticketHeld``).
    /// In the order the sale ran them.
    var ticketSources: [LotteryEntry] {
        drawsInOrder.filter { $0.isWon || !$0.isLottery }
    }

    /// Where the reader's lotteries stand taken together: won where any was,
    /// waiting where none was and one is still to be announced, and lost where
    /// every one was. Nil where none is written down.
    var lotteryStanding: LotteryStanding? {
        let draws = draws
        guard !draws.isEmpty else { return nil }
        if draws.contains(where: \.isWon) { return .won }
        if draws.contains(where: \.isPending) { return .pending }
        return .lost
    }

    /// The round the ticket came from — the first in the order the sale ran
    /// to hold it (``LotteryEntry/holdsTicket``) — or, with none holding it,
    /// the first won, for the event sheet's ticket tile and On This Day. A
    /// win given up before a later round got the seat is not the ticket.
    var wonLottery: LotteryEntry? {
        let rounds = drawsInOrder
        return rounds.first(where: \.holdsTicket) ?? rounds.first(where: \.isWon)
    }

    /// The lottery still to be announced whose results come soonest: the
    /// next day from today on, or, where every day written has gone by, the
    /// latest, which is the one most likely to be in.
    func nextResults(from now: Date = .now) -> LotteryEntry? {
        // A first-come round draws nothing: a day left on it from when it was
        // a lottery is no results day.
        let dated = draws.filter { !$0.isFirstCome && $0.isPending && $0.day != nil }
        let today = CalendarDay(now)
        return dated.filter { $0.day! >= today }.min { $0.day! < $1.day! }
            ?? dated.max { $0.day! < $1.day! }
    }

    /// Whether the reader holds a ticket: a lottery won, or a first-come
    /// round got, and paid for where a payment was written
    /// (``LotteryEntry/holdsTicket``) — the entries say it, and nothing else
    /// is asked. A record from before them that said so itself reads the
    /// same until it is folded in.
    var hasTicket: Bool {
        ticket == .purchased || draws.contains(where: \.holdsTicket)
    }

    /// Whether a round was won and the only thing between it and the ticket
    /// is a payment nobody marked (``LotteryEntry/awaitsPayment``), with no
    /// ticket from anywhere else — what ``TicketReviewView`` asks about once
    /// the event is over.
    var winAwaitsPayment: Bool {
        !hasTicket && draws.contains(where: \.awaitsPayment)
    }

    /// How many rounds the ticket came from: lotteries won and first-come
    /// seats got, each paid for where a payment was written.
    var roundsWon: Int { draws.filter(\.holdsTicket).count }

    /// The class the rounds that gave a ticket were won or got in — the
    /// highest of them where there are several (``SeatClass/order(of:)``).
    /// Nil where none names a class. A win not paid for is no ticket, so its
    /// class is not the ticket's.
    var classOfWins: String? {
        draws
            .filter(\.holdsTicket)
            .compactMap { entry in entry.wonChoice.map(\.seatClass).flatMap { $0.isEmpty ? nil : $0 } }
            .min { SeatClass.order(of: $0) < SeatClass.order(of: $1) }
    }

    /// The class of seat the ticket is: what the rounds that went well say,
    /// and otherwise what was written on the ticket itself — by hand, before
    /// the class was read from the rounds. Everything that shows or counts
    /// the ticket's class reads this.
    ///
    /// Not what was written on the ticket where that is the class of a win
    /// that gives no ticket — still to be paid for, or given up
    /// (``LotteryEntry/holdsTicket``). An earlier build settled every win's
    /// class there as it was won, before a win waited on its payment, and
    /// read back it would be the class of a ticket the reader doesn't hold.
    var ticketClass: String {
        if let classOfWins { return classOfWins }
        return isClassOfUnpaidWin(seatClass) ? "" : seatClass
    }

    /// Whether `seatClass` is the class a round was won in that gives no
    /// ticket (``LotteryEntry/holdsTicket``).
    private func isClassOfUnpaidWin(_ seatClass: String) -> Bool {
        !seatClass.isEmpty && draws.contains { !$0.holdsTicket && $0.wonChoice?.seatClass == seatClass }
    }

    /// Keeps the class written on the ticket to what the rounds say, as the
    /// record is saved: theirs wherever one names a class, and none
    /// where the last that did has gone since `earlier` and the class was
    /// its — or where it is the class of a win that gives no ticket, now or
    /// in `earlier`, which an earlier build settled there as it was won (see
    /// ``ticketClass``). A class no round ever named stays.
    mutating func settleSeatClass(since earlier: Tracking) {
        if let best = classOfWins {
            seatClass = best
        } else if let before = earlier.classOfWins, seatClass == before {
            seatClass = ""
        } else if isClassOfUnpaidWin(seatClass) || earlier.isClassOfUnpaidWin(seatClass) {
            seatClass = ""
        }
    }

    /// Writes down a ticket held where there is none — the reader saying they
    /// went, with the round left for its own page (``LotteryEntry/ticketHeld``).
    /// Where that entry is already here and was since marked otherwise, it is
    /// won again rather than added twice.
    ///
    /// Where a round was won and waits only on its payment being marked
    /// (``LotteryEntry/awaitsPayment``), its steps are marked reached at
    /// `now` instead — the payment, and the pickup where one is written
    /// (``LotteryEntry/reach(_:at:)``): the reader went, so it was paid for
    /// and issued, and a second round beside it would say the seat came twice.
    /// A payment given up (Didn't Pay in Time) is not taken back: that seat
    /// went, and a ticket held is added as for any other.
    mutating func recordTicket(at now: Date = .now) {
        guard !hasTicket else { return }
        if let open = drawsInOrder.first(where: \.awaitsPayment) {
            self = updatingLottery(open.id) { $0.reach(.pickup, at: now) }
            return
        }
        if let held = lotteries.firstIndex(where: { $0.id == LotteryEntry.carriedOverTicketID }) {
            lotteries[held].result = .won(nil)
        } else {
            lotteries.append(.ticketHeld)
        }
    }

    /// A ticket an older record says the reader held, said the way the
    /// entries say it now: the entry carried over from a lottery count won,
    /// where it is still waiting — "applied that many times, and got one" —
    /// or else an entry of its own, won with nothing else known and its
    /// applications not written down, so it counts in no lottery figure.
    /// The old answer is none from then on, so the entry is the reader's to
    /// change or take out like any other.
    ///
    /// Run wherever a record is read — the decoder and the store's columns —
    /// so the same record always folds into the same entries, ids and all.
    mutating func foldLegacyTicket() {
        guard ticket == .purchased else { return }
        ticket = .none
        if !draws.contains(where: \.isWon) {
            if let carried = lotteries.firstIndex(where: {
                $0.id == LotteryEntry.carriedOverID && $0.result == .pending
            }) {
                lotteries[carried].result = .won(nil)
            } else {
                lotteries.append(.ticketHeld)
            }
        }
        // The list now holds both answers, so it is as old as the newer of
        // them — and as new as the record where either was.
        if let ticketAge = edits[.ticket], let listAge = edits[.lotteries] {
            edits[.lotteries] = max(ticketAge, listAge)
        } else {
            edits[.lotteries] = nil
        }
    }
}

// MARK: - Coding

nonisolated extension LotteryEntry: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, round, firstCome, applications, codes, day, minute, opens, deadline, link, payment, pickup, choices,
             result, wonChoice, shows, cost, currency, lotteryCost, markup
        case groups = "draws"
    }

    init(from decoder: any Decoder) throws {
        let record = try decoder.container(keyedBy: CodingKeys.self)
        id = try record.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        round = try record.decodeIfPresent(String.self, forKey: .round) ?? ""
        firstCome = (try? record.decodeIfPresent(Bool.self, forKey: .firstCome)) == true ? true : nil
        applications = min(max(try record.decodeIfPresent(Int.self, forKey: .applications) ?? 1, 0),
                           Self.mostApplications)
        // Codes this build cannot read cost the codes, not the round.
        codes = (try? record.decodeIfPresent([SerialCode].self, forKey: .codes)) ?? []
        day = try record.decodeIfPresent(CalendarDay.self, forKey: .day)
        minute = try record.decodeMinute(forKey: .minute)
        // A deadline this build cannot read is dropped rather than the round.
        opens = (try? record.decodeIfPresent(SaleOpening.self, forKey: .opens)) ?? nil
        deadline = (try? record.decodeIfPresent(LotteryDeadline.self, forKey: .deadline)) ?? nil
        link = (try? record.decodeIfPresent(URL.self, forKey: .link)) ?? nil
        payment = (try? record.decodeIfPresent(TicketMoment.self, forKey: .payment)) ?? nil
        pickup = (try? record.decodeIfPresent(TicketMoment.self, forKey: .pickup)) ?? nil
        choices = try record.decodeIfPresent([LotteryChoice].self, forKey: .choices) ?? []
        result = try LotteryResult(named: record.decodeIfPresent(String.self, forKey: .result),
                                   choice: record.decodeIfPresent(UUID.self, forKey: .wonChoice))
        // Shows or a price this build cannot read cost the pass, not the
        // round.
        shows = (try? record.decodeIfPresent([String].self, forKey: .shows)) ?? []
        cost = try? record.decodeIfPresent(String.self, forKey: .cost)
        currency = try? record.decodeIfPresent(String.self, forKey: .currency)
        lotteryCost = (try? record.decodeIfPresent(Money.self, forKey: .lotteryCost)) ?? nil
        markup = (try? record.decodeIfPresent(Money.self, forKey: .markup)) ?? nil
        // The groups; a round for several shows written by a build from before
        // them has one result, drawn apart here.
        groups = ((try? record.decodeIfPresent([LotteryGroup].self, forKey: .groups)) ?? [])
            .filter { spansShows ? $0.isPass || shows.contains($0.show) : !$0.isPass }
        guard !groups.isEmpty else {
            drawApart()
            return
        }
        // Where none holds its choices, they are those beside, by show: what
        // the first builds with groups wrote.
        if groups.allSatisfy(\.choices.isEmpty) {
            for index in groups.indices {
                groups[index].choices = choices.filter { $0.show == groups[index].show }.map {
                    LotteryChoice(id: $0.id, seatClass: $0.seatClass, quantity: $0.quantity)
                }
            }
        }
        clearOwnAnswers()
    }

    func encode(to encoder: any Encoder) throws {
        var record = encoder.container(keyedBy: CodingKeys.self)
        try record.encode(id, forKey: .id)
        if !round.isEmpty { try record.encode(round, forKey: .round) }
        // Only where it says something, so a round from before it is the
        // same text.
        if firstCome == true { try record.encode(true, forKey: .firstCome) }
        // A round of several groups says it group by group, and here what a
        // build from before them makes the most of.
        let whole = asOne
        try record.encode(whole.applications, forKey: .applications)
        // Left out where there are none, so a round from before them is the
        // same text.
        if !codes.isEmpty { try record.encode(codes, forKey: .codes) }
        try record.encodeIfPresent(day, forKey: .day)
        // Left out where nothing is written, so a round from before them is
        // the same text and not a change to send.
        try record.encodeIfPresent(minute, forKey: .minute)
        try record.encodeIfPresent(opens, forKey: .opens)
        try record.encodeIfPresent(deadline, forKey: .deadline)
        try record.encodeIfPresent(link, forKey: .link)
        try record.encodeIfPresent(whole.payment, forKey: .payment)
        try record.encodeIfPresent(whole.pickup, forKey: .pickup)
        if !whole.choices.isEmpty { try record.encode(whole.choices, forKey: .choices) }
        try record.encode(whole.result.name, forKey: .result)
        try record.encodeIfPresent(whole.result.choice, forKey: .wonChoice)
        // Left out where nothing is written, so a round of one event is the
        // same text as before passes.
        if !shows.isEmpty { try record.encode(shows, forKey: .shows) }
        if !groups.isEmpty { try record.encode(groups, forKey: .groups) }
        try record.encodeIfPresent(cost, forKey: .cost)
        try record.encodeIfPresent(currency, forKey: .currency)
        try record.encodeIfPresent(lotteryCost, forKey: .lotteryCost)
        try record.encodeIfPresent(markup, forKey: .markup)
    }
}

nonisolated private extension KeyedDecodingContainer {
    /// Minutes past midnight, held to the day they are in.
    func decodeMinute(forKey key: Key) throws -> Int? {
        try decodeIfPresent(Int.self, forKey: key).map { min(max($0, 0), 24 * 60 - 1) }
    }
}

// Each written as it stands, a part left out where nothing is written, so a
// round from before it is the same text.

nonisolated extension LotteryDeadline: Codable {
    private enum CodingKeys: String, CodingKey {
        case day, minute
    }

    init(from decoder: any Decoder) throws {
        let record = try decoder.container(keyedBy: CodingKeys.self)
        day = try record.decode(CalendarDay.self, forKey: .day)
        minute = try record.decodeMinute(forKey: .minute)
    }
}

nonisolated extension SaleOpening: Codable {
    private enum CodingKeys: String, CodingKey {
        case day, minute
    }

    init(from decoder: any Decoder) throws {
        let record = try decoder.container(keyedBy: CodingKeys.self)
        day = try record.decode(CalendarDay.self, forKey: .day)
        minute = try record.decodeMinute(forKey: .minute)
    }
}

nonisolated extension TicketMoment: Codable {
    private enum CodingKeys: String, CodingKey {
        case day, minute, done, missed, amount, currency, payAt, link
    }

    init(from decoder: any Decoder) throws {
        let record = try decoder.container(keyedBy: CodingKeys.self)
        day = try record.decode(CalendarDay.self, forKey: .day)
        minute = try record.decodeMinute(forKey: .minute)
        done = try? record.decodeIfPresent(Date.self, forKey: .done)
        missed = try? record.decodeIfPresent(Bool.self, forKey: .missed)
        amount = try? record.decodeIfPresent(String.self, forKey: .amount)
        currency = try? record.decodeIfPresent(String.self, forKey: .currency)
        payAt = try? record.decodeIfPresent(String.self, forKey: .payAt)
        link = try? record.decodeIfPresent(URL.self, forKey: .link)
    }
}

nonisolated extension LotteryChoice: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, seatClass, quantity, show
    }

    init(from decoder: any Decoder) throws {
        let record = try decoder.container(keyedBy: CodingKeys.self)
        id = try record.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        seatClass = try record.decodeIfPresent(String.self, forKey: .seatClass) ?? ""
        quantity = min(max(try record.decodeIfPresent(Int.self, forKey: .quantity) ?? 1, 1), Self.most)
        show = try? record.decodeIfPresent(String.self, forKey: .show)
    }

    func encode(to encoder: any Encoder) throws {
        var record = encoder.container(keyedBy: CodingKeys.self)
        try record.encode(id, forKey: .id)
        if !seatClass.isEmpty { try record.encode(seatClass, forKey: .seatClass) }
        try record.encode(quantity, forKey: .quantity)
        try record.encodeIfPresent(show, forKey: .show)
    }
}

nonisolated extension LotteryEntry {
    /// A list of entries as one column holds it: JSON, its keys sorted so the
    /// same list is always the same text and an unchanged list is not a
    /// change to send. Empty for none.
    static func columnText(of entries: [LotteryEntry]) -> String {
        guard !entries.isEmpty else { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(entries)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// The list a column holds, or nil where it holds none — or none this
    /// build can read.
    ///
    /// Read once per text and kept (``reads``): every screen that badges a
    /// row or adds up the Passport reads the record of each event it shows,
    /// several times a redraw, and decoding the same JSON each time cost the
    /// Passport some 17 ms a redraw on a library of nine hundred ticketed
    /// events. Keyed by the text itself, so an edited list is a new key and
    /// nothing has to be told it changed.
    static func entries(inColumn text: String) -> [LotteryEntry]? {
        guard !text.isEmpty else { return nil }
        let key = text as NSString
        if let read = reads.object(forKey: key) { return read.entries }
        let entries = try? JSONDecoder().decode([LotteryEntry].self, from: Data(text.utf8))
        reads.setObject(ColumnRead(entries: entries), forKey: key)
        return entries
    }

    /// One entry as its own row holds it (``LibraryLottery``): JSON, its keys
    /// sorted, so an unchanged entry is the same text and not a change to send.
    static func rowText(of entry: LotteryEntry) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(entry)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// The entry a row holds, or nil where it holds none this build can read.
    /// Read once per text and kept, for the reason a column is
    /// (``entries(inColumn:)``).
    static func entry(inRow text: String) -> LotteryEntry? {
        guard !text.isEmpty else { return nil }
        let key = "row:\(text)" as NSString
        if let read = reads.object(forKey: key) { return read.entries?.first }
        let entry = try? JSONDecoder().decode(LotteryEntry.self, from: Data(text.utf8))
        reads.setObject(ColumnRead(entries: entry.map { [$0] }), forKey: key)
        return entry
    }

    /// `NSCache` is safe to use from any thread, and lets go of what it holds
    /// when memory runs short.
    nonisolated(unsafe) private static let reads: NSCache<NSString, ColumnRead> = {
        let cache = NSCache<NSString, ColumnRead>()
        cache.countLimit = 4000
        return cache
    }()

    /// One column's text read, readable or not.
    private final class ColumnRead: Sendable {
        let entries: [LotteryEntry]?
        init(entries: [LotteryEntry]?) { self.entries = entries }
    }
}

/// Writes a count into a text field, and reads one back out — how many times
/// a lottery round was applied for.
///
/// The same shape as ``MoneyAmount`` and for one of the same two reasons: no
/// built-in style takes an optional, and the field has to be able to hold
/// nothing while it is being typed into. It reads the digits out of whatever
/// was typed, so the separator it wrote survives an edit and a full-width ３
/// from a Japanese keyboard is the same as 3. Zero and nothing both read as
/// nil, which the field writes as zero — "not written down", as
/// ``LotteryEntry/applications`` has it.
nonisolated struct EntryCount: ParseableFormatStyle {
    var parseStrategy: Strategy { Strategy() }

    func format(_ value: Int?) -> String {
        value.map { $0.formatted(.number) } ?? ""
    }

    nonisolated struct Strategy: ParseStrategy {
        func parse(_ value: String) -> Int? {
            let digits = value.compactMap(\.wholeNumberValue).prefix(4)
            guard !digits.isEmpty else { return nil }
            let count = digits.reduce(0) { $0 * 10 + $1 }
            return count == 0 ? nil : count
        }
    }
}

nonisolated extension FormatStyle where Self == EntryCount {
    static var entries: EntryCount { EntryCount() }
}

/// A value carried beside a record's answers that is none of them: equal to
/// any other, hashed as nothing, so a struct holding it compares and hashes
/// by its answers alone — see ``LotteryEntry/readOn``. Left out of the
/// record's JSON by its own coding keys.
nonisolated struct Aside<Value: Sendable>: Hashable, Sendable {
    var value: Value

    static func == (_: Self, _: Self) -> Bool { true }
    func hash(into _: inout Hasher) {}
}
