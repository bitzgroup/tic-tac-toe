import SpriteKit
import XCTest

/// Records how Apple's `SKCropNode` masks its children, which bitzgroup/SpriteKit mirrors: per
/// pixel, by the coverage its mask node draws. Each test renders the scene, a blue background
/// with a red 60×60 square cropped at its center, with `SKView.texture(from:)` and reads the
/// red channel back (premultiplied, 0–255): 255 where the square shows, 0 where it's cropped.
final class SKCropNodeParityTests: XCTestCase {
    private var window: UIWindow!
    private var view: SKView!
    private var scene: SKScene!
    private var crop: SKCropNode!
    private var content: SKSpriteNode!

    private let center = CGPoint(x: 100, y: 100)

    override func setUp() {
        super.setUp()
        view = SKView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        scene = SKScene(size: view.bounds.size)
        scene.backgroundColor = .blue
        view.presentScene(scene)
        crop = SKCropNode()
        crop.position = center
        content = red()
        crop.addChild(content)
        scene.addChild(crop)
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        view = nil
        scene = nil
        crop = nil
        content = nil
        super.tearDown()
    }

    /// The scene's premultiplied RGBA at each of [points], in scene coordinates.
    private func pixels(_ points: [CGPoint]) -> [[Int]] {
        let texture = view.texture(from: scene)!
        let image = texture.cgImage()
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let scale = CGFloat(width) / texture.size().width
        return points.map { point in
            let i = ((height - 1 - Int(point.y * scale)) * width + Int(point.x * scale)) * 4
            return (0 ..< 4).map { Int(bytes[i + $0]) }
        }
    }

    /// Asserts the red channel at each of [points] (how much of the red square shows there) is
    /// within [accuracy] of [expected].
    private func assertRed(_ expected: [Int], at points: [CGPoint], accuracy: Int = 1, file: StaticString = #filePath, line: UInt = #line) {
        let actual = pixels(points).map { $0[0] }
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (a, e) in zip(actual, expected) {
            XCTAssertLessThanOrEqual(abs(a - e), accuracy, "\(actual) vs \(expected)", file: file, line: line)
        }
    }

    private func red() -> SKSpriteNode { SKSpriteNode(color: .red, size: CGSize(width: 60, height: 60)) }

    private func whiteSprite(_ side: CGFloat = 40) -> SKSpriteNode {
        SKSpriteNode(color: .white, size: CGSize(width: side, height: side))
    }

    private func whiteShape(_ side: CGFloat = 40, alpha: CGFloat = 1) -> SKShapeNode {
        let shape = SKShapeNode(rectOf: CGSize(width: side, height: side))
        shape.fillColor = UIColor(white: 1, alpha: alpha)
        shape.strokeColor = .clear
        return shape
    }

    /// A white texture one texel high, one texel per alpha.
    private func strip(_ alphas: [CGFloat]) -> SKTexture {
        var bytes = [UInt8]()
        for alpha in alphas {
            let value = UInt8((alpha * 255).rounded())
            bytes += [value, value, value, value]
        }
        let image = CGImage(
            width: alphas.count, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: alphas.count * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
        let texture = SKTexture(cgImage: image)
        texture.filteringMode = .nearest
        return texture
    }

    func testWithoutAMaskNothingIsCropped() {
        assertRed([255, 255], at: [center, CGPoint(x: 77, y: 77)])
    }

    func testAMaskCropsPerPixelToItsShapeInTheCropNodesSpace() {
        let circle = SKShapeNode(circleOfRadius: 20)
        circle.fillColor = .white
        circle.strokeColor = .clear
        crop.maskNode = circle
        // Inside the circle; inside its bounding box but outside the circle; outside both.
        assertRed([255, 255, 0, 0], at: [center, CGPoint(x: 100, y: 115), CGPoint(x: 84, y: 84), CGPoint(x: 125, y: 125)])
        circle.position = CGPoint(x: 10, y: 0)
        assertRed([0, 255, 255], at: [CGPoint(x: 85, y: 100), CGPoint(x: 115, y: 100), CGPoint(x: 125, y: 100)])
        circle.position = .zero
        circle.fillColor = .black // the mask's color doesn't matter
        assertRed([255], at: [center])
        crop.setScale(2) // the crop node's transform applies to its mask
        assertRed([255, 0], at: [CGPoint(x: 100, y: 135), CGPoint(x: 100, y: 145)])
        crop.setScale(1)
        let square = whiteSprite()
        square.zRotation = .pi / 4
        crop.maskNode = square
        assertRed([255, 0], at: [CGPoint(x: 100, y: 125), CGPoint(x: 118, y: 118)])
    }

    func testTheMaskIsPlacedByItsOwnTransformWhereverItIs() {
        let elsewhere = SKNode()
        elsewhere.position = CGPoint(x: 50, y: 50)
        elsewhere.alpha = 0.5
        scene.addChild(elsewhere)
        let mask = whiteSprite(10)
        elsewhere.addChild(mask)
        crop.maskNode = mask
        // Cropped around the crop node's origin, its parent's alpha ignored, and drawn where it is too.
        assertRed([255, 0], at: [center, CGPoint(x: 150, y: 150)])
        assertRed([128], at: [CGPoint(x: 50, y: 50)])

        let holder = SKNode() // a mask's descendants mask too
        let part = whiteSprite(10)
        part.position = CGPoint(x: -20, y: 0)
        holder.addChild(part)
        crop.maskNode = holder
        assertRed([255, 0], at: [CGPoint(x: 80, y: 100), center])
    }

    func testAMaskThatsAlsoAChildIsDrawnAsContentToo() {
        let mask = whiteSprite()
        mask.alpha = 0.5
        crop.maskNode = mask
        crop.addChild(mask)
        XCTAssertEqual(pixels([center])[0], [255, 127, 127, 255])
        assertRed([0], at: [CGPoint(x: 77, y: 77)])
    }

    func testAHiddenOrEmptyMaskHidesEverything() {
        let mask = whiteSprite()
        mask.isHidden = true
        crop.maskNode = mask
        assertRed([0], at: [center])
        crop.maskNode = SKNode()
        assertRed([0], at: [center])
    }

    /// A sprite covers the mask wholly wherever its alpha (texture, color and node alpha
    /// together) reaches about 0.05, and not at all below.
    func testASpriteMasksByAnAlphaThreshold() {
        let alphas: [CGFloat] = [0, 0.04, 0.045, 0.05, 0.06, 0.25, 0.5, 1]
        crop.maskNode = SKSpriteNode(texture: strip(alphas), size: CGSize(width: 48, height: 20))
        assertRed([0, 0, 0, 255, 255, 255, 255, 255], at: (0 ..< 8).map { CGPoint(x: 76 + 6 * $0 + 3, y: 100) })

        let sprite = whiteSprite()
        crop.maskNode = sprite
        for (alpha, expected) in [(0.04, 0), (0.06, 255), (0.5, 255)] as [(CGFloat, Int)] {
            sprite.alpha = alpha
            assertRed([expected], at: [center])
        }
        sprite.alpha = 1
        sprite.color = UIColor(white: 1, alpha: 0.04)
        assertRed([0], at: [center])
        sprite.color = UIColor(white: 1, alpha: 0.5)
        assertRed([255], at: [center])

        let texture = SKSpriteNode(texture: strip([0.5]), size: CGSize(width: 40, height: 40))
        texture.alpha = 0.5
        crop.maskNode = texture
        assertRed([255], at: [center])
    }

    /// A shape covers the mask by its alpha (fill color and node alpha together); overlapping
    /// shapes cover it as they'd composite.
    func testAShapeMasksByItsAlpha() {
        let shape = whiteShape()
        crop.maskNode = shape
        for (alpha, expected) in [(0.04, 10), (0.25, 64), (0.5, 128)] as [(CGFloat, Int)] {
            shape.fillColor = UIColor(white: 1, alpha: alpha)
            assertRed([expected], at: [center])
        }
        shape.fillColor = .white
        shape.alpha = 0.25
        assertRed([64], at: [center])

        let holder = SKNode()
        holder.addChild(whiteShape(40, alpha: 0.5))
        holder.addChild(whiteShape(20, alpha: 0.5))
        crop.maskNode = holder
        assertRed([191, 128], at: [center, CGPoint(x: 85, y: 100)])
        holder.alpha = 0.5
        assertRed([111, 64], at: [center, CGPoint(x: 85, y: 100)], accuracy: 2)

        crop.maskNode = whiteShape(40, alpha: 0.5)
        content.alpha = 0.5
        assertRed([64], at: [center])
    }

    func testNestedCropNodesCropToBothMasks() {
        let inner = SKCropNode()
        inner.maskNode = SKSpriteNode(color: .white, size: CGSize(width: 20, height: 60))
        content.removeFromParent()
        inner.addChild(content)
        crop.addChild(inner)
        crop.maskNode = SKSpriteNode(color: .white, size: CGSize(width: 60, height: 20))
        assertRed([255, 0, 0], at: [center, CGPoint(x: 100, y: 120), CGPoint(x: 120, y: 100)])
    }

    /// The crop node's own alpha doesn't apply to its children, though 0 hides them; its
    /// ancestors' and the children's own do.
    func testTheCropNodesOwnAlphaDoesntApply() {
        crop.maskNode = whiteSprite()
        crop.alpha = 0.5
        assertRed([255], at: [center])
        crop.alpha = 0
        assertRed([0], at: [center])
        crop.alpha = 1
        crop.isHidden = true
        assertRed([0], at: [center])
        crop.isHidden = false

        let parent = SKNode()
        parent.alpha = 0.5
        scene.addChild(parent)
        crop.removeFromParent()
        parent.addChild(crop)
        crop.alpha = 0.5
        assertRed([127], at: [center])
        parent.alpha = 1
        crop.alpha = 1
        content.alpha = 0.5
        assertRed([127], at: [center])
    }

    /// The crop node's children draw together where the crop node is in the order: a child's
    /// z-position doesn't lift it over the crop node's siblings.
    func testTheChildrenDrawAtTheCropNodesPlaceInTheOrder() {
        crop.maskNode = whiteSprite()
        content.zPosition = 10
        let sibling = SKSpriteNode(color: .green, size: CGSize(width: 20, height: 20))
        sibling.position = center
        sibling.zPosition = 5
        scene.addChild(sibling)
        XCTAssertEqual(pixels([center])[0], [0, 255, 0, 255])
        crop.zPosition = 10
        XCTAssertEqual(pixels([center])[0], [255, 0, 0, 255])
    }

    /// The children blend with what's beneath the crop node, not in a layer of their own.
    func testTheChildrenBlendWithWhatsBeneath() {
        crop.maskNode = whiteSprite()
        content.blendMode = .add
        XCTAssertEqual(pixels([center])[0], [255, 0, 255, 255])
        content.blendMode = .multiply
        XCTAssertEqual(pixels([center])[0], [0, 0, 0, 255])
    }

    /// Hit-testing ignores the crop: a point the mask crops still finds the node there.
    func testPointQueriesIgnoreTheCrop() {
        crop.maskNode = whiteSprite()
        let cropped = CGPoint(x: 125, y: 125)
        XCTAssertTrue(scene.atPoint(cropped) === content)
        XCTAssertTrue(scene.nodes(at: cropped).contains(content))
        XCTAssertEqual(crop.calculateAccumulatedFrame(), CGRect(x: 70, y: 70, width: 60, height: 60))
    }
}
