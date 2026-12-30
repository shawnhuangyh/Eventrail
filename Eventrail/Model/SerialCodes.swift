import Foundation

/// A code a lottery round is applied for with — a CD's or a Blu-ray's
/// シリアルナンバー, read off a photo of the slip or pasted
/// (``SerialCodeScanner``) — and which of the round's groups it has been put
/// in for.
///
/// A play guide takes one code per application and one group per application —
/// DAY1 S席, DAY1 一般席, DAY2 S席, a pass (``LotteryGroup``) — all on one
/// page, so a code good for four of them is four entries made one at a time.
/// What the round's Serial Codes page follows (``SerialCodesView``): the
/// entries still to make, in order (``LotteryEntry/codeEntries``).
///
/// Kept on the round (``LotteryEntry/codes``), in its JSON.
nonisolated struct SerialCode: Hashable, Identifiable, Sendable {
    var id = UUID()
    /// As printed, hyphens and case included: what is pasted into the page.
    var code: String
    /// The groups it goes in for, in the order it is put in for them
    /// (``LotteryGroup/id``) — on a round of one group, which has no list of
    /// them, the event the round is written on.
    var groups: [LotteryGroup.ID]
    /// Those of ``groups`` the reader said it went in for.
    var entered: [LotteryGroup.ID] = []

    /// Whether it went in for every group it is for.
    var isFinished: Bool { groups.allSatisfy(entered.contains) }

    /// Whether `group` can be taken off it with nothing lost.
    func canLeaveOut(_ group: LotteryGroup.ID) -> Bool {
        groups.contains(group) && groups.count > 1 && !entered.contains(group)
    }
}

/// One application to make, or made: a code, for one group.
nonisolated struct CodeEntry: Hashable, Identifiable, Sendable {
    let codeID: SerialCode.ID
    /// The code's place on the round, counted from one.
    let number: Int
    let code: String
    let group: LotteryGroup.ID
    let isEntered: Bool

    var id: String { "\(codeID.uuidString)/\(group)" }
}

nonisolated extension LotteryEntry {
    /// Every application its codes make, code by code, each for its groups in
    /// order: Code 1 for DAY1, Code 1 for DAY2, Code 2 for DAY1.
    var codeEntries: [CodeEntry] {
        codes.enumerated().flatMap { index, code in
            code.groups.map {
                CodeEntry(codeID: code.id, number: index + 1, code: code.code, group: $0,
                          isEntered: code.entered.contains($0))
            }
        }
    }

    /// The first application still to make; nil with every one made, or no
    /// codes.
    var nextCodeEntry: CodeEntry? { codeEntries.first { !$0.isEntered } }

    /// The application to make once `entry` is.
    func nextCodeEntry(besides entry: CodeEntry) -> CodeEntry? {
        codeEntries.first { !$0.isEntered && $0.id != entry.id }
    }

    /// Adds `codes`, each to go in for `groups`, after those already here —
    /// one already here, as read or as it may be misread
    /// (``SerialCodeText/comparable(_:)``), left as it is.
    mutating func addCodes(_ codes: [String], for groups: [LotteryGroup.ID]) {
        var held = Set(self.codes.map { SerialCodeText.comparable($0.code) })
        for code in codes where held.insert(SerialCodeText.comparable(code)).inserted {
            self.codes.append(SerialCode(code: code, groups: groups))
        }
        countCodes()
    }

    /// Takes the codes, and the shows, that `edited` was given since
    /// `original`, a copy of this round Add Codes had open — and nothing else
    /// of it: a result or a payment that came in for the round meanwhile, from
    /// a notification or another device, stays. `event` is the one the round
    /// is written on.
    ///
    /// Each code goes in for the round's groups as they now stand, but for
    /// those it was left out of.
    mutating func takeCodes(from edited: LotteryEntry, since original: LotteryEntry, on event: String) {
        guard self != original else {
            self = edited
            return
        }
        for show in edited.shows where show != event && !original.shows.contains(show) && !shows.contains(show) {
            addShow(show, besides: event)
        }
        let held = Set(original.codes.map(\.id))
        let offered = Set(edited.groups.map(\.id))
        let standing = groups.isEmpty ? [event] : groups.map(\.id)
        for code in edited.codes where !held.contains(code.id) {
            let leftOut = offered.subtracting(code.groups)
            let wanted = standing.filter { !leftOut.contains($0) }
            addCodes([code.code], for: wanted.isEmpty ? standing : wanted)
        }
    }

    /// Says whether a code went in for one of its groups.
    mutating func setEntered(_ isEntered: Bool, code id: SerialCode.ID, for group: LotteryGroup.ID) {
        changeCode(id) { code in
            // In the groups' own order, so the same marks are the same text.
            code.entered = code.groups.filter { $0 == group ? isEntered : code.entered.contains($0) }
        }
    }

    /// Has a code go in for `groups` — never for none — its marks kept for
    /// those it already did.
    mutating func setCodeGroups(_ groups: [LotteryGroup.ID], of id: SerialCode.ID) {
        guard !groups.isEmpty else { return }
        changeCode(id) { code in
            code.groups = groups
            code.entered = groups.filter(code.entered.contains)
        }
    }

    /// Has every code go in for `group`: a group added is one more thing the
    /// slips in hand are good for (Shawn), and one tap puts it back on them.
    mutating func putCodes(in group: LotteryGroup.ID) {
        for index in codes.indices where !codes[index].groups.contains(group) {
            codes[index].groups.append(group)
        }
        orderCodes()
    }

    /// Takes `group` off every code it can be taken off: not one that has
    /// gone in for it already, nor one that goes in for nothing else.
    mutating func leaveCodesOut(of group: LotteryGroup.ID) {
        for index in codes.indices where codes[index].canLeaveOut(group) {
            codes[index].groups.removeAll { $0 == group }
        }
    }

    /// Writes a code again, as the reader read it.
    mutating func setCode(_ text: String, of id: SerialCode.ID) {
        changeCode(id) { $0.code = text }
    }

    mutating func removeCode(_ id: SerialCode.ID) {
        codes.removeAll { $0.id == id }
        countCodes()
    }

    /// Puts a code just taken out back at `index`, as it was marked — for the
    /// groups the round still has — unless it has been added again since.
    mutating func putBack(_ code: SerialCode, at index: Int) {
        let text = SerialCodeText.comparable(code.code)
        guard !codes.contains(where: { $0.id == code.id || SerialCodeText.comparable($0.code) == text }) else { return }
        codes.insert(code, at: min(index, codes.count))
        keepCodes(to: groups.map(\.id))
        countCodes()
    }

    /// Takes `groups` — the round's, as they now stand — as all its codes can
    /// go in for: one no longer the round's is no code's, and a code left
    /// with none is for every one of them.
    mutating func keepCodes(to groups: [LotteryGroup.ID]) {
        guard !codes.isEmpty, !groups.isEmpty else { return }
        for index in codes.indices {
            let kept = codes[index].groups.filter(groups.contains)
            codes[index].groups = kept.isEmpty ? groups : kept
            codes[index].entered.removeAll { !groups.contains($0) }
        }
    }

    /// Puts what each code goes in for in the order the round has its groups.
    mutating func orderCodes() {
        let order = groups.map(\.id)
        for index in codes.indices where !order.isEmpty {
            codes[index].groups = order.filter(codes[index].groups.contains)
            codes[index].entered = order.filter(codes[index].entered.contains)
        }
    }

    /// The count of entries follows the codes: one for each, whichever of the
    /// round's groups it goes in for (Shawn). Left as it is with none — how
    /// many times the reader applied is still theirs to say.
    private mutating func countCodes() {
        if !codes.isEmpty { applications = min(codes.count, Self.mostApplications) }
    }

    private mutating func changeCode(_ id: SerialCode.ID, _ change: (inout SerialCode) -> Void) {
        guard let index = codes.firstIndex(where: { $0.id == id }) else { return }
        change(&codes[index])
    }
}

nonisolated extension SerialCode: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, code, entered
        /// A show's first group has the show's id, as each once did.
        case groups = "shows"
    }

    init(from decoder: any Decoder) throws {
        let record = try decoder.container(keyedBy: CodingKeys.self)
        id = try record.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        code = try record.decode(String.self, forKey: .code)
        groups = try record.decodeIfPresent([LotteryGroup.ID].self, forKey: .groups) ?? []
        entered = try record.decodeIfPresent([LotteryGroup.ID].self, forKey: .entered) ?? []
    }

    func encode(to encoder: any Encoder) throws {
        var record = encoder.container(keyedBy: CodingKeys.self)
        try record.encode(id, forKey: .id)
        try record.encode(code, forKey: .code)
        try record.encode(groups, forKey: .groups)
        if !entered.isEmpty { try record.encode(entered, forKey: .entered) }
    }
}
