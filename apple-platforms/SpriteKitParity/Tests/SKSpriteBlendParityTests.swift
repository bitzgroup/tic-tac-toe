import SpriteKit
import XCTest

/// Records how Apple tints a partially transparent texture with `color`/`colorBlendFactor` and
/// how each `SKBlendMode` composites a sprite, which bitzgroup/SpriteKit mirrors
/// (PARITY_GAP_PLAN.md R3). Each test renders a node with `SKView.texture(from:)` and reads back
/// its pixels (premultiplied RGBA, 0–255).
///
/// Apple composites premultiplied colors: with S a sprite's premultiplied color and D what's
/// beneath it, each blend mode is one fixed-function blend of S and D (see `blend`).
final class SKSpriteBlendParityTests: XCTestCase {
    private var window: UIWindow!
    private var view: SKView!
    private var scene: SKScene!

    override func setUp() {
        super.setUp()
        view = SKView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        scene = SKScene(size: view.bounds.size)
        view.presentScene(scene)
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        view = nil
        scene = nil
        super.tearDown()
    }

    /// A premultiplied pixel, each channel 0–255.
    private struct Pixel: CustomStringConvertible {
        let r, g, b, a: Double
        init(_ r: Double, _ g: Double, _ b: Double, _ a: Double) { (self.r, self.g, self.b, self.a) = (r, g, b, a) }
        var description: String { "(\(r), \(g), \(b), \(a))" }
        /// Equal within one step, to allow for rounding.
        func isClose(to other: Pixel) -> Bool {
            abs(r - other.r) <= 1 && abs(g - other.g) <= 1 && abs(b - other.b) <= 1 && abs(a - other.a) <= 1
        }
    }

    private func centerPixel(_ node: SKNode) -> Pixel {
        scene.addChild(node)
        defer { node.removeFromParent() }
        let image = view.texture(from: node)!.cgImage()
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let i = ((height / 2) * width + width / 2) * 4
        return Pixel(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2]), Double(pixels[i + 3]))
    }

    private func assertPixel(_ actual: Pixel, _ expected: Pixel, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(actual.isClose(to: expected), "\(actual) is not \(expected)", file: file, line: line)
    }

    /// A 4×4 texture filled with one color, alpha included.
    private func texture(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> SKTexture {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor(red: r, green: g, blue: b, alpha: a).setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        return SKTexture(image: image)
    }

    /// Unpremultiplied (1, 0.5, 0.25) at half alpha.
    private lazy var translucent = texture(1, 0.5, 0.25, 0.5)

    private func tinted(_ color: UIColor, _ factor: CGFloat) -> Pixel {
        let sprite = SKSpriteNode(texture: translucent, size: CGSize(width: 20, height: 20))
        sprite.color = color
        sprite.colorBlendFactor = factor
        return centerPixel(sprite)
    }

    func testATranslucentTextureDrawsAsItsPremultipliedColor() {
        assertPixel(centerPixel(SKSpriteNode(texture: translucent, size: CGSize(width: 20, height: 20))), Pixel(128, 64, 32, 128))
    }

    /// Each texel's unpremultiplied color is multiplied by `mix(1, color, factor)`, alpha
    /// included, as on an opaque texture.
    func testATintMultipliesEachTexelsUnpremultipliedColor() {
        assertPixel(tinted(.red, 0.5), Pixel(128, 32, 16, 128))
        assertPixel(tinted(.red, 1), Pixel(128, 0, 0, 128))
        assertPixel(tinted(UIColor(white: 0.5, alpha: 1), 1), Pixel(64, 32, 16, 128))
        let halfBlue = UIColor(red: 0, green: 0, blue: 1, alpha: 0.5)
        assertPixel(tinted(halfBlue, 0.5), Pixel(48, 24, 24, 96)) // (0.5, 0.25, 0.25) at alpha 0.375
        assertPixel(tinted(halfBlue, 1), Pixel(0, 0, 16, 64)) // (0, 0, 0.25) at alpha 0.25
    }

    /// Apple's blend of a premultiplied [s] over a premultiplied [d], channels 0–1.
    private func blend(_ mode: SKBlendMode, _ s: Pixel, over d: Pixel) -> Pixel {
        let (sr, sg, sb, sa) = (s.r / 255, s.g / 255, s.b / 255, s.a / 255)
        let (dr, dg, db, da) = (d.r / 255, d.g / 255, d.b / 255, d.a / 255)
        func clamp(_ v: Double) -> Double { min(max(v, 0), 1) * 255 }
        func each(_ f: (Double, Double) -> Double, alpha: Double) -> Pixel {
            Pixel(clamp(f(sr, dr)), clamp(f(sg, dg)), clamp(f(sb, db)), clamp(alpha))
        }
        switch mode {
        case .alpha: return each({ s, d in s + d * (1 - sa) }, alpha: sa + da * (1 - sa))
        case .add: return each({ s, d in s + d }, alpha: sa + da)
        case .subtract: return each({ s, d in d - s * sa }, alpha: da)
        case .multiply: return each({ s, d in s * d }, alpha: sa)
        case .multiplyX2: return each({ s, d in 2 * s * d }, alpha: sa)
        case .screen: return each({ s, d in s + d * (1 - s) }, alpha: sa + da * (1 - sa))
        case .replace: return each({ s, _ in s }, alpha: sa)
        case .multiplyAlpha: return each({ s, d in s * d + d * (1 - sa) }, alpha: sa + da * (1 - sa))
        @unknown default: fatalError()
        }
    }

    /// Every blend mode, for a translucent texture and an untextured translucent sprite, at full
    /// and half `alpha`, over an opaque and a half-transparent background.
    func testEachBlendModeIsOneBlendOfPremultipliedColors() {
        let modes: [SKBlendMode] = [.alpha, .add, .subtract, .multiply, .multiplyX2, .screen, .replace, .multiplyAlpha]
        let backgrounds = [UIColor(red: 0.5, green: 0.25, blue: 0.75, alpha: 1), UIColor(red: 0.5, green: 0.25, blue: 0.75, alpha: 0.5)]
        let tops: [() -> SKSpriteNode] = [
            { SKSpriteNode(texture: self.translucent, size: CGSize(width: 60, height: 60)) },
            { SKSpriteNode(color: UIColor(red: 1, green: 0.5, blue: 0.25, alpha: 0.5), size: CGSize(width: 60, height: 60)) },
        ]
        for backgroundColor in backgrounds {
            let background = { SKSpriteNode(color: backgroundColor, size: CGSize(width: 160, height: 160)) }
            let d = centerPixel(background())
            for makeTop in tops {
                for alpha: CGFloat in [1, 0.5] {
                    let alone = makeTop()
                    alone.alpha = alpha
                    let s = centerPixel(alone)
                    for mode in modes {
                        let top = makeTop()
                        top.alpha = alpha
                        top.blendMode = mode
                        let composite = background()
                        composite.addChild(top)
                        let actual = centerPixel(composite)
                        let expected = blend(mode, s, over: d)
                        XCTAssertTrue(
                            actual.isClose(to: expected),
                            "mode \(mode.rawValue), \(s) over \(d): \(actual) is not \(expected)"
                        )
                    }
                }
            }
        }
    }
}
