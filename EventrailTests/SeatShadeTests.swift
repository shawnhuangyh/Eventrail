import Testing
import UIKit
@testable import Eventrail

/// The seat classes' blues, made from a closure the system calls.
struct SeatShadeTests {
    /// SwiftUI draws an animation on a thread of its own and asks the colour
    /// there: a closure left on the main actor stopped the app on the Passport
    /// (1.0 (69), January 2, 2027).
    @Test func isReadOffTheMainThread() async {
        let shade = SeatShade.color(0, of: 3)
        let blues = await Task.detached {
            [UIUserInterfaceStyle.light, .dark].map { style -> CGFloat in
                var blue: CGFloat = 0
                shade.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
                    .getRed(nil, green: nil, blue: &blue, alpha: nil)
                return blue
            }
        }.value
        #expect(abs(blues[0] - 0.54) < 0.01)
        #expect(abs(blues[1] - 1) < 0.01)
    }
}
