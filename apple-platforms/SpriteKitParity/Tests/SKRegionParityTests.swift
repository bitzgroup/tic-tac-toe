import SpriteKit
import XCTest

/// Records which points Apple's `SKRegion` contains, and how `SKFieldNode.region` and
/// `isExclusive` limit fields, which bitzgroup/SpriteKit mirrors (PARITY_GAP_PLAN.md P5). Reading
/// `SKRegion.path` crashes on the simulators, so it isn't recorded.
final class SKRegionParityTests: SKPhysicsParityTestCase {
    private func containing(_ region: SKRegion, _ points: [(CGFloat, CGFloat)]) -> [Bool] {
        points.map { region.contains(CGPoint(x: $0.0, y: $0.1)) }
    }

    private func circlePath(_ radius: CGFloat) -> CGRect {
        CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)
    }

    func testEmptyAndInfinite() {
        XCTAssertEqual(containing(SKRegion(), [(0, 0), (1000, 1000)]), [false, false])
        XCTAssertEqual(containing(.infinite(), [(0, 0), (1e6, -1e6)]), [true, true])
    }

    /// A circle contains its edge; a radius of 0 or less contains every point.
    func testCircles() {
        let points: [(CGFloat, CGFloat)] = [(0, 0), (50, 0), (0, -50), (51, 0), (35.3, 35.3), (35.4, 35.4), (0, 50.01)]
        XCTAssertEqual(containing(SKRegion(radius: 50), points), [true, true, true, false, true, false, false])
        XCTAssertEqual(containing(SKRegion(radius: 0), [(0, 0), (100, 0)]), [true, true])
        XCTAssertEqual(containing(SKRegion(radius: -50), [(0, 0), (1e6, 0)]), [true, true])
        XCTAssertEqual(containing(SKRegion(radius: -50).inverse(), [(0, 0), (100, 0)]), [false, false])
    }

    /// A rectangle is centered on the origin and leaves out its edges.
    func testRectangles() {
        let points: [(CGFloat, CGFloat)] = [(0, 0), (49.99, 29.99), (-49, -29), (50, 0), (-50, 0), (0, 30), (0, -30), (50, 30)]
        XCTAssertEqual(containing(SKRegion(size: CGSize(width: 100, height: 60)), points), [true, true, true, false, false, false, false, false])
        XCTAssertEqual(containing(SKRegion(size: .zero), [(0, 0)]), [false])
        XCTAssertEqual(containing(SKRegion(size: CGSize(width: -100, height: 60)), [(0, 0), (10, 10)]), [false, false])
    }

    /// A path fills by the even-odd rule, edges included, every subpath taken as closed.
    func testPaths() {
        let square = SKRegion(path: CGPath(rect: CGRect(x: 0, y: 0, width: 100, height: 100), transform: nil))
        XCTAssertEqual(containing(square, [(50, 50), (0, 0), (100, 100), (100, 50), (0, 50), (100.01, 50), (-0.01, 50)]), [true, true, true, true, true, false, false])
        let ring = CGMutablePath()
        ring.addEllipse(in: circlePath(100))
        ring.addEllipse(in: circlePath(50))
        XCTAssertEqual(containing(SKRegion(path: ring), [(0, 0), (75, 0), (120, 0)]), [false, true, false], "same direction, still a hole")
        let star = CGMutablePath()
        for i in 0..<5 {
            let a = CGFloat(i) * 4 * .pi / 5 + .pi / 2
            let p = CGPoint(x: 100 * cos(a), y: 100 * sin(a))
            if i == 0 { star.move(to: p) } else { star.addLine(to: p) }
        }
        star.closeSubpath()
        XCTAssertEqual(containing(SKRegion(path: star), [(0, 0), (0, 90), (0, -50)]), [false, true, false])
        let open = CGMutablePath()
        open.move(to: .zero)
        open.addLine(to: CGPoint(x: 100, y: 0))
        open.addLine(to: CGPoint(x: 100, y: 100))
        XCTAssertEqual(containing(SKRegion(path: open), [(90, 10), (10, 90)]), [true, false])
        XCTAssertEqual(containing(SKRegion(path: CGMutablePath()), [(0, 0)]), [false])
    }

    /// `a.byDifference(from: b)` takes `b` away from `a`, despite its label.
    func testCombining() {
        let a = SKRegion(radius: 50)
        let b = SKRegion(size: CGSize(width: 200, height: 20))
        let points: [(CGFloat, CGFloat)] = [(0, 0), (0, 30), (80, 0), (120, 0), (0, 60), (50, 0)]
        XCTAssertEqual(containing(a.inverse(), points), [false, false, true, true, true, false])
        XCTAssertEqual(containing(a.byUnion(with: b), points), [true, true, true, false, false, true])
        XCTAssertEqual(containing(a.byDifference(from: b), points), [false, true, false, false, false, false])
        XCTAssertEqual(containing(a.byIntersection(with: b), points), [true, false, false, false, false, true])
        XCTAssertEqual(containing(a.inverse().inverse(), points), [true, true, false, false, false, true])
        XCTAssertEqual(containing(SKRegion.infinite().inverse(), points), Array(repeating: false, count: 6))
        XCTAssertEqual(containing(a.byDifference(from: .infinite()), points), Array(repeating: false, count: 6))
        XCTAssertEqual(containing(SKRegion.infinite().byDifference(from: a), points), [false, false, true, true, true, false])
        XCTAssertEqual(containing(a.inverse().byUnion(with: b), points), [true, false, true, true, true, true])
        XCTAssertEqual(containing(a.inverse().byIntersection(with: b), points), [false, false, true, false, false, false])
        XCTAssertEqual(containing(a.copy() as! SKRegion, points), containing(a, points))
    }

    /// The acceleration (points/s²) a body of [radius] at [at] gets from [fields], which are
    /// added to the scene in order, read against a reference body falling at −9.8 m/s².
    private func acceleration(_ fields: [SKFieldNode], at: CGPoint = CGPoint(x: 220, y: 200), radius: CGFloat = 10, mask: UInt32 = 0xFFFF_FFFF) -> CGVector {
        world.gravity = CGVector(dx: 0, dy: -9.8)
        for field in fields where field.parent == nil { scene.addChild(field) }
        let body = SKPhysicsBody(circleOfRadius: radius)
        body.linearDamping = 0
        body.collisionBitMask = 0
        body.affectedByGravity = false
        body.fieldBitMask = mask
        let node = add("body", body, at: at)
        let reference = SKPhysicsBody(circleOfRadius: 2)
        reference.fieldBitMask = 0
        reference.collisionBitMask = 0
        reference.linearDamping = 0
        let referenceNode = add("reference", reference, at: CGPoint(x: -900, y: 0))
        runFrames(1.0 / 20)
        let k = -1470 / reference.velocity.dy
        let result = CGVector(dx: body.velocity.dx * k, dy: body.velocity.dy * k)
        node.removeFromParent()
        referenceNode.removeFromParent()
        for field in fields { field.removeFromParent() }
        runFrames(0.05)
        return result
    }

    /// A linear gravity field of (x, y) m/s² at [at].
    private func linear(_ x: Float, _ y: Float, at: CGPoint = CGPoint(x: 200, y: 200), region: SKRegion? = nil, exclusive: Bool = false) -> SKFieldNode {
        let field = SKFieldNode.linearGravityField(withVector: vector_float3(x, y, 0))
        field.position = at
        field.region = region
        field.isExclusive = exclusive
        return field
    }

    private func assertVector(_ v: CGVector, _ x: CGFloat, _ y: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(v.dx, x, accuracy: 0.01, "\(v)", file: file, line: line)
        XCTAssertEqual(v.dy, y, accuracy: 0.01, "\(v)", file: file, line: line)
    }

    /// A field acts on a body whose center is in its region; `nil`, the default, is everywhere.
    func testAFieldActsWhereItsRegionTakesInTheBodysCenter() {
        XCTAssertNil(SKFieldNode.radialGravityField().region)
        for (x, inside) in [(230, true), (249, true), (251, false), (300, false)] as [(CGFloat, Bool)] {
            assertVector(acceleration([linear(1, 0, region: SKRegion(radius: 50))], at: CGPoint(x: x, y: 200), radius: 30), inside ? 150 : 0, 0)
        }
        assertVector(acceleration([linear(1, 0, region: SKRegion(radius: 50).inverse())], at: CGPoint(x: 230, y: 200)), 0, 0)
        assertVector(acceleration([linear(1, 0, region: SKRegion(radius: 50).inverse())], at: CGPoint(x: 300, y: 200)), 150, 0)
        let square = { SKRegion(path: CGPath(rect: CGRect(x: 0, y: 0, width: 100, height: 100), transform: nil)) }
        assertVector(acceleration([linear(1, 0, region: square())], at: CGPoint(x: 250, y: 250)), 150, 0)
        assertVector(acceleration([linear(1, 0, region: square())], at: CGPoint(x: 150, y: 150)), 0, 0)
        let late = linear(1, 0)
        scene.addChild(late)
        runFrames(0.05)
        late.region = SKRegion(radius: 10)
        assertVector(acceleration([late], at: CGPoint(x: 300, y: 200)), 0, 0)
    }

    /// The region is in the field node's coordinates, its rotation and scale included.
    func testTheRegionIsInTheFieldNodesCoordinates() {
        let turned = { () -> SKFieldNode in
            let field = self.linear(1, 0, region: SKRegion(size: CGSize(width: 100, height: 20)))
            field.zRotation = .pi / 2
            return field
        }
        assertVector(acceleration([turned()], at: CGPoint(x: 200, y: 240)), 0, 150)
        assertVector(acceleration([turned()], at: CGPoint(x: 240, y: 200)), 0, 0)
        let scaled = { () -> SKFieldNode in
            let field = self.linear(1, 0, region: SKRegion(radius: 50))
            field.setScale(2)
            return field
        }
        XCTAssertGreaterThan(acceleration([scaled()], at: CGPoint(x: 280, y: 200)).dx, 0)
        assertVector(acceleration([scaled()], at: CGPoint(x: 310, y: 200)), 0, 0)
    }

    /// A field's node scale changes its strength — a linear field by `√(xScale × yScale)`, its
    /// parents' included, its direction unchanged (PARITY_GAP_PLAN.md P9).
    func testAScaledLinearFieldPullsHarder() {
        let p = CGPoint(x: 260, y: 200)
        let doubled = linear(1, 0)
        doubled.setScale(2)
        assertVector(acceleration([doubled], at: p), 300, 0)
        let wide = linear(0, 1)
        wide.xScale = 2
        assertVector(acceleration([wide], at: p), 0, 150 * sqrt(2))
        let mirrored = linear(1, 0)
        mirrored.xScale = -1
        assertVector(acceleration([mirrored], at: p), 150, 0)
        let holder = SKNode()
        holder.setScale(3)
        scene.addChild(holder)
        let inParent = linear(1, 0, at: CGPoint(x: 10, y: 10))
        holder.addChild(inParent)
        assertVector(acceleration([inParent], at: p), 450, 0)
    }

    /// An exclusive field shuts out every other field where it acts: inside its region, on bodies
    /// its category matches, while enabled, whatever its strength.
    func testAnExclusiveFieldShutsOutTheOthersWhereItActs() {
        assertVector(acceleration([linear(1, 0, region: SKRegion(radius: 100), exclusive: true), linear(0, 1)]), 150, 0)
        assertVector(acceleration([linear(1, 0, region: SKRegion(radius: 100), exclusive: true), linear(0, 1)], at: CGPoint(x: 350, y: 200)), 0, 150)
        assertVector(acceleration([linear(1, 0, exclusive: true), linear(0, 1)]), 150, 0)
        let masked = linear(1, 0, exclusive: true)
        masked.categoryBitMask = 0x2
        assertVector(acceleration([masked, linear(0, 1)], mask: 0x1), 0, 150)
        let uncategorized = linear(1, 0, exclusive: true)
        uncategorized.categoryBitMask = 0
        assertVector(acceleration([uncategorized, linear(0, 1)]), 0, 150)
        let disabled = linear(1, 0, exclusive: true)
        disabled.isEnabled = false
        assertVector(acceleration([disabled, linear(0, 1)]), 0, 150)
        let still = linear(1, 0, exclusive: true)
        still.strength = 0
        assertVector(acceleration([still, linear(0, 1)]), 0, 0)
        assertVector(acceleration([linear(1, 0, at: CGPoint(x: 300, y: 200), region: SKRegion(radius: 30), exclusive: true), linear(0, 1)]), 0, 150)
        let drag = SKFieldNode.dragField()
        drag.isExclusive = true
        assertVector(acceleration([drag, linear(0, 1)]), 0, 0)
    }

    /// Of several exclusive fields acting on a body, the one that joined the scene first wins,
    /// whatever its place among its siblings or its `zPosition`.
    func testTheExclusiveFieldThatJoinedFirstWins() {
        assertVector(acceleration([linear(1, 0, exclusive: true), linear(0, 1, exclusive: true), linear(-3, 0)]), 150, 0)
        assertVector(acceleration([linear(0, 1, exclusive: true), linear(1, 0, exclusive: true)]), 0, 150)

        let holder = SKNode()
        scene.addChild(holder)
        let y = linear(0, 1, exclusive: true)
        scene.addChild(y)
        let x = linear(1, 0, exclusive: true)
        holder.addChild(x)
        assertVector(acceleration([x, y]), 0, 150)
        holder.removeFromParent()

        let a = linear(1, 0, exclusive: true), b = linear(0, 1, exclusive: true)
        scene.addChild(a)
        scene.addChild(b)
        runFrames(0.05)
        a.removeFromParent()
        scene.addChild(a)
        assertVector(acceleration([a, b]), 0, 150)

        let c = linear(1, 0, exclusive: true), d = linear(0, 1, exclusive: true)
        scene.addChild(d)
        scene.insertChild(c, at: 0)
        assertVector(acceleration([c, d]), 0, 150)

        let e = linear(1, 0, exclusive: true), f = linear(0, 1, exclusive: true)
        e.zPosition = 5
        scene.addChild(e)
        scene.addChild(f)
        assertVector(acceleration([e, f]), 150, 0)
    }

    /// `sampleFields(at:)` honors regions and exclusive fields.
    func testSampleFieldsHonorsRegionsAndExclusiveFields() {
        scene.addChild(linear(1, 0, region: SKRegion(radius: 50)))
        let body = SKPhysicsBody(circleOfRadius: 5)
        body.affectedByGravity = false
        add("body", body, at: .zero)
        runFrames(0.1)
        let sample = { (x: Float) in self.world.sampleFields(at: vector_float3(x, 200, 0)) }
        XCTAssertEqual(sample(210), vector_float3(1, 0, 0))
        XCTAssertEqual(sample(260), vector_float3(0, 0, 0))
        scene.addChild(linear(0, 1, at: CGPoint(x: 220, y: 200), region: SKRegion(radius: 20), exclusive: true))
        runFrames(0.1)
        XCTAssertEqual(sample(210), vector_float3(0, 1, 0))
        XCTAssertEqual(sample(230), vector_float3(0, 1, 0))
        XCTAssertEqual(sample(245), vector_float3(1, 0, 0))
        XCTAssertEqual(sample(300), vector_float3(0, 0, 0))
    }
}
