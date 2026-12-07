import SpriteKit
import XCTest

/// Records `SKPhysicsBody(texture:size:)` and `SKPhysicsBody(texture:alphaThreshold:size:)`,
/// which bitzgroup/SpriteKit mirrors (its `SKPhysicsTextureBodyTest` checks the same cases). Every
/// texture is 64 texels square, its first data row the bottom one, and every body 128 points
/// square at (200, 200). Apple's tracing is undocumented, so what's recorded is which texels make
/// the shape and where its outline lies, read through `SKPhysicsWorld.body(at:)` and `area`.
final class SKPhysicsTextureBodyParityTests: SKPhysicsParityTestCase {
    private func texture(_ solid: (Int, Int) -> UInt8) -> SKTexture {
        var bytes: [UInt8] = []
        for y in 0..<64 {
            for x in 0..<64 {
                let alpha = solid(x, y)
                bytes += [alpha, alpha, alpha, alpha]
            }
        }
        return SKTexture(data: Data(bytes), size: CGSize(width: 64, height: 64))
    }

    private func mask(_ solid: @escaping (Int, Int) -> Bool) -> SKTexture { texture { solid($0, $1) ? 255 : 0 } }

    private func disc(_ radiusSquared: Double) -> (Int, Int) -> Bool {
        { x, y in
            let dx = Double(x) + 0.5 - 32
            let dy = Double(y) + 0.5 - 32
            return dx * dx + dy * dy < radiusSquared
        }
    }

    private lazy var square = mask { (16..<48).contains($0) && (16..<48).contains($1) }

    private func body(_ texture: SKTexture, _ size: CGSize = CGSize(width: 128, height: 128)) -> SKPhysicsBody? {
        let body: SKPhysicsBody? = SKPhysicsBody(texture: texture, size: size)
        if let body { add("body", body, at: CGPoint(x: 200, y: 200), dynamic: false) }
        return body
    }

    private func contains(_ body: SKPhysicsBody, _ x: CGFloat, _ y: CGFloat) -> Bool {
        world.body(at: CGPoint(x: 200 + x, y: 200 + y)) === body
    }

    /// Where [body] starts, scanning from [x0] in steps of [dx] along y = [y], relative to its node.
    private func edge(_ body: SKPhysicsBody, from x0: CGFloat, step dx: CGFloat, y: CGFloat = 0) -> CGFloat {
        var x = x0
        while !contains(body, x, y) && abs(x) < 80 { x += dx }
        return x
    }

    func testTheOutlineLiesAboutHalfATexelInsideTheSolidTexels() {
        // A 32-texel square, 64 points: its texels span -32...32.
        let squareBody = body(square)!
        XCTAssertEqual(edge(squareBody, from: -40, step: 0.25), -31.25)
        XCTAssertEqual(edge(squareBody, from: 40, step: -0.25), 30.25)
        XCTAssertEqual(squareBody.area, 0.1708, accuracy: 0.0001)
        scene.removeAllChildren()
        XCTAssertEqual(body(mask(disc(576)))!.area, 0.3074, accuracy: 0.0001)
        scene.removeAllChildren()
        let full = body(mask { _, _ in true })!
        XCTAssertEqual(edge(full, from: -70, step: 0.25), -63.5)
        XCTAssertEqual(full.area, 0.7055, accuracy: 0.0001)
    }

    func testAConcaveShapeKeepsItsNotchAndHolesAreFilled() {
        let l = body(mask { x, y in ((8..<56).contains(x) && (8..<24).contains(y)) || ((8..<24).contains(x) && (8..<56).contains(y)) })!
        XCTAssertTrue(contains(l, -40, -40) && contains(l, 40, -40) && contains(l, -40, 40))
        XCTAssertFalse(contains(l, 0, 0) || contains(l, 40, 40))
        scene.removeAllChildren()
        let outer = disc(784)
        let inner = disc(196)
        let ring = body(mask { outer($0, $1) && !inner($0, $1) })!
        XCTAssertTrue(contains(ring, 0, 0))
        XCTAssertEqual(ring.area, 0.4238, accuracy: 0.0001)
    }

    func testOnlyTheShapeFoundFirstScanningRowsFromTheBottomMakesTheBody() {
        func only(_ texture: SKTexture, inside: CGPoint, outside: CGPoint) {
            let found = body(texture)!
            XCTAssertTrue(contains(found, inside.x, inside.y), "inside \(inside)")
            XCTAssertFalse(contains(found, outside.x, outside.y), "outside \(outside)")
            scene.removeAllChildren()
        }
        // A small blob bottom left wins over a big one top right.
        only(mask { x, y in ((4..<12).contains(x) && (4..<12).contains(y)) || ((30..<60).contains(x) && (30..<60).contains(y)) },
             inside: CGPoint(x: -48, y: -48), outside: CGPoint(x: 30, y: 30))
        // Bottom right wins over top left.
        only(mask { x, y in ((4..<20).contains(x) && (44..<60).contains(y)) || ((44..<60).contains(x) && (4..<20).contains(y)) },
             inside: CGPoint(x: 40, y: -40), outside: CGPoint(x: -40, y: 40))
        // The one reaching lower wins, though it's on the right.
        only(mask { x, y in ((4..<20).contains(x) && (24..<40).contains(y)) || ((44..<60).contains(x) && (20..<36).contains(y)) },
             inside: CGPoint(x: 40, y: -10), outside: CGPoint(x: -40, y: 0))
    }

    func testShapesTouchingAtACornerMakeOneBody() {
        let found = body(mask { x, y in ((16..<32).contains(x) && (16..<32).contains(y)) || ((32..<48).contains(x) && (32..<48).contains(y)) })!
        XCTAssertTrue(contains(found, -16, -16) && contains(found, 16, 16))
        XCTAssertEqual(found.area, 0.0852, accuracy: 0.0001)
    }

    func testTooSmallAShapeMakesNoBody() {
        for n in 1...2 {
            XCTAssertNil(body(mask { (30..<(30 + n)).contains($0) && (30..<(30 + n)).contains($1) }), "\(n) texels")
        }
        XCTAssertNil(body(mask { x, y in y == 32 && (8..<56).contains(x) }), "a line")
        XCTAssertNil(body(mask { _, _ in false }), "nothing")
        XCTAssertNotNil(body(mask { (30..<33).contains($0) && (30..<33).contains($1) }), "3 texels")
    }

    func testTheSizeStretchesTheOutline() {
        let narrow = body(square, CGSize(width: 64, height: 128))!
        XCTAssertEqual(edge(narrow, from: 20, step: -0.25), 15.25)
        XCTAssertTrue(contains(narrow, 0, 30))
        XCTAssertFalse(contains(narrow, 0, 33))
        XCTAssertEqual(narrow.area, 0.0854, accuracy: 0.0001)
    }

    /// Alpha 4 × column over rows 8 to 55: a texel counts when its alpha is strictly above the
    /// threshold, which defaults to between 12/255 and 16/255.
    func testATexelCountsWhenItsAlphaIsAboveTheThreshold() {
        let gradient = texture { x, y in (8..<56).contains(y) ? UInt8(x * 4) : 0 }
        for (threshold, left) in [(Float(0), CGFloat(-61.5)), (0.05, -55.5), (0.25, -31.25), (0.5, 0.5), (0.75, 32.5)] {
            let found = SKPhysicsBody(texture: gradient, alphaThreshold: threshold, size: CGSize(width: 128, height: 128))
            add("gradient", found, at: CGPoint(x: 200, y: 200), dynamic: false)
            XCTAssertEqual(edge(found, from: -70, step: 0.25), left, "threshold \(threshold)")
            scene.removeAllChildren()
        }
        let byDefault = body(gradient)!
        XCTAssertEqual(edge(byDefault, from: -70, step: 0.25), -55.5)
        let none: SKPhysicsBody? = SKPhysicsBody(texture: gradient, alphaThreshold: 1, size: CGSize(width: 128, height: 128))
        XCTAssertNil(none)
    }

    func testATextureBodyIsDynamicWithTheDefaultDensity() {
        let found = SKPhysicsBody(texture: square, size: CGSize(width: 128, height: 128))
        XCTAssertTrue(found.isDynamic)
        XCTAssertEqual(found.density, 1)
        XCTAssertEqual(found.mass, found.area, accuracy: 0.0001)
    }
}
