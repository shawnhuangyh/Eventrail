import Testing
@testable import Eventrail

/// What stands in for a flyer nobody has posted: two letters of a name, and the
/// colour that goes with it.
struct NameMarkTests {
    @Test func takesTheFirstTwoLetters() {
        #expect(NameMark(name: "例題さくら").letters == "例題")
        #expect(NameMark(name: "Sample Band").letters == "Sa")
        #expect(NameMark(name: "7ORDER").letters == "7O")
    }

    /// A name that opens on a bracket or a mark is known by what follows it.
    @Test func passesOverMarks() {
        #expect(NameMark(name: "【昼の部】サンプル").letters == "昼の")
        #expect(NameMark(name: "… A").letters == "A")
        #expect(NameMark(name: "☆★").letters.isEmpty)
    }

    /// The same colour for a name on every launch and every device, and one of
    /// the eight there are.
    @Test func keepsItsColour() {
        #expect(NameMark(name: "見本あおい") == NameMark(name: "見本あおい"))
        let shades = ["見本あおい", "例題さくら", "サンプルバンド", "Sample Band", ""].map { NameMark(name: $0).shade }
        #expect(shades.allSatisfy { (0..<8).contains($0) })
        #expect(Set(shades).count > 1)
    }
}
