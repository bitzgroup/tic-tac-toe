import AVFoundation
import SpriteKit
import XCTest

/// Records how Apple's `SKAudioNode` sounds by its position relative to `SKScene.listener`, which
/// bitzgroup/SpriteKit mirrors (PARITY_GAP_PLAN.md U1). Each test plays a 440 Hz tone of amplitude
/// 0.5 from a generated file and measures the scene's audio engine output on each channel.
final class SKAudioPositionalParityTests: XCTestCase {
    private var window: UIWindow!
    private var view: SKView!
    private var scene: SKScene!
    private static var toneURL: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tone.caf")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        let frames: AVAudioFrameCount = 44100 * 2
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            buffer.floatChannelData![0][i] = 0.5 * sin(2 * .pi * 440 * Float(i) / 44100)
        }
        try? FileManager.default.removeItem(at: url)
        let file = try! AVAudioFile(forWriting: url, settings: format.settings)
        try! file.write(from: buffer)
        return url
    }()

    override func setUp() {
        super.setUp()
        view = SKView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        scene = SKScene(size: CGSize(width: 400, height: 400))
        view.presentScene(scene)
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        view = nil
        scene = nil
        super.tearDown()
    }

    private func frames(_ seconds: TimeInterval = 0.3) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// RMS of the main mixer's left and right output over [seconds].
    private func levels(_ seconds: TimeInterval = 0.4) -> (Float, Float) {
        let mixer = scene.audioEngine.mainMixerNode
        var left: Float = 0, right: Float = 0, count = 0
        let lock = NSLock()
        mixer.installTap(onBus: 0, bufferSize: 4096, format: nil) { buffer, _ in
            guard let data = buffer.floatChannelData, buffer.format.channelCount >= 2 else { return }
            lock.lock()
            for i in 0..<Int(buffer.frameLength) {
                left += data[0][i] * data[0][i]
                right += data[1][i] * data[1][i]
            }
            count += Int(buffer.frameLength)
            lock.unlock()
        }
        frames(seconds)
        mixer.removeTap(onBus: 0)
        guard count > 0 else { return (-1, -1) }
        return (sqrt(left / Float(count)), sqrt(right / Float(count)))
    }

    /// Apple's attenuation: the inverse-distance model with a reference distance of 60 points and
    /// a maximum of 400, so `60 / d` with `d` clamped to `60...400`.
    private func expectedGain(_ distance: CGFloat) -> Float {
        Float(60 / min(max(distance, 60), 400))
    }

    /// Plays the tone from [audio] and returns its level on each channel as a fraction of the
    /// level heard right at the listener.
    private func gain(_ audio: SKAudioNode, file: StaticString = #filePath, line: UInt = #line) -> Float {
        frames(0.1)
        let (left, right) = levels()
        XCTAssertEqual(left, right, accuracy: 0.001, "both channels", file: file, line: line)
        return left / fullLevel
    }

    /// A 0.5-amplitude sine's RMS: what the tone measures unattenuated.
    private let fullLevel: Float = 0.5 / sqrt(2)

    private func assertGain(_ audio: SKAudioNode, _ expected: Float, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(gain(audio, file: file, line: line), expected, accuracy: 0.01, file: file, line: line)
    }

    private func playing(at position: CGPoint, in parent: SKNode? = nil) -> SKAudioNode {
        let audio = SKAudioNode(url: Self.toneURL)
        audio.position = position
        (parent ?? scene).addChild(audio)
        frames()
        return audio
    }

    func testDefaults() {
        let audio = SKAudioNode(url: Self.toneURL)
        XCTAssertTrue(audio.isPositional)
        XCTAssertNil(scene.listener)
    }

    /// Without a listener, distances are measured from the scene's origin, whatever its anchor
    /// point; there's no panning.
    func testWithoutAListenerTheSoundFadesWithDistanceFromTheScenesOrigin() {
        let audio = playing(at: CGPoint(x: 30, y: 40))
        assertGain(audio, 1)
        for point in [CGPoint(x: 100, y: 0), CGPoint(x: 0, y: 200), CGPoint(x: 300, y: 200), CGPoint(x: -250, y: 0), CGPoint(x: 1000, y: 0)] {
            audio.position = point
            assertGain(audio, expectedGain(hypot(point.x, point.y)))
        }
        scene.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        audio.position = CGPoint(x: 200, y: 0)
        assertGain(audio, expectedGain(200))
    }

    /// With a listener, from the listener's position in the scene; its rotation changes nothing.
    func testWithAListenerTheSoundFadesWithDistanceFromIt() {
        let holder = SKNode()
        holder.position = CGPoint(x: 100, y: 0)
        holder.setScale(3)
        scene.addChild(holder)
        let listener = SKNode()
        listener.position = CGPoint(x: 20, y: 0) // (160, 0) in the scene
        holder.addChild(listener)
        scene.listener = listener
        let audio = playing(at: CGPoint(x: 160, y: 0))
        assertGain(audio, 1)
        for point in [CGPoint(x: 260, y: 0), CGPoint(x: 160, y: 250), CGPoint(x: 0, y: 0), CGPoint(x: 760, y: 0)] {
            audio.position = point
            assertGain(audio, expectedGain(hypot(point.x - 160, point.y)))
        }
        listener.zRotation = .pi / 2
        assertGain(audio, expectedGain(600))
    }

    /// A listener outside the scene is taken at its own position; clearing it goes back to the
    /// scene's origin.
    func testAListenerOutsideTheSceneIsTakenAtItsOwnPosition() {
        let listener = SKNode()
        listener.position = CGPoint(x: 200, y: 0)
        scene.listener = listener
        let audio = playing(at: CGPoint(x: 0, y: 0))
        assertGain(audio, expectedGain(200))
        scene.listener = nil
        assertGain(audio, 1)
    }

    /// The node's position in the scene counts, through its ancestors' transforms.
    func testTheNodesPositionInTheSceneCounts() {
        let parent = SKNode()
        parent.position = CGPoint(x: 50, y: 0)
        parent.setScale(2)
        scene.addChild(parent)
        let audio = playing(at: CGPoint(x: 50, y: 0), in: parent) // (150, 0) in the scene
        assertGain(audio, expectedGain(150))
    }

    /// `isPositional` changes nothing on the simulators: a node that isn't positional fades too.
    func testIsPositionalChangesNothing() {
        let audio = SKAudioNode(url: Self.toneURL)
        audio.isPositional = false
        audio.position = CGPoint(x: 300, y: 0)
        scene.addChild(audio)
        frames()
        assertGain(audio, expectedGain(300))
        audio.position = CGPoint(x: 120, y: 0)
        assertGain(audio, expectedGain(120))
    }

    /// The node's volume multiplies the attenuation.
    func testVolumeMultipliesTheAttenuation() {
        let audio = playing(at: CGPoint(x: 120, y: 0))
        audio.run(SKAction.changeVolume(to: 0.5, duration: 0))
        assertGain(audio, 0.5 * expectedGain(120))
    }
}
