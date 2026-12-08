import SpriteKit
import XCTest

/// Records how Apple's `SKWarpGeometryGrid` warps sprites and effect nodes, and how the warp actions
/// animate it, which bitzgroup/SpriteKit mirrors.
///
/// Rendering tests draw a 256×256 gradient texture (red = column, green = row from the bottom),
/// with nearest filtering, over a black background, and read the pixels back with
/// `SKView.texture(from:)`, so each pixel says which texel it shows. The model they check against
/// (`Warp.sample`), which every pixel read back follows:
///
/// - A grid's positions are in the unit square of the node's frame: `(0, 0)` its bottom-left
///   corner, `(1, 1)` its top-right, whatever its anchor point.
/// - Each cell is cut into `2^k` × `2^k` smaller cells, whose corners are the cell's source and
///   destination corners interpolated bilinearly, separately in each cell: nothing smooths across
///   cells.
/// - `k` is the fewest halvings, at most `subdivisionLevels`, that bring the cell's bend under 1.5
///   points: its destination corners' twist `bottomLeft − bottomRight − topLeft + topRight`,
///   measured in the scene's points (after the node's scale, whatever the screen's pixel scale),
///   quartered by each halving. A cell whose destination is a parallelogram isn't cut at all, so
///   its source positions are interpolated across its two triangles, not bilinearly.
/// - Each smaller cell is drawn as two triangles split along the diagonal from its bottom-left to
///   its top-right corner, mapping destination positions to texture positions linearly.
final class SKWarpGeometryParityTests: XCTestCase {
    private var window: UIWindow!
    private var view: SKView!
    private var scene: SKScene!

    override func setUp() {
        super.setUp()
        view = SKView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        scene = SKScene(size: CGSize(width: 200, height: 200))
        scene.scaleMode = .fill
        scene.backgroundColor = .black
        view.presentScene(scene)
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        view = nil
        scene = nil
        super.tearDown()
    }

    // MARK: - Grids

    /// A grid of [columns] × [rows] cells, its positions the defaults but for [dest] and [source],
    /// keyed by vertex index.
    private func grid(
        _ columns: Int, _ rows: Int, dest: [Int: SIMD2<Float>] = [:], source: [Int: SIMD2<Float>] = [:]
    ) -> SKWarpGeometryGrid {
        let base = SKWarpGeometryGrid(columns: columns, rows: rows)
        var sources = (0..<base.vertexCount).map { base.sourcePosition(at: $0) }
        var dests = (0..<base.vertexCount).map { base.destPosition(at: $0) }
        for (index, position) in dest { dests[index] = position }
        for (index, position) in source { sources[index] = position }
        return SKWarpGeometryGrid(columns: columns, rows: rows, sourcePositions: sources, destinationPositions: dests)
    }

    private func dests(_ grid: SKWarpGeometryGrid) -> [SIMD2<Float>] { (0..<grid.vertexCount).map { grid.destPosition(at: $0) } }
    private func sources(_ grid: SKWarpGeometryGrid) -> [SIMD2<Float>] { (0..<grid.vertexCount).map { grid.sourcePosition(at: $0) } }

    func testAGridsVerticesRunRowByRowFromTheBottomLeftEvenlySpaced() {
        let grid = SKWarpGeometryGrid(columns: 2, rows: 1)
        XCTAssertEqual(grid.numberOfColumns, 2)
        XCTAssertEqual(grid.numberOfRows, 1)
        XCTAssertEqual(grid.vertexCount, 6)
        let expected: [SIMD2<Float>] = [[0, 0], [0.5, 0], [1, 0], [0, 1], [0.5, 1], [1, 1]]
        XCTAssertEqual(sources(grid), expected)
        XCTAssertEqual(dests(grid), expected)

        let unit = SKWarpGeometryGrid()
        XCTAssertEqual(unit.numberOfColumns, 1)
        XCTAssertEqual(unit.numberOfRows, 1)
        XCTAssertEqual(unit.vertexCount, 4)
    }

    func testReplacingOneSetOfPositionsKeepsTheOther() {
        let grid = SKWarpGeometryGrid(columns: 2, rows: 1)
        let moved = (0..<6).map { SIMD2<Float>(Float($0), 9) }
        let newDests = grid.replacingByDestinationPositions(positions: moved)
        XCTAssertEqual(dests(newDests), moved)
        XCTAssertEqual(sources(newDests), sources(grid))
        let newSources = grid.replacingBySourcePositions(positions: moved)
        XCTAssertEqual(sources(newSources), moved)
        XCTAssertEqual(dests(newSources), dests(grid))
    }

    // MARK: - Warpable nodes

    func testSpritesAndEffectNodesStartUnwarpedWithTwoSubdivisionLevels() {
        let sprite = SKSpriteNode()
        XCTAssertNil(sprite.warpGeometry)
        XCTAssertEqual(sprite.subdivisionLevels, 2)
        let effect = SKEffectNode()
        XCTAssertNil(effect.warpGeometry)
        XCTAssertEqual(effect.subdivisionLevels, 2)
    }

    func testCopiesDropTheWarpAndItsSubdivisionLevels() {
        let sprite = SKSpriteNode(color: .red, size: CGSize(width: 10, height: 10))
        sprite.warpGeometry = grid(1, 1, dest: [3: [2, 2]])
        sprite.subdivisionLevels = 3
        let spriteCopy = sprite.copy() as! SKSpriteNode
        XCTAssertNil(spriteCopy.warpGeometry)
        XCTAssertEqual(spriteCopy.subdivisionLevels, 2)

        let effect = SKEffectNode()
        effect.warpGeometry = grid(1, 1, dest: [3: [2, 2]])
        XCTAssertNil((effect.copy() as! SKEffectNode).warpGeometry)
    }

    func testASpritesFrameIsTheBoundsOfItsDestinationPositions() {
        let sprite = SKSpriteNode(color: .red, size: CGSize(width: 10, height: 10))
        sprite.warpGeometry = grid(1, 1, dest: [0: [-1, 0.25], 3: [1, 3]])
        XCTAssertEqual(sprite.frame, CGRect(x: -15, y: -5, width: 20, height: 30))
        sprite.anchorPoint = .zero
        XCTAssertEqual(sprite.frame, CGRect(x: -10, y: 0, width: 20, height: 30))
        XCTAssertEqual(sprite.calculateAccumulatedFrame(), sprite.frame)

        // Inside the sprite's own frame too.
        sprite.warpGeometry = grid(1, 1, dest: [0: [0.25, 0.25], 1: [0.75, 0.25], 2: [0.25, 0.5], 3: [0.75, 0.5]])
        XCTAssertEqual(sprite.frame, CGRect(x: 2.5, y: 2.5, width: 5, height: 2.5))

        // Source positions don't move the frame.
        sprite.warpGeometry = grid(1, 1, source: [3: [3, 3]])
        XCTAssertEqual(sprite.frame, CGRect(x: 0, y: 0, width: 10, height: 10))
    }

    func testHitTestingFollowsTheWarpedFrame() {
        let sprite = SKSpriteNode(color: .red, size: CGSize(width: 10, height: 10))
        sprite.warpGeometry = grid(1, 1, dest: [3: [2, 2]])
        scene.addChild(sprite)
        XCTAssertTrue(sprite.contains(CGPoint(x: 14, y: 14)))
        XCTAssertTrue(scene.nodes(at: CGPoint(x: 14, y: 14)).contains(sprite))
    }

    func testAnEffectNodesFramesIgnoreItsWarp() {
        let effect = SKEffectNode()
        effect.addChild(SKSpriteNode(color: .red, size: CGSize(width: 10, height: 10)))
        effect.warpGeometry = grid(1, 1, dest: [3: [2, 2]])
        XCTAssertEqual(effect.frame, .zero)
        XCTAssertEqual(effect.calculateAccumulatedFrame(), CGRect(x: -5, y: -5, width: 10, height: 10))
    }

    // MARK: - Rendering

    /// The model of Apple's warp: what a warped quad shows at a point.
    private struct Warp {
        /// The bend, in points, under which Apple stops cutting a cell.
        static let flatness = 1.5

        /// A triangle drawn: its corners' destination and source positions.
        private struct Triangle {
            let dest, source: [SIMD2<Double>]
            let low, high: SIMD2<Double>
        }

        let columns, rows, levels: Int
        let size: SIMD2<Double>
        let source, dest: [SIMD2<Double>]
        private var triangles: [Triangle] = []

        /// [grid] on a node whose frame is [size] points in the scene, cut at most [levels] times.
        init(_ grid: SKWarpGeometryGrid, levels: Int, size: CGSize) {
            columns = grid.numberOfColumns
            rows = grid.numberOfRows
            self.levels = levels
            self.size = SIMD2(Double(size.width), Double(size.height))
            source = (0..<grid.vertexCount).map { SIMD2<Double>(grid.sourcePosition(at: $0)) }
            dest = (0..<grid.vertexCount).map { SIMD2<Double>(grid.destPosition(at: $0)) }
            for row in 0..<rows {
                for column in 0..<columns { addTriangles(column: column, row: row) }
            }
        }

        /// How many times the cell at [column], [row] is halved.
        func cuts(column: Int, row: Int) -> Int {
            let i = row * (columns + 1) + column
            let twist = (dest[i] - dest[i + 1] - dest[i + columns + 1] + dest[i + columns + 2]) * size
            var bend = (twist * twist).sum().squareRoot()
            var cuts = 0
            while cuts < levels && bend > Self.flatness {
                cuts += 1
                bend /= 4
            }
            return cuts
        }

        private mutating func addTriangles(column: Int, row: Int) {
            let i = row * (columns + 1) + column
            let corners = [i, i + 1, i + columns + 1, i + columns + 2]
            func lerp(_ positions: [SIMD2<Double>], _ s: Double, _ t: Double) -> SIMD2<Double> {
                let bottom = positions[corners[0]] * (1 - s) + positions[corners[1]] * s
                let top = positions[corners[2]] * (1 - s) + positions[corners[3]] * s
                return bottom * (1 - t) + top * t
            }
            let n = 1 << cuts(column: column, row: row)
            for j in 0..<n {
                for k in 0..<n {
                    let s = [Double(k) / Double(n), Double(k + 1) / Double(n)]
                    let t = [Double(j) / Double(n), Double(j + 1) / Double(n)]
                    let st = [(s[0], t[0]), (s[1], t[0]), (s[0], t[1]), (s[1], t[1])]
                    let d = st.map { lerp(dest, $0.0, $0.1) }
                    let u = st.map { lerp(source, $0.0, $0.1) }
                    // Split from the bottom-left corner to the top-right one.
                    for (a, b, c) in [(0, 1, 3), (0, 3, 2)] {
                        let corners = [d[a], d[b], d[c]]
                        triangles.append(Triangle(
                            dest: corners, source: [u[a], u[b], u[c]],
                            low: pointwiseMin(pointwiseMin(corners[0], corners[1]), corners[2]),
                            high: pointwiseMax(pointwiseMax(corners[0], corners[1]), corners[2])
                        ))
                    }
                }
            }
        }

        /// The texture position shown at [point], in the unit square of the node's frame, or `nil`
        /// where nothing is drawn.
        func sample(_ point: SIMD2<Double>) -> SIMD2<Double>? {
            for triangle in triangles {
                let epsilon = 1e-9
                guard point.x >= triangle.low.x - epsilon, point.y >= triangle.low.y - epsilon,
                      point.x <= triangle.high.x + epsilon, point.y <= triangle.high.y + epsilon else { continue }
                let (a, b, c) = (triangle.dest[0], triangle.dest[1], triangle.dest[2])
                let area = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
                guard abs(area) > 1e-12 else { continue }
                let wb = ((point.x - a.x) * (c.y - a.y) - (c.x - a.x) * (point.y - a.y)) / area
                let wc = ((b.x - a.x) * (point.y - a.y) - (point.x - a.x) * (b.y - a.y)) / area
                let wa = 1 - wb - wc
                if wa >= -epsilon && wb >= -epsilon && wc >= -epsilon {
                    return triangle.source[0] * wa + triangle.source[1] * wb + triangle.source[2] * wc
                }
            }
            return nil
        }
    }

    /// 256×256: red = column, green = row from the bottom.
    private func gradient() -> SKTexture {
        var bytes = [UInt8](repeating: 0, count: 256 * 256 * 4)
        for y in 0..<256 {
            for x in 0..<256 {
                let i = (y * 256 + x) * 4
                bytes[i] = UInt8(x)
                bytes[i + 1] = UInt8(y)
                bytes[i + 3] = 255
            }
        }
        let texture = SKTexture(data: Data(bytes), size: CGSize(width: 256, height: 256))
        texture.filteringMode = .nearest
        return texture
    }

    /// A 160×160 gradient sprite centered in the scene, its frame from (20, 20) to (180, 180).
    private func sprite(_ warp: SKWarpGeometry?, levels: Int? = nil) -> SKSpriteNode {
        let node = SKSpriteNode(texture: gradient(), size: CGSize(width: 160, height: 160))
        node.position = CGPoint(x: 100, y: 100)
        node.warpGeometry = warp
        if let levels { node.subdivisionLevels = levels }
        return node
    }

    /// A rendered scene's pixels: red, green, alpha, 0–255.
    private struct Image {
        let width, height: Int
        let scale: Double
        let bytes: [UInt8]

        init(_ texture: SKTexture) {
            let image = texture.cgImage()
            width = image.width
            height = image.height
            scale = Double(width) / Double(texture.size().width)
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let context = CGContext(
                data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            self.bytes = bytes
        }

        /// The pixel at column [x], row [y] from the bottom.
        func pixel(_ x: Int, _ y: Int) -> (r: Int, g: Int) {
            let i = ((height - 1 - y) * width + x) * 4
            return (Int(bytes[i]), Int(bytes[i + 1]))
        }
    }

    private func render(_ build: () -> Void) -> Image {
        scene.removeAllChildren()
        build()
        return Image(view.texture(from: scene)!)
    }

    /// Checks every fourth pixel of [image] against [warp] drawn over [frame], in scene points:
    /// the texel the model shows at the pixel's center, or black where it shows nothing. A pixel
    /// also passes if the model matches it half a pixel away, where an edge or a texel boundary
    /// passes through it.
    private func assertWarped(
        _ image: Image, _ warp: Warp, over frame: CGRect, file: StaticString = #filePath, line: UInt = #line
    ) {
        let misses = mismatches(image, warp, over: frame)
        XCTAssertTrue(misses.isEmpty, "\(misses.count) pixels differ: \(misses.prefix(5))", file: file, line: line)
    }

    /// The pixels [assertWarped] finds differ.
    private func mismatches(_ image: Image, _ warp: Warp, over frame: CGRect) -> [String] {
        func expected(_ x: Double, _ y: Double) -> (r: Int, g: Int) {
            let unit = SIMD2((x - frame.minX) / frame.width, (y - frame.minY) / frame.height)
            guard let uv = warp.sample(unit) else { return (0, 0) }
            return (min(255, max(0, Int(floor(uv.x * 256)))), min(255, max(0, Int(floor(uv.y * 256)))))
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
        return misses
    }

    private let spriteFrame = CGRect(x: 20, y: 20, width: 160, height: 160)

    func testAnIdentityGridDrawsTheSpriteUnchanged() {
        let warp = SKWarpGeometryGrid(columns: 1, rows: 1)
        assertWarped(render { scene.addChild(sprite(warp)) }, Warp(warp, levels: 2, size: spriteFrame.size), over: spriteFrame)
    }

    func testWithoutSubdivisionACellIsTwoTrianglesSplitFromBottomLeftToTopRight() {
        for warp in [grid(1, 1, dest: [3: [0.5, 1]]), grid(1, 1, dest: [2: [0.5, 1]])] {
            assertWarped(render { scene.addChild(sprite(warp, levels: 0)) }, Warp(warp, levels: 0, size: spriteFrame.size), over: spriteFrame)
        }
    }

    func testSubdivisionCutsACellBilinearly() {
        let warp = grid(1, 1, dest: [3: [0.5, 1]])
        for levels in [1, 2, 4] {
            assertWarped(render { scene.addChild(sprite(warp, levels: levels)) }, Warp(warp, levels: levels, size: spriteFrame.size), over: spriteFrame)
        }
        let twisted = grid(1, 1, dest: [2: [0.5, 1]])
        assertWarped(render { scene.addChild(sprite(twisted, levels: 1)) }, Warp(twisted, levels: 1, size: spriteFrame.size), over: spriteFrame)
    }

    func testCellsAreSubdividedSeparatelyWithoutSmoothing() {
        let warp = grid(2, 2, dest: [4: [0.75, 0.5]])
        for levels in [0, 1, 2, 3] {
            assertWarped(render { scene.addChild(sprite(warp, levels: levels)) }, Warp(warp, levels: levels, size: spriteFrame.size), over: spriteFrame)
        }
    }

    func testDestinationsOutsideTheUnitSquareDrawOutsideTheSprite() {
        let warp = grid(1, 1, dest: [3: [1.1, 1.1]])
        assertWarped(render { scene.addChild(sprite(warp)) }, Warp(warp, levels: 2, size: spriteFrame.size), over: spriteFrame)
    }

    func testSourcePositionsAreInterpolatedBilinearlyOnlyWhereTheCellIsCut() {
        // A parallelogram isn't cut, whatever its source positions.
        let flat = [
            grid(1, 1, source: [3: [0.5, 0.5]]),
            grid(1, 1, dest: [2: [0.2, 1], 3: [1.2, 1]], source: [3: [0.5, 0.5]]),
        ]
        for warp in flat + [grid(1, 1, dest: [3: [0.5, 1]], source: [3: [0.5, 0.5]])] {
            assertWarped(render { scene.addChild(sprite(warp)) }, Warp(warp, levels: 2, size: spriteFrame.size), over: spriteFrame)
        }
    }

    /// Renders a [size] sprite scaled by [scale] at the scene's center, its top-right corner pulled
    /// left by [bend] points on screen and its source's top-right corner moved to show how it's
    /// cut, and checks it against the model cut [cuts] times.
    private func assertCut(
        _ cuts: Int, bend: Double, size: CGSize, scale: CGFloat = 1, file: StaticString = #filePath, line: UInt = #line
    ) {
        let width = Double(size.width * scale)
        let warp = grid(1, 1, dest: [3: [Float(1 - bend / width), 1]], source: [3: [0.25, 0.25]])
        let image = render {
            let node = sprite(warp, levels: 6)
            node.size = size
            node.setScale(scale)
            scene.addChild(node)
        }
        let shown = CGSize(width: size.width * scale, height: size.height * scale)
        let frame = CGRect(x: 100 - shown.width / 2, y: 100 - shown.height / 2, width: shown.width, height: shown.height)
        let model = Warp(warp, levels: 6, size: shown)
        // The model agrees.
        XCTAssertEqual(model.cuts(column: 0, row: 0), cuts, file: file, line: line)
        assertWarped(image, model, over: frame, file: file, line: line)
    }

    func testACellIsCutUntilItBendsUnderOneAndAHalfPointsInTheScene() {
        assertCut(0, bend: 1.44, size: CGSize(width: 160, height: 160))
        assertCut(1, bend: 1.54, size: CGSize(width: 160, height: 160))
        assertCut(1, bend: 5.8, size: CGSize(width: 160, height: 160))
        assertCut(2, bend: 6.4, size: CGSize(width: 160, height: 160))
        // After the node's scale.
        assertCut(0, bend: 1.44, size: CGSize(width: 80, height: 80), scale: 2)
        assertCut(1, bend: 1.6, size: CGSize(width: 80, height: 80), scale: 2)
        // Measured as a length: a twist along a diagonal.
        let warp = grid(1, 1, dest: [3: [Float(1 - 1.12 / 160), Float(1 - 1.12 / 160)]], source: [3: [0.25, 0.25]])
        XCTAssertEqual(Warp(warp, levels: 6, size: spriteFrame.size).cuts(column: 0, row: 0), 1)
        assertWarped(render { scene.addChild(sprite(warp, levels: 6)) }, Warp(warp, levels: 6, size: spriteFrame.size), over: spriteFrame)
    }

    func testTheWarpIsInTheFramesUnitSquareWhateverTheAnchorAndBeforeTheNodesScale() {
        let warp = grid(1, 1, dest: [3: [0.5, 1]])
        let anchored = render {
            let node = sprite(warp)
            node.anchorPoint = .zero
            node.position = CGPoint(x: 20, y: 20)
            scene.addChild(node)
        }
        assertWarped(anchored, Warp(warp, levels: 2, size: spriteFrame.size), over: spriteFrame)
        let scaled = render {
            let node = sprite(warp)
            node.xScale = 0.5
            scene.addChild(node)
        }
        let scaledFrame = CGRect(x: 60, y: 20, width: 80, height: 160)
        assertWarped(scaled, Warp(warp, levels: 2, size: scaledFrame.size), over: scaledFrame)
    }

    func testAnUntexturedSpriteIsWarpedToo() {
        let image = render {
            let node = SKSpriteNode(color: .white, size: CGSize(width: 160, height: 160))
            node.position = CGPoint(x: 100, y: 100)
            node.warpGeometry = grid(1, 1, dest: [3: [0.5, 0.5]])
            scene.addChild(node)
        }
        // Inside the warped quad, white; above its top-right edge, the background.
        XCTAssertEqual(image.pixel(Int(40 * image.scale), Int(40 * image.scale)).r, 255)
        XCTAssertEqual(image.pixel(Int(160 * image.scale), Int(160 * image.scale)).r, 0)
        XCTAssertEqual(image.pixel(Int(150 * image.scale), Int(30 * image.scale)).r, 255)
    }

    func testAnEffectNodeWarpsItsChildrensFrameOnlyWhenEnablingEffects() {
        let warp = grid(1, 1, dest: [3: [0.5, 1]])
        let frame = CGRect(x: 60, y: 60, width: 80, height: 80)
        let identity = Warp(SKWarpGeometryGrid(columns: 1, rows: 1), levels: 2, size: frame.size)
        for enabled in [true, false] {
            let image = render {
                let effect = SKEffectNode()
                effect.shouldEnableEffects = enabled
                effect.warpGeometry = warp
                effect.position = CGPoint(x: 30, y: 0)
                let child = sprite(nil)
                child.size = CGSize(width: 80, height: 80)
                child.position = CGPoint(x: 70, y: 100)
                effect.addChild(child)
                scene.addChild(effect)
            }
            assertWarped(image, enabled ? Warp(warp, levels: 2, size: frame.size) : identity, over: frame)
        }
    }

    // MARK: - Actions

    /// Runs [action] on [node] for [duration] and checks, every frame, its grid's destination and
    /// source positions against [expected] at the action's elapsed time.
    private func trace(
        _ node: SKSpriteNode, _ action: SKAction, for duration: TimeInterval,
        file: StaticString = #filePath, line: UInt = #line,
        expected: @escaping (TimeInterval) -> (dest: [SIMD2<Float>], source: [SIMD2<Float>]?)
    ) {
        if node.parent == nil { scene.addChild(node) }
        settle()
        var misses: [String] = []
        var samples = 0
        let check = SKAction.customAction(withDuration: duration) { node, elapsed in
            guard let grid = (node as! SKSpriteNode).warpGeometry as? SKWarpGeometryGrid else {
                misses.append("t=\(elapsed): no grid")
                return
            }
            samples += 1
            let want = expected(TimeInterval(elapsed))
            let close = { (a: [SIMD2<Float>], b: [SIMD2<Float>]) in
                a.count == b.count && zip(a, b).allSatisfy { abs($0.x - $1.x) < 1e-3 && abs($0.y - $1.y) < 1e-3 }
            }
            if !close(self.dests(grid), want.dest) || !(want.source.map { close(self.sources(grid), $0) } ?? true) {
                misses.append("t=\(elapsed): \(self.dests(grid)) expected \(want.dest)")
            }
        }
        let done = expectation(description: "action finished")
        node.run(SKAction.group([action, check])) { done.fulfill() }
        wait(for: [done], timeout: duration + 3)
        XCTAssertGreaterThan(samples, 5, file: file, line: line)
        XCTAssertTrue(misses.isEmpty, "\(misses.prefix(3))", file: file, line: line)
    }

    /// Lets the view draw a few frames, so that an action's first frame doesn't take in the time the
    /// view sat idle.
    private func settle() {
        let done = expectation(description: "settled")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { done.fulfill() }
        wait(for: [done], timeout: 2)
    }

    private func mix(_ a: [SIMD2<Float>], _ b: [SIMD2<Float>], _ t: Double) -> [SIMD2<Float>] {
        zip(a, b).map { $0 + ($1 - $0) * Float(min(1, max(0, t))) }
    }

    func testWarpToInterpolatesBothSetsOfPositionsLinearlyFromTheNodesOwn() {
        let start = grid(1, 1, dest: [3: [0.9, 0.9]])
        let target = grid(1, 1, dest: [3: [0.5, 0.25]], source: [3: [0.5, 0.5]])
        let action = SKAction.warp(to: target, duration: 0.5)!
        XCTAssertEqual(action.duration, 0.5)
        trace(sprite(start), action, for: 0.6) { t in
            (self.mix(self.dests(start), self.dests(target), t / 0.5), self.mix(self.sources(start), self.sources(target), t / 0.5))
        }
        // The target itself is left as it was.
        XCTAssertEqual(target.destPosition(at: 3), [0.5, 0.25])
    }

    func testAReversedWarpActionIsTheSameWarp() {
        let start = grid(1, 1, dest: [3: [0.9, 0.9]])
        let target = grid(1, 1, dest: [3: [0.5, 0.25]])
        let reversed = SKAction.warp(to: target, duration: 0.5)!.reversed()
        XCTAssertEqual(reversed.duration, 0.5)
        trace(sprite(start), reversed, for: 0.6) { t in (self.mix(self.dests(start), self.dests(target), t / 0.5), nil) }
    }

    func testWarpToFollowsItsTimingMode() {
        let start = SKWarpGeometryGrid(columns: 1, rows: 1)
        let target = grid(1, 1, dest: [3: [0.5, 0.25]])
        let action = SKAction.warp(to: target, duration: 0.5)!
        action.timingMode = .easeIn
        let node = sprite(start)
        scene.addChild(node)
        settle()
        let done = expectation(description: "half way")
        node.run(SKAction.group([action, SKAction.sequence([SKAction.wait(forDuration: 0.25), SKAction.run { done.fulfill() }])]))
        wait(for: [done], timeout: 3)
        // Eased in, it's well short of half way at half time (0.75, linearly; a frame late, less).
        let x = (node.warpGeometry as! SKWarpGeometryGrid).destPosition(at: 3).x
        XCTAssertGreaterThan(x, 0.77)
        XCTAssertLessThan(x, 0.9)
    }

    func testWarpToJumpsToItsTargetFromNoGridOrADifferentOne() {
        let target = grid(1, 1, dest: [3: [0.5, 0.25]])
        for start in [nil, SKWarpGeometryGrid(columns: 2, rows: 2)] {
            trace(sprite(start), SKAction.warp(to: target, duration: 0.3)!, for: 0.3) { _ in (self.dests(target), nil) }
        }
    }

    func testWarpToOverwritesAGridSetWhileItRuns() {
        let start = grid(1, 1, dest: [3: [0.9, 0.9]])
        let target = grid(1, 1, dest: [3: [0.5, 0.25]])
        let node = sprite(start)
        scene.addChild(node)
        node.run(SKAction.sequence([SKAction.wait(forDuration: 0.2), SKAction.run { node.warpGeometry = self.grid(1, 1, dest: [3: [0, 0]]) }]))
        trace(node, SKAction.warp(to: target, duration: 0.5)!, for: 0.5) { t in (self.mix(self.dests(start), self.dests(target), t / 0.5), nil) }
    }

    /// Where `animate(withWarps:times:)` from [start] through [warps] at [times] is at [t].
    private func keyframes(_ start: SKWarpGeometryGrid, _ warps: [SKWarpGeometryGrid], _ times: [Double], _ t: Double) -> [SIMD2<Float>] {
        var from = dests(start), fromTime = 0.0
        for (warp, time) in zip(warps, times) {
            if t < time { return mix(from, dests(warp), (t - fromTime) / (time - fromTime)) }
            from = dests(warp)
            fromTime = time
        }
        return from
    }

    func testAnimateWithWarpsInterpolatesFromTheNodesGridThroughEachWarpByItsTime() {
        let start = grid(1, 1, dest: [3: [0.9, 0.9]])
        let warps = [grid(1, 1, dest: [3: [0.5, 1]]), grid(1, 1, dest: [3: [1, 0.5]]), grid(1, 1, dest: [3: [0.25, 0.25]])]
        let times = [0.15, 0.3, 0.6]
        let action = SKAction.animate(withWarps: warps, times: times.map { NSNumber(value: $0) })!
        XCTAssertEqual(action.duration, 0.6, accuracy: 1e-6)
        trace(sprite(start), action, for: 0.7) { t in (self.keyframes(start, warps, times, t), nil) }

        // The same reversed.
        trace(sprite(start), action.reversed(), for: 0.7) { t in (self.keyframes(start, warps, times, t), nil) }
    }

    func testAnimateWithWarpsLastsUntilItsLastTime() {
        let warp = SKWarpGeometryGrid(columns: 1, rows: 1)
        XCTAssertEqual(SKAction.animate(withWarps: [warp, warp], times: [1.5, 0.5])!.duration, 0.5, accuracy: 1e-6)
    }

    func testAnimateWithWarpsHoldsItsFirstWarpFromNoGridOrADifferentOne() {
        let warps = [grid(1, 1, dest: [3: [0.5, 1]]), grid(1, 1, dest: [3: [1, 0.5]])]
        let times = [0.15, 0.3]
        for start in [nil, SKWarpGeometryGrid(columns: 2, rows: 2)] {
            let action = SKAction.animate(withWarps: warps, times: times.map { NSNumber(value: $0) })!
            trace(sprite(start), action, for: 0.4) { t in (self.keyframes(warps[0], warps, times, t), nil) }
        }
    }

    /// Runs [action] on [node], grouped with a wait as long as itself, and waits for it to finish.
    private func runToEnd(_ action: SKAction, on node: SKNode) {
        if node.parent == nil { scene.addChild(node) }
        let done = expectation(description: "finished")
        node.run(SKAction.group([action, SKAction.wait(forDuration: action.duration)])) { done.fulfill() }
        wait(for: [done], timeout: action.duration + 3)
    }

    func testAnimateWithWarpsRestoresTheNodesGridOnlyWhenAsked() {
        let start = grid(1, 1, dest: [3: [0.9, 0.9]])
        let warps = [grid(1, 1, dest: [3: [0.5, 1]]), grid(1, 1, dest: [3: [1, 0.5]])]
        for restore in [true, false] {
            let node = sprite(start)
            runToEnd(SKAction.animate(withWarps: warps, times: [0.1, 0.2], restore: restore)!, on: node)
            XCTAssertEqual(dests(node.warpGeometry as! SKWarpGeometryGrid), dests(restore ? start : warps[1]))
        }
        let node = sprite(start)
        runToEnd(SKAction.animate(withWarps: warps, times: [0.1, 0.2])!, on: node)
        XCTAssertEqual(dests(node.warpGeometry as! SKWarpGeometryGrid), dests(warps[1]))

        // Restoring a node that had no grid takes its grid away.
        let bare = sprite(nil)
        runToEnd(SKAction.animate(withWarps: warps, times: [0.1, 0.2], restore: true)!, on: bare)
        XCTAssertNil(bare.warpGeometry)
    }

    /// Apple doesn't call `run(_:completion:)`'s completion for a warp action run on its own, though
    /// the action finishes; it does when the action is inside a group or a sequence.
    func testAWarpActionRunOnItsOwnNeverCallsItsCompletion() {
        let target = grid(1, 1, dest: [3: [0.5, 0.5]])
        let actions = [
            SKAction.warp(to: target, duration: 0.1)!,
            SKAction.animate(withWarps: [target], times: [0.1])!,
        ]
        for action in actions {
            let node = sprite(SKWarpGeometryGrid(columns: 1, rows: 1))
            scene.addChild(node)
            var completed = false
            node.run(action) { completed = true }
            let grouped = expectation(description: "grouped")
            node.run(SKAction.sequence([action])) { grouped.fulfill() }
            wait(for: [grouped], timeout: 3)
            settle()
            XCTAssertFalse(completed)
            XCTAssertFalse(node.hasActions())
            XCTAssertEqual(dests(node.warpGeometry as! SKWarpGeometryGrid), dests(target))
        }
    }
}
