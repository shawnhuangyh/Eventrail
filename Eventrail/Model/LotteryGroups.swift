import Foundation

/// One group of a lottery round (抽選組, Shawn): one thing applied for — DAY1
/// S席, DAY1 A席 or 一般席, DAY2 S席, a pass — with its own choices in order,
/// its own result and payment, added and taken out as the reader likes
/// (``LotteryEntry/groups``). How many times it was applied for is the
/// round's, the same for every group (``LotteryEntry/applications``).
///
/// BanG Dream!'s 抽選券 is put in for each of them on one page, and each is an
/// entry of its own, so each is an option for a serial code
/// (``SerialCode/groups``). DAY1, DAY2 and the pass are drawn apart: winning
/// one says nothing of the others. **Of the groups for one show, only one is
/// won** — as only one of a group's choices is — so a win there is the rest's
/// loss (``LotteryEntry/isShutOut(_:)``).
nonisolated struct LotteryGroup: Hashable, Identifiable, Sendable {
    /// Its name within the round, which the codes go by. A show's first group
    /// has the show's own id.
    let id: String
    /// The show it is for, by Eventernote's id, or ``pass``.
    var show: String
    /// What was applied for, most wanted first.
    var choices: [LotteryChoice] = []
    /// How it went, as the reader gave it, and for a win when it is paid by
    /// and its ticket issued from — each win its own order.
    var result: LotteryResult = .pending
    var payment: TicketMoment?
    var pickup: TicketMoment?

    var isPass: Bool { show == Self.pass }

    var isWon: Bool {
        if case .won = result { return true }
        return false
    }

    /// What ``show`` says of a pass (2DAYS通しチケット), good for every one of
    /// the round's shows. Eventernote's ids are numbers, so this is never one
    /// of theirs.
    static let pass = "pass"
}

// MARK: - Reading them

nonisolated extension LotteryEntry {
    /// The round as the event it is read on reads it (``readOn``): the groups
    /// for that event and for a pass, each a round of its own
    /// (``draw(of:)``) — so a win is its own show's ticket and no other's. A
    /// round of one group is itself. With no event to read it on, every one.
    var draws: [LotteryEntry] {
        guard spansShows, !groups.isEmpty, let readOn else { return everyDraw }
        return groups.filter { $0.isPass || $0.show == readOn }.compactMap { draw(of: $0.id) }
    }

    /// Every group of the round, whichever event reads it: what its own page
    /// and its card list.
    var everyDraw: [LotteryEntry] {
        groups.isEmpty ? [self] : groups.compactMap { draw(of: $0.id) }
    }

    /// A group as a round of its own: what the groups share — the round, its
    /// count, its days, its page — with this one's choices, result and steps. One
    /// show's is a round of one event; a pass's is for them all, at the
    /// round's price. Written back with ``keep(_:)``.
    func draw(of id: LotteryGroup.ID) -> LotteryEntry? {
        guard let group = groups.first(where: { $0.id == id }) else { return nil }
        let isShutOut = isShutOut(group)
        var draw = self
        draw.part = DrawnFrom(round: self.id, group: id, show: group.show, isShutOut: isShutOut)
        draw.id = Self.id(of: id, in: self.id)
        draw.groups = []
        draw.choices = group.choices
        draw.result = isShutOut ? .lost : group.result
        draw.payment = group.payment
        draw.pickup = group.pickup
        draw.codes = codes.filter { $0.groups.contains(id) }
        // The whole round's, which no one group is to say again.
        draw.lotteryCost = nil
        draw.markup = nil
        if !group.isPass {
            draw.shows = []
            draw.price = nil
        }
        return draw
    }

    /// Whether `group`, still waiting by what was given for it, has lost to
    /// another for the same show. Read rather than written, so the win taken
    /// back has it waiting again. Seats got first come shut nothing out.
    func isShutOut(_ group: LotteryGroup) -> Bool {
        !isFirstCome && group.result == .pending
            && groups.contains { $0.id != group.id && $0.show == group.show && $0.isWon }
    }

    /// Writes `draw`, taken out of this round (``draw(of:)``) and changed,
    /// back into it: its own answers to its group, and what the groups share
    /// to them all. The codes are the round's, and stay as they are.
    mutating func keep(_ draw: LotteryEntry) {
        guard let part = draw.part, let at = groups.firstIndex(where: { $0.id == part.group }) else { return }
        // Everything but what is told apart here is shared.
        var round = draw
        round.part = nil
        round.id = id
        round.shows = shows
        round.codes = codes
        round.choices = choices
        round.result = result
        round.payment = payment
        round.pickup = pickup
        round.lotteryCost = lotteryCost
        round.markup = markup
        if !groups[at].isPass { round.price = price }
        round.groups = groups
        round.groups[at].choices = draw.choices
        // A loss read off another group's win is no answer given.
        if !(part.isShutOut && draw.result == .lost) { round.groups[at].result = draw.result }
        round.groups[at].payment = draw.payment
        round.groups[at].pickup = draw.pickup
        round.keepOneWin(of: part.group)
        self = round
    }

    /// Where the group `id` is won, takes back a win of another for the same
    /// show: the one just given is the reader's word.
    private mutating func keepOneWin(of id: LotteryGroup.ID) {
        guard !isFirstCome, let won = groups.first(where: { $0.id == id }), won.isWon else { return }
        for index in groups.indices where groups[index].id != id && groups[index].show == won.show && groups[index].isWon {
            groups[index].result = .pending
        }
    }

    /// Changes the group `part` is, or the round itself where it is none.
    mutating func change(_ part: DrawnFrom?, _ change: (inout LotteryEntry) -> Void) {
        guard let part else { return change(&self) }
        guard var draw = draw(of: part.group) else { return }
        change(&draw)
        keep(draw)
    }

    /// A draw's id — its group's, `name`, mixed with the round's — or that of
    /// a choice an earlier build's round is drawn apart into: the same on
    /// every device and every time it is read.
    private static func id(of name: String, in id: UUID) -> UUID {
        /// FNV-1a, since `Hasher` starts anew with each launch.
        func mix(_ seed: UInt64) -> UInt64 {
            withUnsafeBytes(of: id.uuid) { Array($0) + Array(name.utf8) }
                .reduce(seed) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01B3 }
        }
        var bytes = [mix(0xCBF2_9CE4_8422_2325), mix(0x9E37_79B9_7F4A_7C15)].flatMap { half in
            (0..<8).map { UInt8(truncatingIfNeeded: half >> (8 * $0)) }
        }
        // A version 8 id, the one for ids made this way.
        bytes[6] = bytes[6] & 0x0F | 0x80
        bytes[8] = bytes[8] & 0x3F | 0x80
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}

// MARK: - What it is for

nonisolated extension LotteryEntry {
    /// The round for the events `ids` names — the one it is on first — or
    /// for that one alone where no other is named. A show added is applied
    /// for as the first was, group for group (``addGroups(for:)``); one taken
    /// off takes its groups with it, and its codes go in for those left. Left
    /// with one, a pass is that show's own ticket, where it has no other.
    mutating func setShows(_ ids: [String]) {
        var seen = Set<String>()
        let wanted = ids.filter { seen.insert($0).inserted }
        guard let first = wanted.first, wanted.count > 1 || !groups.isEmpty else { return }
        let held = shows.isEmpty ? [first] : shows
        apart(on: first)
        if wanted.count > 1 {
            shows = wanted
            groups.removeAll { !$0.isPass && !wanted.contains($0.show) }
        } else {
            shows = []
            if groups.contains(where: { $0.show == first }) {
                groups.removeAll { $0.show != first }
            } else {
                groups.removeAll { !$0.isPass }
                for index in groups.indices { groups[index].show = first }
            }
        }
        if groups.isEmpty { groups = [LotteryGroup(id: first, show: first, choices: [LotteryChoice()])] }
        keepCodes(to: groups.map(\.id))
        for show in wanted where !held.contains(show) { addGroups(for: show) }
        together(on: first)
    }

    /// Gives the round one more show, `id` — beside `event`, which it is
    /// written on, where it was for that one alone.
    mutating func addShow(_ id: String, besides event: String) {
        setShows((spansShows ? shows : [event]) + [id])
    }

    /// Adds a group for `show`, or for a pass — for what the last one is for,
    /// where nothing is named — with one choice to fill in, which every code
    /// goes in for. `event` is the one the round is written on.
    @discardableResult
    mutating func addGroup(for show: String? = nil, on event: String) -> LotteryGroup.ID {
        apart(on: event)
        let show = show.flatMap { canApply(for: $0) ? $0 : nil } ?? groups.last?.show ?? event
        let quantity = groups.last?.choices.last?.quantity ?? 1
        let group = LotteryGroup(id: freshID(for: show), show: show, choices: [LotteryChoice(quantity: quantity)])
        groups.append(group)
        putCodes(in: group.id)
        return group.id
    }

    /// Takes a group out, where there is another to keep.
    mutating func removeGroup(_ id: LotteryGroup.ID) {
        guard groups.count > 1, let at = groups.firstIndex(where: { $0.id == id }) else { return }
        let show = groups.remove(at: at).show
        keepCodes(to: groups.map(\.id))
        if !spansShows { together(on: show) }
    }

    /// Has a group be for `show`, or for a pass.
    mutating func setShow(_ show: String, of id: LotteryGroup.ID) {
        guard canApply(for: show), let at = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[at].show = show
        keepOneWin(of: id)
    }

    /// The day of the show this is for, as `event`, the one it is read on,
    /// has it (``Event/localDay``), past which nothing of it is set: a group's
    /// own show's, and the last of them for a pass and for what the round's
    /// groups share. Nil where one of them is a show `named` can't give, whose
    /// day nobody here knows.
    func lastDay(on event: Event, named: (Event.ID) -> Event?) -> Date? {
        let ids = part.flatMap { $0.show == LotteryGroup.pass ? nil : [$0.show] } ?? (spansShows ? shows : [event.id])
        let days = ids.map { $0 == event.id ? event.localDay : named($0)?.localDay }
        return days.contains(nil) ? nil : days.compactMap(\.self).max()
    }

    /// Whether `show` is one of the round's shows, or a pass for several.
    private func canApply(for show: String) -> Bool {
        spansShows ? show == LotteryGroup.pass || shows.contains(show) : show != LotteryGroup.pass
    }

    /// The groups of the first show again for `show`, still to come: what one
    /// day is applied for is nearly always the other's too (Shawn). None
    /// where only a pass is applied for, which `show` is then in.
    private mutating func addGroups(for show: String) {
        guard let alike = groups.first(where: { !$0.isPass })?.show else { return }
        for group in groups.filter({ $0.show == alike }) {
            let copy = LotteryGroup(id: freshID(for: show), show: show,
                                    choices: group.choices.map {
                                        LotteryChoice(seatClass: $0.seatClass, quantity: $0.quantity)
                                    })
            groups.insert(copy, at: groups.firstIndex(where: \.isPass) ?? groups.endIndex)
            putCodes(in: copy.id)
        }
    }

    private func freshID(for show: String) -> LotteryGroup.ID {
        groups.contains { $0.id == show } ? UUID().uuidString : show
    }

    /// Puts the groups in the order of their shows in `shows` — by date — and
    /// a pass's last, those of one show as they were added; and with them what
    /// each code goes in for, which is entered in that order.
    mutating func orderGroups(by shows: [String]) {
        func place(_ group: LotteryGroup) -> Int { shows.firstIndex(of: group.show) ?? shows.endIndex }
        groups = groups.sortedIndirectly { place($0) < place($1) }
        orderCodes()
    }

    /// With its groups apart, the round's own answers say nothing.
    private mutating func apart(on event: String) {
        guard groups.isEmpty else { return }
        keepCodes(to: [event])
        groups = [LotteryGroup(id: event, show: event, choices: choices,
                               result: result, payment: payment, pickup: pickup)]
        clearOwnAnswers()
    }

    /// One group left of a round of one event is the round itself again.
    private mutating func together(on event: String) {
        guard !spansShows, groups.count == 1 else { return }
        let only = groups[0]
        choices = only.choices
        result = only.result
        payment = only.payment
        pickup = only.pickup
        groups = []
        for index in codes.indices {
            codes[index].entered = codes[index].entered.isEmpty ? [] : [event]
            codes[index].groups = [event]
        }
    }

    mutating func clearOwnAnswers() {
        choices = []
        result = .pending
        payment = nil
        pickup = nil
    }
}

// MARK: - Changed in two places

nonisolated extension LotteryEntry {
    /// This round, as it now stands, with what `edited` was changed in since
    /// `original` — the copy of it a page had open — laid over it answer by
    /// answer, its groups, choices and codes one by one. A result or a payment
    /// that came in meanwhile, from a notification or another device, stays
    /// where the page left it alone. Where both gave an answer, the page's is
    /// the reader's last word.
    func applying(changesFrom original: LotteryEntry, to edited: LotteryEntry) -> LotteryEntry {
        guard self != original else { return edited }
        guard edited != original else { return self }
        // On one footing: a round of one group has it apart where another of
        // the three does.
        let others = [original, edited, self].flatMap(\.groups)
        let now = apart(like: others), before = original.apart(like: others), after = edited.apart(like: others)
        func isChanged(_ answer: KeyPath<LotteryEntry, some Equatable>) -> Bool {
            after[keyPath: answer] != before[keyPath: answer]
        }

        var round = now
        if isChanged(\.round) || isChanged(\.firstCome) {
            (round.round, round.firstCome) = (after.round, after.firstCome)
        }
        if isChanged(\.day) || isChanged(\.minute) { (round.day, round.minute) = (after.day, after.minute) }
        if isChanged(\.applications) { round.applications = after.applications }
        if isChanged(\.opens) { round.opens = after.opens }
        if isChanged(\.deadline) { round.deadline = after.deadline }
        if isChanged(\.link) { round.link = after.link }
        if isChanged(\.cost) || isChanged(\.currency) { (round.cost, round.currency) = (after.cost, after.currency) }
        if isChanged(\.lotteryCost) { round.lotteryCost = after.lotteryCost }
        if isChanged(\.markup) { round.markup = after.markup }
        round.codes = Self.codes(of: now, changedFrom: before, to: after)

        guard !others.isEmpty else {
            let own = now.asOne.applying(changesFrom: before.asOne, to: after.asOne)
            (round.choices, round.result) = (own.choices, own.result)
            (round.payment, round.pickup) = (own.payment, own.pickup)
            round.countCodes()
            return round
        }
        let shows = Self.names(now.showsNamed, changedFrom: before.showsNamed, to: after.showsNamed)
        round.shows = shows.count > 1 ? shows : []
        round.groups = Self.inOrder(of: after.groups, since: before.groups, Tracking.list(
            now.groups, changedFrom: before.groups, to: after.groups) { $0.applying(changesFrom: $1, to: $2) })
        round.groups.removeAll { $0.isPass ? shows.isEmpty : !shows.contains($0.show) }
        // Each took off the show the other kept: the page's word.
        guard !round.groups.isEmpty else { return edited }
        if let only = shows.first, shows.count == 1 {
            for index in round.groups.indices { round.groups[index].show = only }
        }
        for group in after.groups where group.isWon && before.groups.first(where: { $0.id == group.id })?.isWon != true {
            round.keepOneWin(of: group.id)
        }
        round.keepCodes(to: round.groups.map(\.id))
        round.orderCodes()
        round.countCodes()
        round.together(on: round.groups[0].show)
        return round
    }

    /// This with its one group apart, by the name `others` has it: the group
    /// with a choice of this one's, else one for the event it is read on —
    /// which is a group of its own where that show's was taken out elsewhere,
    /// never another show's: a win given here was put down to that show.
    private func apart(like others: [LotteryGroup]) -> LotteryEntry {
        guard groups.isEmpty, !others.isEmpty else { return self }
        let own = Set(choices.map(\.id))
        guard let same = others.first(where: { $0.choices.contains { own.contains($0.id) } })
                ?? others.first(where: { $0.show == readOn })
                ?? readOn.map({ LotteryGroup(id: $0, show: $0) }) ?? others.first else { return self }
        var round = self
        round.apart(on: same.id)
        round.groups[0].show = same.isPass ? readOn ?? same.show : same.show
        return round
    }

    /// The events it is for, the one it is written on named too where it is
    /// for that alone.
    private var showsNamed: [String] { spansShows ? shows : groups.first.map { [$0.show] } ?? [] }

    /// The codes of `now` with those `after` was changed in since `before`: a
    /// code the other took in meanwhile is not added twice, and one added on
    /// either side goes in for the groups added on the other.
    private static func codes(of now: LotteryEntry, changedFrom before: LotteryEntry,
                              to after: LotteryEntry) -> [SerialCode] {
        let list = Tracking.list(now.codes, changedFrom: before.codes, to: after.codes) { held, was, code in
            var merged = held
            if code.code != was.code { merged.code = code.code }
            merged.groups = names(held.groups, changedFrom: was.groups, to: code.groups)
            merged.entered = names(held.entered, changedFrom: was.entered, to: code.entered)
            return merged
        }
        let held = Set(now.codes.map(\.id))
        let texts = Set(now.codes.map { SerialCodeText.comparable($0.code) })
        let known = Set(before.codes.map(\.id))
        let groups = Set(before.groups.map(\.id))
        return inOrder(of: after.codes, since: before.codes, list).compactMap { code in
            guard !known.contains(code.id) else { return code }
            if !held.contains(code.id), texts.contains(SerialCodeText.comparable(code.code)) { return nil }
            var code = code
            for group in (held.contains(code.id) ? after : now).groups.map(\.id)
            where !groups.contains(group) && !code.groups.contains(group) {
                code.groups.append(group)
            }
            return code
        }
    }

    /// `current` with the names `edited` added to `original` added, and those
    /// it took out taken out, in its order.
    private static func names(_ current: [String], changedFrom original: [String], to edited: [String]) -> [String] {
        guard edited != original else { return current }
        return edited.filter { !original.contains($0) || current.contains($0) }
            + current.filter { !original.contains($0) && !edited.contains($0) }
    }

    /// `list` in the order `edited` has its items, any it has not after them —
    /// or as it is, where that is `original`'s order still.
    fileprivate static func inOrder<Item: Identifiable>(of edited: [Item], since original: [Item],
                                                        _ list: [Item]) -> [Item] {
        let order = edited.map(\.id)
        guard order != original.map(\.id) else { return list }
        func place(_ item: Item) -> Int { order.firstIndex(of: item.id) ?? order.endIndex }
        return list.sortedIndirectly { place($0) < place($1) }
    }
}

private nonisolated extension LotteryGroup {
    /// The same of a group (``LotteryEntry/applying(changesFrom:to:)``).
    func applying(changesFrom original: LotteryGroup, to edited: LotteryGroup) -> LotteryGroup {
        var group = self
        if edited.show != original.show { group.show = edited.show }
        if edited.result != original.result { group.result = edited.result }
        if edited.payment != original.payment { group.payment = edited.payment }
        if edited.pickup != original.pickup { group.pickup = edited.pickup }
        group.choices = LotteryEntry.inOrder(of: edited.choices, since: original.choices, Tracking.list(
            choices, changedFrom: original.choices, to: edited.choices))
        // What it was won with stays with the win, whichever side gave the win
        // and whichever took the choice off.
        if let id = group.result.choice, !group.choices.contains(where: { $0.id == id }),
           let won = (choices + edited.choices).first(where: { $0.id == id }) {
            group.choices.append(won)
        }
        return group
    }
}

// MARK: - Rounds from before them

nonisolated extension LotteryEntry {
    /// Draws a round for several shows apart that was written with one
    /// result for them all, as an earlier build did, its choices ranked
    /// across them and one naming no show for a pass: a group for each show,
    /// and for the pass.
    ///
    /// A win was one choice's: the group it was for won, with the payment, and
    /// the rest lost. A choice naming no show is the pass's where that won or
    /// has a price; otherwise nobody said so — it was only what a second show
    /// made of it — and it is each show's.
    mutating func drawApart() {
        guard spansShows, groups.isEmpty else { return }
        var won: LotteryChoice?
        var isWon = false
        if case .won(let id) = outcome {
            isWon = true
            won = choices.first { $0.id == id }
        }
        func show(of choice: LotteryChoice?) -> String? { choice?.show.flatMap { shows.contains($0) ? $0 : nil } }
        let opensPass = cost != nil || (isWon && show(of: won) == nil)
            || choices.contains { $0.show == LotteryGroup.pass }
        let wonShow = isWon ? show(of: won) ?? LotteryGroup.pass : nil

        func own(_ target: String) -> [LotteryChoice] {
            choices.compactMap { choice in
                let named = show(of: choice) ?? (opensPass ? LotteryGroup.pass : nil)
                guard named == nil || named == target else { return nil }
                let id = named == nil ? Self.id(of: target, in: choice.id) : choice.id
                return LotteryChoice(id: id, seatClass: choice.seatClass, quantity: choice.quantity)
            }
        }
        var applied = opensPass ? shows.filter { !own($0).isEmpty } + [LotteryGroup.pass] : shows
        // A seat got first come is one group's; nobody lost the others.
        if isFirstCome, let wonShow { applied = [wonShow] }
        let holder = wonShow ?? applied.first
        groups = applied.map { show in
            var group = LotteryGroup(id: show, show: show, choices: own(show),
                                     result: isWon && show != wonShow ? .lost : result)
            if show == holder { (group.payment, group.pickup) = (payment, pickup) }
            return group
        }
        clearOwnAnswers()
        keepCodes(to: groups.map(\.id))
    }

    /// The groups' answers put as one, for the keys a build from before them
    /// reads: their choices one after another, each naming its show, how it
    /// went, and a win's steps.
    var asOne: LotteryGroup {
        guard !groups.isEmpty else {
            return LotteryGroup(id: "", show: "", choices: choices, result: result,
                                payment: payment, pickup: pickup)
        }
        let won = groups.first(where: \.isWon)
        let choices = groups.flatMap { group in
            group.choices.map { choice in
                var choice = choice
                if spansShows { choice.show = group.show }
                return choice
            }
        }
        return LotteryGroup(id: "", show: "",
                            choices: choices,
                            result: won?.result ?? (groups.contains { $0.result == .pending } ? .pending : .lost),
                            payment: won?.payment, pickup: won?.pickup)
    }
}

// MARK: - A record's

nonisolated extension Tracking {
    /// The rounds as the event reads them, each group a round of its own
    /// (``LotteryEntry/draws``): **what everything reads of how the reader's
    /// rounds went** — the ticket, the to-dos, the Passport, the
    /// notifications. ``lotteries`` is the rounds as written.
    var draws: [LotteryEntry] { Self.draws(of: lotteries) }

    /// The draws of `rounds`, in their order. A round with no groups is its
    /// own one draw, so rounds with none among them are handed back as they
    /// are: every list over the library asks this of every event in it.
    static func draws(of rounds: [LotteryEntry]) -> [LotteryEntry] {
        rounds.contains { !$0.groups.isEmpty } ? rounds.flatMap(\.draws) : rounds
    }

    /// The round `id` names, by its own id or one of its draws'.
    func round(holding id: LotteryEntry.ID) -> LotteryEntry? {
        lotteries.first { round in round.id == id || round.everyDraw.contains { $0.id == id } }
    }

    /// This, with the round or the draw `id` changed by `change` — and
    /// nothing, where no such round is here.
    func updatingLottery(_ id: LotteryEntry.ID, _ change: (inout LotteryEntry) -> Void) -> Tracking {
        var record = self
        if let index = lotteries.firstIndex(where: { $0.id == id }) {
            change(&record.lotteries[index])
            return record
        }
        for index in lotteries.indices {
            guard let draw = lotteries[index].everyDraw.first(where: { $0.id == id }) else { continue }
            record.lotteries[index].change(draw.part, change)
            break
        }
        return record
    }
}

// MARK: - Coding

nonisolated extension LotteryGroup: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, show, choices, result, wonChoice, payment, pickup
    }

    init(from decoder: any Decoder) throws {
        let record = try decoder.container(keyedBy: CodingKeys.self)
        show = try record.decode(String.self, forKey: .show)
        id = try record.decodeIfPresent(String.self, forKey: .id) ?? show
        choices = try record.decodeIfPresent([LotteryChoice].self, forKey: .choices) ?? []
        result = try LotteryResult(named: record.decodeIfPresent(String.self, forKey: .result),
                                   choice: record.decodeIfPresent(UUID.self, forKey: .wonChoice))
        payment = (try? record.decodeIfPresent(TicketMoment.self, forKey: .payment)) ?? nil
        pickup = (try? record.decodeIfPresent(TicketMoment.self, forKey: .pickup)) ?? nil
    }

    func encode(to encoder: any Encoder) throws {
        var record = encoder.container(keyedBy: CodingKeys.self)
        if id != show { try record.encode(id, forKey: .id) }
        try record.encode(show, forKey: .show)
        if !choices.isEmpty { try record.encode(choices, forKey: .choices) }
        try record.encode(result.name, forKey: .result)
        try record.encodeIfPresent(result.choice, forKey: .wonChoice)
        try record.encodeIfPresent(payment, forKey: .payment)
        try record.encodeIfPresent(pickup, forKey: .pickup)
    }
}

/// The round's count as each of its groups is written with it: where a build
/// that asked it of every group reads it, and where a round one wrote has it
/// (``LotteryEntry/init(from:)``).
nonisolated struct CountedGroup: Codable {
    private enum CodingKeys: String, CodingKey {
        case applications
    }

    /// Nil where all that is wanted is the count.
    let group: LotteryGroup?
    let applications: Int?

    init(_ group: LotteryGroup, applications: Int) {
        self.group = group
        self.applications = applications
    }

    init(from decoder: any Decoder) throws {
        group = nil
        applications = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Int.self, forKey: .applications)
    }

    func encode(to encoder: any Encoder) throws {
        try group?.encode(to: encoder)
        var record = encoder.container(keyedBy: CodingKeys.self)
        try record.encodeIfPresent(applications, forKey: .applications)
    }
}

nonisolated extension LotteryResult {
    /// As a round's JSON names it, with the choice of a win beside it. One a
    /// later build names is read as still to come rather than as a reason to
    /// drop the record.
    init(named name: String?, choice: LotteryChoice.ID?) {
        self = switch name {
        case "won": .won(choice)
        case "lost": .lost
        default: .pending
        }
    }

    var name: String {
        switch self {
        case .pending: "pending"
        case .won: "won"
        case .lost: "lost"
        }
    }

    var choice: LotteryChoice.ID? {
        if case .won(let choice) = self { return choice }
        return nil
    }
}
