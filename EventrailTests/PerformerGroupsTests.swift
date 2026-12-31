import Foundation
import Testing
@testable import Eventrail

/// Who counts for an event once the reader has said who is in a group: the
/// group and the members billed beside it once, by group or by member.
struct PerformerGroupsTests {
    static let mygo = PerformerGroup(name: "MyGO!!!!!", members: ["羊宮妃那", "立石凛", "青木陽菜", "小日向美香", "林鼓子"])
    static let roselia = PerformerGroup(name: "Roselia", members: ["相羽あいな", "工藤晴香", "中島由貴", "櫻川めぐ", "志崎樹里"])

    let groups = PerformerGroups([Self.mygo, Self.roselia])

    /// The band's live: the band and all five billed.
    let live = Fixtures.event(id: "live", performers: ["MyGO!!!!!"] + PerformerGroupsTests.mygo.members)
    /// A stage greeting billed as the band and the two who came.
    let greeting = Fixtures.event(id: "greeting", performers: ["MyGO!!!!!", "羊宮妃那", "立石凛"])
    /// A screening billed as the band alone.
    let screening = Fixtures.event(id: "screening", performers: ["MyGO!!!!!"])
    /// A member's own event, with a guest from outside any group.
    let solo = Fixtures.event(id: "solo", performers: ["羊宮妃那", "水瀬いのり"])

    @Test func byGroupAMemberBilledBesideTheGroupCountsUnderIt() {
        #expect(groups.names(on: live, counting: .groups) == ["MyGO!!!!!"])
        #expect(groups.names(on: greeting, counting: .groups) == ["MyGO!!!!!"])
        #expect(groups.names(on: screening, counting: .groups) == ["MyGO!!!!!"])
        // Without the group on the bill, a member is themselves.
        #expect(groups.names(on: solo, counting: .groups) == ["羊宮妃那", "水瀬いのり"])
    }

    @Test func byMemberAGroupCountsForThePeopleInIt() {
        #expect(groups.names(on: live, counting: .members) == Set(Self.mygo.members))
        // The page named who came: those two, and not the other three.
        #expect(groups.names(on: greeting, counting: .members) == ["羊宮妃那", "立石凛"])
        // Billed alone, the group is all of them.
        #expect(groups.names(on: screening, counting: .members) == Set(Self.mygo.members))
        #expect(groups.names(on: solo, counting: .members) == ["羊宮妃那", "水瀬いのり"])
    }

    @Test func withNoGroupsTheBillIsCountedAsItStands() {
        #expect(PerformerGroups.none.names(on: live, counting: .groups) == Set(live.performers.map(\.name)))
        #expect(PerformerGroups.none.names(on: live, counting: .members) == Set(live.performers.map(\.name)))
    }

    /// Two groups on one bill — a BanG Dream! festival — each takes its own.
    @Test func twoGroupsOnOneBillEachTakeTheirOwn() {
        let festival = Fixtures.event(id: "fes", performers: ["MyGO!!!!!", "Roselia", "羊宮妃那", "相羽あいな", "愛美"])
        #expect(groups.names(on: festival, counting: .groups) == ["MyGO!!!!!", "Roselia", "愛美"])
        #expect(groups.names(on: festival, counting: .members) == ["羊宮妃那", "相羽あいな", "愛美"])
    }

    /// A bill laid out: each member under the group of theirs billed with
    /// them, in the bill's order, and everybody on it once.
    @Test func aBillIsLaidOutWithMembersUnderTheirGroup() {
        func laidOut(_ event: Event, by groups: PerformerGroups) -> [[String]] {
            groups.lines(of: event).map { [$0.performer.name] + $0.members.map(\.name) }
        }
        #expect(laidOut(live, by: groups) == [["MyGO!!!!!"] + Self.mygo.members])
        #expect(laidOut(greeting, by: groups) == [["MyGO!!!!!", "羊宮妃那", "立石凛"]])
        #expect(laidOut(screening, by: groups) == [["MyGO!!!!!"]])
        #expect(laidOut(solo, by: groups) == [["羊宮妃那"], ["水瀬いのり"]])
        #expect(laidOut(live, by: .none) == live.performers.map { [$0.name] })
        // A guest keeps their place, and a member billed first still goes under.
        let festival = Fixtures.event(id: "fes", performers: ["相羽あいな", "MyGO!!!!!", "羊宮妃那", "愛美", "Roselia", "工藤晴香"])
        #expect(laidOut(festival, by: groups)
            == [["MyGO!!!!!", "羊宮妃那"], ["愛美"], ["Roselia", "相羽あいな", "工藤晴香"]])
        // In two groups on the bill: under the one billed last before them.
        let units = PerformerGroups([PerformerGroup(name: "Band", members: ["A", "B"]),
                                     PerformerGroup(name: "Unit", members: ["A"])])
        let both = Fixtures.event(id: "both", performers: ["Band", "B", "Unit", "A"])
        #expect(laidOut(both, by: units) == [["Band", "B"], ["Unit", "A"]])
    }

    /// Their own page counts every event a member was at: billed, or their
    /// group billed for all of them.
    @Test func aMembersOwnPageCountsTheirGroupBilledAlone() {
        #expect(groups.isBilled("立石凛", on: screening))
        #expect(groups.isBilled("立石凛", on: greeting))
        #expect(!groups.isBilled("青木陽菜", on: greeting))
        #expect(groups.isBilled("MyGO!!!!!", on: live))
        #expect(!groups.isBilled("MyGO!!!!!", on: solo))
    }

    /// A group is never in another, and a group with nobody in it is none.
    @Test func aGroupIsNeverInAnother() {
        let kept = PerformerGroups([
            PerformerGroup(name: "Aqours", members: ["CYaRon!", "伊波杏樹", "伊波杏樹"]),
            PerformerGroup(name: "CYaRon!", members: ["伊波杏樹", "降幡愛"]),
            PerformerGroup(name: "Empty", members: []),
            PerformerGroup(name: "Aqours", members: ["someone else"]),
        ])
        #expect(kept.groups.map(\.name) == ["Aqours", "CYaRon!"])
        #expect(kept.group(named: "Aqours")?.members == ["伊波杏樹"])
        #expect(kept.groups(of: "伊波杏樹") == ["Aqours", "CYaRon!"])
        let bill = Fixtures.event(performers: ["Aqours", "CYaRon!", "伊波杏樹", "降幡愛"])
        #expect(kept.names(on: bill, counting: .groups) == ["Aqours", "CYaRon!"])
        #expect(kept.names(on: bill, counting: .members) == ["伊波杏樹", "降幡愛"])
    }

    @Test func settingMembersKeepsTheGroupsPlace() {
        let kept = [Self.mygo, Self.roselia]
        let moved = PerformerGroups.setting(["相羽あいな"], of: "Roselia", in: kept)
        #expect(moved.map(\.name) == ["MyGO!!!!!", "Roselia"])
        #expect(moved[1].members == ["相羽あいな"])
        let added = PerformerGroups.setting(["A"], of: "New", in: kept)
        #expect(added.map(\.name) == ["MyGO!!!!!", "Roselia", "New"])
        // Nobody in it: no group, kept as a name turned down.
        let deleted = PerformerGroups(PerformerGroups.setting([], of: "MyGO!!!!!", in: kept))
        #expect(deleted.groups.map(\.name) == ["Roselia"])
        #expect(deleted.dismissed == ["MyGO!!!!!"])
        #expect(deleted.kept.map(\.name) == ["MyGO!!!!!", "Roselia"])
        // And named again, a group again.
        let again = PerformerGroups(PerformerGroups.setting(["羊宮妃那"], of: "MyGO!!!!!", in: deleted.kept))
        #expect(again.groups.map(\.name) == ["MyGO!!!!!", "Roselia"])
        #expect(again.dismissed.isEmpty)
    }

    /// Undone, a name turned down may be suggested again, and a group made of
    /// it meanwhile stays.
    @Test func aNameTurnedDownIsTakenBack() {
        let kept = [PerformerGroup(name: "MyGO!!!!!", members: []), Self.roselia]
        #expect(PerformerGroups.suggesting("MyGO!!!!!", in: kept) == [Self.roselia])
        #expect(PerformerGroups.suggesting("Roselia", in: kept) == kept)
    }

    /// A name turned down is no group, and can still be somebody's member.
    @Test func aNameTurnedDownIsNoGroup() {
        let kept = PerformerGroups([PerformerGroup(name: "相羽あいな", members: []), Self.roselia])
        #expect(kept.groups.map(\.name) == ["Roselia"])
        #expect(kept.group(named: "Roselia")?.members.first == "相羽あいな")
        #expect(kept.dismissed == ["相羽あいな"])
    }

    @Test func theColumnReadsBackWhatItWrote() {
        let text = PerformerGroupText.text(of: [Self.mygo, Self.roselia])
        #expect(PerformerGroupText.groups(inText: text) == [Self.mygo, Self.roselia])
        #expect(PerformerGroupText.text(of: []) == "")
        #expect(PerformerGroupText.groups(inText: "").isEmpty)
        #expect(PerformerGroupText.groups(inText: "not json").isEmpty)
    }

    // MARK: - Picking the members

    @Test func candidatesAreTheNamesBilledBesideTheGroupMostOftenFirst() {
        let none = PerformerGroups.none
        let events = [live, greeting, screening, solo, live]
        let candidates = none.candidates(for: "MyGO!!!!!", in: events)
        // The live once though it is listed twice; as often billed, the
        // earlier on the bills first.
        #expect(candidates.prefix(2).map(\.name) == ["羊宮妃那", "立石凛"])
        #expect(candidates.first?.together == 2)
        #expect(candidates.first { $0.name == "林鼓子" }?.together == 1)
        #expect(!candidates.contains { $0.name == "水瀬いのり" })
        // Another group is never offered.
        let festival = Fixtures.event(id: "fes", performers: ["MyGO!!!!!", "Roselia", "相羽あいな"])
        #expect(!PerformerGroups([Self.roselia]).candidates(for: "MyGO!!!!!", in: [festival])
            .contains { $0.name == "Roselia" })
    }

    /// As often billed beside it, the members stand in the order the bills
    /// put them rather than by name.
    @Test func candidatesAsOftenBilledKeepTheBillsOrder() {
        let live = Fixtures.event(id: "r", performers: ["Roselia"] + Self.roselia.members)
        #expect(PerformerGroups.none.candidates(for: "Roselia", in: [live]).map(\.name) == Self.roselia.members)
    }

    /// The guess is a share of the bills the group shares with anybody: a
    /// screening billed as the band alone says nothing of who is in it.
    @Test func aGroupBilledAloneSaysNothingOfItsMembers() {
        #expect(PerformerGroups.sharedBills(of: "MyGO!!!!!", in: [live, greeting, screening, solo, live]) == 2)
    }

    @Test func suggestedAreThoseOnHalfTheBillsOrMore() {
        let candidates = [GroupCandidate(name: "A", together: 9), GroupCandidate(name: "B", together: 5),
                          GroupCandidate(name: "C", together: 4), GroupCandidate(name: "D", together: 1)]
        #expect(PerformerGroups.suggested(candidates, of: 10).map(\.name) == ["A", "B"])
        // Not from one bill alone.
        #expect(PerformerGroups.suggested([GroupCandidate(name: "A", together: 1)], of: 1).isEmpty)
    }

    // MARK: - Finding groups

    /// Three Roselia lives, two MyGO!!!!! lives and a stage greeting, a
    /// screening and a solo event, and the same two billed together thrice.
    static let library: [Event] = {
        let roselia = (1 ... 3).map { Fixtures.event(id: "r\($0)", performers: ["Roselia"] + PerformerGroupsTests.roselia.members) }
        let mygo = (1 ... 2).map { Fixtures.event(id: "m\($0)", performers: ["MyGO!!!!!"] + PerformerGroupsTests.mygo.members) }
        let others = [
            Fixtures.event(id: "g", performers: ["MyGO!!!!!", "羊宮妃那", "立石凛"]),
            Fixtures.event(id: "s", performers: ["MyGO!!!!!"]),
            Fixtures.event(id: "solo", performers: ["羊宮妃那", "水瀬いのり"]),
        ] + (1 ... 3).map { Fixtures.event(id: "p\($0)", performers: ["A", "B"]) }
        return roselia + mygo + others
    }()

    /// A band is billed before its members; a member billed before the rest
    /// of them is the band's, not a group of their own.
    @Test func groupsAreFoundByWhoIsBilledAfterThem() {
        let found = PerformerGroups.none.suggestions(in: Self.library)
        #expect(found.map(\.name) == ["MyGO!!!!!", "Roselia"])
        #expect(found.first { $0.name == "Roselia" }?.members == Self.roselia.members)
        #expect(found.first { $0.name == "Roselia" }?.events == 3)
        // The two the greeting named first, then the rest in the bills' order.
        #expect(found.first { $0.name == "MyGO!!!!!" }?.members == Self.mygo.members)
        #expect(found.first { $0.name == "MyGO!!!!!" }?.events == 3)
    }

    /// Never a group kept, a name turned down, or a member of a group kept —
    /// nor, with the band turned down, one of its members as a group.
    @Test func whatTheReaderSaidIsNotSuggestedAgain() {
        let kept = PerformerGroups([Self.roselia, PerformerGroup(name: "MyGO!!!!!", members: [])])
        #expect(kept.suggestions(in: Self.library).isEmpty)
    }

    /// The same two billed after one name: too few names on the bill to say.
    @Test func aPairIsNoGroup() {
        let pairs = (1 ... 4).map { Fixtures.event(id: "\($0)", performers: ["A", "B"]) }
        #expect(PerformerGroups.none.suggestions(in: pairs).isEmpty)
    }

    // MARK: - The Passport

    @Test func thePassportCountsAGroupAndItsMembersOnce() {
        let events = [live, greeting, screening, solo]
        let byGroup = PassportStats(events: events, groups: groups, counting: .groups) { _ in Tracking() }
        #expect(byGroup.performers == 3)
        #expect(byGroup.topPerformers.map(\.name) == ["MyGO!!!!!", "水瀬いのり", "羊宮妃那"])
        #expect(byGroup.topPerformers.map(\.count) == [3, 1, 1])

        let byMember = PassportStats(events: events, groups: groups, counting: .members) { _ in Tracking() }
        #expect(byMember.performers == 6)
        #expect(byMember.topPerformers.first { $0.name == "羊宮妃那" }?.count == 4)
        #expect(byMember.topPerformers.first { $0.name == "林鼓子" }?.count == 2)
        #expect(!byMember.topPerformers.contains { $0.name == "MyGO!!!!!" })

        let asBilled = PassportStats(events: events) { _ in Tracking() }
        #expect(asBilled.performers == 7)
    }
}
