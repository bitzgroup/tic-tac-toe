import SpriteKit
import XCTest

/// Records the field kinds beyond gravity, drag and velocity (spring, electric, magnetic, vortex,
/// noise, turbulence, custom) and `SKPhysicsWorld.sampleFields(at:)`, which bitzgroup/SpriteKit
/// mirrors (PARITY_GAP_PLAN.md P5). Fields work in meters (150 points): a field's force is in
/// newtons, and a body accelerates by it divided by its mass. Distances `d` below are in meters
/// from the field node, never less than `minimumRadius`.
final class SKFieldKindsParityTests: SKPhysicsParityTestCase {
    /// Lets the newly presented scene settle first: its first frames can come late, and a body
    /// added before then has its first physics step stretched over the wait.
    override func setUp() {
        super.setUp()
        runFrames(0.2)
    }

    /// The acceleration (points/s²) a body of [radius] at [at] gets from [field] at (200, 200)
    /// over its first frames, read against a reference body falling at −9.8 m/s², so the number
    /// of physics steps doesn't matter.
    private func acceleration(
        of field: SKFieldNode,
        at: CGPoint = CGPoint(x: 300, y: 200),
        radius: CGFloat = 10,
        charge: CGFloat = 0,
        velocity: CGVector = .zero,
        parent: SKNode? = nil
    ) -> CGVector {
        accelerations(of: field, at: at, radii: [radius], charge: charge, velocity: velocity, parent: parent)[0]
    }

    /// [acceleration] for bodies of each of [radii], all at [at] in the same run (they don't
    /// collide), so they go through the same physics steps.
    private func accelerations(
        of field: SKFieldNode,
        at: CGPoint = CGPoint(x: 300, y: 200),
        radii: [CGFloat],
        charge: CGFloat = 0,
        velocity: CGVector = .zero,
        parent: SKNode? = nil
    ) -> [CGVector] {
        world.gravity = CGVector(dx: 0, dy: -9.8)
        if parent == nil { field.position = CGPoint(x: 200, y: 200) }
        (parent ?? scene).addChild(field)
        let bodies = radii.map { radius in
            let body = SKPhysicsBody(circleOfRadius: radius)
            body.linearDamping = 0
            body.collisionBitMask = 0
            body.charge = charge
            body.affectedByGravity = false
            return body
        }
        let nodes = bodies.map { add("body", $0, at: at) }
        bodies.forEach { $0.velocity = velocity }
        let reference = SKPhysicsBody(circleOfRadius: 2)
        reference.fieldBitMask = 0
        reference.collisionBitMask = 0
        reference.linearDamping = 0
        let referenceNode = add("reference", reference, at: CGPoint(x: -900, y: 0))
        runFrames(1.0 / 20)
        let k = -1470 / reference.velocity.dy
        let result = bodies.map { CGVector(dx: ($0.velocity.dx - velocity.dx) * k, dy: ($0.velocity.dy - velocity.dy) * k) }
        nodes.forEach { $0.removeFromParent() }
        referenceNode.removeFromParent()
        field.removeFromParent()
        runFrames(0.05)
        return result
    }

    private func weak<T: SKFieldNode>(_ field: T, _ strength: Float = 0.001) -> T {
        field.strength = strength
        return field
    }

    /// The mass of a circle body of [radius] points: π r² in square meters.
    private func mass(_ radius: CGFloat) -> CGFloat { .pi * pow(radius / 150, 2) }

    private func assertVector(_ v: CGVector, _ x: CGFloat, _ y: CGFloat, accuracy: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(v.dx, x, accuracy: accuracy, "\(v)", file: file, line: line)
        XCTAssertEqual(v.dy, y, accuracy: accuracy, "\(v)", file: file, line: line)
    }

    func testDefaults() {
        XCTAssertEqual(SKFieldNode.springField().falloff, -1)
        XCTAssertEqual(SKFieldNode.electricField().falloff, 1)
        XCTAssertEqual(SKFieldNode.magneticField().falloff, 1)
        XCTAssertEqual(SKFieldNode.vortexField().falloff, 0)
        XCTAssertEqual(SKFieldNode.customField { _, _, _, _, _ in .zero }.falloff, 0)
        let noise = SKFieldNode.noiseField(withSmoothness: 0.3, animationSpeed: 2)
        XCTAssertEqual(noise.falloff, 0)
        XCTAssertEqual(noise.smoothness, 0.3, accuracy: 1e-6)
        XCTAssertEqual(noise.animationSpeed, 2)
        let turbulence = SKFieldNode.turbulenceField(withSmoothness: 3, animationSpeed: -2)
        XCTAssertEqual(turbulence.falloff, 0)
        XCTAssertEqual(turbulence.smoothness, 3, "not clamped")
        XCTAssertEqual(turbulence.animationSpeed, -2)
        XCTAssertEqual(SKFieldNode.radialGravityField().smoothness, 0)
        XCTAssertEqual(SKFieldNode.radialGravityField().animationSpeed, 0)
        XCTAssertEqual(SKFieldNode.springField().strength, 1)
    }

    /// A spring pulls with `strength × d` newtons (its default falloff is −1), so it accelerates
    /// a lighter body more.
    func testASpringPullsInProportionToDistance() {
        assertVector(acceleration(of: weak(.springField())), -0.001 * (2.0 / 3) / mass(10) * 150, 0, accuracy: 0.1)
        assertVector(acceleration(of: weak(.springField()), radius: 20), -0.001 * (2.0 / 3) / mass(20) * 150, 0, accuracy: 0.05)
        assertVector(acceleration(of: weak(.springField()), at: CGPoint(x: 350, y: 200)), -0.001 / mass(10) * 150, 0, accuracy: 0.15)
    }

    /// An electric field pushes a charge away (pulls an opposite one) with
    /// `strength × charge / d` newtons; an uncharged body feels nothing.
    func testAnElectricFieldActsOnCharge() {
        let near = 0.001 / (2.0 / 3) / mass(10) * 150
        assertVector(acceleration(of: weak(.electricField()), charge: 1), near, 0, accuracy: 0.2)
        assertVector(acceleration(of: weak(.electricField()), charge: -1), -near, 0, accuracy: 0.2)
        assertVector(acceleration(of: weak(.electricField()), charge: 0.5), near / 2, 0, accuracy: 0.1)
        assertVector(acceleration(of: weak(.electricField()), radius: 20, charge: 2), 2 * 0.001 / (2.0 / 3) / mass(20) * 150, 0, accuracy: 0.1)
        assertVector(acceleration(of: weak(.electricField())), 0, 0, accuracy: 0)
    }

    /// A magnetic field pushes a moving body sideways with `velocity × B` newtons, `B` being
    /// `strength / d` out of the screen. The charge only switches it on: any nonzero charge, of
    /// either sign, feels the same force, and an uncharged body none.
    func testAMagneticFieldPushesAMovingChargeSideways() {
        let up = CGVector(dx: 0, dy: 150)
        let expected = 0.001 * 1 / (2.0 / 3) / mass(10) * 150
        for charge in [1, -1, 0.5, 2] as [CGFloat] {
            assertVector(acceleration(of: weak(.magneticField()), charge: charge, velocity: up), expected, 0, accuracy: 0.2)
        }
        assertVector(acceleration(of: weak(.magneticField()), charge: 1, velocity: CGVector(dx: 0, dy: 300)), 2 * expected, 0, accuracy: 0.3)
        assertVector(acceleration(of: weak(.magneticField()), radius: 20, charge: 2, velocity: up), 0.001 / (2.0 / 3) / mass(20) * 150, 0, accuracy: 0.1)
        assertVector(acceleration(of: weak(.magneticField()), charge: 0, velocity: up), 0, 0, accuracy: 0)
        assertVector(acceleration(of: weak(.magneticField()), charge: 1), 0, 0, accuracy: 0)
    }

    /// A vortex pushes at right angles to the line from the field, counterclockwise, at
    /// `strength / mass²` meters per second squared (a force of `strength / mass`), whatever the
    /// body's velocity, and divided by `d` raised to `falloff`. It does nothing while
    /// `|strength × mass|` is below 2⁻¹⁵.
    func testAVortexTurnsBodiesAround() {
        func expected(_ strength: CGFloat, _ radius: CGFloat) -> CGFloat { strength / pow(mass(radius), 2) * 150 }
        assertVector(acceleration(of: weak(.vortexField()), radius: 20), 0, expected(0.001, 20), accuracy: 0.1)
        assertVector(acceleration(of: weak(.vortexField()), radius: 20, velocity: CGVector(dx: 150, dy: 0)), 0, expected(0.001, 20), accuracy: 0.1)
        assertVector(acceleration(of: weak(.vortexField(), -0.001), radius: 20), 0, -expected(0.001, 20), accuracy: 0.1)
        assertVector(acceleration(of: weak(.vortexField()), radius: 30), 0, expected(0.001, 30), accuracy: 0.02)
        assertVector(acceleration(of: weak(.vortexField()), at: CGPoint(x: 200, y: 300), radius: 20), -expected(0.001, 20), 0, accuracy: 0.1)
        assertVector(acceleration(of: weak(.vortexField()), at: CGPoint(x: 350, y: 200), radius: 20), 0, expected(0.001, 20), accuracy: 0.1)
        let fallingOff = weak(SKFieldNode.vortexField())
        fallingOff.falloff = 1
        assertVector(acceleration(of: fallingOff, at: CGPoint(x: 250, y: 200), radius: 20), 0, 3 * expected(0.001, 20), accuracy: 0.5)
        // Below the cutoff: 0.00054 × 0.05585 and 0.0021 × 0.01396 are under 2⁻¹⁵ (3.05e-5);
        // 0.001 × 0.03142 and 0.003 × 0.01396 are over it.
        assertVector(acceleration(of: weak(.vortexField(), 0.00054), radius: 20), 0, 0, accuracy: 0)
        assertVector(acceleration(of: weak(.vortexField(), 0.0021), radius: 10), 0, 0, accuracy: 0)
        XCTAssertGreaterThan(acceleration(of: weak(.vortexField()), radius: 15).dy, 100)
        XCTAssertGreaterThan(acceleration(of: weak(.vortexField(), 0.003), radius: 10).dy, 1000)
    }

    /// Noise is a force (a heavier body moves less), the same with the body moving or not.
    /// Turbulence is an acceleration (mass doesn't matter) that grows with the square of the
    /// speed, and is nothing on a body at rest.
    func testNoiseIsAForceAndTurbulenceGrowsWithSpeed() {
        let light = acceleration(of: weak(.noiseField(withSmoothness: 0.5, animationSpeed: 0), 0.01))
        let heavy = acceleration(of: weak(.noiseField(withSmoothness: 0.5, animationSpeed: 0), 0.01), radius: 20)
        XCTAssertGreaterThan(hypot(light.dx, light.dy), 1)
        XCTAssertEqual(heavy.dx * 4, light.dx, accuracy: 0.05 * abs(light.dx))
        XCTAssertEqual(heavy.dy * 4, light.dy, accuracy: 0.05 * abs(light.dy) + 0.05)

        func turbulence(speed: CGFloat) -> CGVector {
            acceleration(of: weak(.turbulenceField(withSmoothness: 0.5, animationSpeed: 0), 0.01), velocity: CGVector(dx: 0, dy: speed))
        }
        assertVector(turbulence(speed: 0), 0, 0, accuracy: 0)
        let slow = turbulence(speed: 75)
        let fast = turbulence(speed: 150)
        XCTAssertGreaterThan(hypot(fast.dx, fast.dy), 0.5)
        XCTAssertEqual(hypot(fast.dx, fast.dy) / hypot(slow.dx, slow.dy), 4, accuracy: 0.3)
        // Bodies in the same run, as one moving through the noise samples it where it has got to.
        let together = accelerations(
            of: weak(.turbulenceField(withSmoothness: 0.5, animationSpeed: 0), 0.01), radii: [10, 20], velocity: CGVector(dx: 0, dy: 150)
        )
        XCTAssertGreaterThan(hypot(together[0].dx, together[0].dy), 0.5)
        assertVector(together[1], together[0].dx, together[0].dy, accuracy: 0.01)
    }

    /// A linear field's vector turns with the field node's rotation in the scene, its parents'
    /// included; radial and vortex fields don't care.
    func testALinearFieldTurnsWithTheFieldNode() {
        let turned = SKFieldNode.linearGravityField(withVector: vector_float3(0.001, 0, 0))
        turned.zRotation = .pi / 2
        assertVector(acceleration(of: turned, radius: 20), 0, 0.15, accuracy: 0.002)
        let holder = SKNode()
        holder.position = CGPoint(x: 200, y: 200)
        holder.zRotation = .pi
        scene.addChild(holder)
        let inTurnedParent = SKFieldNode.linearGravityField(withVector: vector_float3(0.001, 0, 0))
        assertVector(acceleration(of: inTurnedParent, radius: 20, parent: holder), -0.15, 0, accuracy: 0.002)
        let vortex = weak(SKFieldNode.vortexField())
        vortex.zRotation = .pi / 2
        assertVector(acceleration(of: vortex, radius: 20), 0, 0.001 / pow(mass(20), 2) * 150, accuracy: 0.1)
    }

    /// A custom field's block gets the body's position from the field node and its velocity, in
    /// meters, both turned by the field node's rotation (not undone: a field turned a quarter
    /// turn counterclockwise sees a body to its right as above it), the position then divided by
    /// its scale (`SKFieldScaleParityTests`; here the scale is along the turned offset's unmoved
    /// axis); and the body's mass and charge. The force it returns is in newtons, along the scene's axes.
    func testACustomFieldsBlockGetsTheBodyTurnedByTheFieldsRotation() {
        var calls: [(position: vector_float3, velocity: vector_float3, mass: Float, charge: Float, time: TimeInterval)] = []
        let field = SKFieldNode.customField { position, velocity, mass, charge, time in
            calls.append((position, velocity, mass, charge, time))
            return vector_float3(0.001, 0, 0)
        }
        field.zRotation = .pi / 2
        field.xScale = 2
        let result = acceleration(of: field, radius: 20, charge: 0.5, velocity: CGVector(dx: 0, dy: 150))
        assertVector(result, 0.001 / mass(20) * 150, 0, accuracy: 0.01)
        XCTAssertEqual(calls[1].time - calls[0].time, 1.0 / 120, accuracy: 1e-6)
        let first = calls[0]
        XCTAssertEqual(first.position.x, 0, accuracy: 1e-4)
        XCTAssertEqual(first.position.y, 2.0 / 3, accuracy: 1e-4)
        XCTAssertEqual(first.velocity.x, -1, accuracy: 1e-4)
        XCTAssertEqual(first.velocity.y, 0, accuracy: 1e-4)
        XCTAssertEqual(first.mass, Float(mass(20)), accuracy: 1e-6)
        XCTAssertEqual(first.charge, 0.5)
    }

    /// Adds a resting body far away (fields only take their places in the world once it has
    /// stepped with a body in it), then [fields] at their positions, and lets a frame run.
    private func withFields(_ fields: [SKFieldNode], _ check: () -> Void) {
        let body = SKPhysicsBody(circleOfRadius: 1)
        body.isDynamic = false
        add("anchor", body, at: CGPoint(x: -5000, y: -5000))
        fields.forEach(scene.addChild)
        runFrames(0.1)
        check()
        fields.forEach { $0.removeFromParent() }
    }

    private func sample(_ x: CGFloat, _ y: CGFloat) -> vector_float3 {
        world.sampleFields(at: vector_float3(Float(x), Float(y), 0))
    }

    private func assertSample(_ x: CGFloat, _ y: CGFloat, _ expected: (Float, Float), accuracy: Float = 1e-4, file: StaticString = #filePath, line: UInt = #line) {
        let v = sample(x, y)
        XCTAssertEqual(v.x, expected.0, accuracy: accuracy, "\(v)", file: file, line: line)
        XCTAssertEqual(v.y, expected.1, accuracy: accuracy, "\(v)", file: file, line: line)
        XCTAssertEqual(v.z, 0, file: file, line: line)
    }

    /// `sampleFields(at:)` (a point in the scene) sums the forces of the fields, in newtons, on a
    /// body of 1 kg with a charge of 1 at rest there — so velocity-driven fields add nothing.
    func testSampleFieldsSumsTheForcesOnAOneKilogramUnitChargeAtRest() {
        let radial = SKFieldNode.radialGravityField()
        radial.position = CGPoint(x: 200, y: 200)
        withFields([radial]) {
            // 3 by 4 meters away: a pull of 1/25 N.
            assertSample(650, 800, (-0.6 / 25, -0.8 / 25))
        }
        let linear = SKFieldNode.linearGravityField(withVector: vector_float3(1, 2, 0))
        withFields([linear]) { assertSample(17, -40, (1, 2)) }
        let spring = SKFieldNode.springField()
        spring.position = CGPoint(x: 200, y: 200)
        withFields([spring]) { assertSample(500, 200, (-2, 0)) }
        let electric = SKFieldNode.electricField()
        electric.position = CGPoint(x: 200, y: 200)
        withFields([electric]) { assertSample(200, 500, (0, 0.5)) }
        let vortex = SKFieldNode.vortexField()
        vortex.position = CGPoint(x: 200, y: 200)
        withFields([vortex]) { assertSample(500, 200, (0, 1)) }
        let resting = [
            SKFieldNode.dragField(), SKFieldNode.velocityField(withVector: vector_float3(3, 4, 0)), SKFieldNode.magneticField(),
            SKFieldNode.turbulenceField(withSmoothness: 0.5, animationSpeed: 1),
        ]
        withFields(resting) { assertSample(320, 70, (0, 0), accuracy: 0) }
        let two = [SKFieldNode.linearGravityField(withVector: vector_float3(1, 0, 0)), SKFieldNode.linearGravityField(withVector: vector_float3(0, 3, 0))]
        withFields(two) { assertSample(0, 0, (1, 3)) }
        let off = SKFieldNode.linearGravityField(withVector: vector_float3(1, 0, 0))
        off.isEnabled = false
        let masked = SKFieldNode.linearGravityField(withVector: vector_float3(0, 1, 0))
        masked.categoryBitMask = 0
        withFields([off, masked]) { assertSample(0, 0, (0, 0), accuracy: 0) }
    }

    /// A custom field is sampled like a body: its block gets the point from the field node in
    /// meters, no velocity and a mass and charge of 1. Its last argument, documented as the time
    /// step, is how long the world has simulated with bodies in it (about the 0.1 seconds run
    /// here), for bodies too.
    func testSampleFieldsCallsACustomFieldsBlockForAOneKilogramUnitCharge() {
        var calls: [(position: vector_float3, velocity: vector_float3, mass: Float, charge: Float, time: TimeInterval)] = []
        let field = SKFieldNode.customField { position, velocity, mass, charge, time in
            calls.append((position, velocity, mass, charge, time))
            return vector_float3(7, 8, 9)
        }
        field.position = CGPoint(x: 200, y: 200)
        withFields([field]) {
            calls = []
            assertSample(500, 50, (7, 8), accuracy: 0)
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(calls[0].position.x, 2, accuracy: 1e-5)
            XCTAssertEqual(calls[0].position.y, -1, accuracy: 1e-5)
            XCTAssertEqual(calls[0].velocity, .zero)
            XCTAssertEqual(calls[0].mass, 1)
            XCTAssertEqual(calls[0].charge, 1)
            XCTAssertEqual(calls[0].time, 0.1, accuracy: 0.05)
        }
    }

    /// Before the world has stepped with a body in it, every field is sampled as if it sat at
    /// the scene's origin.
    func testBeforeAnyBodyFieldsAreSampledFromTheOrigin() {
        let radial = SKFieldNode.radialGravityField()
        radial.falloff = 0
        radial.position = CGPoint(x: 200, y: 200)
        scene.addChild(radial)
        runFrames(0.1)
        assertSample(300, 400, (-0.6, -0.8))
    }
}
