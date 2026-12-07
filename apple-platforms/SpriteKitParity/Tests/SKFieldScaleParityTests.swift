import SpriteKit
import XCTest

/// Records how a field node's scale changes its field, which bitzgroup/SpriteKit mirrors
/// (PARITY_GAP_PLAN.md P9). With `k = √|xScale × yScale|` (its parents' scales included), a
/// field's strength is multiplied by `k`, and the distance its falloff and direction use is the
/// body's offset divided by the scale. Radial, spring, electric, magnetic, vortex and drag fields
/// divide the offset along the scene's axes, the field's rotation left out; noise, turbulence
/// and custom fields turn the offset by the rotation first. A custom field's force isn't
/// multiplied by `k`, and a velocity field ignores its scale — and its strength — altogether.
final class SKFieldScaleParityTests: XCTestCase {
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

    /// Steps the world once, 1/120 of a second.
    private func step() {
        time += 1.0 / 120
        renderer.update(atTime: time)
    }

    /// A body of radius 10 at [at], moving at [velocity], with [charge].
    private func addBody(at: CGPoint, velocity: CGVector = .zero, charge: CGFloat = 0) -> SKPhysicsBody {
        let node = SKNode()
        node.position = at
        let body = SKPhysicsBody(circleOfRadius: 10)
        body.linearDamping = 0
        body.affectedByGravity = false
        body.charge = charge
        node.physicsBody = body
        scene.addChild(node)
        body.velocity = velocity
        return body
    }

    /// The acceleration (points/s²) [field], at (200, 200) with [scale] and [rotation], gives a
    /// body at [at] over one step.
    private func acceleration(
        _ field: SKFieldNode,
        scale: (CGFloat, CGFloat) = (1, 1),
        rotation: CGFloat = 0,
        at: CGPoint = CGPoint(x: 260, y: 200),
        velocity: CGVector = .zero,
        charge: CGFloat = 0
    ) -> CGVector {
        scene.removeAllChildren()
        field.position = CGPoint(x: 200, y: 200)
        field.xScale = scale.0
        field.yScale = scale.1
        field.zRotation = rotation
        scene.addChild(field)
        let body = addBody(at: at, velocity: velocity, charge: charge)
        step()
        return CGVector(dx: (body.velocity.dx - velocity.dx) * 120, dy: (body.velocity.dy - velocity.dy) * 120)
    }

    private func radial(falloff: Float = 2) -> SKFieldNode {
        let field = SKFieldNode.radialGravityField()
        field.strength = 1
        field.falloff = falloff
        return field
    }

    private func assertVector(_ v: CGVector, _ x: CGFloat, _ y: CGFloat, accuracy: CGFloat = 0.01, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(v.dx, x, accuracy: accuracy, "\(v)", file: file, line: line)
        XCTAssertEqual(v.dy, y, accuracy: accuracy, "\(v)", file: file, line: line)
    }

    /// A radial field 0.4 m from a body pulls with 150 / 0.4² points/s² unscaled; scaled by 2 it
    /// is twice as strong and the body half as far away; scaled by ½, half as strong and twice
    /// as far. A non-uniform scale divides the offset along the scene's axes.
    func testAScaledRadialFieldMeasuresDistanceInItsOwnUnits() {
        assertVector(acceleration(radial()), -937.5, 0)
        assertVector(acceleration(radial(), scale: (2, 2)), -7500, 0, accuracy: 0.1)
        assertVector(acceleration(radial(), scale: (0.5, 0.5)), -117.1875, 0)
        assertVector(acceleration(radial(), scale: (2, 1)), -3750 * sqrt(2), 0, accuracy: 0.1)
        assertVector(acceleration(radial(), scale: (1, 2)), -937.5 * sqrt(2), 0, accuracy: 0.1)
        assertVector(acceleration(radial(), scale: (-1, 1)), 937.5, 0)
        assertVector(acceleration(radial(falloff: 0)), -150, 0)
        assertVector(acceleration(radial(falloff: 0), scale: (2, 2)), -300, 0)
    }

    /// The direction is the offset divided by the scale along the scene's axes, whatever the
    /// field's rotation: (60, 30) under an `xScale` of 2 points diagonally.
    func testARadialFieldsDirectionIsTheScaledOffsetUnturned() {
        let at = CGPoint(x: 260, y: 230)
        assertVector(acceleration(radial(falloff: 0), at: at), -134.1641, -67.0821)
        assertVector(acceleration(radial(falloff: 0), scale: (2, 1), at: at), -150, -150)
        assertVector(acceleration(radial(falloff: 0), scale: (1, 2), at: at), -205.7983, -51.4496)
        assertVector(acceleration(radial(falloff: 0), scale: (-1, 1), at: at), 134.1641, -67.0821)
        assertVector(acceleration(radial(falloff: 0), rotation: .pi / 2, at: at), -134.1641, -67.0821)
        assertVector(acceleration(radial(falloff: 0), scale: (2, 1), rotation: 0.3, at: at), -150, -150)
    }

    /// `minimumRadius` is compared with the scaled distance.
    func testMinimumRadiusAppliesToTheScaledDistance() {
        let field = { () -> SKFieldNode in
            let field = self.radial()
            field.minimumRadius = 100
            return field
        }
        assertVector(acceleration(field()), -337.5, 0)
        assertVector(acceleration(field(), scale: (2, 2)), -675, 0)
        assertVector(acceleration(field(), scale: (0.5, 0.5)), -117.1875, 0)
    }

    /// A linear field's vector turns with the field but isn't scaled; its strength is.
    func testALinearFieldIsStrongerButPointsTheSameWay() {
        let linear = { (falloff: Float) -> SKFieldNode in
            let field = SKFieldNode.linearGravityField(withVector: vector_float3(1, 0, 0))
            field.strength = 1
            field.falloff = falloff
            return field
        }
        assertVector(acceleration(linear(0), scale: (2, 1)), 150 * sqrt(2), 0)
        assertVector(acceleration(linear(0), scale: (2, 1), rotation: 0.3), 150 * sqrt(2) * cos(0.3), 150 * sqrt(2) * sin(0.3))
        assertVector(acceleration(linear(1)), 375, 0)
        assertVector(acceleration(linear(1), scale: (2, 2)), 1500, 0, accuracy: 0.1)
        assertVector(acceleration(linear(1), scale: (2, 1)), 750 * sqrt(2), 0, accuracy: 0.1)
        assertVector(acceleration(linear(1), scale: (1, 2)), 375 * sqrt(2), 0)
    }

    /// A spring's falloff of −1 cancels a uniform scale: the field is `k` times stronger, the
    /// body `k` times closer.
    func testAUniformlyScaledSpringIsUnchanged() {
        let one = acceleration(.springField())
        assertVector(acceleration(.springField(), scale: (2, 2)), one.dx, one.dy, accuracy: 0.1)
        assertVector(acceleration(.springField(), scale: (0.5, 0.5)), one.dx, one.dy, accuracy: 0.1)
        assertVector(acceleration(.springField(), scale: (2, 1)), one.dx / sqrt(2), 0, accuracy: 0.1)
        assertVector(acceleration(.springField(), scale: (1, 2)), one.dx * sqrt(2), 0, accuracy: 0.1)
    }

    /// Electric, magnetic, vortex and drag fields scale the same way.
    func testTheOtherForceFieldsScaleTheSameWay() {
        let electric = acceleration(.electricField(), charge: 1)
        assertVector(acceleration(.electricField(), scale: (2, 2), charge: 1), electric.dx * 4, 0, accuracy: 1)
        assertVector(acceleration(.electricField(), scale: (-1, 1), charge: 1), -electric.dx, 0, accuracy: 0.1)
        let up = CGVector(dx: 0, dy: 100)
        let magnetic = acceleration(.magneticField(), velocity: up, charge: 1)
        assertVector(acceleration(.magneticField(), scale: (2, 1), velocity: up, charge: 1), magnetic.dx * 2 * sqrt(2), 0, accuracy: 1)
        assertVector(acceleration(.magneticField(), scale: (-1, 1), velocity: up, charge: 1), magnetic.dx, 0, accuracy: 0.1)
        let vortex = { () -> SKFieldNode in
            let field = SKFieldNode.vortexField()
            field.strength = 0.01
            return field
        }
        let at = CGPoint(x: 260, y: 230)
        let turning = acceleration(vortex(), at: at)
        XCTAssertEqual(turning.dy / turning.dx, -2, accuracy: 1e-4)
        let wide = acceleration(vortex(), scale: (2, 1), at: at)
        XCTAssertEqual(wide.dy / wide.dx, -1, accuracy: 1e-4)
        XCTAssertEqual(hypot(wide.dx, wide.dy), hypot(turning.dx, turning.dy) * sqrt(2), accuracy: 0.1)
        let mirrored = acceleration(vortex(), scale: (-1, 1), at: at)
        assertVector(mirrored, turning.dx, -turning.dy, accuracy: 0.1)
        let drag = { () -> SKFieldNode in
            let field = SKFieldNode.dragField()
            field.strength = 0.01
            field.falloff = 1
            return field
        }
        let right = CGVector(dx: 100, dy: 0)
        let dragged = acceleration(drag(), velocity: right)
        assertVector(acceleration(drag(), scale: (2, 2), velocity: right), dragged.dx * 4, 0, accuracy: 0.01)
        assertVector(acceleration(drag(), scale: (2, 1), velocity: right), dragged.dx * 2 * sqrt(2), 0, accuracy: 0.01)
    }

    /// A noise field is sampled where the body is in the field's own coordinates, rotation and
    /// scale included, and is `k` times stronger.
    func testANoiseFieldIsSampledInItsOwnCoordinates() {
        let noise = { () -> SKFieldNode in
            let field = SKFieldNode.noiseField(withSmoothness: 0.5, animationSpeed: 0)
            field.strength = 1
            return field
        }
        let local = acceleration(noise(), at: CGPoint(x: 245, y: 215))
        assertVector(acceleration(noise(), scale: (2, 2), at: CGPoint(x: 290, y: 230)), local.dx * 2, local.dy * 2, accuracy: 0.1)
        let turnedLocal = acceleration(noise(), at: CGPoint(x: 185, y: 260))
        let turned = acceleration(noise(), scale: (2, 1), rotation: .pi / 2, at: CGPoint(x: 260, y: 230))
        assertVector(turned, turnedLocal.dx * sqrt(2), turnedLocal.dy * sqrt(2), accuracy: 0.1)
    }

    /// A custom field's block gets the body's offset turned by the field's rotation, then divided
    /// by its scale; what it returns isn't scaled.
    func testACustomFieldGetsTheOffsetInItsOwnUnits() {
        var positions: [vector_float3] = []
        let custom = { () -> SKFieldNode in
            SKFieldNode.customField { position, _, _, _, _ in
                positions.append(position)
                return vector_float3(0.001, 0, 0)
            }
        }
        let one = acceleration(custom(), at: CGPoint(x: 260, y: 230))
        positions.removeAll()
        let wide = acceleration(custom(), scale: (2, 1), rotation: 0.3, at: CGPoint(x: 260, y: 230))
        assertVector(wide, one.dx, one.dy, accuracy: 1e-3)
        XCTAssertEqual(positions[0].x, Float(0.4 * cos(0.3) - 0.2 * sin(0.3)) / 2, accuracy: 1e-5)
        XCTAssertEqual(positions[0].y, Float(0.4 * sin(0.3) + 0.2 * cos(0.3)), accuracy: 1e-5)
    }

    /// A field's parents' scales multiply its own.
    func testParentsScalesCount() {
        let holder = SKNode()
        holder.xScale = 2
        holder.position = CGPoint(x: 200, y: 200)
        scene.addChild(holder)
        let field = radial()
        field.yScale = 2
        holder.addChild(field)
        let body = addBody(at: CGPoint(x: 260, y: 200))
        step()
        XCTAssertEqual(body.velocity.dx * 120, -7500, accuracy: 0.1)
    }

    /// A velocity field sets its vector, in meters per second, as the body's velocity: its scale,
    /// rotation, strength and falloff change nothing.
    func testAVelocityFieldIgnoresScaleAndStrength() {
        let configurations: [(SKFieldNode) -> Void] = [
            { _ in },
            { $0.setScale(2) },
            { $0.xScale = -1 },
            { $0.zRotation = .pi / 2 },
            { $0.strength = 0 },
            { $0.strength = 5 },
            { $0.strength = -1 },
            { $0.falloff = 2 },
        ]
        for configure in configurations {
            scene.removeAllChildren()
            let field = SKFieldNode.velocityField(withVector: vector_float3(3, 1, 0))
            field.position = CGPoint(x: 200, y: 200)
            configure(field)
            scene.addChild(field)
            let body = addBody(at: CGPoint(x: 260, y: 200), velocity: CGVector(dx: 0, dy: 20))
            step()
            assertVector(body.velocity, 450, 150, accuracy: 1e-3)
        }
    }

    /// Scaling a field after it was added takes effect on the next step.
    func testAScaleChangedLaterTakesEffect() {
        let field = SKFieldNode.linearGravityField(withVector: vector_float3(1, 0, 0))
        field.strength = 1
        field.position = CGPoint(x: 200, y: 200)
        scene.addChild(field)
        let body = addBody(at: CGPoint(x: 260, y: 200))
        step()
        field.setScale(2)
        let before = body.velocity.dx
        step()
        XCTAssertEqual((body.velocity.dx - before) * 120, 300, accuracy: 0.01)
    }
}
