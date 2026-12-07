import SpriteKit
import XCTest

/// Records how Apple's `SKEffectNode` draws its children, which bitzgroup/SpriteKit mirrors: with
/// `shouldEnableEffects` set, as one image across the node's accumulated frame, drawn with the node's
/// alpha, blend mode and shader; and how a scene, an effect node too, does the same across its size,
/// its image starting from its background and drawn over it. Also records the accumulated frame that image covers. Each test renders a black 200×200 scene with
/// `SKView.texture(from:)` and reads premultiplied RGBA (0–255) back.
final class SKEffectNodeParityTests: XCTestCase {
    private var window: UIWindow!
    private var view: SKView!
    private var scene: SKScene!

    private let center = CGPoint(x: 100, y: 100)

    /// Inside only the red square, where the squares overlap, inside only the green square, and outside both.
    private let points = [CGPoint(x: 80, y: 80), CGPoint(x: 110, y: 110), CGPoint(x: 140, y: 140), CGPoint(x: 20, y: 20)]

    override func setUp() {
        super.setUp()
        view = SKView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        scene = SKScene(size: view.bounds.size)
        scene.backgroundColor = .black
        view.presentScene(scene)
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        view = nil
        scene = nil
        super.tearDown()
    }

    // MARK: - Helpers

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

    /// Asserts the RGB at each of [points] is within [accuracy] of [expected].
    private func assertRGB(
        _ expected: [[Int]], at points: [CGPoint], accuracy: Int = 2, file: StaticString = #filePath, line: UInt = #line
    ) {
        let actual = pixels(points).map { Array($0[0 ..< 3]) }
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (a, e) in zip(actual, expected) {
            for (x, y) in zip(a, e) {
                XCTAssertLessThanOrEqual(abs(x - y), accuracy, "\(actual) vs \(expected)", file: file, line: line)
            }
        }
    }

    private func shader(_ body: String) -> SKShader { SKShader(source: "void main() {\n\(body)\n}") }

    @discardableResult
    private func sprite(_ color: UIColor, _ size: CGFloat, at position: CGPoint, in parent: SKNode) -> SKSpriteNode {
        let sprite = SKSpriteNode(color: color, size: CGSize(width: size, height: size))
        sprite.position = position
        parent.addChild(sprite)
        return sprite
    }

    /// An effect node at the scene's origin holding two overlapping 60×60 squares: red over 70…130 and
    /// green, above it, over 90…150, on both axes. Its accumulated frame is 70…150.
    private func overlappingSquares(in parent: SKNode? = nil) -> SKEffectNode {
        let effect = SKEffectNode()
        sprite(.red, 60, at: CGPoint(x: 100, y: 100), in: effect)
        sprite(.green, 60, at: CGPoint(x: 120, y: 120), in: effect)
        (parent ?? scene).addChild(effect)
        return effect
    }

    // MARK: - Defaults

    func testDefaults() {
        let effect = SKEffectNode()
        XCTAssertTrue(effect.shouldEnableEffects)
        XCTAssertFalse(effect.shouldRasterize)
        XCTAssertTrue(effect.shouldCenterFilter)
        XCTAssertEqual(effect.blendMode, .alpha)
        XCTAssertNil(effect.shader)
        XCTAssertFalse(scene.shouldEnableEffects) // a scene's default differs
    }

    // MARK: - Drawing the children as one image

    func testAlphaAppliesToTheChildrenAsOneImage() {
        let effect = overlappingSquares()
        effect.alpha = 0.5
        assertRGB([[127, 0, 0], [0, 127, 0], [0, 127, 0], [0, 0, 0]], at: points)
        effect.shouldEnableEffects = false // a plain node: each child at half alpha, red showing through green
        assertRGB([[127, 0, 0], [64, 127, 0], [0, 127, 0], [0, 0, 0]], at: points)
    }

    func testNestedEffectNodesEachApplyTheirAlphaToOneImage() {
        let outer = SKEffectNode()
        scene.addChild(outer)
        let inner = overlappingSquares(in: outer)
        inner.alpha = 0.5
        outer.alpha = 0.5
        assertRGB([[63, 0, 0], [0, 63, 0], [0, 63, 0], [0, 0, 0]], at: points)
    }

    func testTheBlendModeAppliesToTheImage() {
        sprite(UIColor(red: 0, green: 0, blue: 0.5, alpha: 1), 200, at: center, in: scene)
        let effect = overlappingSquares()
        effect.blendMode = .add
        assertRGB([[255, 0, 127], [0, 255, 127], [0, 255, 127], [0, 0, 127]], at: points)
        effect.shouldEnableEffects = false // the children draw with their own blend mode
        assertRGB([[255, 0, 0], [0, 255, 0], [0, 255, 0], [0, 0, 127]], at: points)
    }

    func testTheChildrenBlendAmongThemselvesOverTransparency() {
        sprite(UIColor(red: 0, green: 0, blue: 0.5, alpha: 1), 200, at: center, in: scene)
        let effect = overlappingSquares()
        effect.children.forEach { ($0 as! SKSpriteNode).blendMode = .add }
        // Added to each other in the image, which then covers the blue below.
        assertRGB([[255, 0, 0], [255, 255, 0], [0, 255, 0], [0, 0, 127]], at: points)
        effect.shouldEnableEffects = false
        assertRGB([[255, 0, 127], [255, 255, 127], [0, 255, 127], [0, 0, 127]], at: points)
    }

    func testTheChildrenSortAmongThemselvesAtTheNodesPlace() {
        let effect = overlappingSquares()
        effect.children[0].zPosition = 10
        sprite(.blue, 40, at: CGPoint(x: 110, y: 110), in: scene).zPosition = 5
        // Red, raised among the children, stays below blue, which is above the effect node.
        assertRGB([[0, 0, 255], [255, 0, 0]], at: [CGPoint(x: 110, y: 110), CGPoint(x: 80, y: 80)])
        effect.shouldEnableEffects = false
        assertRGB([[255, 0, 0], [255, 0, 0]], at: [CGPoint(x: 110, y: 110), CGPoint(x: 80, y: 80)])
    }

    func testTheImageIsDrawnAgainWhenTheChildrenChangeEvenWhenRasterized() {
        let effect = SKEffectNode()
        effect.shouldRasterize = true
        let child = sprite(.red, 60, at: center, in: effect)
        scene.addChild(effect)
        assertRGB([[255, 0, 0]], at: [center])
        child.color = .green
        assertRGB([[0, 255, 0]], at: [center])
        child.position = CGPoint(x: 50, y: 50)
        assertRGB([[0, 0, 0], [0, 255, 0]], at: [center, CGPoint(x: 50, y: 50)])
    }

    // MARK: - Shaders

    func testAShaderDrawsTheImageAcrossTheAccumulatedFrame() {
        let effect = overlappingSquares()
        effect.shader = shader("gl_FragColor = vec4(v_tex_coord, 0.0, 1.0);")
        // v_tex_coord runs 0…1 across 70…150, right and up; nothing is drawn outside it.
        assertRGB(
            [[32, 32, 0], [128, 128, 0], [224, 224, 0], [0, 0, 0], [4, 4, 0], [252, 4, 0], [4, 252, 0], [252, 252, 0]],
            at: points + [CGPoint(x: 71, y: 71), CGPoint(x: 149, y: 71), CGPoint(x: 71, y: 149), CGPoint(x: 149, y: 149)],
            accuracy: 3
        )
        effect.shader = shader("gl_FragColor = vec4(1.0, 0.0, 0.0, 1.0);")
        // Even where no child draws (140, 80), as is, whatever the node's alpha.
        effect.alpha = 0.5
        assertRGB([[255, 0, 0], [0, 0, 0]], at: [CGPoint(x: 140, y: 80), CGPoint(x: 20, y: 20)])
    }

    func testTheShadersTextureIsTheImageAndItsColorMixTheNodesAlpha() {
        let effect = overlappingSquares()
        effect.shader = shader("gl_FragColor = texture2D(u_texture, v_tex_coord);")
        assertRGB([[255, 0, 0], [0, 255, 0], [0, 255, 0], [0, 0, 0]], at: points)
        effect.alpha = 0.5
        effect.shader = shader("gl_FragColor = SKDefaultShading();")
        assertRGB([[127, 0, 0], [0, 127, 0], [0, 127, 0], [0, 0, 0]], at: points)
        effect.shader = shader("gl_FragColor = v_color_mix;") // white at the node's alpha, premultiplied
        assertRGB([[127, 127, 127], [127, 127, 127], [127, 127, 127], [0, 0, 0]], at: points)
    }

    func testAShaderDoesNothingWithEffectsDisabled() {
        let effect = overlappingSquares()
        effect.shader = shader("gl_FragColor = vec4(v_tex_coord, 0.0, 1.0);")
        effect.shouldEnableEffects = false
        assertRGB([[255, 0, 0], [0, 255, 0], [0, 255, 0], [0, 0, 0]], at: points)
    }

    func testTheFrameFollowsTheNodesTransformAndReachesPastTheScene() {
        let effect = overlappingSquares()
        effect.shader = shader("gl_FragColor = vec4(v_tex_coord, 0.0, 1.0);")
        effect.position = CGPoint(x: -30, y: 0)
        assertRGB([[4, 4, 0], [252, 252, 0]], at: [CGPoint(x: 41, y: 71), CGPoint(x: 119, y: 149)], accuracy: 3)
        effect.position = .zero
        effect.xScale = 0.5 // 35…75 across
        assertRGB([[7, 4, 0], [250, 252, 0]], at: [CGPoint(x: 36, y: 71), CGPoint(x: 74, y: 149)], accuracy: 4)
        effect.removeFromParent()
        let past = SKEffectNode()
        sprite(.red, 100, at: CGPoint(x: 180, y: 100), in: past) // 130…230 across, past the scene's edge
        past.shader = effect.shader
        scene.addChild(past)
        assertRGB([[3, 128, 0], [176, 128, 0]], at: [CGPoint(x: 131, y: 100), CGPoint(x: 199, y: 100)], accuracy: 3)
    }

    func testTheFrameIncludesHiddenChildren() {
        let effect = SKEffectNode()
        sprite(.red, 20, at: CGPoint(x: 50, y: 50), in: effect)
        sprite(.green, 20, at: CGPoint(x: 150, y: 150), in: effect).isHidden = true
        scene.addChild(effect)
        effect.shader = shader("gl_FragColor = vec4(v_tex_coord, 0.0, 1.0);")
        // 40…160 across, not 40…60.
        assertRGB([[41, 41, 0], [128, 128, 0]], at: [CGPoint(x: 59, y: 59), center], accuracy: 3)
    }

    func testAnEffectNodeWithoutAnAreaDrawsNothing() {
        let effect = SKEffectNode()
        effect.shader = shader("gl_FragColor = vec4(1.0);")
        scene.addChild(effect)
        assertRGB([[0, 0, 0], [0, 0, 0]], at: [CGPoint(x: 5, y: 5), center])
    }

    // MARK: - Scenes

    func testASceneShaderDrawsTheWholeSceneOnlyWithEffectsEnabled() {
        scene.backgroundColor = .blue
        sprite(.red, 60, at: center, in: scene)
        scene.shader = shader("gl_FragColor = vec4(v_tex_coord, 0.0, 1.0);")
        assertRGB([[255, 0, 0], [0, 0, 255]], at: [center, CGPoint(x: 5, y: 5)])
        scene.shouldEnableEffects = true
        assertRGB(
            [[128, 128, 0], [7, 7, 0], [249, 7, 0], [249, 249, 0]],
            at: [center, CGPoint(x: 5, y: 5), CGPoint(x: 195, y: 5), CGPoint(x: 195, y: 195)],
            accuracy: 3
        )
        scene.shader = shader("gl_FragColor = texture2D(u_texture, v_tex_coord);")
        assertRGB([[255, 0, 0], [0, 0, 255]], at: [center, CGPoint(x: 5, y: 5)])
        // The image starts from the background: opaque even where no node draws.
        scene.shader = shader("gl_FragColor = vec4(0.0, 0.0, 0.0, texture2D(u_texture, v_tex_coord).a);")
        assertRGB([[0, 0, 0], [0, 0, 0]], at: [center, CGPoint(x: 5, y: 5)])
        scene.shader = shader("gl_FragColor = SKDefaultShading();")
        assertRGB([[255, 0, 0], [0, 0, 255]], at: [center, CGPoint(x: 5, y: 5)])
    }

    func testASceneWithEffectsEnabledDrawsItselfAsOneImageOverItsBackground() {
        scene.backgroundColor = .blue
        sprite(.red, 60, at: CGPoint(x: 100, y: 100), in: scene)
        sprite(.green, 60, at: CGPoint(x: 120, y: 120), in: scene)
        scene.alpha = 0.5
        // Each node at half alpha; the background never takes the scene's alpha.
        assertRGB([[127, 0, 128], [64, 127, 64], [0, 127, 128], [0, 0, 255]], at: points)
        scene.shouldEnableEffects = true // the scene, background included, as one image at half alpha
        assertRGB([[127, 0, 128], [0, 127, 128], [0, 127, 128], [0, 0, 255]], at: points)
        scene.shader = shader("gl_FragColor = SKDefaultShading();")
        assertRGB([[127, 0, 128], [0, 127, 128], [0, 127, 128], [0, 0, 255]], at: points)
        scene.shader = shader("gl_FragColor = v_color_mix;") // across the whole scene, over its background
        assertRGB([[127, 127, 255], [127, 127, 255], [127, 127, 255], [127, 127, 255]], at: points)
        scene.shader = nil
        scene.blendMode = .add
        assertRGB([[127, 0, 255], [0, 127, 255], [0, 127, 255], [0, 0, 255]], at: points)
    }

    // MARK: - Accumulated frame

    func testTheAccumulatedFrameLeavesOutFramesWithoutAnArea() {
        let node = SKNode()
        sprite(.red, 20, at: CGPoint(x: 100, y: 100), in: node)
        let empty = SKNode()
        empty.position = CGPoint(x: -10, y: 0)
        node.addChild(empty)
        scene.addChild(node)
        XCTAssertEqual(node.calculateAccumulatedFrame(), CGRect(x: 90, y: 90, width: 20, height: 20))

        let onlyEmpty = SKNode()
        onlyEmpty.position = CGPoint(x: 3, y: 4)
        for position in [CGPoint(x: -10, y: 0), CGPoint(x: 10, y: 5)] {
            let child = SKNode()
            child.position = position
            onlyEmpty.addChild(child)
        }
        XCTAssertEqual(onlyEmpty.calculateAccumulatedFrame(), CGRect(x: 3, y: 4, width: 0, height: 0))

        let outer = SKNode()
        outer.position = CGPoint(x: 50, y: 50)
        let inner = SKNode()
        inner.position = CGPoint(x: 10, y: 10)
        inner.isHidden = true
        outer.addChild(inner)
        sprite(.red, 4, at: CGPoint(x: 20, y: 20), in: inner)
        XCTAssertEqual(outer.calculateAccumulatedFrame(), CGRect(x: 78, y: 78, width: 4, height: 4))
    }
}
