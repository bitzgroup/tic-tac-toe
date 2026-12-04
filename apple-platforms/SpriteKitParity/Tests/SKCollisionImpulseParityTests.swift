import SpriteKit
import XCTest

/// Records Apple's `SKPhysicsContact.collisionImpulse`, which bitzgroup/SpriteKit mirrors
/// (PARITY_GAP_PLAN.md P5): the normal impulse at the first contact point, in kilograms times
/// points per second — a body's mass times its change of speed along the normal.
final class SKCollisionImpulseParityTests: SKPhysicsParityTestCase, SKPhysicsContactDelegate {
    private var beganImpulses: [CGFloat] = []
    private var endedImpulses: [CGFloat] = []

    func didBegin(_ contact: SKPhysicsContact) { beganImpulses.append(contact.collisionImpulse) }

    func didEnd(_ contact: SKPhysicsContact) { endedImpulses.append(contact.collisionImpulse) }

    override func setUp() {
        super.setUp()
        world.contactDelegate = self
    }

    /// A ball of 10 points weighs π / 225 kg.
    private let ballMass = CGFloat.pi / 225

    private func floor() {
        let edge = SKPhysicsBody(edgeFrom: CGPoint(x: -1000, y: 100), to: CGPoint(x: 1000, y: 100))
        edge.contactTestBitMask = 0xFFFF_FFFF
        add("floor", edge, at: .zero, dynamic: false)
    }

    @discardableResult
    private func launch(_ body: SKPhysicsBody, at: CGPoint, velocity: CGVector, rotation: CGFloat = 0) -> SKPhysicsBody {
        body.linearDamping = 0
        body.angularDamping = 0
        body.affectedByGravity = false
        body.contactTestBitMask = 0xFFFF_FFFF
        add("body", body, at: at).zRotation = rotation
        body.velocity = velocity
        return body
    }

    @discardableResult
    private func ball(at: CGPoint = CGPoint(x: 0, y: 160), velocity: CGVector = CGVector(dx: 0, dy: -300), radius: CGFloat = 10, restitution: CGFloat = 0, friction: CGFloat = 0.2) -> SKPhysicsBody {
        let body = SKPhysicsBody(circleOfRadius: radius)
        body.restitution = restitution
        body.friction = friction
        return launch(body, at: at, velocity: velocity)
    }

    private func reset() {
        for child in scene.children { child.removeFromParent() }
        runFrames(0.05)
        beganImpulses = []
        endedImpulses = []
    }

    /// A ball hitting a floor reports its mass times its change of speed: from −300 to the
    /// floor's default restitution of 0.2, 60 points per second back up. The pair ends with the
    /// impulse of the last step it touched in, 0 after a slow bounce.
    func testABallHittingAFloorReportsItsMassTimesItsChangeOfSpeed() {
        floor()
        let body = ball()
        runFrames(0.6)
        XCTAssertEqual(body.velocity.dy, 60, accuracy: 0.01)
        XCTAssertEqual(beganImpulses.count, 1)
        XCTAssertEqual(beganImpulses.first ?? -1, ballMass * 360, accuracy: 1e-4)
        XCTAssertEqual(endedImpulses, [0])
    }

    func testTheImpulseGrowsWithSpeedRestitutionAndMass() {
        for (speed, restitution, radius, change) in [(150, 0, 10, 180), (600, 0, 10, 720), (300, 0.5, 10, 450), (300, 0, 20, 360)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            reset()
            floor()
            let body = ball(velocity: CGVector(dx: 0, dy: -speed), radius: radius, restitution: restitution)
            runFrames(0.6)
            XCTAssertEqual(beganImpulses.first ?? -1, body.mass * change, accuracy: 1e-3, "\(speed) \(restitution) \(radius)")
        }
    }

    /// A bounce that leaves the floor at once ends with the impulse it began with.
    func testABounceThatLeavesAtOnceEndsWithTheImpulseItBeganWith() {
        floor()
        ball(restitution: 1)
        runFrames(0.6)
        XCTAssertEqual(beganImpulses.first ?? -1, ballMass * 600, accuracy: 1e-4)
        XCTAssertEqual(endedImpulses, beganImpulses)
    }

    /// Friction slows the ball along the floor but doesn't count.
    func testFrictionDoesntCount() {
        floor()
        let body = ball(velocity: CGVector(dx: 300, dy: -300))
        runFrames(0.6)
        XCTAssertLessThan(body.velocity.dx, 300)
        XCTAssertEqual(beganImpulses.first ?? -1, ballMass * 360, accuracy: 1e-4)
    }

    /// Two balls report the change of either one; a lighter one against a heavier, its own.
    func testTwoBallsReportTheChangeOfEitherOne() {
        ball(at: CGPoint(x: 0, y: 200), velocity: CGVector(dx: 300, dy: 0))
        ball(at: CGPoint(x: 60, y: 200), velocity: .zero)
        runFrames(0.6)
        XCTAssertEqual(beganImpulses.first ?? -1, ballMass * 150, accuracy: 1e-4)
        reset()
        let light = ball(at: CGPoint(x: 0, y: 200), velocity: CGVector(dx: 300, dy: 0))
        ball(at: CGPoint(x: 70, y: 200), velocity: .zero, radius: 20)
        runFrames(0.6)
        XCTAssertEqual(light.velocity.dx, 60, accuracy: 0.01)
        XCTAssertEqual(beganImpulses.first ?? -1, ballMass * 240, accuracy: 1e-4)
    }

    /// A box landing flat touches at two corners and reports half its change; on a corner, all.
    func testABoxLandingFlatReportsHalfItsChange() {
        for width in [20, 40, 80] as [CGFloat] {
            reset()
            floor()
            let body = SKPhysicsBody(rectangleOf: CGSize(width: width, height: 20))
            body.restitution = 0
            launch(body, at: CGPoint(x: 0, y: 160), velocity: CGVector(dx: 0, dy: -300))
            runFrames(0.6)
            XCTAssertEqual(beganImpulses.first ?? -1, body.mass * 360 / 2, accuracy: 1e-3, "\(width)")
        }
        reset()
        floor()
        let body = SKPhysicsBody(rectangleOf: CGSize(width: 20, height: 20))
        body.restitution = 0
        launch(body, at: CGPoint(x: 0, y: 170), velocity: CGVector(dx: 0, dy: -300), rotation: .pi / 4)
        runFrames(0.6)
        XCTAssertEqual(beganImpulses.first ?? -1, body.mass * 360, accuracy: 1e-3)
    }

    /// A pair that doesn't collide reports a number that grows with the square of the speed and
    /// matches nothing the bodies do; bitzgroup/SpriteKit reports 0.
    func testAPairThatDoesntCollideReportsAnUnrelatedNumber() {
        var impulses: [CGFloat] = []
        for speed in [150, 300, 600] as [CGFloat] {
            reset()
            floor()
            let body = ball(velocity: CGVector(dx: 0, dy: -speed))
            body.collisionBitMask = 0
            runFrames(0.6)
            XCTAssertEqual(body.velocity.dy, -speed)
            impulses.append(beganImpulses.first ?? -1)
        }
        XCTAssertGreaterThan(impulses[0], 0)
        XCTAssertEqual(impulses[1] / impulses[0], 4, accuracy: 0.01)
    }
}
