import SpriteKit
import XCTest

/// Records how Apple's `SKLightNode` lights and shadows sprites, and what
/// `SKTexture.generatingNormalMap` makes, which bitzgroup/SpriteKit mirrors. Each test renders the
/// scene, over a black background, with `SKView.texture(from:)` and reads back its pixels
/// (premultiplied RGBA, 0–255).
///
/// Apple doesn't document its lighting model. The one recorded here (`expected`) reproduces every
/// pixel read back to within three steps of 255:
///
/// - Each light sits `h` above the scene, `h` being a quarter of the scene's smaller side, in
///   scene coordinates. For a pixel at `p`, `L` is the unit vector from `(p, 0)` to
///   `(light, h)` and `r` that vector's length.
/// - The surface normal `N` is the sprite's normal texture decoded as `2c − 1` and normalized;
///   without one, it is the decoded `(127, 127, 255)` (what `generatingNormalMap` makes of a flat
///   texture), not exactly `(0, 0, 1)`.
/// - Each light adds `sprite × lightColor × max(0, N·L) × attenuation`, the light's color
///   multiplied by its alpha, and `sprite × ambientColor`.
/// - Each light also adds a white specular term, `0.255 × max(0, R·V)^16 × attenuation`, `R` being
///   `L` reflected about `N` and `V = (0, 0, 1)`. (A half-vector term to the 64th power fits as
///   well at 8 bits.) It ignores the light's and the sprite's color and alpha: it's added after the
///   rest has been multiplied by the sprite's alpha.
/// - `attenuation` is `min(1, (2h / (falloff × r))²)`, and `1` for a falloff of `0`.
/// - Every channel is then clamped to `0...1`.
final class SKLightNodeParityTests: XCTestCase {
    private var window: UIWindow!
    private var view: SKView!
    private var scene: SKScene!

    override func setUp() {
        super.setUp()
        present(sceneSize: CGSize(width: 200, height: 200))
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        view = nil
        scene = nil
        super.tearDown()
    }

    /// Presents an empty scene of [sceneSize], over a black background, stretched over a 200×200
    /// view.
    private func present(sceneSize: CGSize) {
        window?.isHidden = true
        view = SKView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        scene = SKScene(size: sceneSize)
        scene.scaleMode = .fill
        scene.backgroundColor = .black
        view.presentScene(scene)
    }

    // MARK: - Reading pixels

    /// A premultiplied pixel, each channel 0–255.
    private struct Pixel: Equatable, CustomStringConvertible {
        let r, g, b, a: Double
        init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 255) { (self.r, self.g, self.b, self.a) = (r, g, b, a) }
        var description: String { "(\(Int(r)), \(Int(g)), \(Int(b)), \(Int(a)))" }
        func isClose(to other: Pixel, within tolerance: Double) -> Bool {
            abs(r - other.r) <= tolerance && abs(g - other.g) <= tolerance && abs(b - other.b) <= tolerance
                && abs(a - other.a) <= tolerance
        }
    }

    /// A texture's pixels, readable at points measured from its bottom-left corner.
    private struct Image {
        let width, height: Int
        let scale: CGFloat
        let bytes: [UInt8]

        init(_ texture: SKTexture) {
            let image = texture.cgImage()
            width = image.width
            height = image.height
            scale = CGFloat(width) / texture.size().width
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let context = CGContext(
                data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            self.bytes = bytes
        }

        /// The pixel at column [x], row [y] counted from the top.
        func texel(_ x: Int, _ y: Int) -> Pixel {
            let i = (y * width + x) * 4
            return Pixel(Double(bytes[i]), Double(bytes[i + 1]), Double(bytes[i + 2]), Double(bytes[i + 3]))
        }

        /// The pixel covering [point].
        subscript(_ point: CGPoint) -> Pixel {
            texel(min(Int(point.x * scale), width - 1), min(height - 1 - Int(point.y * scale), height - 1))
        }

        /// The center of the pixel covering [point], where the scene was actually sampled.
        func center(_ point: CGPoint) -> CGPoint {
            CGPoint(x: (floor(point.x * scale) + 0.5) / scale, y: (floor(point.y * scale) + 0.5) / scale)
        }
    }

    /// Renders the scene after [build] has filled it.
    private func render(_ build: () -> Void) -> Image {
        scene.removeAllChildren()
        build()
        return Image(view.texture(from: scene)!)
    }

    // MARK: - Building scenes

    private struct Light {
        var position: CGPoint
        var color = UIColor.white
        var ambient = UIColor.black
        var falloff: CGFloat = 0
        var category: UInt32 = 1
    }

    @discardableResult
    private func addLight(_ light: Light) -> SKLightNode {
        let node = SKLightNode()
        node.position = light.position
        node.lightColor = light.color
        node.ambientColor = light.ambient
        node.falloff = light.falloff
        node.categoryBitMask = light.category
        scene.addChild(node)
        return node
    }

    /// A lit sprite covering the whole scene.
    @discardableResult
    private func addFloor(_ color: UIColor, normal: SKTexture? = nil, lightingBitMask: UInt32 = 1) -> SKSpriteNode {
        let floor = SKSpriteNode(color: color, size: scene.size)
        floor.position = CGPoint(x: scene.size.width / 2, y: scene.size.height / 2)
        floor.lightingBitMask = lightingBitMask
        floor.normalTexture = normal
        scene.addChild(floor)
        return floor
    }

    /// A [width]×[height] texture whose texel at column `x`, row `y` (from the top) is
    /// `fill(x, y)`.
    private func texture(_ width: Int, _ height: Int, _ fill: (Int, Int) -> UIColor) -> SKTexture {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            for x in 0..<width {
                for y in 0..<height {
                    fill(x, y).setFill()
                    context.cgContext.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        return SKTexture(image: image)
    }

    /// A 4×4 normal texture of one 8-bit color.
    private func normalTexture(_ r: Int, _ g: Int, _ b: Int) -> SKTexture {
        texture(4, 4) { _, _ in UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }
    }

    // MARK: - The model

    private typealias RGB = (r: Double, g: Double, b: Double)

    private func rgb(_ color: UIColor) -> (RGB, Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return ((Double(r), Double(g), Double(b)), Double(a))
    }

    /// The normal Apple reads from an 8-bit normal texel.
    private func decode(_ r: Int, _ g: Int, _ b: Int) -> SIMD3<Double> {
        simd_normalize(SIMD3(Double(r), Double(g), Double(b)) * 2 / 255 - 1)
    }

    /// The pixel the model gives a sprite of [color] at scene point [point] with [normal] under
    /// [lights], over black.
    private func expected(_ color: UIColor, at point: CGPoint, lights: [Light], normal: SIMD3<Double>? = nil) -> Pixel {
        let n = normal ?? decode(127, 127, 255)
        let h = Double(min(scene.size.width, scene.size.height)) / 4
        let (sprite, alpha) = rgb(color)
        var lit: RGB = (0, 0, 0)
        var specular = 0.0
        for light in lights {
            let v = SIMD3(Double(light.position.x - point.x), Double(light.position.y - point.y), h)
            let r = simd_length(v)
            let l = v / r
            let nDotL = simd_dot(n, l)
            let reflected = 2 * nDotL * n - l
            let attenuation = light.falloff == 0 ? 1 : min(1, pow(2 * h / (Double(light.falloff) * r), 2))
            let (lightColor, lightAlpha) = rgb(light.color)
            let (ambient, _) = rgb(light.ambient)
            let diffuse = max(0, nDotL) * attenuation * lightAlpha
            lit.r += sprite.r * (lightColor.r * diffuse + ambient.r)
            lit.g += sprite.g * (lightColor.g * diffuse + ambient.g)
            lit.b += sprite.b * (lightColor.b * diffuse + ambient.b)
            specular += 0.255 * pow(max(0, reflected.z), 16) * attenuation
        }
        func channel(_ c: Double) -> Double { (min(1, max(0, c * alpha + specular)) * 255).rounded() }
        return Pixel(channel(lit.r), channel(lit.g), channel(lit.b))
    }

    private func assertModel(
        _ image: Image, _ color: UIColor, lights: [Light], normal: SIMD3<Double>? = nil,
        at points: [CGPoint], within tolerance: Double = 3, file: StaticString = #filePath, line: UInt = #line
    ) {
        for point in points {
            let actual = image[point]
            let wanted = expected(color, at: image.center(point), lights: lights, normal: normal)
            XCTAssertTrue(actual.isClose(to: wanted, within: tolerance), "at \(point): \(actual) is not \(wanted)", file: file, line: line)
        }
    }

    /// Points from [center] out to [radius] along each axis, every [step].
    private func cross(_ center: CGPoint, radius: CGFloat, step: CGFloat) -> [CGPoint] {
        stride(from: 0, through: radius, by: step).flatMap { d in
            [CGPoint(x: center.x + d, y: center.y), CGPoint(x: center.x - d, y: center.y),
             CGPoint(x: center.x, y: center.y + d), CGPoint(x: center.x, y: center.y - d)]
        }
    }

    private let center = CGPoint(x: 100, y: 100)
    private let gray = UIColor(white: 0.5, alpha: 1)
    private let unlitGray = Pixel(127, 127, 127)

    // MARK: - Defaults and which sprites are lit

    func testDefaults() {
        let light = SKLightNode()
        XCTAssertTrue(light.isEnabled)
        func components(_ color: UIColor) -> [Double] { let ((r, g, b), a) = rgb(color); return [r, g, b, a] }
        XCTAssertEqual(components(light.lightColor), [1, 1, 1, 1])
        XCTAssertEqual(components(light.ambientColor), [0, 0, 0, 1])
        XCTAssertEqual(components(light.shadowColor), [0, 0, 0, 0.5])
        XCTAssertEqual(light.falloff, 1)
        XCTAssertEqual(light.categoryBitMask, 1)

        let sprite = SKSpriteNode(color: .white, size: CGSize(width: 10, height: 10))
        XCTAssertEqual(sprite.lightingBitMask, 0)
        XCTAssertEqual(sprite.shadowCastBitMask, 0)
        XCTAssertEqual(sprite.shadowedBitMask, 0)
        XCTAssertNil(sprite.normalTexture)
    }

    /// A sprite is lit only by enabled lights whose `categoryBitMask` its `lightingBitMask`
    /// shares; lit by none, it draws as it would without lights, not dark.
    func testASpriteIsLitOnlyByEnabledLightsItsLightingBitMaskSelects() {
        let edge = CGPoint(x: 190, y: 100)
        func floorPixel(lightingBitMask: UInt32, category: UInt32 = 1, enabled: Bool = true) -> Pixel {
            render {
                addFloor(gray, lightingBitMask: lightingBitMask)
                addLight(Light(position: center, category: category)).isEnabled = enabled
            }[edge]
        }
        XCTAssertTrue(floorPixel(lightingBitMask: 0).isClose(to: unlitGray, within: 1))
        XCTAssertTrue(floorPixel(lightingBitMask: 1, category: 2).isClose(to: unlitGray, within: 1))
        XCTAssertTrue(floorPixel(lightingBitMask: 1, enabled: false).isClose(to: unlitGray, within: 1))
        XCTAssertFalse(floorPixel(lightingBitMask: 1).isClose(to: unlitGray, within: 1))
        XCTAssertFalse(floorPixel(lightingBitMask: 3, category: 2).isClose(to: unlitGray, within: 1))
    }

    /// `texture(from:)` lights a scene, but draws a lit node on its own unlit.
    func testOnlyASceneTextureShowsLighting() {
        let floor = addFloor(gray)
        addLight(Light(position: center))
        let node = Image(view.texture(from: floor)!)
        let lit = Image(view.texture(from: scene)!)
        XCTAssertTrue(node[CGPoint(x: 190, y: 100)].isClose(to: unlitGray, within: 1))
        XCTAssertFalse(lit[CGPoint(x: 190, y: 100)].isClose(to: unlitGray, within: 1))
    }

    // MARK: - The lighting model

    /// Diffuse and specular light around a light over the middle of the scene, for scenes of
    /// several shapes: the light's height follows the scene's smaller side.
    func testDiffuseAndSpecularFromALightAQuarterOfTheSmallerSideAbove() {
        for size in [CGSize(width: 200, height: 200), CGSize(width: 300, height: 200), CGSize(width: 200, height: 300),
                     CGSize(width: 100, height: 100), CGSize(width: 400, height: 100)] {
            present(sceneSize: size)
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2 - 1
            for color in [UIColor.black, UIColor(white: 0.8, alpha: 1)] {
                let light = Light(position: middle, color: UIColor(white: 0.8, alpha: 1))
                let image = render {
                    addFloor(color)
                    addLight(light)
                }
                assertModel(image, color, lights: [light], at: cross(middle, radius: radius, step: radius / 33))
            }
        }
    }

    /// The light's color and alpha scale the diffuse light only; the specular light stays white
    /// and isn't scaled by the sprite's color or alpha either.
    func testSpecularIgnoresTheLightsAndTheSpritesColorAndAlpha() {
        let cases: [(UIColor, Light)] = [
            (.white, Light(position: center, color: .red)),
            (.black, Light(position: center, color: .black)),
            (UIColor(white: 0.8, alpha: 1), Light(position: center, color: UIColor(white: 1, alpha: 0.5))),
            (UIColor(white: 0.8, alpha: 0.5), Light(position: center, color: UIColor(white: 0.8, alpha: 1))),
        ]
        for (color, light) in cases {
            let image = render {
                addFloor(color)
                addLight(light)
            }
            assertModel(image, color, lights: [light], at: cross(center, radius: 60, step: 4))
        }
        // A node's own alpha acts like its color's.
        let light = Light(position: center, color: UIColor(white: 0.8, alpha: 1))
        let image = render {
            addFloor(UIColor(white: 0.8, alpha: 1)).alpha = 0.5
            addLight(light)
        }
        assertModel(image, UIColor(white: 0.8, alpha: 0.5), lights: [light], at: cross(center, radius: 60, step: 4))
    }

    /// Every light adds its diffuse, specular and ambient light; the ambient light is the sprite's
    /// color times the light's `ambientColor`, everywhere, whatever the falloff.
    func testLightsAndTheirAmbientLightAdd() {
        let color = UIColor(red: 1, green: 0.5, blue: 0.25, alpha: 1)
        let setups: [[Light]] = [
            [Light(position: center, color: UIColor(white: 0.3, alpha: 1), ambient: UIColor(red: 0.5, green: 0.25, blue: 1, alpha: 1))],
            [Light(position: center, color: .black, ambient: UIColor(white: 0.2, alpha: 1), falloff: 3)],
            [Light(position: center, color: UIColor(white: 0.3, alpha: 1), ambient: UIColor(white: 0.1, alpha: 1)),
             Light(position: CGPoint(x: 40, y: 150), color: UIColor(red: 0, green: 0.4, blue: 0.2, alpha: 1),
                   ambient: UIColor(white: 0.1, alpha: 1), falloff: 1.5)],
        ]
        for lights in setups {
            let image = render {
                addFloor(color)
                lights.forEach { addLight($0) }
            }
            assertModel(image, color, lights: lights, at: cross(center, radius: 95, step: 5))
        }
    }

    /// `falloff` dims the light by `min(1, (2h / (falloff × r))²)`, and `0` doesn't dim it at all,
    /// in a scene of any size.
    func testFalloffDimsTheLightBeyondADistanceItSets() {
        for size in [CGSize(width: 200, height: 200), CGSize(width: 400, height: 400)] {
            present(sceneSize: size)
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            for falloff: CGFloat in [0, 0.5, 1, 1.5, 2, 2.5, 3, 4] {
                let color = UIColor(white: 0.8, alpha: 1)
                let light = Light(position: middle, color: color, falloff: falloff)
                let image = render {
                    addFloor(color)
                    addLight(light)
                }
                assertModel(image, color, lights: [light], at: cross(middle, radius: size.width / 2 - 1, step: size.width / 80))
            }
        }
    }

    /// Lighting is worked out in the scene's coordinates: scaling the lit sprite, or a parent of
    /// both the sprite and the light, changes nothing on screen.
    func testLightingFollowsSceneCoordinates() {
        let color = UIColor(white: 0.8, alpha: 1)
        let light = Light(position: center, color: color, falloff: 1)
        let scaledSprite = render {
            addFloor(color).setScale(2)
            addLight(light)
        }
        assertModel(scaledSprite, color, lights: [light], at: cross(center, radius: 95, step: 5))
        let scaledParent = render {
            let parent = SKNode()
            parent.setScale(0.5)
            parent.position = CGPoint(x: 50, y: 50)
            scene.addChild(parent)
            let floor = SKSpriteNode(color: color, size: CGSize(width: 400, height: 400))
            floor.position = center
            floor.lightingBitMask = 1
            parent.addChild(floor)
            let node = SKLightNode()
            node.position = center
            node.falloff = 1
            node.lightColor = color
            parent.addChild(node)
        }
        assertModel(scaledParent, color, lights: [light], at: cross(center, radius: 95, step: 5))
    }

    /// A normal texture turns the surface each texel faces: `2c − 1`, normalized, with green up.
    /// Without one, a sprite is lit as by a normal texture of `(127, 127, 255)`.
    func testANormalTextureTurnsTheSurface() {
        let light = Light(position: center, color: UIColor(white: 0.5, alpha: 1))
        for (r, g, b) in [(128, 128, 255), (153, 128, 252), (178, 128, 247), (218, 128, 218), (37, 128, 218), (128, 218, 218), (255, 128, 128)] {
            for color in [gray, UIColor.black] {
                let image = render {
                    addFloor(color, normal: normalTexture(r, g, b))
                    addLight(light)
                }
                assertModel(image, color, lights: [light], normal: decode(r, g, b), at: cross(center, radius: 90, step: 4))
            }
        }
        let dim = Light(position: center, color: UIColor(white: 0.2, alpha: 1))
        let none = render {
            addFloor(.white)
            addLight(dim)
        }
        let flat = render {
            addFloor(.white, normal: normalTexture(127, 127, 255))
            addLight(dim)
        }
        for point in cross(center, radius: 95, step: 5) {
            XCTAssertEqual(none[point], flat[point], "at \(point)")
        }
    }

    // MARK: - Shadows

    private let shadowLight = Light(position: CGPoint(x: 50, y: 100), color: UIColor(white: 0.6, alpha: 1))

    /// A white floor lit by [shadowLight], and a blue 20×20 caster at the middle of the scene,
    /// under the floor so it doesn't cover what's read back.
    private func shadowScene(
        shadowColor: UIColor = .black, ambient: UIColor = .black, castBitMask: UInt32 = 1,
        shadowedBitMask: UInt32 = 1, category: UInt32 = 1, configure: (SKSpriteNode) -> Void = { _ in }
    ) -> Image {
        render {
            addFloor(.white, lightingBitMask: 3).shadowedBitMask = shadowedBitMask
            let caster = SKSpriteNode(color: .blue, size: CGSize(width: 20, height: 20))
            caster.position = center
            caster.zPosition = -1
            caster.shadowCastBitMask = castBitMask
            configure(caster)
            scene.addChild(caster)
            var light = shadowLight
            light.ambient = ambient
            light.category = category
            addLight(light).shadowColor = shadowColor
        }
    }

    /// A caster shadows everything its frame hides from the light, its own place included, with a
    /// hard edge; the rest is lit as without it.
    func testACasterShadowsWhatItHidesFromTheLight() {
        let image = shadowScene()
        // From (50, 100), the caster's corners at (90, 90) and (90, 110) bound the shadow: at
        // x = 195 it spans y from 63.75 to 136.25.
        let shadowed = [CGPoint(x: 92, y: 100), CGPoint(x: 100, y: 100), CGPoint(x: 150, y: 100), CGPoint(x: 195, y: 100),
                        CGPoint(x: 150, y: 122), CGPoint(x: 195, y: 134), CGPoint(x: 195, y: 66)]
        for point in shadowed {
            XCTAssertEqual(image[point], Pixel(0, 0, 0), "at \(point)")
        }
        let lit = [CGPoint(x: 88, y: 100), CGPoint(x: 150, y: 128), CGPoint(x: 195, y: 139), CGPoint(x: 195, y: 61),
                   CGPoint(x: 100, y: 115), CGPoint(x: 20, y: 100)]
        assertModel(image, .white, lights: [shadowLight], at: lit)
    }

    /// A shadowed pixel is everything lighting it, ambient light included, mixed towards the
    /// shadow color by its alpha: `mix(lit, shadowColor.rgb, shadowColor.alpha)`.
    func testAShadowMixesTheLitColorTowardsTheShadowColor() {
        let point = CGPoint(x: 150, y: 100)
        let ambient = UIColor(white: 0.2, alpha: 1)
        var light = shadowLight
        light.ambient = ambient
        for shadowColor in [UIColor(white: 0, alpha: 0.5), .red, UIColor(red: 1, green: 0, blue: 0, alpha: 0.5),
                            UIColor(red: 0, green: 0.5, blue: 1, alpha: 0.25)] {
            let image = shadowScene(shadowColor: shadowColor, ambient: ambient)
            let lit = expected(.white, at: image.center(point), lights: [light])
            let ((r, g, b), a) = rgb(shadowColor)
            func mix(_ lit: Double, _ shadow: Double) -> Double { (lit * (1 - a) + shadow * 255 * a).rounded() }
            let wanted = Pixel(mix(lit.r, r), mix(lit.g, g), mix(lit.b, b))
            XCTAssertTrue(image[point].isClose(to: wanted, within: 3), "\(shadowColor): \(image[point]) is not \(wanted)")
        }
    }

    /// A light's shadow is mixed over the light of every light on that pixel, unshadowed ones too.
    func testAShadowMixesOverEveryLightsLight() {
        let point = CGPoint(x: 150, y: 100)
        let first = Light(position: CGPoint(x: 50, y: 100), color: UIColor(white: 0.3, alpha: 1), ambient: UIColor(white: 0.1, alpha: 1))
        let second = Light(position: CGPoint(x: 150, y: 180), color: UIColor(white: 0.2, alpha: 1),
                           ambient: UIColor(white: 0.05, alpha: 1), category: 2)
        let image = render {
            addFloor(.white, lightingBitMask: 3)
            let caster = SKSpriteNode(color: .blue, size: CGSize(width: 20, height: 20))
            caster.position = center
            caster.shadowCastBitMask = 1
            scene.addChild(caster)
            addLight(first).shadowColor = UIColor(red: 1, green: 0, blue: 0, alpha: 0.5)
            addLight(second)
        }
        let lit = expected(.white, at: image.center(point), lights: [first, second])
        let wanted = Pixel(((lit.r + 255) / 2).rounded(), (lit.g / 2).rounded(), (lit.b / 2).rounded())
        XCTAssertTrue(image[point].isClose(to: wanted, within: 3), "\(image[point]) is not \(wanted)")
    }

    /// Whether a light's shadow falls depends only on the caster's `shadowCastBitMask` sharing the
    /// light's `categoryBitMask`: the receiving sprite's `shadowedBitMask` is ignored, even when
    /// it's `0`.
    func testShadowsFollowTheCastersBitMaskAndIgnoreShadowedBitMask() {
        let point = CGPoint(x: 150, y: 100)
        let cases: [(cast: UInt32, shadowed: UInt32, category: UInt32, falls: Bool)] = [
            (1, 1, 1, true), (1, 2, 1, true), (1, 0, 1, true), (3, 3, 2, true),
            (2, 1, 1, false), (2, 2, 1, false), (0, 1, 1, false), (1, 1, 2, false),
        ]
        for c in cases {
            let pixel = shadowScene(castBitMask: c.cast, shadowedBitMask: c.shadowed, category: c.category)[point]
            XCTAssertEqual(pixel == Pixel(0, 0, 0), c.falls, "cast \(c.cast), shadowed \(c.shadowed), category \(c.category): \(pixel)")
        }
    }

    /// Any visible caster shadows fully, however translucent; a hidden or fully transparent one
    /// casts nothing.
    func testAnyVisibleCasterShadowsFully() {
        let point = CGPoint(x: 150, y: 100)
        for alpha: CGFloat in [1, 0.5, 0.1] {
            XCTAssertEqual(shadowScene { $0.alpha = alpha }[point], Pixel(0, 0, 0), "alpha \(alpha)")
        }
        XCTAssertNotEqual(shadowScene { $0.alpha = 0 }[point], Pixel(0, 0, 0))
        XCTAssertNotEqual(shadowScene { $0.isHidden = true }[point], Pixel(0, 0, 0))
    }

    /// A textured caster's shadow follows its texture's opaque texels, not its frame.
    func testATexturedCastersShadowFollowsItsTexture() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let disc = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20), format: format).image { context in
            UIColor.blue.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        // From (50, 100), a 40×40 caster at (100, 100) shadows y from about 7 to 193 at x = 190
        // as a square, but only from about 39 to 161 as a disc.
        let square = shadowScene { $0.size = CGSize(width: 40, height: 40) }
        let round = shadowScene { caster in
            caster.texture = SKTexture(image: disc)
            caster.size = CGSize(width: 40, height: 40)
        }
        for y: CGFloat in [15, 25, 175, 185] {
            XCTAssertEqual(square[CGPoint(x: 190, y: y)], Pixel(0, 0, 0), "square at y \(y)")
            XCTAssertNotEqual(round[CGPoint(x: 190, y: y)], Pixel(0, 0, 0), "disc at y \(y)")
        }
        for y: CGFloat in [50, 100, 150] {
            XCTAssertEqual(round[CGPoint(x: 190, y: y)], Pixel(0, 0, 0), "disc at y \(y)")
        }
    }

    // MARK: - generatingNormalMap

    /// The 8-bit texel Apple writes for [n]: `floor((n + 1) / 2 × 255)`, opaque.
    private func encode(_ n: SIMD3<Double>) -> Pixel {
        let c = (n + 1) / 2 * 255
        return Pixel(c.x.rounded(.down), c.y.rounded(.down), c.z.rounded(.down))
    }

    /// The Rec. 601 luma of [color] as stored in an 8-bit texture.
    private func luma(_ color: UIColor) -> Double {
        let ((r, g, b), _) = rgb(color)
        func stored(_ c: Double) -> Double { (c * 255).rounded() / 255 }
        return 0.299 * stored(r) + 0.587 * stored(g) + 0.114 * stored(b)
    }

    /// What `generatingNormalMap(withSmoothness: 0, contrast:)` gives a texture filled by [fill]:
    /// at each texel, the central difference of the luma (an edge texel standing in for its
    /// missing neighbor), times the contrast, turned into a normal facing down the slope, y up.
    private func expectedNormals(_ width: Int, _ height: Int, contrast: Double, _ fill: (Int, Int) -> UIColor) -> [[Pixel]] {
        func l(_ x: Int, _ y: Int) -> Double { luma(fill(min(max(x, 0), width - 1), min(max(y, 0), height - 1))) }
        return (0..<height).map { y in
            (0..<width).map { x in
                let dx = (l(x + 1, y) - l(x - 1, y)) / 2 * contrast
                let dyDown = (l(x, y + 1) - l(x, y - 1)) / 2 * contrast
                return encode(simd_normalize(SIMD3(-dx, dyDown, 1)))
            }
        }
    }

    private func assertNormals(
        _ texture: SKTexture, _ wanted: [[Pixel]], within tolerance: Double = 0, file: StaticString = #filePath, line: UInt = #line
    ) {
        let image = Image(texture)
        XCTAssertEqual(image.width, wanted[0].count, file: file, line: line)
        XCTAssertEqual(image.height, wanted.count, file: file, line: line)
        for y in 0..<min(image.height, wanted.count) {
            for x in 0..<min(image.width, wanted[0].count) {
                XCTAssertTrue(
                    image.texel(x, y).isClose(to: wanted[y][x], within: tolerance),
                    "texel (\(x), \(y)): \(image.texel(x, y)) is not \(wanted[y][x])", file: file, line: line
                )
            }
        }
    }

    /// With no smoothing, a normal map faces each texel down its luma slope scaled by the
    /// contrast, at the texture's size, to within one step (Apple rounds the smallest slopes to
    /// flat).
    func testANormalMapFollowsTheLumaSlopeTimesTheContrast() {
        let fills: [(Int, Int, (Int, Int) -> UIColor)] = [
            (8, 4, { x, _ in UIColor(white: CGFloat(x) / 7, alpha: 1) }),
            (16, 4, { x, _ in UIColor(white: CGFloat(x) / 15, alpha: 1) }),
            (4, 8, { _, y in UIColor(white: CGFloat(y) / 7, alpha: 1) }),
            (8, 4, { x, _ in UIColor(red: CGFloat(x) / 7, green: 0, blue: 0, alpha: 1) }),
            (8, 4, { x, _ in UIColor(red: 0, green: CGFloat(x) / 7, blue: 0, alpha: 1) }),
            (8, 4, { x, _ in UIColor(red: 0, green: 0, blue: CGFloat(x) / 7, alpha: 1) }),
            (4, 4, { _, _ in UIColor(red: 0.3, green: 0.6, blue: 0.9, alpha: 1) }),
            (16, 4, { x, _ in x == 8 ? .white : .black }),
        ]
        for (width, height, fill) in fills {
            let source = texture(width, height, fill)
            for contrast in [1.0, 2, 0.5] {
                assertNormals(
                    source.generatingNormalMap(withSmoothness: 0, contrast: CGFloat(contrast)),
                    expectedNormals(width, height, contrast: contrast, fill), within: 1
                )
            }
        }
    }

    /// `generatingNormalMap()` acts like no smoothing and a contrast of 12, to within one step.
    func testTheDefaultNormalMapActsLikeAContrastOf12() {
        for width in [8, 16] {
            let fill: (Int, Int) -> UIColor = { x, _ in UIColor(white: CGFloat(x) / CGFloat(width - 1), alpha: 1) }
            assertNormals(texture(width, 4, fill).generatingNormalMap(), expectedNormals(width, 4, contrast: 12, fill), within: 1)
        }
    }

    /// Smoothing spreads a single bright column's slope in a way not reduced to a formula here;
    /// these are the rows Apple writes, smoothness `1` and above being the same.
    func testSmoothingAColumnGivesTheseRows() {
        let impulse = texture(16, 4) { x, _ in x == 8 ? .white : .black }
        func row(_ changes: [Int: Pixel]) -> [Pixel] { (0..<16).map { changes[$0] ?? Pixel(127, 127, 255) } }
        let rows: [(CGFloat, [Pixel])] = [
            (0.25, row([7: Pixel(3, 127, 158), 9: Pixel(251, 127, 158)])),
            (0.5, row([6: Pixel(0, 127, 135), 7: Pixel(0, 127, 131), 9: Pixel(254, 127, 131), 10: Pixel(254, 127, 135)])),
            (1, row([4: Pixel(117, 127, 254), 5: Pixel(113, 127, 254), 6: Pixel(109, 127, 253), 7: Pixel(106, 127, 253),
                     9: Pixel(148, 127, 253), 10: Pixel(145, 127, 253), 11: Pixel(141, 127, 254), 12: Pixel(137, 127, 254)])),
            (2, row([4: Pixel(117, 127, 254), 5: Pixel(113, 127, 254), 6: Pixel(109, 127, 253), 7: Pixel(106, 127, 253),
                     9: Pixel(148, 127, 253), 10: Pixel(145, 127, 253), 11: Pixel(141, 127, 254), 12: Pixel(137, 127, 254)])),
        ]
        for (smoothness, wanted) in rows {
            let image = Image(impulse.generatingNormalMap(withSmoothness: smoothness, contrast: 1))
            XCTAssertEqual((0..<16).map { image.texel($0, 2) }, wanted, "smoothness \(smoothness)")
        }
    }
}
