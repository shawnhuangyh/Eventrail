import Foundation

nonisolated extension Sequence {
    /// The elements in the order `areInIncreasingOrder` puts them in, each
    /// moved once — for elements that are costly to move, as ``Event`` is and
    /// everything holding one. Elements in no order to each other keep the
    /// order they came in.
    ///
    /// An event holds Foundation's dates, addresses and clocks, whose layout
    /// is the system's to know rather than this app's, so every move a sort
    /// makes goes through the runtime: sorting seven hundred events by date
    /// took ten times as long as sorting their positions. So the positions
    /// are sorted, and the elements put in that order at the end.
    func sortedIndirectly(by areInIncreasingOrder: (Element, Element) throws -> Bool) rethrows -> [Element] {
        let elements = Array(self)
        let order = try elements.indices.sorted { a, b in
            if try areInIncreasingOrder(elements[a], elements[b]) { return true }
            if try areInIncreasingOrder(elements[b], elements[a]) { return false }
            return a < b
        }
        return order.map { elements[$0] }
    }
}
