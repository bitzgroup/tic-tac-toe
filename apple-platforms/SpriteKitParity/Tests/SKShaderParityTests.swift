import SpriteKit
import XCTest

/// Records what Apple's `SKShader` gives a shader's source, and what the node draws with it, which
/// bitzgroup/SpriteKit mirrors: the built-in symbols (`u_texture`, `v_tex_coord`, `v_color_mix`,
/// `SKDefaultShading()`, `u_path_length`, `v_path_distance`), custom uniforms and attributes, and shaders on
/// sprites, shapes and emitters. Each test renders a black 200×200 scene with
/// `SKView.texture(from:)` and reads premultiplied RGBA (0–255) back.
final class SKShaderParityTests: XCTestCase {
    private var window: UIWindow!
    private var view: SKView!
    private var scene: SKScene!

    private let center = CGPoint(x: 100, y: 100)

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

    /// A 100×100 sprite at the scene's center, spanning 50…150 on both axes.
    private func sprite(_ color: UIColor = .red) -> SKSpriteNode {
        let sprite = SKSpriteNode(color: color, size: CGSize(width: 100, height: 100))
        sprite.position = center
        scene.addChild(sprite)
        return sprite
    }

    /// A [width]×1 texture, one premultiplied RGBA texel per entry of [texels].
    private func texture(_ texels: [[UInt8]]) -> SKTexture {
        let bytes = texels.flatMap { $0 }
        let image = CGImage(
            width: texels.count, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: texels.count * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
        let texture = SKTexture(cgImage: image)
        texture.filteringMode = .nearest
        return texture
    }

    // MARK: - Sprites

    func testDefaultShadingIsWhatTheSpriteDrawsWithoutAShader() {
        let node = sprite(UIColor(red: 1, green: 0.5, blue: 0, alpha: 1))
        node.alpha = 0.5
        let plain = pixels([center])
        node.shader = shader("gl_FragColor = SKDefaultShading();")
        XCTAssertEqual(pixels([center]), plain)
        assertRGB([[128, 64, 0]], at: [center])
    }

    func testTheShadersColorIsDrawnAsIsWithoutTheNodesAlpha() {
        let node = sprite()
        node.alpha = 0.5
        node.shader = shader("gl_FragColor = vec4(0.0, 1.0, 0.0, 1.0);")
        assertRGB([[0, 255, 0]], at: [center])
        node.shader = shader("gl_FragColor = vec4(0.0, 0.5, 0.0, 0.5);")
        assertRGB([[0, 128, 0]], at: [center]) // premultiplied, over black
    }

    func testTexCoordSpansTheSpriteFromItsBottomLeft() {
        sprite().shader = shader("gl_FragColor = vec4(v_tex_coord, 0.0, 1.0);")
        assertRGB(
            [[3, 3, 0], [252, 3, 0], [3, 252, 0], [128, 128, 0]],
            at: [CGPoint(x: 51, y: 51), CGPoint(x: 149, y: 51), CGPoint(x: 51, y: 149), center],
            accuracy: 3
        )
    }

    func testTexCoordIsInTheWholeTexturesSpaceForASubTexture() {
        let whole = texture([[255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255], [255, 255, 255, 255]])
        let half = SKTexture(rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1), in: whole)
        let node = SKSpriteNode(texture: half, size: CGSize(width: 100, height: 100))
        node.position = center
        scene.addChild(node)
        node.shader = shader("gl_FragColor = vec4(v_tex_coord.x, 0.0, 0.0, 1.0);")
        assertRGB([[128, 0, 0], [255, 0, 0]], at: [CGPoint(x: 50, y: 100), CGPoint(x: 149, y: 100)], accuracy: 4)
        node.shader = shader("gl_FragColor = texture2D(u_texture, v_tex_coord);")
        // At the centers of the sub-texture's two texels.
        assertRGB([[0, 0, 255], [255, 255, 255]], at: [CGPoint(x: 75, y: 100), CGPoint(x: 125, y: 100)])
    }

    func testTheTextureIsPremultiplied() {
        let node = SKSpriteNode(texture: texture([[128, 0, 0, 128]]), size: CGSize(width: 100, height: 100))
        node.position = center
        scene.addChild(node)
        node.shader = shader("vec4 c = texture2D(u_texture, v_tex_coord); gl_FragColor = vec4(c.r, c.a, 0.0, 1.0);")
        assertRGB([[128, 128, 0]], at: [center])
    }

    func testColorMixCarriesTheTintAndAlphaPremultiplied() {
        let node = sprite(UIColor(red: 1, green: 0.5, blue: 0, alpha: 1))
        node.alpha = 0.5
        node.shader = shader("gl_FragColor = vec4(v_color_mix.rgb, 1.0);")
        assertRGB([[128, 64, 0]], at: [center])
        node.shader = shader("gl_FragColor = vec4(v_color_mix.a, 0.0, 0.0, 1.0);")
        assertRGB([[128, 0, 0]], at: [center])
    }

    func testColorMixOfATexturedSpriteIsWhiteBlendedTowardItsColor() {
        let node = SKSpriteNode(texture: texture([[255, 255, 255, 255]]), size: CGSize(width: 100, height: 100))
        node.position = center
        scene.addChild(node)
        node.color = UIColor(red: 0, green: 0, blue: 1, alpha: 1)
        node.colorBlendFactor = 0.5
        node.shader = shader("gl_FragColor = vec4(v_color_mix.rgb, 1.0);")
        assertRGB([[128, 128, 255]], at: [center])
        node.shader = shader("gl_FragColor = SKDefaultShading();")
        assertRGB([[128, 128, 255]], at: [center])
    }

    func testCustomUniforms() {
        let node = sprite()
        let shader = shader("gl_FragColor = vec4(u_f, u_v2.y, u_v4.b, 1.0) + texture2D(u_t, vec2(0.5)) * 0.0;")
        shader.uniforms = [
            SKUniform(name: "u_f", float: 0.25),
            SKUniform(name: "u_v2", vectorFloat2: vector_float2(0, 0.5)),
            SKUniform(name: "u_v4", vectorFloat4: vector_float4(0, 0, 0.75, 1)),
            SKUniform(name: "u_t", texture: texture([[255, 255, 255, 255]])),
        ]
        node.shader = shader
        assertRGB([[64, 128, 191]], at: [center])
        shader.uniformNamed("u_f")!.floatValue = 1
        assertRGB([[255, 128, 191]], at: [center])
        let sampling = SKShader(source: "void main() { gl_FragColor = texture2D(u_t, vec2(0.5)); }")
        sampling.uniforms = [SKUniform(name: "u_t", texture: texture([[0, 128, 0, 128]]))]
        node.shader = sampling
        assertRGB([[0, 128, 0]], at: [center]) // a uniform texture is premultiplied too
    }

    func testTimeIsAvailable() {
        sprite().shader = shader("gl_FragColor = vec4(u_time >= 0.0 ? 1.0 : 0.0, 0.0, 0.0, 1.0);")
        assertRGB([[255, 0, 0]], at: [center])
    }

    func testAShaderThatFailsToCompileDrawsTheDefaultShading() {
        sprite().shader = shader("gl_FragColor = undefined_symbol;")
        assertRGB([[255, 0, 0]], at: [center])
    }

    func testAttributesGiveEachNodeSharingAShaderItsOwnValue() {
        let shared = shader("gl_FragColor = vec4(a_level, a_pair.y, 0.0, 1.0);")
        shared.attributes = [
            SKAttribute(name: "a_level", type: .float),
            SKAttribute(name: "a_pair", type: .vectorFloat2),
        ]
        let left = sprite()
        left.size = CGSize(width: 40, height: 40)
        left.position = CGPoint(x: 50, y: 100)
        let right = sprite()
        right.size = CGSize(width: 40, height: 40)
        right.position = CGPoint(x: 150, y: 100)
        left.shader = shared
        right.shader = shared
        left.setValue(SKAttributeValue(float: 0.25), forAttribute: "a_level")
        left.setValue(SKAttributeValue(vectorFloat2: vector_float2(0, 1)), forAttribute: "a_pair")
        right.setValue(SKAttributeValue(float: 1), forAttribute: "a_level")
        XCTAssertEqual(left.value(forAttributeNamed: "a_level")?.floatValue, 0.25)
        XCTAssertNil(right.value(forAttributeNamed: "a_pair"))
        right.setValue(SKAttributeValue(vectorFloat2: vector_float2(0, 0)), forAttribute: "a_pair")
        assertRGB([[64, 255, 0], [255, 0, 0]], at: [CGPoint(x: 50, y: 100), CGPoint(x: 150, y: 100)])
        let shape = SKShapeNode(rectOf: CGSize(width: 20, height: 20))
        shape.position = CGPoint(x: 100, y: 40)
        shape.fillColor = .red
        shape.fillShader = shared
        shape.setValue(SKAttributeValue(float: 0.5), forAttribute: "a_level")
        shape.setValue(SKAttributeValue(vectorFloat2: vector_float2(0, 0.5)), forAttribute: "a_pair")
        scene.addChild(shape)
        assertRGB([[128, 128, 0]], at: [shape.position])
    }

    // MARK: - Shapes

    /// A 100×100 square shape at the scene's center, filled red, its stroke 10 wide and green.
    private func square() -> SKShapeNode {
        let shape = SKShapeNode(rectOf: CGSize(width: 100, height: 100))
        shape.position = center
        shape.fillColor = .red
        shape.strokeColor = .green
        shape.lineWidth = 10
        scene.addChild(shape)
        return shape
    }

    func testAFillShaderShadesOnlyTheFill() {
        let shape = square()
        shape.alpha = 0.5
        shape.fillShader = shader("gl_FragColor = SKDefaultShading();")
        assertRGB([[128, 0, 0], [0, 128, 0]], at: [center, CGPoint(x: 100, y: 150)])
        shape.fillShader = shader("gl_FragColor = vec4(0.0, 0.0, 1.0, 1.0);")
        assertRGB([[0, 0, 255], [0, 128, 0]], at: [center, CGPoint(x: 100, y: 150)])
        shape.fillShader = shader("gl_FragColor = vec4(v_color_mix.rgb, 1.0);")
        assertRGB([[128, 0, 0]], at: [center])
    }

    func testAFillShadersTexCoordSpansThePathsBoundingBox() {
        square().fillShader = shader("gl_FragColor = vec4(v_tex_coord, 0.0, 1.0);")
        assertRGB(
            [[15, 15, 0], [240, 15, 0], [128, 128, 0]],
            at: [CGPoint(x: 56, y: 56), CGPoint(x: 144, y: 56), center],
            accuracy: 4
        )
    }

    func testAStrokeShaderShadesOnlyTheStroke() {
        let shape = square()
        shape.strokeShader = shader("gl_FragColor = vec4(0.0, 0.0, 1.0, 1.0);")
        assertRGB([[255, 0, 0], [0, 0, 255]], at: [center, CGPoint(x: 100, y: 150)])
        shape.strokeShader = shader("gl_FragColor = SKDefaultShading();")
        assertRGB([[0, 255, 0]], at: [CGPoint(x: 100, y: 150)])
    }

    func testPathLengthAndDistanceAlongTheStroke() {
        let shape = square()
        shape.strokeShader = shader("gl_FragColor = vec4(u_path_length / 1000.0, v_path_distance / 400.0, 0.0, 1.0);")
        // The path is 400 long; the distance runs from its bottom left corner counterclockwise.
        assertRGB(
            [[102, 6, 0], [102, 57, 0], [102, 70, 0], [102, 121, 0], [102, 134, 0], [102, 185, 0], [102, 198, 0], [102, 249, 0]],
            at: [
                CGPoint(x: 60, y: 50), CGPoint(x: 140, y: 50), CGPoint(x: 150, y: 60), CGPoint(x: 150, y: 140),
                CGPoint(x: 140, y: 150), CGPoint(x: 60, y: 150), CGPoint(x: 50, y: 140), CGPoint(x: 50, y: 60),
            ],
            accuracy: 4
        )
        shape.fillShader = shader("gl_FragColor = vec4(u_path_length / 1000.0, 0.0, 0.0, 1.0);")
        assertRGB([[0, 0, 0]], at: [center]) // a fill has no path length
    }

    // MARK: - Emitters

    func testAnEmitterShaderShadesEachParticle() {
        let emitter = SKEmitterNode()
        emitter.particleTexture = texture([[255, 255, 255, 255]])
        emitter.particleSize = CGSize(width: 40, height: 40)
        emitter.particleBirthRate = 1000
        emitter.numParticlesToEmit = 1
        emitter.particleLifetime = 10
        emitter.particleSpeed = 0
        emitter.particleColor = .red
        emitter.particleColorBlendFactor = 1
        emitter.particleAlpha = 0.5
        emitter.position = center
        scene.addChild(emitter)
        emitter.advanceSimulationTime(1)
        emitter.shader = shader("gl_FragColor = SKDefaultShading();")
        assertRGB([[128, 0, 0]], at: [center])
        emitter.shader = shader("gl_FragColor = vec4(v_color_mix.rgb, 1.0);")
        assertRGB([[128, 0, 0]], at: [center])
        emitter.shader = shader("gl_FragColor = vec4(v_tex_coord, 0.0, 1.0);")
        assertRGB([[13, 13, 0], [128, 128, 0]], at: [CGPoint(x: 82, y: 82), center], accuracy: 4)
    }
}
