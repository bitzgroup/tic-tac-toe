import XCTest

/// Records whether Apple's `SKTexture.usesMipmaps` averages a texture drawn smaller than its size
/// on screen (PARITY_GAP_PLAN.md T3). The host's `mipmaps` scenario shows the same fine stripes,
/// half of them white, shrunk about half on tvOS and more on iOS: left without mipmaps, right with.
/// With mipmaps the stripes would average out to gray; on the simulators they don't, and both
/// sprites draw the same, whether the texture is made from data or from an image.
final class SKTextureMipmapParityUITests: XCTestCase {
    /// The red channel across the middle of the sprite centered at [fx] of the screen's width.
    private func samples(_ image: CGImage, centeredAt fx: Double) -> [Int] {
        let width = image.width
        let height = image.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        // The sprites are 100 points of a 400-point scene stretched over the screen.
        let row = height / 2
        let center = Int(fx * Double(width))
        let half = width / 16
        return (center - half..<center + half).map { Int(data[(row * width + $0) * 4]) }
    }

    private func assertMipmapsChangeNothing(_ arguments: [String], line: UInt = #line) {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "mipmaps"] + arguments
        app.launch()
        XCTAssertTrue(app.staticTexts["state"].waitForExistence(timeout: 5), line: line)
        sleep(1)
        let image = XCUIScreen.main.screenshot().image.cgImage!
        let plain = samples(image, centeredAt: 0.25)
        let mipmapped = samples(image, centeredAt: 0.75)
        XCTAssertFalse(plain.allSatisfy { abs($0 - 128) <= 12 }, "\(plain)", line: line)
        XCTAssertEqual(mipmapped, plain, line: line)
        app.terminate()
    }

    func testMipmapsChangeNothingOnTheSimulators() {
        assertMipmapsChangeNothing([])
        assertMipmapsChangeNothing(["-fromImage"])
    }
}
