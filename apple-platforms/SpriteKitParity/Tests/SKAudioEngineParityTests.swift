import AVFoundation
import SpriteKit
import XCTest

/// Records Apple's scene audio engine and the audio actions around it, which bitzgroup/SpriteKit
/// mirrors: the main mixer's volume, when the engine runs, `stereoPan`/`changeReverb`, and
/// `playSoundFileNamed(_:waitForCompletion:)`'s duration. Levels are measured on the scene's main
/// mixer output while a 440 Hz tone of amplitude 0.5 plays.
final class SKAudioEngineParityTests: SKViewParityTestCase {
    override class var viewSide: CGFloat { 400 }

    private static var toneURL: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("engine-tone.caf")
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

    /// A 0.5-amplitude sine's RMS: what the tone measures at full volume.
    private let fullLevel: Float = 0.5 / sqrt(2)

    private func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// RMS of [scene]'s main mixer output on each channel over [seconds], or `nil` if the engine
    /// produced nothing (it isn't running).
    private func levels(_ seconds: TimeInterval = 0.3, of scene: SKScene? = nil) -> (Float, Float)? {
        let mixer = (scene ?? self.scene).audioEngine.mainMixerNode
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
        pump(seconds)
        mixer.removeTap(onBus: 0)
        return count > 0 ? (sqrt(left / Float(count)), sqrt(right / Float(count))) : nil
    }

    /// An unpositioned tone playing in the scene, and the player behind it.
    private func tone() -> (SKAudioNode, AVAudioPlayerNode) {
        let audio = SKAudioNode(url: Self.toneURL)
        audio.isPositional = false
        scene.addChild(audio)
        pump(0.3)
        return (audio, audio.avAudioNode as! AVAudioPlayerNode)
    }

    private func assertFull(_ level: (Float, Float)?, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(level?.0 ?? -1, fullLevel, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(level?.1 ?? -1, fullLevel, accuracy: 0.01, file: file, line: line)
    }

    // MARK: - The main mixer

    /// The main mixer's `outputVolume` scales everything the scene's audio nodes play, linearly.
    /// Each scene has its own engine, and the volume stays through pausing.
    func testTheMainMixersVolumeScalesTheScenesAudioLinearly() {
        _ = tone()
        let mixer = scene.audioEngine.mainMixerNode
        XCTAssertEqual(mixer.outputVolume, 1)
        for volume: Float in [0, 0.25, 0.5, 0.75] {
            mixer.outputVolume = volume
            pump(0.2)
            XCTAssertEqual(levels()?.0 ?? -1, fullLevel * volume, accuracy: 0.01, "\(volume)")
        }
        mixer.outputVolume = 0.3
        view.isPaused = true
        pump(0.2)
        view.isPaused = false
        pump(0.2)
        XCTAssertEqual(mixer.outputVolume, 0.3)
        XCTAssertFalse(SKScene(size: scene.size).audioEngine === scene.audioEngine)
    }

    // MARK: - When the engine runs

    /// Pausing the view or the scene stops the scene's engine, silencing its audio nodes; resuming
    /// starts it again, even after the app paused the engine itself.
    func testPausingTheViewOrTheSceneStopsTheEngine() {
        _ = tone()
        XCTAssertTrue(scene.audioEngine.isRunning)
        view.isPaused = true
        pump(0.2)
        XCTAssertFalse(scene.audioEngine.isRunning)
        XCTAssertNil(levels())
        view.isPaused = false
        pump(0.2)
        XCTAssertTrue(scene.audioEngine.isRunning)
        assertFull(levels())

        scene.isPaused = true
        pump(0.2)
        XCTAssertFalse(scene.audioEngine.isRunning)
        scene.isPaused = false
        pump(0.2)
        XCTAssertTrue(scene.audioEngine.isRunning)

        scene.audioEngine.pause()
        pump(0.2)
        XCTAssertFalse(scene.audioEngine.isRunning)
        view.isPaused = true
        pump(0.2)
        view.isPaused = false
        pump(0.2)
        XCTAssertTrue(scene.audioEngine.isRunning)
    }

    /// Presenting another scene stops the old scene's engine; presenting it again restarts it.
    func testPresentingAnotherSceneStopsTheOldScenesEngine() {
        _ = tone()
        let old = scene!
        let next = SKScene(size: old.size)
        view.presentScene(next)
        pump(0.3)
        XCTAssertFalse(old.audioEngine.isRunning)
        XCTAssertTrue(next.audioEngine.isRunning)
        view.presentScene(old)
        pump(0.3)
        XCTAssertTrue(old.audioEngine.isRunning)
        assertFull(levels())
    }

    // MARK: - Pan and reverb

    /// `stereoPan` moves the player's `pan` linearly, clamped to −1...1, and `changeReverb` its
    /// `reverbBlend`, clamped to 0...1 — but neither changes what's heard: the player feeds the
    /// engine's 3D environment node, which ignores `pan` and has its reverb off.
    func testStereoPanAndChangeReverbOnlyMoveTheirValues() {
        let (audio, player) = tone()
        XCTAssertEqual(player.pan, 0)
        XCTAssertEqual(player.reverbBlend, 0)
        XCTAssertTrue(scene.audioEngine.outputConnectionPoints(for: player, outputBus: 0).first?.node is AVAudioEnvironmentNode)

        audio.run(.stereoPan(to: -1, duration: 0.5))
        audio.run(.changeReverb(to: 0.8, duration: 0.5))
        pump(0.25)
        XCTAssertEqual(player.pan, -0.5, accuracy: 0.15)
        XCTAssertEqual(player.reverbBlend, 0.4, accuracy: 0.12)
        pump(0.4)
        XCTAssertEqual(player.pan, -1)
        XCTAssertEqual(player.reverbBlend, 0.8, accuracy: 1e-6)
        assertFull(levels())

        audio.run(.stereoPan(by: 0.5, duration: 0))
        audio.run(.changeReverb(by: 0.5, duration: 0))
        pump(0.1)
        XCTAssertEqual(player.pan, -0.5)
        XCTAssertEqual(player.reverbBlend, 1)
        audio.run(.stereoPan(by: 2, duration: 0))
        audio.run(.changeReverb(to: -1, duration: 0))
        pump(0.1)
        XCTAssertEqual(player.pan, 1)
        XCTAssertEqual(player.reverbBlend, 0)
        assertFull(levels())
    }

    // MARK: - playSoundFileNamed

    /// Waiting for completion, the action lasts the clip's length — known as soon as it's made —
    /// and that wait stops while the view is paused. Not waiting, or with a missing file, it lasts
    /// nothing. The sound doesn't go through the scene's engine.
    func testPlaySoundFileNamedWaitingLastsTheClip() {
        XCTAssertEqual(SKAction.playSoundFileNamed("ParityTone.wav", waitForCompletion: true).duration, 0.5, accuracy: 1e-3)
        XCTAssertEqual(SKAction.playSoundFileNamed("ParityTone.wav", waitForCompletion: false).duration, 0)
        XCTAssertEqual(SKAction.playSoundFileNamed("Missing.wav", waitForCompletion: true).duration, 0)

        let node = SKNode()
        scene.addChild(node)
        var start = Date()
        var finished: TimeInterval = -1
        node.run(.playSoundFileNamed("ParityTone.wav", waitForCompletion: true)) { finished = Date().timeIntervalSince(start) }
        let heard = levels(0.3)
        pump(0.5)
        XCTAssertEqual(finished, 0.5, accuracy: 0.1)
        XCTAssertEqual(heard?.0 ?? 0, 0, accuracy: 1e-6, "not through the scene's engine")

        finished = -1
        start = Date()
        node.run(.playSoundFileNamed("ParityTone.wav", waitForCompletion: true)) { finished = Date().timeIntervalSince(start) }
        pump(0.2)
        view.isPaused = true
        pump(0.6)
        XCTAssertEqual(finished, -1)
        view.isPaused = false
        pump(0.6)
        XCTAssertEqual(finished, 1.1, accuracy: 0.15)
    }

    // MARK: - Leaving the scene

    /// Taking a playing node out of the scene silences it, and adding it back plays it again. A
    /// node added while the app has paused the engine misses its autoplay: it stays silent once
    /// the engine starts again.
    func testRemovingANodeSilencesItAndAddingItBackPlaysIt() {
        let (audio, player) = tone()
        audio.removeFromParent()
        pump(0.2)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(levels()?.0 ?? -1, 0, accuracy: 1e-6)
        scene.addChild(audio)
        pump(0.3)
        XCTAssertTrue(player.isPlaying)
        assertFull(levels())

        audio.removeFromParent()
        scene.audioEngine.pause()
        pump(0.1)
        let added = SKAudioNode(url: Self.toneURL)
        added.isPositional = false
        scene.addChild(added)
        pump(0.2)
        try? scene.audioEngine.start()
        pump(0.2)
        XCTAssertFalse((added.avAudioNode as! AVAudioPlayerNode).isPlaying)
        XCTAssertLessThan(levels()?.0 ?? -1, 0.05)
    }
}
