import Metal
import SpriteKit
import XCTest

/// Records Apple's inverse kinematics (`SKAction.reach`, `SKReachConstraints`), which
/// bitzgroup/SpriteKit mirrors (PARITY_GAP_PLAN.md N5). Frames are stepped one sixtieth of a second
/// at a time through an `SKRenderer`, so the timing is exact.
///
/// What it shows: when the action starts, Apple solves the pose once by cyclic coordinate descent.
/// It turns each joint in turn, from the end node's parent up to the root node, to point the end
/// node at the target. It skips a turn smaller than 0.25° and stops as soon as the end node is
/// within one point of the target, or when a whole pass turns nothing. Each joint's rotation is
/// kept within -π...π and within its `reachConstraints`. Bones are the child nodes' positions,
/// turned by the joints' rotations, with scale ignored. The joints then turn linearly from their
/// rotations to the solved ones over the duration.
final class SKReachParityTests: XCTestCase {
    private var scene: SKScene!
    private var renderer: SKRenderer!
    private var time: TimeInterval = 0

    override func setUp() {
        super.setUp()
        scene = SKScene(size: CGSize(width: 400, height: 400))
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

    private func step(_ frames: Int = 1) {
        for _ in 0..<frames {
            time += 1.0 / 60
            renderer.update(atTime: time)
        }
    }

    /// A root and [count] nodes after it along +x, each [length] from the last; the last is the end.
    private func chain(_ count: Int, _ length: CGFloat = 100) -> [SKNode] {
        var nodes = [SKNode()]
        scene.addChild(nodes[0])
        for _ in 0..<count {
            let node = SKNode()
            node.position = CGPoint(x: length, y: 0)
            nodes.last!.addChild(node)
            nodes.append(node)
        }
        return nodes
    }

    private func rotations(_ nodes: [SKNode]) -> [CGFloat] { nodes.map(\.zRotation) }

    private func assertRotations(
        _ nodes: [SKNode], _ expected: [CGFloat], accuracy: CGFloat = 1e-4,
        _ message: String = "", file: StaticString = #filePath, line: UInt = #line
    ) {
        let actual = rotations(nodes)
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (a, e) in zip(actual, expected) {
            XCTAssertEqual(a, e, accuracy: accuracy, "\(message) \(actual)", file: file, line: line)
        }
    }

    /// Final joint rotations, root first, for chains of 100-point bones from the scene's origin.
    private let solved: [(Int, CGPoint, [CGFloat])] = [
        (1, CGPoint(x: 0, y: 100), [1.5707964]),
        (1, CGPoint(x: 50, y: 50), [0.7853981]),
        (1, CGPoint(x: 100, y: 100), [0.7853981]),
        (1, CGPoint(x: 150, y: 150), [0.7853982]),
        (1, CGPoint(x: 200, y: 50), [0.2449790]),
        (1, CGPoint(x: -50, y: 120), [1.9655875]),
        (1, CGPoint(x: 10, y: -170), [-1.5120406]),
        (1, CGPoint(x: 250, y: 100), [0.3805064]),
        (2, CGPoint(x: 0, y: 100), [0.5154198, 2.0984814]),
        (2, CGPoint(x: 50, y: 50), [-0.4201956, 2.4111934]),
        (2, CGPoint(x: 100, y: 100), [0.0000000, 1.5707964]),
        (2, CGPoint(x: 150, y: 150), [0.7094407, 0.1433614]),
        (2, CGPoint(x: 200, y: 50), [0.1230578, 0.2351938]),
        (2, CGPoint(x: -50, y: 120), [1.0926698, 1.7345965]),
        (2, CGPoint(x: 10, y: -170), [-0.9462986, -1.1237693]),
        (2, CGPoint(x: 250, y: 100), [0.3624856, 0.0286473]),
        (3, CGPoint(x: 0, y: 100), [1.1412688, 0.4386119, 2.7129486]),
        (3, CGPoint(x: 50, y: 50), [0.5290064, 1.2357334, 2.7794466]),
        (3, CGPoint(x: 100, y: 100), [0.1183150, 0.3227043, 2.2312119]),
        (3, CGPoint(x: 150, y: 150), [0.1167266, 0.3547394, 1.4963254]),
        (3, CGPoint(x: 200, y: 50), [-0.0354581, -0.4315352, 1.9289502]),
        (3, CGPoint(x: -50, y: 120), [1.8917071, -1.0773787, 2.8276372]),
        (3, CGPoint(x: 10, y: -170), [-0.6668763, -0.5947108, -1.7505484]),
        (3, CGPoint(x: 250, y: 100), [0.0129918, 0.0951276, 0.9404597]),
        (4, CGPoint(x: 0, y: 100), [0.6732568, 2.0630229, 1.9163816, 3.0023849]),
        (4, CGPoint(x: 50, y: 50), [-0.1520000, 2.2796924, 1.3477432, 2.9441972]),
        (4, CGPoint(x: 100, y: 100), [0.1424063, 1.1222160, 0.7779322, 2.8311949]),
        (4, CGPoint(x: 150, y: 150), [0.1280295, 0.4477645, 0.2713662, 2.2155974]),
        (4, CGPoint(x: 200, y: 50), [0.0000000, 0.0329179, 0.2032074, 2.6670213]),
        (4, CGPoint(x: -50, y: 120), [1.1418110, 1.7068105, 2.0234227, 3.1088676]),
        (4, CGPoint(x: 10, y: -170), [-0.7794275, -1.5051889, -0.5541201, 2.8957818]),
        (4, CGPoint(x: 250, y: 100), [0.0045017, 0.0189239, 0.0899271, 1.9787458]),
    ]

    func testTheSolvedPoseIsCyclicCoordinateDescent() {
        for (count, target, expected) in solved {
            scene.removeAllChildren()
            let nodes = chain(count)
            nodes.last!.run(SKAction.reach(to: target, rootNode: nodes[0], duration: 0))
            step(2)
            assertRotations(Array(nodes.dropLast()), expected, "\(count) joints to \(target)")
            XCTAssertEqual(nodes.last!.zRotation, 0)
        }
    }

    /// The pose is solved when the action starts; each joint then turns linearly to it.
    func testTheJointsTurnLinearlyToThePoseSolvedAtTheStart() {
        let nodes = chain(3)
        let final: [CGFloat] = [0.1167266, 0.3547394, 1.4963254, 0]
        nodes.last!.run(SKAction.reach(to: CGPoint(x: 150, y: 150), rootNode: nodes[0], duration: 1))
        step()
        assertRotations(nodes, [0, 0, 0, 0])
        var frame = 1
        for next in [2, 10, 30, 59] {
            step(next - frame)
            frame = next
            let t = CGFloat(frame - 1) / 60
            assertRotations(nodes, final.map { $0 * t }, "frame \(frame)")
        }
        step(2)
        assertRotations(nodes, final)
        step(10)
        assertRotations(nodes, final)
    }

    /// A target node is taken where it is when the action starts.
    func testATargetNodeIsTakenWhereItIsAtTheStart() {
        let nodes = chain(3)
        let target = SKNode()
        target.position = CGPoint(x: 150, y: 150)
        scene.addChild(target)
        nodes.last!.run(SKAction.reach(to: target, rootNode: nodes[0], duration: 1))
        step(30)
        target.position = CGPoint(x: 0, y: 250)
        step(40)
        assertRotations(Array(nodes.dropLast()), [0.1167266, 0.3547394, 1.4963254])
    }

    /// Only the joints from the end node's parent up to the root node turn.
    func testOnlyTheJointsUpToTheRootNodeTurn() {
        var nodes = chain(3)
        nodes[3].run(SKAction.reach(to: CGPoint(x: 150, y: 150), rootNode: nodes[1], duration: 0))
        step(2)
        assertRotations(nodes, [0, 0.5823528, 1.3333442, 0], accuracy: 1e-3)
        scene.removeAllChildren()
        nodes = chain(3)
        nodes[2].run(SKAction.reach(to: CGPoint(x: 150, y: 150), rootNode: nodes[0], duration: 0))
        step(2)
        assertRotations(nodes, [0.7094407, 0.1433614, 0, 0], accuracy: 1e-3)
        scene.removeAllChildren()
        nodes = chain(3)
        nodes[3].run(SKAction.reach(to: CGPoint(x: 150, y: 150), rootNode: nodes[3], duration: 0))
        step(2)
        assertRotations(nodes, [0, 0, 0, 0])
    }

    /// A target straight along the chain, ahead or behind, turns nothing.
    func testATargetInLineWithTheChainTurnsNothing() {
        for target in [CGPoint(x: 600, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 0, y: 0), CGPoint(x: -100, y: 0)] {
            scene.removeAllChildren()
            let nodes = chain(3)
            nodes.last!.run(SKAction.reach(to: target, rootNode: nodes[0], duration: 0))
            step(2)
            assertRotations(nodes, [0, 0, 0, 0], "\(target)")
        }
    }

    /// A joint's rotation stays within its `reachConstraints`, the root node's included.
    func testReachConstraintsLimitEachJoint() {
        let nodes = chain(3)
        XCTAssertNil(nodes[1].reachConstraints)
        let limits = SKReachConstraints(lowerAngleLimit: -0.3, upperAngleLimit: 0.3)
        XCTAssertEqual(limits.lowerAngleLimit, -0.3)
        XCTAssertEqual(limits.upperAngleLimit, 0.3)
        for node in nodes.dropLast() { node.reachConstraints = limits }
        nodes.last!.run(SKAction.reach(to: CGPoint(x: 0, y: 300), rootNode: nodes[0], duration: 0))
        step(2)
        assertRotations(nodes, [0.3, 0.3, 0.3, 0])
    }

    /// The solve starts from the joints' rotations and the root's place, and ignores scale.
    func testTheSolveStartsFromTheCurrentPoseAndIgnoresScale() {
        let nodes = chain(3)
        nodes[1].zRotation = 0.5
        nodes[0].position = CGPoint(x: 20, y: 10)
        nodes[2].xScale = 2
        nodes.last!.run(SKAction.reach(to: CGPoint(x: 150, y: 150), rootNode: nodes[0], duration: 0))
        step(2)
        assertRotations(nodes, [0.01676, 0.55002, 1.58072, 0], accuracy: 1e-3)
    }

    /// With a velocity, the duration is set when the action is made, from the root node's chain
    /// of first children: the end node's path to the solved pose, measured as the chords between
    /// its places at 0, 1/8, …, 7/8 of the way, over the velocity. Without children, it's 0.
    func testAVelocitysDurationIsSetWhenTheActionIsMade() {
        let expected: [(Int, CGPoint, TimeInterval)] = [
            (1, CGPoint(x: 0, y: 100), 1.3722400665283203), (1, CGPoint(x: 150, y: 150), 0.6869475245475769),
            (2, CGPoint(x: 0, y: 100), 2.5386343002319336), (2, CGPoint(x: 150, y: 150), 1.3655222654342651),
            (3, CGPoint(x: 0, y: 100), 4.68862771987915), (3, CGPoint(x: 150, y: 150), 2.113356113433838),
            (3, CGPoint(x: 300, y: 10), 0.08720995485782623), (3, CGPoint(x: 50, y: 0), 0),
        ]
        for (count, target, duration) in expected {
            scene.removeAllChildren()
            let nodes = chain(count)
            let action = SKAction.reach(to: target, rootNode: nodes[0], velocity: 100)
            XCTAssertEqual(action.duration, duration, accuracy: 1e-4, "\(count) joints to \(target)")
        }
        XCTAssertEqual(SKAction.reach(to: CGPoint(x: 150, y: 150), rootNode: SKNode(), velocity: 100).duration, 0)

        let nodes = chain(3)
        nodes.last!.run(SKAction.reach(to: CGPoint(x: 150, y: 150), rootNode: nodes[0], velocity: 100))
        step(61)
        let t = CGFloat(1) / 2.113356113433838
        assertRotations(nodes, [0.1167266 * t, 0.3547394 * t, 1.4963254 * t, 0], accuracy: 2e-4)
    }
}
