import XCTest

/// Records what Apple's `SKTransition`s draw and how `pausesIncomingScene`/`pausesOutgoingScene`
/// behave, which bitzgroup/SpriteKit mirrors. The host's `transition` scenario goes from four
/// colored quadrants (red bottom left, green bottom right, magenta top left, yellow top right) to a
/// blue scene with a cyan square in the middle; the tests read the screen's pixels part-way through,
/// either while it runs or frozen by pausing the view.
final class SKTransitionParityUITests: XCTestCase {
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "transition"] + arguments
        app.launch()
        return app
    }

    private func state(_ app: XCUIApplication) -> String {
        let label = app.staticTexts["state"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        return label.label
    }

    private func value(_ key: String, in state: String) -> String? {
        state.split(separator: " ").first { $0.hasPrefix("\(key)=") }.map { String($0.dropFirst(key.count + 1)) }
    }

    private func elapsedMs(_ app: XCUIApplication) -> Int {
        value("transitionElapsedMs", in: state(app)).flatMap(Int.init) ?? -1
    }

    private func waitForElapsed(_ app: XCUIApplication, _ ms: Int) {
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            if elapsedMs(app) >= ms { return }
            usleep(50_000)
        }
        XCTFail("transition never reached \(ms) ms")
    }

    /// The screen's colors, each pixel reduced to one letter: R, G, B, M (magenta), Y, C (cyan),
    /// K (black), or ? for anything in between.
    private struct Screen {
        let width: Int
        let height: Int
        let data: [UInt8]

        init(_ image: CGImage) {
            width = image.width
            height = image.height
            var data = [UInt8](repeating: 0, count: width * height * 4)
            let context = CGContext(
                data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            self.data = data
        }

        /// The color at a point given as fractions of the screen, measured from the bottom left.
        func color(_ fx: Double, _ fy: Double) -> Character {
            let x = min(width - 1, Int(fx * Double(width)))
            let row = min(height - 1, Int((1 - fy) * Double(height)))
            let i = (row * width + x) * 4
            func level(_ v: UInt8) -> Int? { v > 170 ? 1 : (v < 80 ? 0 : nil) }
            guard let r = level(data[i]), let g = level(data[i + 1]), let b = level(data[i + 2]) else { return "?" }
            switch (r, g, b) {
            case (1, 0, 0): return "R"
            case (0, 1, 0): return "G"
            case (0, 0, 1): return "B"
            case (1, 0, 1): return "M"
            case (1, 1, 0): return "Y"
            case (0, 1, 1): return "C"
            case (0, 0, 0): return "K"
            default: return "?"
            }
        }

        /// The color at a point given as fractions of the screen, measured from the bottom left,
        /// as fractions of full intensity.
        func rgb(_ fx: Double, _ fy: Double) -> (r: Double, g: Double, b: Double) {
            let x = min(width - 1, Int(fx * Double(width)))
            let row = min(height - 1, Int((1 - fy) * Double(height)))
            let i = (row * width + x) * 4
            return (Double(data[i]) / 255, Double(data[i + 1]) / 255, Double(data[i + 2]) / 255)
        }

        /// Where along a line (a row from the left, a column from the bottom) something other than
        /// black first and last shows, as `-1...1` across the screen; `nil` if nothing does.
        func lit(horizontal: Bool, at fixed: Double) -> (first: Double, last: Double)? {
            var first: Double?
            var last: Double?
            for step in 0..<1000 {
                let f = (Double(step) + 0.5) / 1000
                let (r, g, b) = horizontal ? rgb(f, fixed) : rgb(fixed, f)
                if max(r, g, b) > 0.25 {
                    first = first ?? f
                    last = f
                }
            }
            guard let first, let last else { return nil }
            return (2 * first - 1, 2 * last - 1)
        }

        /// How far from the start of a line (left end of a row, bottom of a column) the color
        /// first stops being `from`, as a fraction of the screen.
        func edge(horizontal: Bool, at fixed: Double, from: Character) -> Double {
            for step in 0..<1000 {
                let f = (Double(step) + 0.5) / 1000
                if (horizontal ? color(f, fixed) : color(fixed, f)) != from { return f }
            }
            return 1
        }
    }

    /// Apple's door timing: `3t² − 2t³`.
    private func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }

    /// Screenshots [app] at about [fraction] of a [duration]-second transition, returning the
    /// screen and the range of transition progress the screenshot was taken within.
    private func capture(_ app: XCUIApplication, at fraction: Double, of duration: Double) -> (Screen, ClosedRange<Double>) {
        waitForElapsed(app, Int(fraction * duration * 1000))
        let before = Double(elapsedMs(app)) / 1000 / duration
        let screen = Screen(XCUIScreen.main.screenshot().image.cgImage!)
        let after = Double(elapsedMs(app)) / 1000 / duration
        return (screen, before...after)
    }

    /// Asserts [observed] lies within what [model] gives over [progress], give or take [slack].
    private func assertWithin(
        _ observed: Double, _ model: (Double) -> Double, over progress: ClosedRange<Double>, slack: Double = 0.01,
        _ message: String, line: UInt = #line
    ) {
        let a = model(progress.lowerBound)
        let b = model(progress.upperBound)
        XCTAssertGreaterThanOrEqual(observed, min(a, b) - slack, message, line: line)
        XCTAssertLessThanOrEqual(observed, max(a, b) + slack, message, line: line)
    }

    private let duration = 20.0

    /// Launches a [duration]-second transition with [arguments], pauses the view [fraction] of
    /// the way through, and returns the frozen screen with the progress it was paused at. The
    /// frame on screen can be a few frames older than that, so the transition is long.
    private func frozen(_ arguments: [String], at fraction: Double, of duration: Double = 20) -> (Screen, Double) {
        let app = launch(arguments + ["-duration", "\(duration)", "-pauseAt", "\(fraction * duration)"])
        defer { app.terminate() }
        let deadline = Date().addingTimeInterval(60)
        var pausedMs = -1
        while pausedMs < 0 && Date() < deadline {
            pausedMs = value("pausedMs", in: state(app)).flatMap(Int.init) ?? -1
            if pausedMs < 0 { usleep(100_000) }
        }
        XCTAssertGreaterThanOrEqual(pausedMs, 0, "the view never paused")
        return (Screen(XCUIScreen.main.screenshot().image.cgImage!), Double(pausedMs) / 1000 / duration)
    }

    func testPausingTheViewHoldsTheTransitionWhereItIs() {
        let app = launch(["-transition", "crossFade", "-duration", "8", "-pauseAt", "2"])
        defer { app.terminate() }
        let deadline = Date().addingTimeInterval(30)
        while value("pausedMs", in: state(app)) == "-1" && Date() < deadline { usleep(100_000) }
        let before = Screen(XCUIScreen.main.screenshot().image.cgImage!).rgb(0.25, 0.25)
        sleep(3)
        let after = Screen(XCUIScreen.main.screenshot().image.cgImage!).rgb(0.25, 0.25)
        XCTAssertEqual(after.r, before.r, accuracy: 0.01)
        XCTAssertEqual(after.b, before.b, accuracy: 0.01)
        XCTAssertGreaterThan(before.r, 0.2, "still part-way through")
    }

    func testCrossFadeDrawsTheIncomingSceneOverTheOutgoingOneFadedOutOverBlack() {
        for fraction in [0.25, 0.5, 0.75] {
            let (screen, t) = frozen(["-transition", "crossFade"], at: fraction)
            let e = ease(t)
            // The outgoing scene at 1 − e over black, then the incoming one at e over that.
            let red = screen.rgb(0.25, 0.25)
            XCTAssertEqual(red.r, (1 - e) * (1 - e), accuracy: 0.03, "outgoing red at \(t)")
            XCTAssertEqual(red.b, e, accuracy: 0.03, "incoming blue at \(t)")
            XCTAssertEqual(screen.rgb(0.45, 0.45).g, e, accuracy: 0.03, "incoming cyan at \(t)")
        }
    }

    func testFadeGoesThroughItsColorWithTheEasing() {
        var (screen, t) = frozen(["-transition", "fade"], at: 0.25)
        XCTAssertEqual(screen.rgb(0.25, 0.25).r, 1 - 2 * ease(t), accuracy: 0.03, "outgoing red at \(t)")
        XCTAssertEqual(screen.rgb(0.25, 0.25).b, 0, accuracy: 0.03)
        (screen, t) = frozen(["-transition", "fade"], at: 0.75)
        XCTAssertEqual(screen.rgb(0.25, 0.25).b, 2 * ease(t) - 1, accuracy: 0.03, "incoming blue at \(t)")
        XCTAssertEqual(screen.rgb(0.25, 0.25).r, 0, accuracy: 0.03)

        (screen, t) = frozen(["-transition", "fadeWhite"], at: 0.25)
        let red = screen.rgb(0.25, 0.25)
        XCTAssertEqual(red.r, 1, accuracy: 0.03)
        XCTAssertEqual(red.g, 2 * ease(t), accuracy: 0.03, "white mixed in at \(t)")
        (screen, t) = frozen(["-transition", "fadeWhite"], at: 0.75)
        let blue = screen.rgb(0.25, 0.25)
        XCTAssertEqual(blue.b, 1, accuracy: 0.03)
        XCTAssertEqual(blue.r, 2 - 2 * ease(t), accuracy: 0.03, "white mixed out at \(t)")
    }

    /// Where along a line the incoming (blue) scene first and last shows, as fractions of the screen.
    private func blue(_ screen: Screen, horizontal: Bool, at fixed: Double) -> (Double, Double) {
        var first = 1.0
        var last = 0.0
        for step in 0..<1000 {
            let f = (Double(step) + 0.5) / 1000
            if (horizontal ? screen.color(f, fixed) : screen.color(fixed, f)) == "B" {
                first = min(first, f)
                last = f
            }
        }
        return (first, last)
    }

    func testMoveInBringsTheIncomingSceneInFromTheDirectionOverTheStillOutgoingOne() {
        for fraction in [0.3, 0.7] {
            var (screen, t) = frozen(["-transition", "moveIn", "-direction", "right"], at: fraction)
            // From the right edge, moving left.
            XCTAssertEqual(blue(screen, horizontal: true, at: 0.25).0, 1 - ease(t), accuracy: 0.01, "moveIn right at \(t)")
            XCTAssertEqual(screen.color(0.02, 0.25), "R", "the outgoing scene stays put")
            (screen, t) = frozen(["-transition", "moveIn", "-direction", "up"], at: fraction)
            // From the top edge, moving down.
            XCTAssertEqual(blue(screen, horizontal: false, at: 0.25).0, 1 - ease(t), accuracy: 0.01, "moveIn up at \(t)")
            XCTAssertEqual(screen.color(0.25, 0.02), "R", "the outgoing scene stays put")
        }
    }

    func testPushAndRevealMoveTheOutgoingSceneTowardsTheDirection() {
        for fraction in [0.3, 0.7] {
            var (screen, t) = frozen(["-transition", "push", "-direction", "up"], at: fraction)
            // The incoming scene comes up from the bottom, pushing the outgoing one up.
            XCTAssertEqual(blue(screen, horizontal: false, at: 0.25).1, ease(t), accuracy: 0.01, "push up at \(t)")
            XCTAssertEqual(screen.edge(horizontal: false, at: 0.25, from: "B"), ease(t), accuracy: 0.01)
            (screen, t) = frozen(["-transition", "reveal", "-direction", "left"], at: fraction)
            // The outgoing scene slides off to the left over the still incoming one.
            XCTAssertEqual(blue(screen, horizontal: true, at: 0.25).0, 1 - ease(t), accuracy: 0.01, "reveal left at \(t)")
        }
    }

    /// A flip, as fitted to the recorded frames on iPhone and Apple TV (most within 0.02 of the
    /// recorded edges): the scene, as the square `-1...1` of the screen's normalized coordinates,
    /// turns by π · ease(t) about the screen's middle line, pushed back by 0.8 of the sine of the
    /// angle, seen from 3 in front; the incoming scene is on the back. Returns a corner's place.
    private func flipped(_ x: Double, _ y: Double, t: Double, horizontal: Bool) -> (Double, Double) {
        let theta = Double.pi * ease(t)
        let angle = theta < .pi / 2 ? theta : theta - .pi
        let z: Double
        var point = (x, y)
        if horizontal {
            point.1 = y * cos(angle)
            z = y * sin(angle) - 0.8 * abs(sin(angle))
        } else {
            point.0 = x * cos(angle)
            z = -x * sin(angle) - 0.8 * abs(sin(angle))
        }
        let k = 3 / (3 - z)
        return (point.0 * k, point.1 * k)
    }

    func testFlipsTurnTheScenesOverInPerspective() {
        for fraction in [0.25, 0.4, 0.6, 0.75] {
            var (screen, t) = frozen(["-transition", "flipHorizontal"], at: fraction)
            // The edge farther away, and how wide it is.
            let far = t < 0.5 ? -1.0 : 1.0
            let (_, y) = flipped(1, far, t: t, horizontal: true)
            let column = screen.lit(horizontal: false, at: 0.5)!
            XCTAssertEqual(far < 0 ? column.first : column.last, y, accuracy: 0.03, "flipHorizontal far edge at \(t)")
            let row = screen.lit(horizontal: true, at: (y + 1) / 2 - far * 0.01)!
            XCTAssertEqual(row.last, flipped(1, far, t: t, horizontal: true).0, accuracy: 0.03, "far edge width at \(t)")
            XCTAssertEqual(screen.color(t < 0.5 ? 0.6 : 0.5, t < 0.5 ? 0.55 : 0.5), t < 0.5 ? "Y" : "C", "which scene shows at \(t)")

            (screen, t) = frozen(["-transition", "flipVertical"], at: fraction)
            let farX = t < 0.5 ? 1.0 : -1.0
            let (x, top) = flipped(farX, 1, t: t, horizontal: false)
            let line = screen.lit(horizontal: true, at: 0.5)!
            XCTAssertEqual(farX > 0 ? line.last : line.first, x, accuracy: 0.03, "flipVertical far edge at \(t)")
            // Measured at the bottom, clear of the status bar: the edge is as tall below as above.
            let edge = screen.lit(horizontal: false, at: (x + 1) / 2 - farX * 0.01)!
            XCTAssertEqual(-edge.first, top, accuracy: 0.03, "far edge height at \(t)")
        }
    }

    /// Doorway's doors, as fitted to the recorded frames on iPhone and Apple TV: each half of the
    /// outgoing scene swings away about its outer edge by 0.75π · t (linear, unlike the doors
    /// effects' easing), in perspective seen from 4 in front of the screen's normalized `-1...1`,
    /// and darkens to min(1, 0.67 + 0.59 cos angle) of its colors.
    func testDoorwaySwingsTheDoorsAwayInPerspectiveAndDarkensThem() {
        for fraction in [0.25, 0.5, 0.7] {
            let (screen, t) = frozen(["-transition", "doorway"], at: fraction)
            let angle = 0.75 * Double.pi * t
            // The left door's inner edge, half the screen's width (1) from its hinge.
            let inner = (-1 + cos(angle)) * 4 / (4 + sin(angle))
            var edge = 1.0
            for step in 0..<1000 {
                let f = (Double(step) + 0.5) / 1000
                let (r, g, b) = screen.rgb(f, 0.25)
                if !(r > 0.25 && g < 0.25 && b < 0.25) {
                    edge = f
                    break
                }
            }
            XCTAssertEqual(edge * 2 - 1, inner, accuracy: 0.03, "door edge at \(t)")
            let brightness = min(1, 0.67 + 0.59 * cos(angle))
            XCTAssertEqual(screen.rgb(0.002, 0.25).r, brightness, accuracy: 0.03, "door brightness at \(t)")
            XCTAssertEqual(screen.rgb(0.998, 0.25).g, brightness, accuracy: 0.03, "right door brightness at \(t)")
        }
    }

    func testDoorsOpenSplitTheOutgoingSceneAndSlideEachHalfOutWithoutScaling() {
        for fraction in [0.3, 0.7] {
            let (screen, t) = frozen(["-transition", "doorsOpenHorizontal"], at: fraction)
            let progress = t...t
            // The left half's right edge, over the stationary incoming scene.
            let edge = screen.edge(horizontal: true, at: 0.25, from: "R")
            assertWithin(edge, { 0.5 - 0.5 * self.ease($0) }, over: progress, "left door at \(progress)")
            // The doors aren't scaled: the quadrant boundary stays at mid-height.
            XCTAssertEqual(screen.color(0.05, 0.49), "R")
            XCTAssertEqual(screen.color(0.05, 0.51), "M")
            // The incoming scene doesn't move: its cyan square stays at the middle.
            XCTAssertEqual(screen.edge(horizontal: false, at: 0.5, from: "B"), 0.375, accuracy: 0.01)
        }

        let vertical = launch(["-transition", "doorsOpenVertical", "-duration", "\(duration)"])
        let (screen, progress) = capture(vertical, at: 0.5, of: duration)
        let edge = screen.edge(horizontal: false, at: 0.25, from: "R")
        assertWithin(edge, { 0.5 - 0.5 * self.ease($0) }, over: progress, "bottom door at \(progress)")
        vertical.terminate()
    }

    func testDoorsCloseSlideTheIncomingScenesHalvesInFromTheEdges() {
        let horizontal = launch(["-transition", "doorsCloseHorizontal", "-duration", "\(duration)"])
        var (screen, progress) = capture(horizontal, at: 0.5, of: duration)
        // The incoming scene's left half, from the left edge to where the outgoing scene shows.
        assertWithin(screen.edge(horizontal: true, at: 0.25, from: "B"), { 0.5 * self.ease($0) }, over: progress, "left door at \(progress)")
        horizontal.terminate()

        let vertical = launch(["-transition", "doorsCloseVertical", "-duration", "\(duration)"])
        for fraction in [0.3, 0.7] {
            (screen, progress) = capture(vertical, at: fraction, of: duration)
            let edge = screen.edge(horizontal: false, at: 0.25, from: "B")
            assertWithin(edge, { 0.5 * self.ease($0) }, over: progress, "bottom door at \(progress)")
            // The panel is moved, not squashed: the cyan square's lower half stays 0.125 tall,
            // ending at the panel's edge.
            let cyanStart = screen.edge(horizontal: false, at: 0.5, from: "B")
            if cyanStart < edge - 0.01 {
                XCTAssertEqual(edge - cyanStart, 0.125, accuracy: 0.01)
            }
        }
        vertical.terminate()
    }

    /// The incoming scene of a doorway transition comes forward from about 0.42 of its size, as
    /// `1 / (1 + distance)` with the distance eased like the doors. A fit to the recorded sizes
    /// (within 0.03 of each), not Apple's exact formula.
    func testDoorwayBringsTheIncomingSceneForwardOverBlack() {
        let app = launch(["-transition", "doorway", "-duration", "\(duration)"])
        let scale: (Double) -> Double = { 1 / (1 + (1 / 0.42 - 1) * (1 - self.ease($0))) }
        for fraction in [0.3, 0.5, 0.8] {
            let (screen, progress) = capture(app, at: fraction, of: duration)
            let bottom = screen.edge(horizontal: false, at: 0.5, from: "K")
            assertWithin(1 - 2 * bottom, scale, over: progress, slack: 0.03, "incoming scale at \(progress)")
        }
        app.terminate()
    }

    private func counts(_ state: String) -> (outgoing: Int, incoming: Int) {
        (Int(value("updates", in: state) ?? "") ?? -1, Int(value("incomingUpdates", in: state) ?? "") ?? -1)
    }

    func testByDefaultBothScenesArePausedUntilTheTransitionEnds() {
        // Reading the state takes a while, so the transition is long enough to check it while running.
        let app = launch(["-transition", "crossFade", "-duration", "12"])
        waitForElapsed(app, 500)
        let early = state(app)
        sleep(1)
        let later = state(app)
        XCTAssertLessThan(Int(value("transitionElapsedMs", in: later) ?? "") ?? .max, 12000)
        XCTAssertEqual(value("scenePaused", in: later), "true")
        XCTAssertEqual(value("incomingPaused", in: later), "true")
        XCTAssertEqual(counts(later).outgoing, counts(early).outgoing, "the outgoing scene gets no update(_:)")
        // Apple gives the incoming scene one update before pausing it.
        XCTAssertLessThanOrEqual(counts(later).incoming, 1)

        waitForElapsed(app, 13000)
        let after = state(app)
        XCTAssertEqual(value("presented", in: after), "incoming")
        XCTAssertEqual(value("scenePaused", in: after), "false")
        XCTAssertEqual(value("incomingPaused", in: after), "false")
        sleep(1)
        XCTAssertGreaterThan(counts(state(app)).incoming, counts(after).incoming)
        XCTAssertEqual(counts(state(app)).outgoing, counts(after).outgoing, "a replaced scene stops running")
        app.terminate()
    }

    func testScenesTheTransitionDoesntPauseKeepRunning() {
        let app = launch(["-transition", "crossFade", "-duration", "12", "-pausesIncoming", "false", "-pausesOutgoing", "false"])
        waitForElapsed(app, 500)
        let early = state(app)
        sleep(1)
        let later = state(app)
        XCTAssertLessThan(Int(value("transitionElapsedMs", in: later) ?? "") ?? .max, 12000)
        XCTAssertEqual(value("scenePaused", in: later), "false")
        XCTAssertEqual(value("incomingPaused", in: later), "false")
        XCTAssertGreaterThan(counts(later).outgoing, counts(early).outgoing)
        XCTAssertGreaterThan(counts(later).incoming, counts(early).incoming)
        app.terminate()
    }
}
