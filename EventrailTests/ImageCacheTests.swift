import Testing
import UIKit
@testable import Eventrail

/// How large ``ImageCache`` decodes a flyer for where it is drawn.
struct ImageCacheTests {
    /// A plain picture of `width` by `height` pixels, as PNG bytes.
    private func picture(_ width: Int, _ height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
            .pngData { context in
                UIColor.systemTeal.setFill()
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }
    }

    private func pixels(_ image: UIImage?) -> (width: Int, height: Int)? {
        image?.cgImage.map { ($0.width, $0.height) }
    }

    @Test func aRowDecodesAFlyerJustLargeEnoughToFillIt() throws {
        // The largest flyer looked at: filled into a 5:7 row, its height is
        // what has to cover the box.
        let wide = try #require(pixels(ImageCache.decode(picture(2048, 1365), fit: .row)))
        #expect(wide.height >= Int(ImageCache.Fit.rowBox.height))
        #expect(wide.height <= Int(ImageCache.Fit.rowBox.height) + 1)
        #expect(wide.width >= Int(ImageCache.Fit.rowBox.width))

        // Taller than the box's shape: its width covers it.
        let tall = try #require(pixels(ImageCache.decode(picture(1000, 2000), fit: .row)))
        #expect(tall.width >= Int(ImageCache.Fit.rowBox.width))
        #expect(tall.width <= Int(ImageCache.Fit.rowBox.width) + 1)
        #expect(tall.height >= Int(ImageCache.Fit.rowBox.height))
    }

    @Test func aFlyerIsNeverDecodedLargerThanItIs() throws {
        let small = try #require(pixels(ImageCache.decode(picture(120, 90), fit: .row)))
        #expect(small.width == 120 && small.height == 90)

        let whole = try #require(pixels(ImageCache.decode(picture(2048, 1365), fit: .whole)))
        #expect(whole.width == 2048 && whole.height == 1365)
    }

    @Test func somethingThatIsNotAPictureDecodesToNothing() {
        #expect(ImageCache.decode(Data("<html>Not here</html>".utf8), fit: .row) == nil)
        #expect(ImageCache.decode(Data("<html>Not here</html>".utf8), fit: .whole) == nil)
    }
}
