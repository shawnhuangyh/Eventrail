import Foundation

// What a round cost the reader beside the price its ticket prints (Shawn):
// what applying in a lottery cost, or what a ticket bought second-hand was
// over its price. It is the round's, not a ticket's: a 申込券 goes in for
// every show the round is for, so its cost is shared evenly among them.

nonisolated extension LotteryEntry {
    /// What the round cost beside its ticket's price, by the kind of round it
    /// is: a lottery's own cost, or a second-hand ticket's markup. Nothing for
    /// any other first-come round. What was written while it was another kind
    /// is kept, and counts for nothing.
    var extraCost: Money? {
        if isFirstCome { return isResale ? markup : nil }
        return lotteryCost
    }

    /// One show's share of ``extraCost``: an even part of it each.
    var extraCostPerShow: Money? { extraCost.map { $0.shared(among: shows.count) } }
}

nonisolated extension Money {
    /// An even part of this for each of `count`.
    func shared(among count: Int) -> Money {
        count > 1 ? Money(amount: amount / Decimal(count), currency: currency) : self
    }
}

/// What one ticket came to: its price, and its share of what the rounds
/// behind it cost (``LotteryEntry/extraCost``), each in the currency it was
/// written in. What the Passport counts as spent; the price alone is what the
/// ticket prints and what is owed.
nonisolated struct TicketSpending {
    /// The event whose ticket it is — a pass's, the one it is counted on
    /// (``SharedRounds/owners(in:at:tracking:)``).
    let event: Event
    /// The draw a pass was won in; nil for an event's own ticket.
    var pass: LotteryEntry?
    var price: Money?
    var lotteries: [Money] = []
    var markups: [Money] = []

    /// Whether nothing written says what was paid. A markup alone doesn't:
    /// it is over a price nobody wrote.
    var isBlank: Bool { price == nil && lotteries.isEmpty }

    /// The one currency all of it is in, or nil where it is in several.
    var currency: String? {
        let codes = Set((lotteries + (price.map { [$0] + markups } ?? [])).map(\.currency))
        return codes.count == 1 ? codes.first : nil
    }

    /// What it came to: exactly, where it is all in one currency, and
    /// otherwise put into `currency` at `rates` — nil where nothing is
    /// written, or a part of it can't be converted. Never less than nothing
    /// for the ticket itself, the lotteries still paid.
    func paid(orIn currency: String, at rates: CurrencyRates?) -> Money? {
        guard !isBlank else { return nil }
        if let only = self.currency {
            let ticket = price.map { price in max(markups.reduce(price.amount) { $0 + $1.amount }, 0) } ?? 0
            return Money(amount: lotteries.reduce(ticket) { $0 + $1.amount }, currency: only)
        }
        func sum(_ parts: [Money]) -> Double? {
            parts.reduce(0 as Double?) { total, part in
                guard let total, let amount = part.converted(to: currency, at: rates) else { return nil }
                return total + amount
            }
        }
        guard let ticket = sum(price.map { [$0] + markups } ?? []), let lotteries = sum(lotteries) else { return nil }
        return Money(amount: Decimal(max(ticket, 0) + lotteries), currency: currency)
    }

    /// What was spent on each ticket of `events`: an event's own, and each
    /// pass once, on one of its events.
    ///
    /// A show's share of a lottery goes to the ticket it was got into with,
    /// lost or won: its own, or the pass it holds instead. A markup goes to
    /// the ticket bought. A pass has all that is left of its own round, as it
    /// has its whole price, so the shares never come to more than was paid —
    /// and to less only where a show the round was for has no ticket here.
    static func all(in events: [Event], tracking: (Event) -> Tracking) -> [TicketSpending] {
        let records = events.map { ($0, tracking($0)) }
        var tickets: [TicketSpending] = []
        // Other rounds' shares, by the pass that is their show's ticket, and
        // how many shows took a round's share elsewhere than to its pass.
        var besidePass: [LotteryEntry.ID: [Money]] = [:]
        var taken: [LotteryEntry.ID: Int] = [:]
        for (event, record) in records {
            let pass = record.passHeld
            var own = TicketSpending(event: event, price: record.price)
            for var round in record.lotteries {
                guard let share = round.extraCostPerShow else { continue }
                if round.isFirstCome {
                    round.readOn = event.id
                    guard round.draws.contains(where: { $0.holdsTicket && !$0.isPass }) else { continue }
                    own.markups.append(share)
                } else if let pass {
                    guard pass.roundID != round.id else { continue }
                    besidePass[pass.id, default: []].append(share)
                } else {
                    own.lotteries.append(share)
                }
                taken[round.id, default: 0] += 1
            }
            if pass == nil { tickets.append(own) }
        }

        let owners = SharedRounds.owners(in: events, tracking: tracking)
        var counted: Set<LotteryEntry.ID> = []
        for (event, record) in records {
            for pass in record.drawsInOrder where pass.isPass && pass.holdsTicket && owners[pass.id] == event.id {
                var ticket = TicketSpending(event: event, pass: pass, price: pass.price,
                                            lotteries: besidePass[pass.id] ?? [])
                if let round = record.round(holding: pass.id), let whole = round.extraCost,
                   counted.insert(round.id).inserted {
                    let count = max(round.shows.count, 1)
                    let left = count - taken[round.id, default: 0]
                    if left > 0 {
                        let rest = Money(amount: whole.amount * Decimal(left) / Decimal(count), currency: whole.currency)
                        if round.isFirstCome { ticket.markups.append(rest) } else { ticket.lotteries.append(rest) }
                    }
                }
                tickets.append(ticket)
            }
        }
        return tickets.filter { !$0.isBlank }
    }
}

// MARK: - Coding

nonisolated extension Money: Codable {
    private enum CodingKeys: String, CodingKey {
        case amount, currency
    }

    /// The amount is text, as ``TicketMoment/amount`` is: JSON's own numbers
    /// are read back through a `Double`.
    init(from decoder: any Decoder) throws {
        let record = try decoder.container(keyedBy: CodingKeys.self)
        let text = try record.decode(String.self, forKey: .amount)
        guard let amount = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
            throw DecodingError.dataCorruptedError(forKey: .amount, in: record, debugDescription: "Not an amount: \(text)")
        }
        self.init(amount: amount, currency: try record.decodeIfPresent(String.self, forKey: .currency) ?? Currencies.yen)
    }

    func encode(to encoder: any Encoder) throws {
        var record = encoder.container(keyedBy: CodingKeys.self)
        try record.encode("\(amount)", forKey: .amount)
        try record.encode(currency, forKey: .currency)
    }
}
