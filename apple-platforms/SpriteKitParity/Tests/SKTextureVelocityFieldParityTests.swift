import SpriteKit
import XCTest

/// Records `SKFieldNode.velocityField(with:)`, the texture-driven velocity field, which
/// bitzgroup/SpriteKit mirrors (PARITY_GAP_PLAN.md P5). The texture is a lookup table indexed by
/// the body's velocity, not its position: with the velocity `v` in meters per second turned by
/// the field's rotation, the texel read is column `Int(width / 2 + v.x × width)` and row
/// `Int(height / 2 + v.y × height)` counted from the top (each truncated towards zero, `width / 2`
/// in whole pixels), and a body whose velocity reads outside the texture is stopped. A texel's
/// red and green bytes `c` are `(c − 127) / 127` meters per second, times its alpha over 255,
/// and the body's velocity is set to that times `(strength × √|xScale × yScale| / dᶠᵃˡˡᵒᶠᶠ)²`,
/// `d` measured as for the other fields.
final class SKTextureVelocityFieldParityTests: XCTestCase {
    private var scene: SKScene!
    private var renderer: SKRenderer!
    private var time: TimeInterval = 100

    override func setUp() {
        super.setUp()
        scene = SKScene(size: CGSize(width: 400, height: 400))
        scene.physicsWorld.gravity = .zero
        renderer = SKRenderer(device: MTLCreateSystemDefaultDevice()!)
        renderer.scene = scene
        renderer.update(atTime: time)
    }

    private func step() {
        time += 1.0 / 120
        renderer.update(atTime: time)
    }

    /// A texture of [width]×[height] pixels, each [color].
    private func solid(_ color: [UInt8], width: Int = 1, height: Int = 1) -> SKTexture {
        var bytes: [UInt8] = []
        for _ in 0..<(width * height) { bytes += color }
        return SKTexture(data: Data(bytes), size: CGSize(width: width, height: height))
    }

    /// 256×256: red is the column, green the row from the bottom.
    private func gradient() -> SKTexture {
        var bytes: [UInt8] = []
        for row in 0..<256 {
            for column in 0..<256 { bytes += [UInt8(column), UInt8(row), 128, 255] }
        }
        return SKTexture(data: Data(bytes), size: CGSize(width: 256, height: 256))
    }

    private func field(_ texture: SKTexture?, _ configure: (SKFieldNode) -> Void = { _ in }) -> SKFieldNode {
        let field = texture.map { SKFieldNode.velocityField(with: $0) } ?? SKFieldNode.velocityField(withVector: vector_float3(1, 0, 0))
        field.position = CGPoint(x: 200, y: 200)
        configure(field)
        return field
    }

    private func addBody(at: CGPoint, velocity: CGVector) -> SKPhysicsBody {
        let node = SKNode()
        node.position = at
        let body = SKPhysicsBody(circleOfRadius: 5)
        body.linearDamping = 0
        body.affectedByGravity = false
        node.physicsBody = body
        scene.addChild(node)
        body.velocity = velocity
        return body
    }

    /// The velocity [field] sets, after one step, on a body at [at] moving at [velocity].
    private func velocity(_ field: SKFieldNode, at: CGPoint = CGPoint(x: 350, y: 200), from velocity: CGVector = .zero) -> CGVector {
        scene.removeAllChildren()
        scene.addChild(field)
        let body = addBody(at: at, velocity: velocity)
        step()
        return body.velocity
    }

    /// The gradient's column and row from the bottom that set [v].
    private func texel(_ v: CGVector) -> CGPoint {
        CGPoint(x: (v.dx * 127 / 150 + 127).rounded(), y: (v.dy * 127 / 150 + 127).rounded())
    }

    private func assertVector(_ v: CGVector, _ x: CGFloat, _ y: CGFloat, accuracy: CGFloat = 0.01, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(v.dx, x, accuracy: accuracy, "\(v)", file: file, line: line)
        XCTAssertEqual(v.dy, y, accuracy: accuracy, "\(v)", file: file, line: line)
    }

    private func mps(_ c: CGFloat, alpha: CGFloat = 255) -> CGFloat { (c - 127) / 127 * 150 * alpha / 255 }

    /// A texel's red and green set the velocity, `(c − 127) / 127` m/s times alpha over 255; blue
    /// is ignored. The body's own velocity is replaced.
    func testATexelSetsTheVelocity() {
        assertVector(velocity(field(solid([255, 128, 0, 255])), from: CGVector(dx: 0, dy: 20)), mps(255), mps(128))
        assertVector(velocity(field(solid([0, 127, 255, 255]))), -150, 0)
        assertVector(velocity(field(solid([192, 64, 128, 255]))), mps(192), mps(64))
        assertVector(velocity(field(solid([64, 64, 64, 128]))), mps(64, alpha: 128), mps(64, alpha: 128))
        assertVector(velocity(field(solid([0, 0, 0, 0]))), 0, 0)
    }

    /// The velocity is multiplied by `(strength × √|xScale × yScale|)²`.
    func testStrengthAndScaleCountSquared() {
        let t = solid([255, 128, 128, 255])
        assertVector(velocity(field(t) { $0.strength = 2 }), mps(255) * 4, mps(128) * 4)
        assertVector(velocity(field(t) { $0.strength = 0.5 }), mps(255) / 4, mps(128) / 4)
        assertVector(velocity(field(t) { $0.strength = -1 }), mps(255), mps(128))
        assertVector(velocity(field(t) { $0.strength = 0 }), 0, 0)
        assertVector(velocity(field(t) { $0.xScale = 2 }), mps(255) * 2, mps(128) * 2)
        assertVector(velocity(field(t) { $0.strength = 2; $0.setScale(2) }), mps(255) * 16, mps(128) * 16, accuracy: 0.1)
    }

    /// With a falloff, the velocity is divided by `d` raised to twice the falloff, `d` in meters
    /// divided by the field's scale, never less than `minimumRadius`.
    func testFalloffCountsSquared() {
        let t = solid([255, 128, 128, 255])
        let at = CGPoint(x: 260, y: 200)
        assertVector(velocity(field(t) { $0.falloff = 1 }, at: at), mps(255) * 6.25, mps(128) * 6.25, accuracy: 0.05)
        assertVector(velocity(field(t) { $0.falloff = 1; $0.setScale(2) }, at: at), mps(255) * 100, mps(128) * 100, accuracy: 0.5)
        assertVector(velocity(field(t) { $0.falloff = 1; $0.minimumRadius = 75; $0.setScale(2) }, at: at), mps(255) * 16, mps(128) * 16, accuracy: 0.1)
    }

    /// The body's velocity picks the texel, wherever the body and the field are.
    func testTheBodysVelocityPicksTheTexel() {
        let g = gradient()
        XCTAssertEqual(texel(velocity(field(g))), CGPoint(x: 128, y: 127))
        XCTAssertEqual(texel(velocity(field(g), at: CGPoint(x: 10, y: 390))), CGPoint(x: 128, y: 127))
        XCTAssertEqual(texel(velocity(field(g), from: CGVector(dx: 1, dy: 0))), CGPoint(x: 129, y: 127))
        XCTAssertEqual(texel(velocity(field(g), from: CGVector(dx: 7, dy: 0))), CGPoint(x: 139, y: 127))
        XCTAssertEqual(texel(velocity(field(g), from: CGVector(dx: 20, dy: 0))), CGPoint(x: 162, y: 127))
        XCTAssertEqual(texel(velocity(field(g), from: CGVector(dx: 0, dy: 20))), CGPoint(x: 128, y: 93))
        XCTAssertEqual(texel(velocity(field(g), from: CGVector(dx: 0, dy: -20))), CGPoint(x: 128, y: 162))
        XCTAssertEqual(texel(velocity(field(g), from: CGVector(dx: 30, dy: 40))), CGPoint(x: 179, y: 59))
        let scaled = velocity(field(g) { $0.setScale(2) }, from: CGVector(dx: 20, dy: 0))
        XCTAssertEqual(texel(CGVector(dx: scaled.dx / 4, dy: scaled.dy / 4)), CGPoint(x: 162, y: 127), "the scale doesn't move the texel")
    }

    /// The velocity is turned by the field's rotation before it picks the texel; the velocity set
    /// isn't turned back.
    func testTheFieldsRotationTurnsTheVelocity() {
        let g = gradient()
        XCTAssertEqual(texel(velocity(field(g) { $0.zRotation = .pi / 2 }, from: CGVector(dx: 0, dy: 20))), CGPoint(x: 93, y: 127))
        XCTAssertEqual(texel(velocity(field(g) { $0.zRotation = 0.3 }, from: CGVector(dx: 0, dy: 20))), CGPoint(x: 117, y: 95))
        assertVector(velocity(field(solid([255, 128, 128, 255])) { $0.zRotation = .pi / 2 }), mps(255), mps(128))
    }

    /// A velocity that reads outside the texture stops the body: on each axis, `Int(n / 2 + v × n)`
    /// must be in `0..<n`.
    func testAVelocityOutsideTheTextureStopsTheBody() {
        let edges: [(Int, [(CGFloat, Bool)])] = [
            (1, [(-150, false), (-149.5, true), (149.5, true), (150, false)]),
            (2, [(-150, false), (-149.5, true), (74.5, true), (75, false)]),
            (3, [(-100, false), (-99.5, true), (99.5, true), (100, false)]),
            (4, [(-112.5, false), (-112, true), (74.5, true), (75, false)]),
        ]
        for (n, cases) in edges {
            let t = solid([255, 255, 128, 255], width: n, height: n)
            for (speed, acts) in cases {
                let across = velocity(field(t), from: CGVector(dx: speed, dy: 0))
                XCTAssertEqual(across.dx != 0, acts, "\(n) px, dx \(speed)")
                let up = velocity(field(t), from: CGVector(dx: 0, dy: speed))
                XCTAssertEqual(up.dx != 0, acts, "\(n) px, dy \(speed)")
            }
        }
        let g = gradient()
        assertVector(velocity(field(g), from: CGVector(dx: -75.5, dy: 0)), -150, 0)
        assertVector(velocity(field(g), from: CGVector(dx: -76, dy: 0)), 0, 0)
    }

    /// So a body sent faster than the texture reaches is stopped on the next step.
    func testATooFastBodyIsStoppedNextStep() {
        scene.addChild(field(solid([255, 128, 128, 255])))
        let body = addBody(at: CGPoint(x: 350, y: 200), velocity: .zero)
        step()
        assertVector(body.velocity, mps(255), mps(128))
        step()
        assertVector(body.velocity, 0, 0)
    }

    /// A texture cut from another reads only its own pixels.
    func testASubTextureReadsItsOwnPixels() {
        var bytes: [UInt8] = []
        for _ in 0..<2 {
            for column in 0..<4 { bytes += [column < 2 ? 0 : 255, 128, 128, 255] }
        }
        let strip = SKTexture(data: Data(bytes), size: CGSize(width: 4, height: 2))
        let right = SKTexture(rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1), in: strip)
        assertVector(velocity(field(right), from: CGVector(dx: -60, dy: 0)), mps(255), mps(128))
        assertVector(velocity(field(strip), from: CGVector(dx: -60, dy: 0)), -150, mps(128))
    }

    /// The velocity read is the body's at the start of the step, and gravity isn't added after.
    func testGravityIsNotAdded() {
        scene.physicsWorld.gravity = CGVector(dx: 0, dy: -9.8)
        scene.addChild(field(gradient()))
        let body = addBody(at: CGPoint(x: 260, y: 200), velocity: CGVector(dx: 20, dy: 0))
        body.affectedByGravity = true
        step()
        XCTAssertEqual(texel(body.velocity), CGPoint(x: 162, y: 127))
        XCTAssertEqual(body.velocity.dy, 0, accuracy: 1e-4)
    }

    /// `texture` reads `nil` on a velocity field, made with one or not, and back on other kinds.
    /// Setting one on a vector velocity field makes it read the texture; taking it from a
    /// texture field leaves the field doing nothing, its `direction` being `Float.greatestFiniteMagnitude`.
    /// A copy of a texture field does nothing either.
    func testTheTextureProperty() {
        let t = solid([255, 128, 128, 255])
        XCTAssertNil(field(t).texture)
        XCTAssertEqual(field(t).direction, vector_float3(repeating: .greatestFiniteMagnitude))
        let radial = SKFieldNode.radialGravityField()
        radial.texture = t
        XCTAssertTrue(radial.texture === t)
        assertVector(velocity(field(nil) { $0.texture = t }, from: CGVector(dx: 0, dy: 10)), mps(255), mps(128))
        XCTAssertNil(field(nil) { $0.texture = t }.texture)
        assertVector(velocity(field(t) { $0.texture = nil }, from: CGVector(dx: 0, dy: 10)), 0, 10)
        let copy = field(t).copy() as! SKFieldNode
        copy.position = CGPoint(x: 200, y: 200)
        assertVector(velocity(copy, from: CGVector(dx: 0, dy: 10)), 0, 10)
    }
}
