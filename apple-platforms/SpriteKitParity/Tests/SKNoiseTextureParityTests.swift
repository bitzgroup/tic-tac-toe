import SpriteKit
import XCTest

/// Records the structure of `SKTexture(noiseWithSmoothness:size:grayscale:)` and
/// `SKTexture(vectorNoiseWithSmoothness:size:)`, which bitzgroup/SpriteKit mirrors with its own
/// noise (PARITY_GAP_PLAN.md T3). Apple's pixels are the same every time, on iOS and tvOS alike,
/// but its noise isn't documented, so only its structure is recorded: the size, the channels, the
/// range of values and how far apart pixels stay alike for a given smoothness.
final class SKNoiseTextureParityTests: XCTestCase {
    /// The texture's bytes as its `CGImage` holds them: premultiplied RGBA, the top row first.
    private func bytes(_ texture: SKTexture) -> [UInt8] {
        [UInt8](texture.cgImage().dataProvider!.data! as Data)
    }

    private func gray(_ smoothness: CGFloat, _ size: Int) -> [Double] {
        let b = bytes(SKTexture(noiseWithSmoothness: smoothness, size: CGSize(width: size, height: size), grayscale: true))
        return (0..<(size * size)).map { Double(b[$0 * 4]) }
    }

    private func deviation(_ values: [Double]) -> Double {
        let mean = values.reduce(0, +) / Double(values.count)
        return (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)).squareRoot()
    }

    /// The correlation of each pixel with the one [lag] to its right.
    private func correlation(_ values: [Double], _ size: Int, _ lag: Int) -> Double {
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)
        var covariance = 0.0
        var count = 0
        for y in 0..<size {
            for x in 0..<(size - lag) {
                covariance += (values[y * size + x] - mean) * (values[y * size + x + lag] - mean)
                count += 1
            }
        }
        return covariance / Double(count) / variance
    }

    func testTheSizeIsRoundedToWholePixels() {
        let texture = SKTexture(noiseWithSmoothness: 0.5, size: CGSize(width: 10.6, height: 7.2), grayscale: true)
        XCTAssertEqual(texture.size(), CGSize(width: 11, height: 7))
        XCTAssertEqual(texture.cgImage().width, 11)
        XCTAssertEqual(SKTexture(vectorNoiseWithSmoothness: 0.5, size: CGSize(width: 3, height: 5)).size(), CGSize(width: 3, height: 5))
        XCTAssertEqual(texture.filteringMode, .linear)
    }

    func testTheSameArgumentsGiveTheSamePixels() {
        let size = CGSize(width: 64, height: 64)
        XCTAssertEqual(bytes(SKTexture(noiseWithSmoothness: 0.5, size: size, grayscale: true)), bytes(SKTexture(noiseWithSmoothness: 0.5, size: size, grayscale: true)))
        XCTAssertEqual(bytes(SKTexture(noiseWithSmoothness: 0.5, size: size, grayscale: false)), bytes(SKTexture(noiseWithSmoothness: 0.5, size: size, grayscale: false)))
        XCTAssertEqual(bytes(SKTexture(vectorNoiseWithSmoothness: 0.5, size: size)), bytes(SKTexture(vectorNoiseWithSmoothness: 0.5, size: size)))
    }

    /// Grayscale noise has the same value in every channel, alpha included. Color and vector
    /// noise look like four independent channels of noise with red, green and blue each capped
    /// at alpha: alpha is never less than any of them, and equals the largest in about three
    /// pixels out of four, where at least one of three independent channels reaches it.
    func testTheChannels() {
        let size = CGSize(width: 64, height: 64)
        let grayBytes = bytes(SKTexture(noiseWithSmoothness: 0.5, size: size, grayscale: true))
        for i in 0..<(64 * 64) {
            let pixel = grayBytes[(i * 4)..<(i * 4 + 4)]
            XCTAssertTrue(pixel.allSatisfy { $0 == pixel.first })
        }
        for texture in [SKTexture(noiseWithSmoothness: 0, size: size, grayscale: false), SKTexture(vectorNoiseWithSmoothness: 0, size: size)] {
            let b = bytes(texture)
            var colored = false
            var capped = 0
            for i in 0..<(64 * 64) {
                let pixel = Array(b[(i * 4)..<(i * 4 + 4)])
                let largest = pixel[0..<3].max()!
                XCTAssertGreaterThanOrEqual(pixel[3], largest)
                if pixel[3] == largest { capped += 1 }
                if pixel[0] != pixel[1] { colored = true }
            }
            XCTAssertTrue(colored)
            XCTAssertTrue((0.6...0.95).contains(Double(capped) / Double(64 * 64)), "\(capped)")
        }
    }

    func testValuesSpan14To240() {
        for smoothness in [CGFloat(-1), 0, 0.25] {
            let values = gray(smoothness, 128)
            XCTAssertEqual(values.min(), 14, "smoothness \(smoothness)")
            XCTAssertEqual(values.max(), 240, "smoothness \(smoothness)")
        }
        XCTAssertTrue(gray(0.5, 128).allSatisfy { (14...240).contains($0) })
        XCTAssertTrue(gray(1.5, 64).allSatisfy { (14...240).contains($0) })
    }

    /// Below a smoothness of about −0.2 every pixel is independent; from there, features grow
    /// with the smoothness, and a smoothness of 1.5 leaves a 64-pixel texture nearly flat. It
    /// isn't clamped.
    func testSmoothnessSetsHowFarApartPixelsStayAlike() {
        XCTAssertLessThan(abs(correlation(gray(-1, 128), 128, 1)), 0.1)
        let rough = gray(0, 128)
        XCTAssertTrue((0.3...0.7).contains(correlation(rough, 128, 1)))
        XCTAssertLessThan(correlation(rough, 128, 2), 0.15)
        XCTAssertTrue((0.85...0.97).contains(correlation(gray(0.25, 128), 128, 1)))
        XCTAssertGreaterThan(correlation(gray(0.5, 128), 128, 1), 0.95)
        XCTAssertLessThan(deviation(gray(1.5, 64)), 8)
    }

    /// The features are sized in pixels, not in proportion to the texture.
    func testTheFeaturesAreSizedInPixels() {
        let small = correlation(gray(0.25, 64), 64, 4)
        let large = correlation(gray(0.25, 256), 256, 4)
        XCTAssertLessThan(abs(small - large), 0.15, "\(small) vs \(large)")
    }

    func testVectorNoiseGrowsSmootherWithItsSmoothness() {
        func redCorrelation(_ smoothness: CGFloat) -> Double {
            let b = bytes(SKTexture(vectorNoiseWithSmoothness: smoothness, size: CGSize(width: 128, height: 128)))
            return correlation((0..<(128 * 128)).map { Double(b[$0 * 4]) }, 128, 1)
        }
        XCTAssertLessThan(redCorrelation(0), 0.7)
        XCTAssertGreaterThan(redCorrelation(0.5), 0.95)
    }
}
