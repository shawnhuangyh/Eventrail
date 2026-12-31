import SwiftUI

extension View {
    /// An event's title held to a few lines, cut in the middle where it runs
    /// over: a tour's nights, and one day's two shows, are told apart only by
    /// the Day1 or 夜の部 their titles end in, which was what went.
    func titleLines(_ limit: Int = 2) -> some View {
        lineLimit(limit).truncationMode(.middle)
    }
}
