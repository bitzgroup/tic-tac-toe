import SpriteKit
import XCTest

/// Records how Apple's `SKTransformNode` rotates its children in 3D, which bitzgroup/SpriteKit
/// mirrors.
///
/// The model every test here checks:
///
/// - Setting `xRotation`, `yRotation` or `zRotation` (or `setEulerAngles`) makes the rotation
///   `R = Rz(z) · Ry(y) · Rx(x)` from the three properties. `setQuaternion`/`setRotationMatrix` set
///   the rotation without changing the three properties, and `eulerAngles()` is read back from the
///   rotation.
/// - Points in a transform node's subtree are carried in 3D, starting at `z = 0`. A transform node
///   maps them through a matrix `N`, then its scale, then a second, hidden 2D rotation that the
///   rotate actions turn (counter-clockwise, as on any node) without changing `zRotation`, then its
///   position. Other nodes move `x` and `y` as usual and keep `z`; the scene drops it. So children
///   are projected orthographically, and `zPosition` only orders drawing: it isn't depth.
/// - `N` is the transpose of `R`, except for the entry in row 0, column 2: Apple computes it from
///   the rotation's quaternion `(w, x, y, z)` as `2w(x − y)` instead of `2(xz − wy)`. A single
///   transform node never shows it, since its children's points start at `z = 0`; it shows in
///   nested transform nodes and in points converted into the subtree (`Model.matrix`).
/// - Because `N` is the transpose, `zRotation` alone turns children clockwise, and a face turned
///   away is drawn mirrored.
/// - Converting a point into the subtree applies the inverse of the whole 3D chain to `(x, y, 0)`
///   and drops `z`: unless the rotation is about z alone, that isn't the inverse of converting out.
///
/// Rendering tests draw a 256×256 gradient texture (red = column, green = row from the bottom),
/// with nearest filtering, over a black background, and read the pixels back with
/// `SKView.texture(from:)`, so each pixel says which texel it shows.
final class SKTransformNodeParityTests: SKViewParityTestCase {
    override func setUp() {
        super.setUp()
        scene.scaleMode = .fill
        scene.backgroundColor = .black
    }

    // MARK: - Rotation

    /// `Rz(z) · Ry(y) · Rx(x)`, rows first.
    private func rotation(_ x: Double, _ y: Double, _ z: Double) -> [[Double]] {
        let (cx, sx, cy, sy, cz, sz) = (cos(x), sin(x), cos(y), sin(y), cos(z), sin(z))
        return [
            [cy * cz, cz * sy * sx - sz * cx, cz * sy * cx + sz * sx],
            [cy * sz, sz * sy * sx + cz * cx, sz * sy * cx - cz * sx],
            [-sy, cy * sx, cy * cx],
        ]
    }

    private func assertMatrix(
        _ matrix: simd_float3x3, _ rows: [[Double]], file: StaticString = #filePath, line: UInt = #line
    ) {
        for row in 0..<3 {
            for column in 0..<3 {
                XCTAssertEqual(Double(matrix[column][row]), rows[row][column], accuracy: 1e-5, "[\(row)][\(column)]", file: file, line: line)
            }
        }
    }

    private func assertVector(
        _ vector: SIMD3<Float>, _ expected: SIMD3<Double>, file: StaticString = #filePath, line: UInt = #line
    ) {
        for i in 0..<3 {
            XCTAssertEqual(Double(vector[i]), expected[i], accuracy: 1e-5, "[\(i)]", file: file, line: line)
        }
    }

    /// Apple's matrices, rows first.
    private enum Model {
        /// The quaternion `(w, x, y, z)` of `Rz(z) · Ry(y) · Rx(x)`.
        static func quaternion(_ x: Double, _ y: Double, _ z: Double) -> [Double] {
            let (cx, sx, cy, sy, cz, sz) = (cos(x / 2), sin(x / 2), cos(y / 2), sin(y / 2), cos(z / 2), sin(z / 2))
            return [
                cz * cy * cx + sz * sy * sx,
                cz * cy * sx - sz * sy * cx,
                cz * sy * cx + sz * cy * sx,
                sz * cy * cx - cz * sy * sx,
            ]
        }

        /// `N`: the transpose of the rotation, but for Apple's entry in row 0, column 2.
        static func matrix(_ rotation: [[Double]], _ x: Double, _ y: Double, _ z: Double) -> [[Double]] {
            var n = (0..<3).map { row in (0..<3).map { column in rotation[column][row] } }
            let q = quaternion(x, y, z)
            n[0][2] = 2 * q[0] * (q[1] - q[2])
            return n
        }

        static func multiply(_ a: [[Double]], _ b: [[Double]]) -> [[Double]] {
            (0..<3).map { i in (0..<3).map { j in (0..<3).reduce(0) { $0 + a[i][$1] * b[$1][j] } } }
        }

        static func inverse(_ m: [[Double]]) -> [[Double]] {
            let (a, b, c) = (m[0][0], m[0][1], m[0][2]), (d, e, f) = (m[1][0], m[1][1], m[1][2])
            let (g, h, i) = (m[2][0], m[2][1], m[2][2])
            let det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
            return [
                [(e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det],
                [(f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det],
                [(d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det],
            ]
        }

        /// The 2D map a child's points at `z = 0` take through [m]: its top-left 2×2.
        static func projected(_ m: [[Double]]) -> [[Double]] { [[m[0][0], m[0][1]], [m[1][0], m[1][1]]] }
    }

    private func matrix(_ x: Double, _ y: Double, _ z: Double) -> [[Double]] {
        Model.matrix(rotation(x, y, z), x, y, z)
    }

    func testTheModelsQuaternionMatchesApples() {
        let node = SKTransformNode()
        node.xRotation = 0.4
        node.yRotation = -0.6
        node.zRotation = 1.1
        let q = Model.quaternion(0.4, -0.6, 1.1), actual = node.quaternion()
        let sign: Float = actual.real * Float(q[0]) < 0 ? -1 : 1
        XCTAssertEqual(Double(sign * actual.real), q[0], accuracy: 1e-6)
        XCTAssertEqual(Double(sign * actual.imag.x), q[1], accuracy: 1e-6)
        XCTAssertEqual(Double(sign * actual.imag.y), q[2], accuracy: 1e-6)
        XCTAssertEqual(Double(sign * actual.imag.z), q[3], accuracy: 1e-6)
    }

    func testATransformNodeStartsUnrotated() {
        let node = SKTransformNode()
        XCTAssertEqual(node.xRotation, 0)
        XCTAssertEqual(node.yRotation, 0)
        XCTAssertEqual(node.zRotation, 0)
        assertVector(node.eulerAngles(), SIMD3(0, 0, 0))
        assertMatrix(node.rotationMatrix(), rotation(0, 0, 0))
        XCTAssertEqual(node.quaternion(), simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
    }

    func testItsRotationIsAboutZThenYThenX() {
        let node = SKTransformNode()
        node.xRotation = 0.3
        node.yRotation = 0.5
        node.zRotation = 0.7
        assertMatrix(node.rotationMatrix(), rotation(0.3, 0.5, 0.7))
        assertVector(node.eulerAngles(), SIMD3(0.3, 0.5, 0.7))
        let expected = simd_quatf(angle: 0.7, axis: SIMD3(0, 0, 1)) * simd_quatf(angle: 0.5, axis: SIMD3(0, 1, 0))
            * simd_quatf(angle: 0.3, axis: SIMD3(1, 0, 0))
        XCTAssertEqual(node.quaternion().real, expected.real, accuracy: 1e-5)
        XCTAssertEqual(simd_distance(node.quaternion().imag, expected.imag), 0, accuracy: 1e-5)
    }

    func testSettingEulerAnglesSetsTheThreeRotations() {
        let node = SKTransformNode()
        node.setEulerAngles(SIMD3(0.3, 0.5, 0.7))
        XCTAssertEqual(node.xRotation, 0.3, accuracy: 1e-6)
        XCTAssertEqual(node.yRotation, 0.5, accuracy: 1e-6)
        XCTAssertEqual(node.zRotation, 0.7, accuracy: 1e-6)
        assertMatrix(node.rotationMatrix(), rotation(0.3, 0.5, 0.7))
        node.zRotation = 0.1
        XCTAssertEqual(node.xRotation, 0.3, accuracy: 1e-6)
        assertVector(node.eulerAngles(), SIMD3(0.3, 0.5, 0.1))
    }

    func testAQuaternionOrMatrixSetsTheRotationButNotTheThreeAngles() {
        let node = SKTransformNode()
        node.setQuaternion(simd_quatf(angle: 0.5, axis: SIMD3(0, 1, 0)))
        XCTAssertEqual(node.yRotation, 0)
        assertMatrix(node.rotationMatrix(), rotation(0, 0.5, 0))
        assertVector(node.eulerAngles(), SIMD3(0, 0.5, 0))

        // The next angle set rebuilds the rotation from the three angles.
        node.xRotation = 0.3
        assertVector(node.eulerAngles(), SIMD3(0.3, 0, 0))

        node.setRotationMatrix(simd_float3x3(simd_quatf(angle: 0.5, axis: SIMD3(0, 0, 1))))
        XCTAssertEqual(node.zRotation, 0)
        XCTAssertEqual(node.xRotation, 0.3, accuracy: 1e-6)
        assertVector(node.eulerAngles(), SIMD3(0, 0, 0.5))
        let q = node.quaternion()
        XCTAssertEqual(q.real, Float(cos(0.25)), accuracy: 1e-6)
        XCTAssertEqual(q.imag.z, Float(sin(0.25)), accuracy: 1e-6)
    }

    func testEulerAnglesAreReadBackWithTheYAngleWithinAQuarterTurn() {
        let node = SKTransformNode()
        node.setEulerAngles(SIMD3(0.3, 2.0, 0.2))
        XCTAssertEqual(node.yRotation, 2.0, accuracy: 1e-6)
        assertVector(node.eulerAngles(), SIMD3(0.3 - .pi, .pi - 2.0, 0.2 - .pi))

        node.xRotation = 4
        node.yRotation = 0
        node.zRotation = 0
        assertVector(node.eulerAngles(), SIMD3(4 - 2 * .pi, 0, 0))
    }

    func testACopyKeepsOnlyItsZRotation() {
        let node = SKTransformNode()
        node.xRotation = 0.3
        node.yRotation = 0.5
        node.zRotation = 0.7
        let copy = node.copy() as! SKTransformNode
        XCTAssertEqual(copy.xRotation, 0)
        XCTAssertEqual(copy.yRotation, 0)
        XCTAssertEqual(copy.zRotation, 0.7, accuracy: 1e-6)
        assertVector(copy.eulerAngles(), SIMD3(0, 0, 0.7))

        node.setQuaternion(simd_quatf(angle: 0.5, axis: SIMD3(0, 1, 0)))
        let fromQuaternion = node.copy() as! SKTransformNode
        assertVector(fromQuaternion.eulerAngles(), SIMD3(0, 0, 0.7))
    }

    // MARK: - Rendering

    /// A transform node at the scene's center holding a 160×160 gradient sprite at [offset].
    @discardableResult
    private func place(
        _ x: CGFloat = 0, _ y: CGFloat = 0, _ z: CGFloat = 0, offset: CGPoint = .zero
    ) -> (SKTransformNode, SKSpriteNode) {
        scene.removeAllChildren()
        let node = SKTransformNode()
        node.position = CGPoint(x: 100, y: 100)
        node.xRotation = x
        node.yRotation = y
        node.zRotation = z
        let sprite = SKSpriteNode(texture: gradientTexture(), size: CGSize(width: 160, height: 160))
        sprite.position = offset
        node.addChild(sprite)
        scene.addChild(node)
        return (node, sprite)
    }

    /// A rendered scene's pixels: red, green, 0–255.
    private func render() -> RenderedImage { RenderedImage(view.texture(from: scene)!) }

    /// The 2D map `p ↦ Rᵀ · (p.x, p.y, 0)` takes a child's point to, as `[[a, b], [c, d]]`, rows
    /// first.
    private func projection(_ x: Double, _ y: Double, _ z: Double) -> [[Double]] {
        let r = rotation(x, y, z)
        return [[r[0][0], r[1][0]], [r[0][1], r[1][1]]]
    }

    /// Checks every fourth pixel of [image] against the gradient sprite drawn through [map] (rows
    /// first) from the scene's center plus [offset]: the texel the map shows at the pixel's center,
    /// or black where it shows nothing. A pixel also passes if the model matches it half a pixel
    /// away, where an edge or a texel boundary passes through it.
    private func assertProjected(
        _ image: RenderedImage, _ map: [[Double]], offset: CGPoint = .zero, file: StaticString = #filePath, line: UInt = #line
    ) {
        let det = map[0][0] * map[1][1] - map[0][1] * map[1][0]
        func expected(_ x: Double, _ y: Double) -> (r: Int, g: Int) {
            guard abs(det) > 1e-9 else { return (0, 0) }
            let dx = x - 100 - offset.x, dy = y - 100 - offset.y
            let u = (map[1][1] * dx - map[0][1] * dy) / det, v = (-map[1][0] * dx + map[0][0] * dy) / det
            guard abs(u) < 80, abs(v) < 80 else { return (0, 0) }
            return (Int(floor((u + 80) / 160 * 256)), Int(floor((v + 80) / 160 * 256)))
        }
        var misses: [String] = []
        for py in stride(from: 0, to: image.height, by: 4) {
            for px in stride(from: 0, to: image.width, by: 4) {
                let x = (Double(px) + 0.5) / image.scale, y = (Double(py) + 0.5) / image.scale
                let actual = image.pixel(px, py)
                let half = 0.5 / image.scale
                let candidates = [(0.0, 0.0), (half, 0), (-half, 0), (0, half), (0, -half)].map { expected(x + $0.0, y + $0.1) }
                if !candidates.contains(where: { abs($0.r - actual.r) <= 2 && abs($0.g - actual.g) <= 2 }) {
                    misses.append("(\(x), \(y)): \(actual), expected \(candidates[0])")
                }
            }
        }
        XCTAssertTrue(misses.isEmpty, "\(misses.count) pixels differ: \(misses.prefix(5))", file: file, line: line)
    }

    func testUnrotatedChildrenDrawUnchanged() {
        place()
        assertProjected(render(), [[1, 0], [0, 1]])
    }

    func testAYRotationNarrowsChildrenWithoutPerspective() {
        place(0, .pi / 3)
        let image = render()
        assertProjected(image, projection(0, .pi / 3, 0))
        // An orthographic projection: the narrowed sprite stays a rectangle, half as wide.
        XCTAssertEqual(image.pixel(Int(61 * image.scale), Int(25 * image.scale)).r, 1, accuracy: 2)
        XCTAssertEqual(image.pixel(Int(59 * image.scale), Int(25 * image.scale)).r, 0)
    }

    func testAnXRotationFlattensChildrenVertically() {
        place(.pi / 3)
        assertProjected(render(), projection(.pi / 3, 0, 0))
    }

    func testAZRotationAloneTurnsChildrenClockwise() {
        place(0, 0, .pi / 2)
        let image = render()
        assertProjected(image, [[0, 1], [-1, 0]])
        // The texture's right edge (red 255) is at the bottom: turned clockwise.
        XCTAssertEqual(image.pixel(Int(100 * image.scale), Int(22 * image.scale)).r, 252, accuracy: 4)
    }

    func testRotationsCombineThroughTheTransposedMatrix() {
        place(0.4, 0.6, 0.5)
        assertProjected(render(), projection(0.4, 0.6, 0.5))
    }

    func testAFaceTurnedAwayIsDrawnMirrored() {
        place(0, .pi)
        let image = render()
        assertProjected(image, [[-1, 0], [0, 1]])
        XCTAssertEqual(image.pixel(Int(22 * image.scale), Int(100 * image.scale)).r, 252, accuracy: 4)

        place(0, 2)
        assertProjected(render(), projection(0, 2, 0))
    }

    func testChildrenRotateAboutTheTransformNodesOrigin() {
        place(0, .pi / 3, offset: CGPoint(x: 30, y: 0))
        // The child's position is projected too: (30, 0) lands at (15, 0).
        assertProjected(render(), projection(0, .pi / 3, 0), offset: CGPoint(x: 15, y: 0))
    }

    func testItsScaleAppliesAfterTheRotation() {
        let (node, _) = place(.pi / 3, 0, .pi / 2)
        node.xScale = 0.5
        let p = projection(.pi / 3, 0, .pi / 2)
        assertProjected(render(), [[p[0][0] * 0.5, p[0][1] * 0.5], [p[1][0], p[1][1]]])
        XCTAssertEqual(node.calculateAccumulatedFrame(), CGRect(x: 60, y: 60, width: 80, height: 80))
    }

    func testRotateActionsTurnAHiddenRotationAfterTheProjection() {
        let (node, _) = place()
        node.run(SKAction.rotate(toAngle: .pi / 2, duration: 0))
        let ran = expectation(description: "ran")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { ran.fulfill() }
        wait(for: [ran], timeout: 2)
        XCTAssertEqual(node.zRotation, 0)
        assertVector(node.eulerAngles(), SIMD3(0, 0, 0))

        node.yRotation = .pi / 3
        let p = projection(0, .pi / 3, 0)
        // Counter-clockwise by a quarter turn, after the projection.
        assertProjected(render(), [[-p[1][0], -p[1][1]], [p[0][0], p[0][1]]])

        node.zRotation = 0.5
        let sprite = node.children[0]
        let point = scene.convert(CGPoint(x: 80, y: 0), from: sprite)
        let q = projection(0, .pi / 3, 0.5)
        XCTAssertEqual(point.x, 100 - 80 * q[1][0], accuracy: 1e-3)
        XCTAssertEqual(point.y, 100 + 80 * q[0][0], accuracy: 1e-3)

        // A copy keeps zRotation but not the hidden rotation.
        let copy = node.copy() as! SKTransformNode
        scene.addChild(copy)
        let copied = scene.convert(CGPoint(x: 80, y: 0), from: copy.children[0])
        let r = projection(0, 0, 0.5)
        XCTAssertEqual(copied.x, 100 + 80 * r[0][0], accuracy: 1e-3)
        XCTAssertEqual(copied.y, 100 + 80 * r[1][0], accuracy: 1e-3)
    }

    /// An outer transform node turned by [outer] (x, y, z) holding an inner one turned by [inner],
    /// with [between] (if any) in between, holding the gradient sprite.
    @discardableResult
    private func nest(
        _ outer: (CGFloat, CGFloat, CGFloat), _ inner: (CGFloat, CGFloat, CGFloat), between: SKNode? = nil
    ) -> (SKTransformNode, SKTransformNode, SKSpriteNode) {
        scene.removeAllChildren()
        let outerNode = SKTransformNode()
        outerNode.position = CGPoint(x: 100, y: 100)
        (outerNode.xRotation, outerNode.yRotation, outerNode.zRotation) = outer
        let innerNode = SKTransformNode()
        (innerNode.xRotation, innerNode.yRotation, innerNode.zRotation) = inner
        let sprite = SKSpriteNode(texture: gradientTexture(), size: CGSize(width: 160, height: 160))
        innerNode.addChild(sprite)
        if let between {
            between.addChild(innerNode)
            outerNode.addChild(between)
        } else {
            outerNode.addChild(innerNode)
        }
        scene.addChild(outerNode)
        return (outerNode, innerNode, sprite)
    }

    func testNestedTransformNodesComposeInThreeDimensions() {
        nest((0, .pi / 6, 0), (0, .pi / 6, 0))
        // Twice a sixth of a turn about y narrows by cos(60°), not cos²(30°).
        assertProjected(render(), [[0.5, 0], [0, 1]])
    }

    func testNestedRotationsShowApplesMatrixEntry() {
        let (_, _, sprite) = nest((0.5, 0, 0), (0, 0.7, 0))
        let map = Model.projected(Model.multiply(matrix(0.5, 0, 0), matrix(0, 0.7, 0)))
        assertProjected(render(), map)
        // (80, 0) lands farther than 80 from the center: no rotation does that.
        let point = scene.convert(CGPoint(x: 80, y: 0), from: sprite)
        XCTAssertEqual(point.x, 100 + 80 * (cos(0.7) + sin(0.7) * sin(0.5)), accuracy: 1e-3)
        XCTAssertEqual(point.y, 100 + 80 * sin(0.7) * sin(0.5), accuracy: 1e-3)

        nest((0.4, 0.6, 0.5), (-0.3, 0.8, -0.2))
        assertProjected(render(), Model.projected(Model.multiply(matrix(0.4, 0.6, 0.5), matrix(-0.3, 0.8, -0.2))))
    }

    func testNodesBetweenTransformNodesKeepDepth() {
        let turned = SKNode()
        turned.position = CGPoint(x: 20, y: 0)
        turned.zRotation = .pi / 2
        let (_, _, sprite) = nest((0, .pi / 6, 0), (0, .pi / 6, 0), between: turned)
        let n = matrix(0, .pi / 6, 0)
        // (80, 0) → inner (n · p) → turned a quarter (x, y keep z) → moved by (20, 0) → outer.
        let inner = (0..<3).map { n[$0][0] * 80 }
        let between = [-inner[1] + 20, inner[0], inner[2]]
        let outer = (0..<2).map { row in (0..<3).reduce(0) { $0 + n[row][$1] * between[$1] } }
        let point = scene.convert(CGPoint(x: 80, y: 0), from: sprite)
        XCTAssertEqual(point.x, 100 + outer[0], accuracy: 1e-3)
        XCTAssertEqual(point.y, 100 + outer[1], accuracy: 1e-3)

        let scaled = SKNode()
        scaled.xScale = 0.5
        let (_, _, inScaled) = nest((0, .pi / 6, 0), (0, .pi / 6, 0), between: scaled)
        let halved = [inner[0] * 0.5, inner[1], inner[2]]
        let x = (0..<3).reduce(0) { $0 + n[0][$1] * halved[$1] }
        XCTAssertEqual(scene.convert(CGPoint(x: 80, y: 0), from: inScaled).x, 100 + x, accuracy: 1e-3)
    }

    func testAnInnerTransformNodesScaleAndPositionApplyAfterItsMatrix() {
        let (_, inner, sprite) = nest((0, .pi / 6, 0), (0, .pi / 6, 0))
        inner.xScale = 0.5
        inner.position = CGPoint(x: 10, y: 5)
        let n = matrix(0, .pi / 6, 0)
        let p: [Double] = [n[0][0] * 80 * 0.5 + 10, n[1][0] * 80 + 5, n[2][0] * 80]
        let point = scene.convert(CGPoint(x: 80, y: 0), from: sprite)
        let x: Double = n[0][0] * p[0] + n[0][1] * p[1] + n[0][2] * p[2]
        let y: Double = n[1][0] * p[0] + n[1][1] * p[1] + n[1][2] * p[2]
        XCTAssertEqual(point.x, 100 + x, accuracy: 1e-3)
        XCTAssertEqual(point.y, 100 + y, accuracy: 1e-3)
    }

    func testZPositionOnlyOrdersDrawingAndIsNotDepth() {
        scene.removeAllChildren()
        let node = SKTransformNode()
        node.position = CGPoint(x: 100, y: 100)
        node.yRotation = .pi / 3
        let back = SKSpriteNode(color: .red, size: CGSize(width: 40, height: 40))
        let front = SKSpriteNode(color: .blue, size: CGSize(width: 40, height: 40))
        front.zPosition = 50
        node.addChild(back)
        node.addChild(front)
        scene.addChild(node)
        let image = render()
        // Both are drawn 20 points wide around the center; the higher zPosition covers the other,
        // and isn't moved sideways by being "nearer".
        XCTAssertEqual(image.pixel(Int(91 * image.scale), Int(100 * image.scale)).b, 255)
        XCTAssertEqual(image.pixel(Int(109 * image.scale), Int(100 * image.scale)).b, 255)
        XCTAssertEqual(image.pixel(Int(89 * image.scale), Int(100 * image.scale)).b, 0)
        XCTAssertEqual(image.pixel(Int(111 * image.scale), Int(100 * image.scale)).b, 0)
        XCTAssertEqual(image.pixel(Int(100 * image.scale), Int(100 * image.scale)).r, 0)
    }

    // MARK: - Frames and points

    func testFramesStayUnprojectedButTheAccumulatedFrameBoundsTheProjection() {
        let (node, sprite) = place(0, .pi / 3)
        XCTAssertEqual(node.frame, CGRect(x: 100, y: 100, width: 0, height: 0))
        XCTAssertEqual(sprite.frame, CGRect(x: -80, y: -80, width: 160, height: 160))
        let accumulated = node.calculateAccumulatedFrame()
        XCTAssertEqual(accumulated.minX, 60, accuracy: 1e-3)
        XCTAssertEqual(accumulated.width, 80, accuracy: 1e-3)
        XCTAssertEqual(accumulated.minY, 20, accuracy: 1e-3)
        XCTAssertEqual(accumulated.height, 160, accuracy: 1e-3)

        let (turned, _) = place(0, 0, .pi / 4)
        let box = turned.calculateAccumulatedFrame()
        XCTAssertEqual(box.width, 160 * 2.0.squareRoot(), accuracy: 1e-2)
    }

    func testPointsConvertedOutOfTheSubtreeAreProjected() {
        let (_, sprite) = place(0.4, 0.6, 0.5)
        let p = projection(0.4, 0.6, 0.5)
        let a = scene.convert(CGPoint(x: 80, y: 0), from: sprite)
        XCTAssertEqual(a.x, 100 + 80 * p[0][0], accuracy: 1e-3)
        XCTAssertEqual(a.y, 100 + 80 * p[1][0], accuracy: 1e-3)
        let b = scene.convert(CGPoint(x: 0, y: 80), from: sprite)
        XCTAssertEqual(b.x, 100 + 80 * p[0][1], accuracy: 1e-3)
        XCTAssertEqual(b.y, 100 + 80 * p[1][1], accuracy: 1e-3)
    }

    /// Converts [point] from the scene into the subtree under the transform node at the scene's
    /// center turned by [m], per the model: the inverse of `m` applied to `(x, y, 0)`.
    private func into(_ m: [[Double]], _ point: CGPoint) -> (Double, Double) {
        let inverse = Model.inverse(m)
        let (x, y) = (point.x - 100, point.y - 100)
        return (inverse[0][0] * x + inverse[0][1] * y, inverse[1][0] * x + inverse[1][1] * y)
    }

    func testPointsConvertedIntoTheSubtreeGoThroughTheInverseOfItsMatrix() {
        let (_, turned) = place(0, 0, 0.5)
        let back = turned.convert(scene.convert(CGPoint(x: 40, y: 10), from: turned), from: scene)
        XCTAssertEqual(back.x, 40, accuracy: 1e-3)
        XCTAssertEqual(back.y, 10, accuracy: 1e-3)

        let (_, sprite) = place(0, .pi / 3)
        XCTAssertEqual(scene.convert(CGPoint(x: 80, y: 0), from: sprite).x, 140, accuracy: 1e-3)
        // Back in, (140, 100) is narrowed again rather than widened to (80, 0).
        XCTAssertEqual(sprite.convert(CGPoint(x: 140, y: 100), from: scene).x, 20, accuracy: 1e-3)

        let (_, tilted) = place(0.4)
        let point = tilted.convert(CGPoint(x: 100, y: 140), from: scene)
        XCTAssertEqual(point.x, -40 * sin(0.4) * sin(0.4), accuracy: 1e-3)
        XCTAssertEqual(point.y, 40 * cos(0.4), accuracy: 1e-3)

        for (x, y, z) in [(0.4, 0.6, 0.5), (-1.2, 0.3, 2.0), (0.9, -1.1, -0.4)] {
            let (_, child) = place(x, y, z)
            let target = CGPoint(x: 130, y: 85)
            let expected = into(matrix(x, y, z), target)
            let actual = child.convert(target, from: scene)
            XCTAssertEqual(actual.x, expected.0, accuracy: 1e-3, "\((x, y, z))")
            XCTAssertEqual(actual.y, expected.1, accuracy: 1e-3, "\((x, y, z))")
        }

        let (_, _, nested) = nest((0.5, 0, 0), (0, 0.7, 0))
        let expected = into(Model.multiply(matrix(0.5, 0, 0), matrix(0, 0.7, 0)), CGPoint(x: 130, y: 85))
        let actual = nested.convert(CGPoint(x: 130, y: 85), from: scene)
        XCTAssertEqual(actual.x, expected.0, accuracy: 1e-3)
        XCTAssertEqual(actual.y, expected.1, accuracy: 1e-3)
    }

    /// A point leaving one transform node's subtree for another's keeps its `z`: it goes through
    /// the first node's matrix and then the inverse of the second's, without dropping `z` in
    /// the scene's space in between.
    func testPointsConvertedAcrossSubtreesKeepTheirDepth() {
        let a = SKTransformNode()
        a.position = CGPoint(x: 100, y: 100)
        a.xRotation = 0.4
        a.yRotation = 0.6
        let b = SKTransformNode()
        b.position = CGPoint(x: 50, y: 60)
        b.xRotation = 0.5
        b.yRotation = 0.4
        scene.addChild(a)
        scene.addChild(b)
        let p = [30.0, 20.0, 0.0]
        let n = matrix(0.4, 0.6, 0)
        let lifted = (0..<3).map { r in n[r][0] * p[0] + n[r][1] * p[1] } as [Double]
        let q = [lifted[0] + 50, lifted[1] + 40, lifted[2]]
        let inverse = Model.inverse(matrix(0.5, 0.4, 0))
        let x: Double = inverse[0][0] * q[0] + inverse[0][1] * q[1] + inverse[0][2] * q[2]
        let y: Double = inverse[1][0] * q[0] + inverse[1][1] * q[1] + inverse[1][2] * q[2]
        let actual = b.convert(CGPoint(x: 30, y: 20), from: a)
        XCTAssertEqual(actual.x, x, accuracy: 1e-3)
        XCTAssertEqual(actual.y, y, accuracy: 1e-3)
        XCTAssertGreaterThan(abs(lifted[2]), 1, "the point has depth to keep")
    }

    /// `move(toParent:)` carries the position the way `convert` does, through nested transform
    /// nodes and across subtrees.
    func testMovingANodeCarriesItsPositionLikeConverting() {
        let between = SKNode()
        between.position = CGPoint(x: 10, y: 5)
        between.xScale = 0.5
        let (outer, inner, _) = nest((.pi / 3, 0, 0), (0, .pi / 4, 0.3), between: between)
        inner.position = CGPoint(x: 20, y: 0)
        let other = SKTransformNode()
        other.position = CGPoint(x: 50, y: 60)
        other.xRotation = 0.5
        other.yRotation = 0.4
        scene.addChild(other)
        for (from, to) in [(inner, scene!), (scene!, inner), (inner, other), (between, outer), (other, between)] as [(SKNode, SKNode)] {
            let node = SKNode()
            node.position = CGPoint(x: 30, y: 20)
            node.zRotation = 0.2
            from.addChild(node)
            let expected = to.convert(node.position, from: from)
            node.move(toParent: to)
            XCTAssertTrue(node.parent === to)
            XCTAssertEqual(node.position.x, expected.x, accuracy: 1e-3)
            XCTAssertEqual(node.position.y, expected.y, accuracy: 1e-3)
            XCTAssertEqual(node.zRotation, 0.2, accuracy: 1e-6)
        }
    }

    func testHitTestingFollowsTheProjection() {
        place(0, .pi / 3)
        XCTAssertTrue(scene.atPoint(CGPoint(x: 139, y: 100)) is SKSpriteNode)
        XCTAssertTrue(scene.nodes(at: CGPoint(x: 141, y: 100)).isEmpty)

        // Turned by an eighth, a square's corner of its bounding box misses the square itself.
        place(0, 0, .pi / 4)
        XCTAssertTrue(scene.atPoint(CGPoint(x: 170, y: 100)) is SKSpriteNode)
        XCTAssertFalse(scene.atPoint(CGPoint(x: 180, y: 180)) is SKSpriteNode)
        XCTAssertTrue(scene.nodes(at: CGPoint(x: 180, y: 180)).first is SKTransformNode)

        // Tilted, a point is tested in the sprite after converting it in: a corner of the transform
        // node's accumulated frame is outside the drawn sprite but, converted in, inside it.
        place(0.8, 0.8)
        let frame = scene.children[0].calculateAccumulatedFrame()
        let corner = CGPoint(x: frame.maxX - 1, y: frame.minY + 1)
        let drawn = Model.projected(matrix(0.8, 0.8, 0))
        let det = drawn[0][0] * drawn[1][1] - drawn[0][1] * drawn[1][0]
        let (dx, dy) = (corner.x - 100, corner.y - 100)
        let unprojected = ((drawn[1][1] * dx - drawn[0][1] * dy) / det, (-drawn[1][0] * dx + drawn[0][0] * dy) / det)
        XCTAssertFalse(abs(unprojected.0) < 80 && abs(unprojected.1) < 80)
        let (u, v) = into(matrix(0.8, 0.8, 0), corner)
        XCTAssertTrue(abs(u) < 80 && abs(v) < 80)
        XCTAssertTrue(scene.atPoint(corner) is SKSpriteNode)
    }
}
