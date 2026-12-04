import SpriteKit
import XCTest

/// Records how Apple's `SKPhysicsJoint`s move their bodies, their limits, and their
/// `reactionForce`/`reactionTorque`, which bitzgroup/SpriteKit mirrors (PARITY_GAP_PLAN.md P5).
/// The scene is stepped one frame at a time through an `SKRenderer`, so the timing is exact.
///
/// What it shows: joints act as Box2D 2.3's do. A pin lets a hanging body swing; a fixed joint
/// welds; a sliding joint's axis turns with `bodyA`. Angle and distance limits are measured from
/// the bodies' placement when the joint is added; a body is stopped once a step's start finds it
/// past a limit, and moved back to 2° (a pin) or 0.675 points (a sliding joint) past it. A pin's
/// `frictionTorque` is the most torque, in newton-meters, a motor turning at `rotationSpeed`
/// applies. `reactionForce`/`reactionTorque` are the impulses the joint gave `bodyB` in the last
/// 1/120-second step, in kilograms times meters (or square meters) per second; a pin's torque
/// counts only its limits. Bodies a joint connects neither collide nor report contact.
final class SKPhysicsJointParityTests: XCTestCase, SKPhysicsContactDelegate {
    private var scene: SKScene!
    private var renderer: SKRenderer!
    private var time: TimeInterval = 0
    private var began: [String] = []

    func didBegin(_ contact: SKPhysicsContact) {
        let names = [contact.bodyA.node?.name ?? "?", contact.bodyB.node?.name ?? "?"].sorted()
        began.append(names.joined(separator: "-"))
    }

    override func setUp() {
        super.setUp()
        scene = SKScene(size: CGSize(width: 400, height: 400))
        scene.physicsWorld.gravity = .zero
        renderer = SKRenderer(device: MTLCreateSystemDefaultDevice()!)
        renderer.scene = scene
        time = 100
        renderer.update(atTime: time)
    }

    override func tearDown() {
        renderer = nil
        scene = nil
        super.tearDown()
    }

    /// Advances [frames] frames of [interval] seconds each.
    private func step(_ frames: Int = 1, interval: TimeInterval = 1.0 / 60) {
        for _ in 0..<frames {
            time += interval
            renderer.update(atTime: time)
        }
    }

    /// Advances one 1/120-second physics step at a time.
    private func physicsStep(_ steps: Int = 1) { step(steps, interval: 1.0 / 120) }

    @discardableResult
    private func node(_ body: SKPhysicsBody, _ x: CGFloat, _ y: CGFloat, dynamic: Bool = true) -> SKNode {
        let node = SKNode()
        node.position = CGPoint(x: x, y: y)
        body.isDynamic = dynamic
        body.linearDamping = 0
        body.angularDamping = 0
        node.physicsBody = body
        scene.addChild(node)
        return node
    }

    private func pivot() -> SKNode { node(SKPhysicsBody(circleOfRadius: 5), 200, 300, dynamic: false) }

    /// A 100×10 box to the right of the pivot, its left end on it.
    private func beam() -> SKNode { node(SKPhysicsBody(rectangleOf: CGSize(width: 100, height: 10)), 250, 300) }

    private func pin(_ a: SKNode, _ b: SKNode, at anchor: CGPoint = CGPoint(x: 200, y: 300)) -> SKPhysicsJointPin {
        let pin = SKPhysicsJointPin.joint(withBodyA: a.physicsBody!, bodyB: b.physicsBody!, anchor: anchor)
        scene.physicsWorld.add(pin)
        return pin
    }

    private func assertPoint(_ point: CGPoint, _ x: CGFloat, _ y: CGFloat, accuracy: CGFloat = 1e-3, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(point.x, x, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(point.y, y, accuracy: accuracy, file: file, line: line)
    }

    private func assertVector(_ vector: CGVector, _ dx: CGFloat, _ dy: CGFloat, accuracy: CGFloat = 1e-7, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(vector.dx, dx, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(vector.dy, dy, accuracy: accuracy, file: file, line: line)
    }

    /// A box pinned at one end swings down; the pin's force is what keeps its end in place and it
    /// reports no torque.
    func testAPinLetsAHangingBoxSwing() {
        scene.physicsWorld.gravity = CGVector(dx: 0, dy: -9.8)
        let bob = beam()
        let joint = pin(pivot(), bob)
        step(5)
        assertPoint(bob.position, 249.8238, 295.8059)
        XCTAssertEqual(bob.zRotation, -0.08398, accuracy: 1e-4)
        step(25)
        assertPoint(bob.position, 169.1684, 260.6375)
        XCTAssertEqual(bob.zRotation, -2.23525, accuracy: 1e-4)
        XCTAssertEqual(bob.physicsBody!.angularVelocity, -5.72598, accuracy: 1e-3)
        assertVector(joint.reactionForce, 0.0036909, 0.0061641)
        XCTAssertEqual(joint.reactionTorque, 0)
    }

    /// Two free balls pinned between them turn together about the pin.
    func testAPinBetweenFreeBodiesTurnsThem() {
        let a = node(SKPhysicsBody(circleOfRadius: 10), 100, 200)
        let b = node(SKPhysicsBody(circleOfRadius: 10), 140, 200)
        _ = pin(a, b, at: CGPoint(x: 120, y: 200))
        b.physicsBody!.velocity = CGVector(dx: 0, dy: 50)
        step(30)
        assertPoint(a.position, 103.0012, 201.9627)
        assertPoint(b.position, 136.9990, 223.0376)
        XCTAssertEqual(a.zRotation, 0.55492, accuracy: 1e-4)
        XCTAssertEqual(b.zRotation, 0.55492, accuracy: 1e-4)
    }

    /// A ball hanging still reports its weight over one 1/120-second step, whatever the frame
    /// length or the world's speed, on `bodyB`.
    func testReactionForceIsTheLastStepsImpulseOnBodyB() {
        scene.physicsWorld.gravity = CGVector(dx: 0, dy: -9.8)
        let anchor = pivot()
        let ball = node(SKPhysicsBody(circleOfRadius: 10), 200, 250)
        let joint = pin(anchor, ball)
        XCTAssertEqual(joint.reactionForce, .zero)
        let weightPerStep = ball.physicsBody!.mass * 9.8 / 120
        step(10)
        assertVector(joint.reactionForce, 0, weightPerStep)
        step(1, interval: 1.0 / 20)
        assertVector(joint.reactionForce, 0, weightPerStep)
        scene.physicsWorld.speed = 0.5
        step(2)
        assertVector(joint.reactionForce, 0, weightPerStep)

        scene.physicsWorld.remove(joint)
        let swapped = pin(ball, anchor)
        step(10)
        assertVector(swapped.reactionForce, 0, -weightPerStep)
    }

    /// A beam welded at one end reports its weight and the torque of its weight about the weld,
    /// in meters of 150 points.
    func testAFixedJointsReactionHoldsABeam() {
        scene.physicsWorld.gravity = CGVector(dx: 0, dy: -9.8)
        let bar = beam()
        let joint = SKPhysicsJointFixed.joint(withBodyA: pivot().physicsBody!, bodyB: bar.physicsBody!, anchor: CGPoint(x: 200, y: 300))
        scene.physicsWorld.add(joint)
        step(60)
        let weightPerStep = bar.physicsBody!.mass * 9.8 / 120
        assertPoint(bar.position, 250, 300)
        XCTAssertEqual(bar.zRotation, 0, accuracy: 1e-6)
        assertVector(joint.reactionForce, 0, weightPerStep)
        XCTAssertEqual(joint.reactionTorque, weightPerStep * 50 / 150, accuracy: 1e-7)
    }

    /// Welded free bodies keep their offset and relative rotation as they move.
    func testAFixedJointKeepsTheBodiesRelativeRotation() {
        let a = node(SKPhysicsBody(circleOfRadius: 10), 100, 200)
        let b = node(SKPhysicsBody(rectangleOf: CGSize(width: 40, height: 10)), 140, 200)
        b.zRotation = 0.4
        scene.physicsWorld.add(SKPhysicsJointFixed.joint(withBodyA: a.physicsBody!, bodyB: b.physicsBody!, anchor: CGPoint(x: 120, y: 200)))
        b.physicsBody!.velocity = CGVector(dx: 0, dy: 50)
        step(30)
        assertPoint(a.position, 102.7082, 203.3250)
        assertPoint(b.position, 137.8731, 222.3887)
        XCTAssertEqual(a.zRotation, 0.49678, accuracy: 1e-4)
        XCTAssertEqual(b.zRotation, 0.89678, accuracy: 1e-4)
    }

    /// The limits bound `bodyB`'s rotation relative to `bodyA`'s, less their relative rotation
    /// when the joint was added; the swing stops a step past the lower limit. The reaction torque
    /// is the limit's.
    func testAPinsAngleLimitsAreMeasuredFromTheRotationWhenAdded() {
        scene.physicsWorld.gravity = CGVector(dx: 0, dy: -9.8)
        let anchor = pivot()
        anchor.zRotation = 0.3
        let bob = beam()
        let joint = pin(anchor, bob)
        joint.shouldEnableLimits = true
        joint.lowerAngleLimit = -0.5
        joint.upperAngleLimit = 0.5
        step(30)
        XCTAssertEqual(bob.zRotation, -0.53022, accuracy: 1e-4)
        assertPoint(bob.position, 243.1349, 274.7140)
        assertVector(joint.reactionForce, 0, 0.0036296)
        XCTAssertEqual(joint.reactionTorque, 0.0010438, accuracy: 1e-6)

        for child in scene.children { child.removeFromParent() }
        let tilted = beam()
        tilted.zRotation = 0.2
        let later = pin(pivot(), tilted)
        later.shouldEnableLimits = true
        later.lowerAngleLimit = -0.5
        later.upperAngleLimit = 0.5
        step(60)
        XCTAssertEqual(tilted.zRotation, 0.2 - 0.53022, accuracy: 1e-4)
        XCTAssertEqual(later.lowerAngleLimit, -0.5)
    }

    /// A pin turning fast goes a step past its limit, then is turned back over a few steps to 2°
    /// past it.
    func testAPinPastItsLimitIsTurnedBackTo2DegreesPastIt() {
        let bob = beam()
        let joint = pin(pivot(), bob)
        joint.shouldEnableLimits = true
        joint.lowerAngleLimit = -0.2
        joint.upperAngleLimit = 0.2
        bob.physicsBody!.angularVelocity = 10
        bob.physicsBody!.velocity = CGVector(dx: 0, dy: 500)
        var rotations: [CGFloat] = []
        for _ in 0..<5 {
            physicsStep()
            rotations.append(bob.zRotation)
        }
        for (rotation, expected) in zip(rotations, [0.08319, 0.16616, 0.24892, 0.24078, 0.23736]) {
            XCTAssertEqual(rotation, expected, accuracy: 1e-4)
        }
        physicsStep(9)
        XCTAssertEqual(bob.zRotation, 0.2 + .pi / 90, accuracy: 1e-4)
        XCTAssertEqual(bob.physicsBody!.angularVelocity, 0, accuracy: 1e-3)
    }

    /// `rotationSpeed` alone does nothing; `frictionTorque` is the most torque, in newton-meters,
    /// spent turning the bodies at it — friction, at the default speed of 0.
    func testFrictionTorqueIsAMotorTurningAtRotationSpeed() {
        let bob = beam()
        let joint = pin(pivot(), bob)
        joint.rotationSpeed = 2
        step(2)
        XCTAssertEqual(bob.zRotation, 0)
        joint.frictionTorque = 0.0001
        var speeds: [CGFloat] = []
        for _ in 0..<3 {
            physicsStep()
            speeds.append(bob.physicsBody!.angularVelocity)
        }
        for (index, speed) in speeds.enumerated() {
            XCTAssertEqual(speed, 0.000126247 * CGFloat(index + 1), accuracy: 1e-7)
        }
        joint.frictionTorque = 10
        step(30)
        XCTAssertEqual(bob.physicsBody!.angularVelocity, 2, accuracy: 1e-3)
        XCTAssertEqual(joint.reactionTorque, 0)

        for child in scene.children { child.removeFromParent() }
        scene.physicsWorld.gravity = CGVector(dx: 0, dy: -9.8)
        let swinging = beam()
        pin(pivot(), swinging).frictionTorque = 0.001
        step(30)
        XCTAssertEqual(swinging.zRotation, -2.22233, accuracy: 1e-4)
    }

    /// The axis turns with `bodyA`, and the bodies don't turn relative to each other.
    func testASlidingJointsAxisTurnsWithBodyA() {
        let rail = node(SKPhysicsBody(circleOfRadius: 5), 200, 200)
        rail.physicsBody!.mass = 1000
        let cart = node(SKPhysicsBody(circleOfRadius: 10), 200, 200)
        let joint = SKPhysicsJointSliding.joint(withBodyA: rail.physicsBody!, bodyB: cart.physicsBody!, anchor: CGPoint(x: 200, y: 200), axis: CGVector(dx: 1, dy: 0))
        scene.physicsWorld.add(joint)
        rail.physicsBody!.angularVelocity = 1
        cart.physicsBody!.velocity = CGVector(dx: 30, dy: 0)
        step(60)
        XCTAssertEqual(rail.zRotation, 0.99953, accuracy: 1e-4)
        XCTAssertEqual(cart.zRotation, 0.99953, accuracy: 1e-4)
        assertPoint(cart.position, 218.9809, 229.5307)
    }

    /// The limits bound how far `bodyB` slides from where it was when the joint was added. A body
    /// sliding past one is stopped the next step; one more than 0.675 points past is moved back to
    /// 0.675 points past it in the step it passes.
    func testASlidingJointsLimitsAreMeasuredFromWhereBodyBStarted() {
        let rail = node(SKPhysicsBody(circleOfRadius: 5), 200, 200, dynamic: false)
        let cart = node(SKPhysicsBody(circleOfRadius: 10), 220, 200)
        let joint = SKPhysicsJointSliding.joint(withBodyA: rail.physicsBody!, bodyB: cart.physicsBody!, anchor: CGPoint(x: 200, y: 200), axis: CGVector(dx: 1, dy: 0))
        joint.shouldEnableLimits = true
        joint.lowerDistanceLimit = -30
        joint.upperDistanceLimit = 50
        scene.physicsWorld.add(joint)
        cart.physicsBody!.velocity = CGVector(dx: 90, dy: 40)
        step(10)
        assertPoint(cart.position, 235, 200)
        XCTAssertEqual(joint.reactionForce, .zero)
        step(50)
        assertPoint(cart.position, 270.25, 200)
        XCTAssertEqual(cart.physicsBody!.velocity.dx, 0, accuracy: 1e-3)
        cart.physicsBody!.velocity = CGVector(dx: -200, dy: 0)
        step(60)
        assertPoint(cart.position, 189.325, 200)

        for child in scene.children { child.removeFromParent() }
        let fastRail = node(SKPhysicsBody(circleOfRadius: 5), 200, 200, dynamic: false)
        let fastCart = node(SKPhysicsBody(circleOfRadius: 10), 200, 200)
        let fast = SKPhysicsJointSliding.joint(withBodyA: fastRail.physicsBody!, bodyB: fastCart.physicsBody!, anchor: CGPoint(x: 200, y: 200), axis: CGVector(dx: 1, dy: 0))
        fast.shouldEnableLimits = true
        fast.lowerDistanceLimit = -10
        fast.upperDistanceLimit = 10
        scene.physicsWorld.add(fast)
        fastCart.physicsBody!.velocity = CGVector(dx: 560, dy: 0)
        physicsStep(2)
        XCTAssertEqual(fastCart.position.x, 209.3333, accuracy: 1e-3)
        physicsStep()
        XCTAssertEqual(fastCart.position.x, 210.675, accuracy: 1e-3)
        XCTAssertEqual(fastCart.physicsBody!.velocity.dx, 560, accuracy: 1e-3)
        physicsStep()
        XCTAssertEqual(fastCart.position.x, 210.675, accuracy: 1e-3)
        XCTAssertEqual(fastCart.physicsBody!.velocity.dx, 0, accuracy: 1e-3)
    }

    /// A spring is Box2D's soft distance joint: undamped at 2 Hz, a ball pushed off its rest
    /// length comes back in half a second.
    func testASpringIsASoftDistanceJoint() {
        let wall = node(SKPhysicsBody(circleOfRadius: 5), 200, 300, dynamic: false)
        let ball = node(SKPhysicsBody(circleOfRadius: 10), 200, 200)
        let spring = SKPhysicsJointSpring.joint(withBodyA: wall.physicsBody!, bodyB: ball.physicsBody!, anchorA: CGPoint(x: 200, y: 300), anchorB: CGPoint(x: 200, y: 200))
        spring.frequency = 2
        spring.damping = 0
        scene.physicsWorld.add(spring)
        ball.physicsBody!.velocity = CGVector(dx: 0, dy: -100)
        var heights: [CGFloat] = []
        for _ in 0..<30 {
            step()
            heights.append(ball.position.y)
        }
        for (frame, expected) in [(0, 198.369), (6, 192.672), (14, 199.923), (21, 206.214), (29, 200.131)] {
            XCTAssertEqual(heights[frame], CGFloat(expected), accuracy: 2e-3)
        }
        assertVector(spring.reactionForce, 0, -1.6033e-5, accuracy: 1e-8)
        XCTAssertEqual(spring.reactionTorque, 0)
    }

    /// A spring pulling a box off its center turns it.
    func testASpringOffCenterTurnsTheBody() {
        let wall = node(SKPhysicsBody(circleOfRadius: 5), 200, 300, dynamic: false)
        let box = node(SKPhysicsBody(rectangleOf: CGSize(width: 100, height: 10)), 250, 200)
        let spring = SKPhysicsJointSpring.joint(withBodyA: wall.physicsBody!, bodyB: box.physicsBody!, anchorA: CGPoint(x: 200, y: 300), anchorB: CGPoint(x: 290, y: 200))
        spring.frequency = 1
        spring.damping = 0.1
        scene.physicsWorld.add(spring)
        box.physicsBody!.velocity = CGVector(dx: 0, dy: -100)
        step(60)
        assertPoint(box.position, 227.1629, 126.8437)
        XCTAssertEqual(box.zRotation, 1.36766, accuracy: 1e-4)
    }

    /// A limit joint's `maxLength` is the anchors' distance when it's made; a box swinging on it
    /// from one end turns.
    func testALimitJointIsARopeAsLongAsTheAnchorsAreApart() {
        scene.physicsWorld.gravity = CGVector(dx: 0, dy: -9.8)
        let wall = node(SKPhysicsBody(circleOfRadius: 5), 200, 300, dynamic: false)
        let box = node(SKPhysicsBody(rectangleOf: CGSize(width: 100, height: 10)), 250, 250)
        let limit = SKPhysicsJointLimit.joint(withBodyA: wall.physicsBody!, bodyB: box.physicsBody!, anchorA: CGPoint(x: 200, y: 300), anchorB: CGPoint(x: 290, y: 250))
        XCTAssertEqual(limit.maxLength, sqrt(90 * 90 + 50 * 50), accuracy: 1e-3)
        scene.physicsWorld.add(limit)
        step(20)
        assertPoint(box.position, 226.7797, 181.9273)
        XCTAssertEqual(box.zRotation, 0.84687, accuracy: 1e-4)
        assertVector(limit.reactionForce, -0.0013049, 0.0020150)
        step(40)
        assertPoint(box.position, 134.0987, 188.4377, accuracy: 2e-3)
        XCTAssertEqual(box.zRotation, 1.75790, accuracy: 1e-4)
        XCTAssertEqual(limit.reactionTorque, 0)
    }

    /// Overlapping balls a joint connects neither push each other apart nor report contact; each
    /// still collides with a third.
    func testBodiesAJointConnectsNeitherCollideNorReportContact() {
        scene.physicsWorld.contactDelegate = self
        for kind in ["pin", "limit", "none"] {
            for child in scene.children { child.removeFromParent() }
            scene.physicsWorld.removeAllJoints()
            began = []
            let a = node(SKPhysicsBody(circleOfRadius: 10), 200, 200)
            let b = node(SKPhysicsBody(circleOfRadius: 10), 210, 200)
            let c = node(SKPhysicsBody(circleOfRadius: 10), 192, 200)
            for (name, node) in [("a", a), ("b", b), ("c", c)] {
                node.name = name
                node.physicsBody!.contactTestBitMask = 0xFFFF_FFFF
            }
            if kind == "pin" { _ = pin(a, b, at: CGPoint(x: 205, y: 200)) }
            if kind == "limit" {
                scene.physicsWorld.add(SKPhysicsJointLimit.joint(withBodyA: a.physicsBody!, bodyB: b.physicsBody!, anchorA: a.position, anchorB: b.position))
            }
            step(10)
            let expected = kind == "none" ? ["a-b", "a-c", "b-c"] : ["a-c", "b-c"]
            XCTAssertEqual(began.sorted(), expected, kind)
            if kind == "pin" { XCTAssertEqual(b.position.x - a.position.x, 10, accuracy: 1e-3) }
        }
    }
}
