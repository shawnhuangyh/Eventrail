import UIKit

/// The blues the Passport draws classes of seat in.
///
/// **Off the main actor**: SwiftUI draws an animation on a thread of its own,
/// and asks a colour made from a closure there which one it is. Written where
/// everything is the main actor's by default, the closure was too, and being
/// asked stopped the app.
nonisolated enum SeatShade {
    /// The `place`th of `count` blues, strongest first: dark to pale on a
    /// light page, and bright to deep on a dark one. Two classes stand as far
    /// apart as the first and second of three do.
    static func color(_ place: Int, of count: Int) -> UIColor {
        let share = Double(place) / Double(max(count - 1, 2))
        return UIColor { traits in
            let ends: (from: [Double], to: [Double]) = traits.userInterfaceStyle == .dark
                ? ([0.62, 0.79, 1.00], [0.17, 0.32, 0.52])
                : ([0.11, 0.30, 0.54], [0.70, 0.80, 0.93])
            let mixed = zip(ends.from, ends.to).map { $0 + ($1 - $0) * share }
            return UIColor(red: mixed[0], green: mixed[1], blue: mixed[2], alpha: 1)
        }
    }
}
