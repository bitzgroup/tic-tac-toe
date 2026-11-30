import SpriteKit
import XCTest

/// Records `SKFieldNode`'s defaults and how its gravity fields weaken with distance —
/// bitzgroup/SpriteKit (PARITY_GAP_PLAN.md P6) mirrors them. A gravity field accelerates at
/// `strength` meters per second squared (150 points per second squared) divided by the distance
/// from the field node in meters, never less than `minimumRadius` (in points), raised to `falloff`.
/// A drag field (PARITY_GAP_PLAN.md P7) is a force that grows with the square of the speed.
final class SKFieldParityTests: XCTestCase {
    /// Records, after each frame's physics, the tracked body's x velocity and a reference body's
    /// y velocity.
    final class Recorder: SKScene {
        var body: SKPhysicsBody?
        var reference: SKPhysicsBody?
        var samples: [(vx: CGFloat, referenceVy: CGFloat)] = []
        override func didSimulatePhysics() {
            if let body { samples.append((body.velocity.dx, reference?.velocity.dy ?? 0)) }
        }
    }

    private var window: UIWindow!
    private var view: SKView!
    private var scene: Recorder!

    override func setUp() {
        super.setUp()
        view = SKView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        scene = Recorder(size: view.bounds.size)
        view.presentScene(scene)
        runFrames(0.2)
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        view = nil
        scene = nil
        super.tearDown()
    }

    private func runFrames(_ seconds: Double) {
        let done = expectation(description: "frames")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { done.fulfill() }
        wait(for: [done], timeout: seconds + 2)
    }

    /// Runs a free body [distance] points to the right of [field] for a few frames, next to a
    /// reference body the field doesn't affect (`fieldBitMask` 0) falling under the world's
    /// default gravity, and returns both velocities after each frame's physics.
    private func samples(
        under field: SKFieldNode,
        at distance: CGFloat,
        radius: CGFloat = 2,
        initialVelocity: CGVector = .zero,
        affectedByGravity: Bool = true
    ) -> [(vx: CGFloat, referenceVy: CGFloat)] {
        field.position = CGPoint(x: 0, y: 200)
        scene.addChild(field)
        func freeBody(at position: CGPoint) -> SKPhysicsBody {
            let node = SKNode()
            node.position = position
            let body = SKPhysicsBody(circleOfRadius: radius)
            body.linearDamping = 0
            body.collisionBitMask = 0
            node.physicsBody = body
            scene.addChild(node)
            return body
        }
        let body = freeBody(at: CGPoint(x: distance, y: 200))
        body.velocity = initialVelocity
        body.affectedByGravity = affectedByGravity
        let reference = freeBody(at: CGPoint(x: -500, y: 200))
        reference.fieldBitMask = 0
        scene.samples = []
        scene.body = body
        scene.reference = reference
        runFrames(0.1)
        scene.body = nil
        scene.reference = nil
        body.node?.removeFromParent()
        reference.node?.removeFromParent()
        field.removeFromParent()
        return scene.samples
    }

    /// The x acceleration (points/s²) [field] gives a body [distance] points to its right — its
    /// velocity after a few frames as a share of the reference body's, which falls at the world's
    /// −9.8 m/s² (−1470 points/s²). The ratio doesn't depend on how many physics steps ran. The
    /// body moves well under a point in that time at the distances used here.
    private func acceleration(of field: SKFieldNode, at distance: CGFloat, radius: CGFloat = 2) -> CGFloat {
        let sample = samples(under: field, at: distance, radius: radius)[2]
        return sample.vx / sample.referenceVy * -1470
    }

    private func constantRadial() -> SKFieldNode {
        let field = SKFieldNode.radialGravityField()
        field.falloff = 0
        return field
    }

    func testDefaults() {
        let radial = SKFieldNode.radialGravityField()
        XCTAssertEqual(radial.falloff, 2)
        XCTAssertEqual(radial.strength, 1)
        XCTAssertEqual(radial.minimumRadius, 0.0045776367, accuracy: 1e-9)
        let others = [
            SKFieldNode.linearGravityField(withVector: vector_float3(0, -1, 0)),
            SKFieldNode.dragField(),
            SKFieldNode.velocityField(withVector: vector_float3(1, 0, 0)),
        ]
        for field in others {
            XCTAssertEqual(field.falloff, 0)
            XCTAssertEqual(field.strength, 1)
            XCTAssertEqual(field.minimumRadius, 0.0045776367, accuracy: 1e-9)
        }
    }

    /// With no falloff, strength 1 is 1 m/s² — 150 points/s², the same units as
    /// `SKPhysicsWorld.gravity` — at any distance and whatever the body's mass. (Pulling towards
    /// the field node, so negative here.)
    func testStrengthIsMetersPerSecondSquared() {
        XCTAssertEqual(acceleration(of: constantRadial(), at: 30), -150, accuracy: 1)
        XCTAssertEqual(acceleration(of: constantRadial(), at: 300), -150, accuracy: 1)
        XCTAssertEqual(acceleration(of: constantRadial(), at: 150, radius: 20), -150, accuracy: 1)
        let strong = constantRadial()
        strong.strength = 3
        XCTAssertEqual(acceleration(of: strong, at: 150), -450, accuracy: 3)
    }

    /// The default falloff of 2 is inverse-square in meters: full strength one meter (150 points)
    /// away, a quarter at two meters, four times at half a meter.
    func testFalloffDividesByTheDistanceInMeters() {
        XCTAssertEqual(acceleration(of: .radialGravityField(), at: 150), -150, accuracy: 1)
        XCTAssertEqual(acceleration(of: .radialGravityField(), at: 300), -37.5, accuracy: 0.3)
        XCTAssertEqual(acceleration(of: .radialGravityField(), at: 75), -600, accuracy: 15)
        let linearFalloff = SKFieldNode.radialGravityField()
        linearFalloff.falloff = 1
        XCTAssertEqual(acceleration(of: linearFalloff, at: 300), -75, accuracy: 0.5)
        let rootFalloff = SKFieldNode.radialGravityField()
        rootFalloff.falloff = 0.5
        XCTAssertEqual(acceleration(of: rootFalloff, at: 300), -106.07, accuracy: 0.7)
    }

    /// `minimumRadius` is in points: 150 points from the field, a minimum of 300 makes it act as
    /// if two meters away (a quarter of its strength), while a minimum of 1 changes nothing.
    func testMinimumRadiusIsInPoints() {
        let far = SKFieldNode.radialGravityField()
        far.minimumRadius = 300
        XCTAssertEqual(acceleration(of: far, at: 150), -37.5, accuracy: 0.3)
        let tiny = SKFieldNode.radialGravityField()
        tiny.minimumRadius = 1
        XCTAssertEqual(acceleration(of: tiny, at: 150), -150, accuracy: 1)
    }

    /// A linear field's vector isn't normalized, and falloff weakens it with distance from the
    /// field node too.
    func testLinearFieldsUseTheirVectorAsGivenAndFallOff() {
        let field = SKFieldNode.linearGravityField(withVector: vector_float3(2, 0, 0))
        XCTAssertEqual(acceleration(of: field, at: 150), 300, accuracy: 2)
        let fallingOff = SKFieldNode.linearGravityField(withVector: vector_float3(1, 0, 0))
        fallingOff.falloff = 2
        XCTAssertEqual(acceleration(of: fallingOff, at: 75), 600, accuracy: 15)
        XCTAssertEqual(acceleration(of: fallingOff, at: 300), 37.5, accuracy: 0.3)
    }

    /// The tracked body's velocity after each frame under a drag [field], with the body out of
    /// the world's gravity, next to what Apple's drag model predicts for the same substeps: a
    /// force of `strength` newtons per (m/s)² against the whole velocity, divided by the mass
    /// and by the distance in meters raised to `falloff`, integrated explicitly every 1/120 s
    /// (the body moves after its velocity changes). Each frame's substep count is read from the
    /// reference body, whose velocity changes by 12.25 points/s per substep under gravity.
    private func dragSamples(
        _ field: SKFieldNode,
        at distance: CGFloat = 30,
        radius: CGFloat = 2,
        velocity: CGVector
    ) -> [(observed: CGFloat, predicted: CGFloat)] {
        let samples = samples(
            under: field, at: distance, radius: radius, initialVelocity: velocity, affectedByGravity: false
        )
        let mass = CGFloat.pi * pow(radius / 150, 2)
        var v = (x: velocity.dx / 150, y: velocity.dy / 150)
        var meters = distance / 150
        var lastReference: CGFloat = 0
        return samples.map { sample in
            let substeps = Int(((lastReference - sample.referenceVy) / 12.25).rounded())
            lastReference = sample.referenceVy
            for _ in 0..<substeps {
                let k = CGFloat(field.strength) / pow(meters, CGFloat(field.falloff))
                let factor = -k * hypot(v.x, v.y) / mass / 120
                v = (v.x + v.x * factor, v.y + v.y * factor)
                meters += v.x / 120
            }
            return (sample.vx, min(v.x * 150, 36000))
        }
    }

    private func assertFollowsTheModel(
        _ samples: [(observed: CGFloat, predicted: CGFloat)],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertGreaterThan(samples.count, 2, file: file, line: line)
        for sample in samples {
            XCTAssertEqual(sample.observed, sample.predicted, accuracy: 0.5, file: file, line: line)
        }
    }

    private func drag(_ strength: Float) -> SKFieldNode {
        let field = SKFieldNode.dragField()
        field.strength = strength
        return field
    }

    func testDragPushesWithTheSquareOfTheSpeedAndSlowsALighterBodyMore() {
        assertFollowsTheModel(dragSamples(drag(0.003), velocity: CGVector(dx: 300, dy: 0)))
        assertFollowsTheModel(dragSamples(drag(0.01), velocity: CGVector(dx: 600, dy: 0)))
        assertFollowsTheModel(dragSamples(drag(0.01), radius: 10, velocity: CGVector(dx: 300, dy: 0)))
    }

    func testDragPushesAgainstTheWholeVelocity() {
        assertFollowsTheModel(dragSamples(drag(0.003), velocity: CGVector(dx: 300, dy: 300)))
    }

    func testDragWeakensWithFalloff() {
        let field = drag(0.003)
        field.falloff = 2
        assertFollowsTheModel(dragSamples(field, at: 300, velocity: CGVector(dx: 300, dy: 0)))
    }

    /// Integrated explicitly, a strong drag overshoots: the body reverses faster each substep
    /// until it reaches the 36000 points/s speed cap.
    func testTooStrongADragOvershootsToTheSpeedCap() {
        let overshooting = dragSamples(drag(0.05), velocity: CGVector(dx: 300, dy: 0))
        XCTAssertLessThan(overshooting[0].observed, 0)
        assertFollowsTheModel(overshooting)
        let capped = dragSamples(drag(0.1), velocity: CGVector(dx: 300, dy: 0))
        XCTAssertEqual(capped[2].observed, 36000, accuracy: 10)
    }
}
