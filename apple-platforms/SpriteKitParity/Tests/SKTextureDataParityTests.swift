import SpriteKit
import XCTest

/// Records how Apple builds textures from raw pixel data (`SKTexture(data:size:…)`,
/// `SKMutableTexture`) and how `filteringMode` and `usesMipmaps` sample them, which
/// bitzgroup/SpriteKit mirrors (PARITY_GAP_PLAN.md T3). Each test draws a sprite, renders it with
/// `SKView.texture(from:)` and reads back its pixels (premultiplied RGBA, 0–255), measuring sizes
/// in pixels so the screen's scale doesn't matter.
final class SKTextureDataParityTests: XCTestCase {
    private var window: UIWindow!
    private var view: SKView!
    private var scene: SKScene!

    override func setUp() {
        super.setUp()
        view = SKView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        scene = SKScene(size: view.bounds.size)
        view.presentScene(scene)
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        view = nil
        scene = nil
        super.tearDown()
    }

    /// The screen's pixels per point.
    private var scale: CGFloat {
        let probe = SKSpriteNode(color: .white, size: CGSize(width: 10, height: 10))
        scene.addChild(probe)
        defer { probe.removeFromParent() }
        return CGFloat(view.texture(from: probe)!.cgImage().width) / 10
    }

    /// [image]'s pixels, premultiplied RGBA, top row first.
    private func pixels(_ image: CGImage) -> [[[Int]]] {
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (0..<height).map { y in
            (0..<width).map { x in
                let i = (y * width + x) * 4
                return [Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]), Int(bytes[i + 3])]
            }
        }
    }

    /// [texture] drawn on a sprite [points] points square, as pixels, top row first.
    private func drawn(_ texture: SKTexture, points: Int) -> [[[Int]]] {
        let sprite = SKSpriteNode(texture: texture, size: CGSize(width: points, height: points))
        scene.addChild(sprite)
        defer { sprite.removeFromParent() }
        return pixels(view.texture(from: sprite)!.cgImage())
    }

    /// [texture] drawn on a sprite with one point per texel, as the colors at each texel's center,
    /// top row first.
    private func texels(_ texture: SKTexture) -> [[[Int]]] {
        let columns = Int(texture.size().width)
        let rows = Int(texture.size().height)
        let sprite = SKSpriteNode(texture: texture, size: texture.size())
        scene.addChild(sprite)
        defer { sprite.removeFromParent() }
        let image = pixels(view.texture(from: sprite)!.cgImage())
        let step = image.count / rows
        return (0..<rows).map { row in (0..<columns).map { column in image[row * step + step / 2][column * step + step / 2] } }
    }

    private let red: [UInt8] = [255, 0, 0, 255]
    private let green: [UInt8] = [0, 255, 0, 255]
    private let blue: [UInt8] = [0, 0, 255, 255]
    private let white: [UInt8] = [255, 255, 255, 255]

    /// Red, green, blue, white: the data's first two pixels, then its last two.
    private var fourColorBytes: [UInt8] { [red, green, blue, white].flatMap { $0 } }

    private var fourColors: Data { Data(fourColorBytes) }

    private func nearest(_ texture: SKTexture) -> SKTexture {
        texture.filteringMode = .nearest
        return texture
    }

    func testDataStartsAtTheBottomRow() {
        let texture = nearest(SKTexture(data: fourColors, size: CGSize(width: 2, height: 2)))
        XCTAssertEqual(texture.size(), CGSize(width: 2, height: 2))
        let image = texels(texture)
        XCTAssertEqual(image[0], [[0, 0, 255, 255], [255, 255, 255, 255]])
        XCTAssertEqual(image[1], [[255, 0, 0, 255], [0, 255, 0, 255]])
    }

    func testFlippedDataStartsAtTheTopRow() {
        let texture = nearest(SKTexture(data: fourColors, size: CGSize(width: 2, height: 2), flipped: true))
        let image = texels(texture)
        XCTAssertEqual(image[0], [[255, 0, 0, 255], [0, 255, 0, 255]])
        XCTAssertEqual(image[1], [[0, 0, 255, 255], [255, 255, 255, 255]])
    }

    /// The bytes are premultiplied and used as they are: red written as (255, 0, 0, 128) adds
    /// full red over black, more than any color at that alpha could.
    func testDataIsPremultiplied() {
        let half = Data([128, 0, 0, 128, 128, 0, 0, 128, 128, 0, 0, 128, 128, 0, 0, 128])
        XCTAssertEqual(texels(SKTexture(data: half, size: CGSize(width: 2, height: 2)))[0][0], [128, 0, 0, 128])

        let overbright = Data([255, 0, 0, 128, 255, 0, 0, 128, 255, 0, 0, 128, 255, 0, 0, 128])
        let black = SKSpriteNode(color: .black, size: CGSize(width: 4, height: 4))
        black.addChild(SKSpriteNode(texture: SKTexture(data: overbright, size: CGSize(width: 2, height: 2))))
        scene.addChild(black)
        let image = pixels(view.texture(from: black)!.cgImage())
        XCTAssertEqual(image[image.count / 2][image.count / 2], [255, 0, 0, 255])
    }

    /// `rowLength` and `alignment` change nothing: the rows are read as if tightly packed.
    func testRowLengthAndAlignmentAreIgnored() {
        let padding: [UInt8] = [9, 9, 9, 9]
        let rows: [[UInt8]] = [red, green, padding, blue, white, padding]
        let padded = Data(rows.joined())
        for (rowLength, alignment) in [(3, 4), (12, 4), (3, 1), (12, 1), (2, 8)] as [(UInt32, UInt32)] {
            let texture = nearest(SKTexture(data: padded, size: CGSize(width: 2, height: 2), rowLength: rowLength, alignment: alignment))
            let image = texels(texture)
            XCTAssertEqual(image[0], [[9, 9, 9, 9], [0, 0, 255, 255]], "rowLength \(rowLength), alignment \(alignment)")
            XCTAssertEqual(image[1], [[255, 0, 0, 255], [0, 255, 0, 255]], "rowLength \(rowLength), alignment \(alignment)")
        }
    }

    /// A data texture's image (`cgImage()`) is as drawn: the data's first row at the bottom.
    func testADataTexturesImageIsAsDrawn() {
        let image = pixels(SKTexture(data: fourColors, size: CGSize(width: 2, height: 2)).cgImage())
        XCTAssertEqual(image[0], [[0, 0, 255, 255], [255, 255, 255, 255]])
        XCTAssertEqual(image[1], [[255, 0, 0, 255], [0, 255, 0, 255]])
    }

    /// Writes [bytes] at the start of [texture]'s pixel data and returns the bytes it held before.
    private func modify(_ texture: SKMutableTexture, writing bytes: [UInt8]) -> [UInt8] {
        var before: [UInt8] = []
        texture.modifyPixelData { pointer, length in
            let pixels = pointer!.assumingMemoryBound(to: UInt8.self)
            before = (0..<length).map { pixels[$0] }
            for (i, byte) in bytes.enumerated() { pixels[i] = byte }
        }
        return before
    }

    /// A mutable texture starts clear; its pixel data is laid out like `SKTexture(data:size:)`'s.
    func testAMutableTextureStartsClearAndIsLaidOutLikeData() {
        let texture = SKMutableTexture(size: CGSize(width: 2, height: 2))
        XCTAssertEqual(texture.size(), CGSize(width: 2, height: 2))
        XCTAssertEqual(texture.filteringMode, .linear)
        XCTAssertFalse(texture.usesMipmaps)
        texture.filteringMode = .nearest
        XCTAssertEqual(modify(texture, writing: fourColorBytes), [UInt8](repeating: 0, count: 16))
        let image = texels(texture)
        XCTAssertEqual(image[0], [[0, 0, 255, 255], [255, 255, 255, 255]])
        XCTAssertEqual(image[1], [[255, 0, 0, 255], [0, 255, 0, 255]])
    }

    /// Each call hands over the pixels as last written, and each change is drawn.
    func testModifyingAgainStartsFromTheLastContents() {
        let texture = SKMutableTexture(size: CGSize(width: 2, height: 2))
        texture.filteringMode = .nearest
        _ = modify(texture, writing: [UInt8](repeating: 255, count: 16))
        XCTAssertEqual(texels(texture)[0][0], [255, 255, 255, 255])
        XCTAssertEqual(modify(texture, writing: red), [UInt8](repeating: 255, count: 16))
        let image = texels(texture)
        XCTAssertEqual(image[1][0], [255, 0, 0, 255])
        XCTAssertEqual(image[0][0], [255, 255, 255, 255])
    }

    /// `modifyPixelData` runs its block before returning, on the calling thread.
    func testModifyPixelDataRunsItsBlockBeforeReturning() {
        let texture = SKMutableTexture(size: CGSize(width: 2, height: 2))
        var ran = false
        var onMainThread = false
        texture.modifyPixelData { _, _ in
            ran = true
            onMainThread = Thread.isMainThread
        }
        XCTAssertTrue(ran)
        XCTAssertTrue(onMainThread)
    }

    /// Vertical stripes, white, black, black, white, repeated, eight times as many texels across
    /// as an 8-point sprite has screen pixels. Each screen pixel's center falls between two white
    /// texels, so a linear filter alone reads white, and half of each pixel's texels are white, so
    /// an average would be gray.
    private func stripesShrunkEightTimes() -> SKTexture {
        let side = 64 * Int(scale)
        var bytes: [UInt8] = []
        for _ in 0..<side {
            for x in 0..<side {
                bytes += x % 4 == 0 || x % 4 == 3 ? white : [0, 0, 0, 255]
            }
        }
        return SKTexture(data: Data(bytes), size: CGSize(width: side, height: side))
    }

    /// The red channel of each pixel along the middle row of [texture] drawn 8 points square.
    private func middleRow(_ texture: SKTexture) -> [Int] {
        let image = drawn(texture, points: 8)
        return image[image.count / 2].map { $0[0] }
    }

    private func isBlackAndWhite(_ row: [Int]) -> Bool { row.allSatisfy { $0 <= 2 || $0 >= 253 } }

    /// A linear filter reads only the texels next to each screen pixel's center, so a texture
    /// shrunk eight times isn't averaged; nor is it with `usesMipmaps` (see
    /// `SKTextureMipmapParityUITests` for the screen).
    func testAShrunkTextureIsntAveragedWithOrWithoutMipmaps() {
        let texture = stripesShrunkEightTimes()
        XCTAssertFalse(texture.usesMipmaps)
        XCTAssertTrue(middleRow(texture).allSatisfy { $0 >= 253 }, "\(middleRow(texture))")
        texture.usesMipmaps = true
        XCTAssertTrue(middleRow(texture).allSatisfy { $0 >= 253 }, "\(middleRow(texture))")
    }

    /// Changing `filteringMode` after the texture has been drawn applies.
    func testFilteringModeChangedAfterDrawingApplies() {
        let texture = SKTexture(data: Data(red + blue), size: CGSize(width: 2, height: 1))
        texture.filteringMode = .nearest
        let sharp = middleRow(texture)
        XCTAssertTrue(isBlackAndWhite(sharp), "\(sharp)")
        texture.filteringMode = .linear
        let smooth = middleRow(texture)
        XCTAssertFalse(isBlackAndWhite(smooth), "\(smooth)")
    }
}
