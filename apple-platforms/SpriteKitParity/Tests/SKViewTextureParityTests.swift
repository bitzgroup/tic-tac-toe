import SpriteKit
import XCTest

/// Records what Apple's `SKView.texture(from:)` and `texture(from:crop:)` render, which
/// bitzgroup/SpriteKit mirrors (PARITY_GAP_PLAN.md V6), and the parentless-node frames they
/// depend on. Each test reads back the texture's pixels (premultiplied RGBA, 0–255).
final class SKViewTextureParityTests: XCTestCase {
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
        scene.backgroundColor = UIColor(white: 1.0 / 3, alpha: 1)
        view.presentScene(scene)
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        view = nil
        scene = nil
        super.tearDown()
    }

    private enum Color: Equatable { case red, blue, gray, clear, other }

    /// Classifies [texture]'s pixel at each of [points], measured in points from its bottom-left.
    private func colors(_ texture: SKTexture?, at points: [CGPoint], file: StaticString = #filePath, line: UInt = #line) -> [Color] {
        guard let texture else {
            XCTFail("no texture", file: file, line: line)
            return []
        }
        let image = texture.cgImage()
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let scale = CGFloat(width) / texture.size().width
        return points.map { point in
            let i = ((height - 1 - Int(point.y * scale)) * width + Int(point.x * scale)) * 4
            switch (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3]) {
            case (255, 0, 0, 255): return .red
            case (0, 0, 255, 255): return .blue
            case (85, 85, 85, 255): return .gray
            case (0, 0, 0, 0): return .clear
            default: return .other
            }
        }
    }

    /// A 40×20 node: a red 20×20 square left of its origin, a blue one right of it.
    private func twoTone() -> SKSpriteNode {
        let node = SKSpriteNode(color: .red, size: CGSize(width: 20, height: 20))
        node.anchorPoint = CGPoint(x: 1, y: 0.5)
        let right = SKSpriteNode(color: .blue, size: CGSize(width: 20, height: 20))
        right.anchorPoint = CGPoint(x: 0, y: 0.5)
        node.addChild(right)
        return node
    }

    private let leftAndRight = [CGPoint(x: 5, y: 10), CGPoint(x: 35, y: 10)]

    func testATextureCoversTheNodesAccumulatedFrameWhereverItIs() {
        let node = twoTone()
        scene.addChild(node)
        for position in [CGPoint(x: 100, y: 100), CGPoint(x: 37, y: 11)] {
            node.position = position
            let texture = view.texture(from: node)
            XCTAssertEqual(texture?.size(), CGSize(width: 40, height: 20))
            XCTAssertEqual(texture?.filteringMode, .linear)
            XCTAssertEqual(colors(texture, at: leftAndRight), [.red, .blue])
        }
    }

    func testTheNodesOwnScaleRotationAndAlphaApply() {
        let node = twoTone()
        scene.addChild(node)
        node.xScale = 2
        XCTAssertEqual(view.texture(from: node)?.size(), CGSize(width: 80, height: 20))
        XCTAssertEqual(colors(view.texture(from: node), at: [CGPoint(x: 10, y: 10), CGPoint(x: 70, y: 10)]), [.red, .blue])
        node.xScale = 1
        node.zRotation = .pi / 2
        let rotated = view.texture(from: node)?.size() ?? .zero // its frame's size, float error included
        XCTAssertEqual(rotated.width, 20, accuracy: 0.001)
        XCTAssertEqual(rotated.height, 40, accuracy: 0.001)
        XCTAssertEqual(colors(view.texture(from: node), at: [CGPoint(x: 10, y: 5), CGPoint(x: 10, y: 35)]), [.red, .blue])
        node.zRotation = 0
        node.alpha = 0.5
        XCTAssertEqual(colors(view.texture(from: node), at: leftAndRight), [.other, .other]) // half-transparent
    }

    func testAncestorsTransformsAndAlphaDont() {
        let parent = SKNode()
        parent.setScale(3)
        parent.alpha = 0.5
        parent.zRotation = .pi / 2
        scene.addChild(parent)
        let node = twoTone()
        parent.addChild(node)
        XCTAssertEqual(view.texture(from: node)?.size(), CGSize(width: 40, height: 20))
        XCTAssertEqual(colors(view.texture(from: node), at: leftAndRight), [.red, .blue])
    }

    func testAHiddenNodeGivesATransparentTexture() {
        let node = twoTone()
        node.isHidden = true
        scene.addChild(node)
        XCTAssertEqual(view.texture(from: node)?.size(), CGSize(width: 40, height: 20))
        XCTAssertEqual(colors(view.texture(from: node), at: leftAndRight), [.clear, .clear])
    }

    func testANodeWithNothingToCoverGivesNil() {
        let empty = SKNode()
        scene.addChild(empty)
        XCTAssertNil(view.texture(from: empty))
    }

    /// A parentless node's frame applies its own position, rotation and scale, and its texture
    /// matches that frame.
    func testAParentlessNodesFrameAndTextureApplyItsOwnTransform() {
        let node = twoTone()
        node.position = CGPoint(x: 30, y: 40)
        node.zRotation = .pi / 2
        node.xScale = 1.5
        let frame = node.calculateAccumulatedFrame()
        XCTAssertEqual(frame.origin.x, 20, accuracy: 0.001)
        XCTAssertEqual(frame.origin.y, 10, accuracy: 0.001)
        XCTAssertEqual(frame.width, 20, accuracy: 0.001)
        XCTAssertEqual(frame.height, 60, accuracy: 0.001)
        XCTAssertEqual(node.frame.minX, 20, accuracy: 0.001)
        XCTAssertEqual(node.frame.minY, 10, accuracy: 0.001)
        XCTAssertEqual(node.frame.height, 30, accuracy: 0.001)
        XCTAssertEqual(colors(view.texture(from: node), at: [CGPoint(x: 10, y: 5), CGPoint(x: 10, y: 55)]), [.red, .blue])
    }

    /// The crop rect is in the node's parent's space, ignoring further ancestors; whatever of it
    /// the node doesn't cover is transparent.
    func testACropIsInTheParentsSpace() {
        let node = twoTone()
        node.position = CGPoint(x: 100, y: 100)
        scene.addChild(node)
        let cropped = view.texture(from: node, crop: CGRect(x: 90, y: 90, width: 20, height: 20))
        XCTAssertEqual(cropped?.size(), CGSize(width: 20, height: 20))
        XCTAssertEqual(colors(cropped, at: [CGPoint(x: 5, y: 10), CGPoint(x: 15, y: 10)]), [.red, .blue])
        let beyond = view.texture(from: node, crop: CGRect(x: 70, y: 100, width: 20, height: 20))
        XCTAssertEqual(colors(beyond, at: [CGPoint(x: 5, y: 5), CGPoint(x: 15, y: 5), CGPoint(x: 15, y: 15)]), [.clear, .red, .clear])

        let parent = SKNode()
        parent.position = CGPoint(x: 50, y: 50)
        parent.setScale(2)
        scene.addChild(parent)
        let nested = twoTone()
        nested.position = CGPoint(x: 10, y: 10)
        parent.addChild(nested)
        let inParentSpace = view.texture(from: nested, crop: CGRect(x: -10, y: 0, width: 40, height: 20))
        XCTAssertEqual(colors(inParentSpace, at: [CGPoint(x: 5, y: 10), CGPoint(x: 35, y: 10)]), [.red, .blue])
        let inSceneSpace = view.texture(from: nested, crop: CGRect(x: 40, y: 60, width: 80, height: 40))
        XCTAssertEqual(colors(inSceneSpace, at: [CGPoint(x: 20, y: 20), CGPoint(x: 60, y: 20)]), [.clear, .clear])
    }

    func testASceneRendersItsWholeSizeOverItsBackground() {
        let node = twoTone()
        node.position = CGPoint(x: 100, y: 100)
        scene.addChild(node)
        let texture = view.texture(from: scene)
        XCTAssertEqual(texture?.size(), scene.size)
        XCTAssertEqual(colors(texture, at: [CGPoint(x: 90, y: 100), CGPoint(x: 110, y: 100), CGPoint(x: 150, y: 150)]), [.red, .blue, .gray])
    }
}
