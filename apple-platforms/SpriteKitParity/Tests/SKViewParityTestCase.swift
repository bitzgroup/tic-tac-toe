import SpriteKit
import XCTest

/// A window showing an `SKView`. SpriteKit runs a view's frames only while it's in a visible
/// window, so every probe that runs or renders a presented scene needs one.
final class ParityWindow {
    let window: UIWindow
    let view: SKView

    init(size: CGSize) {
        view = SKView(frame: CGRect(origin: .zero, size: size))
        window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
    }

    convenience init(side: CGFloat) {
        self.init(size: CGSize(width: side, height: side))
    }

    /// Hides the window, which stops the view's frames.
    func close() {
        window.isHidden = true
    }
}

/// A probe with a presented scene: `setUp` shows a `viewSide`-square view in a window and presents
/// `makeScene(size:)` in it, sized to the view; `tearDown` hides the window.
class SKViewParityTestCase: XCTestCase {
    /// The side of the square view `setUp` shows, in points.
    class var viewSide: CGFloat { 200 }

    private var host: ParityWindow!
    var window: UIWindow! { host?.window }
    var view: SKView! { host?.view }
    var scene: SKScene!

    /// The scene `setUp` presents, or `nil` for none.
    func makeScene(size: CGSize) -> SKScene? {
        SKScene(size: size)
    }

    override func setUp() {
        super.setUp()
        host = ParityWindow(side: Self.viewSide)
        scene = makeScene(size: host.view.bounds.size)
        if let scene { host.view.presentScene(scene) }
    }

    override func tearDown() {
        host.close()
        host = nil
        scene = nil
        super.tearDown()
    }
}

extension XCTestCase {
    /// Lets the main run loop, and so any presented scene, run for about [seconds].
    func runFrames(_ seconds: TimeInterval) {
        let done = expectation(description: "frames")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { done.fulfill() }
        wait(for: [done], timeout: seconds + 2)
    }
}

/// A rendered texture's pixels, as 8-bit premultiplied RGBA.
struct RenderedImage {
    let width, height: Int
    /// Pixels per point.
    let scale: Double
    let bytes: [UInt8]

    init(_ texture: SKTexture) {
        let image = texture.cgImage()
        width = image.width
        height = image.height
        scale = Double(width) / Double(texture.size().width)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.bytes = bytes
    }

    /// The pixel at column [x], row [y] counted from the bottom.
    func pixel(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int, a: Int) {
        let i = ((height - 1 - y) * width + x) * 4
        return (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]), Int(bytes[i + 3]))
    }
}

/// A 256×256 texture whose red channel is its column and green its row from the bottom, opaque,
/// with nearest filtering: each pixel it's drawn to says which texel it shows.
func gradientTexture() -> SKTexture {
    var bytes = [UInt8](repeating: 0, count: 256 * 256 * 4)
    for y in 0..<256 {
        for x in 0..<256 {
            let i = (y * 256 + x) * 4
            bytes[i] = UInt8(x)
            bytes[i + 1] = UInt8(y)
            bytes[i + 3] = 255
        }
    }
    let texture = SKTexture(data: Data(bytes), size: CGSize(width: 256, height: 256))
    texture.filteringMode = .nearest
    return texture
}
