import SpriteKit
import UIKit

// Host app for the SpriteKit parity probes: it records what Apple's real SpriteKit does, so the
// behavior bitzgroup/SpriteKit mirrors on Android is checked against the framework itself rather
// than against documentation. Not part of the Tic-Tac-Toe game.
//
// A UI test picks a scenario with the `-scenario <name>` launch argument and reads the result from
// the `state` label, which is refreshed several times a second.

/// Counts frame-loop callbacks and records every press delivered to it.
final class ProbeScene: SKScene {
    var updates = 0
    var pressLog: [String] = []
    /// When `false`, the forwarding view controller passes presses on up the responder chain.
    var handlesPresses = true

    override func update(_ currentTime: TimeInterval) {
        updates += 1
    }

    private func log(_ phase: String, _ presses: Set<UIPress>) {
        for press in presses {
            pressLog.append("\(phase):\(press.type.probeName)")
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        log("began", presses)
    }

    /// Every touch delivered, as `<phase initial><tapCount>` (`b1`, `m1`, `e2`, ...).
    var touchLog: [String] = []
    /// For each touch delivered: how old its `timestamp` was on delivery, against `systemUptime`.
    var timestampLagsMs: [Int] = []
    var forces: Set<String> = []

    private func log(_ phase: String, _ touches: Set<UITouch>) {
        for touch in touches {
            touchLog.append("\(phase)\(touch.tapCount)")
            timestampLagsMs.append(Int((ProcessInfo.processInfo.systemUptime - touch.timestamp) * 1000))
            forces.insert("\(touch.force)/\(touch.maximumPossibleForce)")
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { log("b", touches) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { log("m", touches) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { log("e", touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { log("c", touches) }

    override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        log("changed", presses)
    }

    /// Every focus update the focus engine reported to the scene, as `<previous>><next>`.
    var focusLog: [String] = []

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        focusLog.append("\(focusName(context.previouslyFocusedItem))>\(focusName(context.nextFocusedItem))")
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        log("ended", presses)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        log("cancelled", presses)
    }
}

func focusName(_ item: UIFocusItem?) -> String {
    guard let item else { return "nil" }
    if let node = item as? SKNode { return node.name ?? "unnamed" }
    if let view = item as? UIView, let id = view.accessibilityIdentifier { return id }
    return String(describing: type(of: item))
}

/// A focusable square of the `focus` scenario: logs the presses delivered to it.
final class FocusProbeNode: SKSpriteNode {
    static var pressLog: [String] = []

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses { Self.pressLog.append("\(name ?? "?"):\(press.type.probeName)") }
    }
}

/// A child node that would take presses if SpriteKit delivered them to nodes below the scene.
final class ProbeChild: SKSpriteNode {
    var pressCount = 0

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        pressCount += presses.count
    }
}

extension UIPress.PressType {
    var probeName: String {
        switch self {
        case .upArrow: "up"
        case .downArrow: "down"
        case .leftArrow: "left"
        case .rightArrow: "right"
        case .select: "select"
        case .menu: "menu"
        case .playPause: "playPause"
        default: "other(\(rawValue))"
        }
    }
}

@main
final class ParityHostAppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = ParityHostSceneDelegate.self
        return configuration
    }
}

final class ParityHostSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = ProbeViewController()
        window?.makeKeyAndVisible()
    }
}

/// An `SKView` that can be made first responder, to see whether SpriteKit then hands presses on.
final class ProbeSKView: SKView {
    var acceptsFirstResponder = false
    override var canBecomeFirstResponder: Bool { acceptsFirstResponder }
}

final class ProbeViewController: UIViewController {
    let skView = ProbeSKView()
    var scene = ProbeScene(size: CGSize(width: 400, height: 400))
    let child = ProbeChild(color: .gray, size: CGSize(width: 400, height: 400))
    let label = UILabel()
    private var timer: Timer?

    private var scenario: String {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-scenario"), index + 1 < arguments.count else { return "" }
        return arguments[index + 1]
    }

    override func loadView() {
        view = skView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        child.position = CGPoint(x: 200, y: 200)
        child.isUserInteractionEnabled = true
        scene.addChild(child)
        label.numberOfLines = 0
        label.textColor = .white
        label.font = .systemFont(ofSize: 18)
        label.accessibilityIdentifier = "state"
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 40),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -40),
            label.topAnchor.constraint(equalTo: view.topAnchor, constant: 80),
        ])

        switch scenario {
        case "transition":
            startTransitionScenario()
        case "mipmaps":
            startMipmapScenario()
        case "presentPaused":
            scene.isPaused = true
            skView.presentScene(scene)
        case "focus":
            startFocusScenario()
        case "touches":
            // Touches go to the scene itself, not the press-probe child covering it.
            child.isUserInteractionEnabled = false
            skView.presentScene(scene)
        case "forwardedPassedOn":
            scene.handlesPresses = false
            skView.presentScene(scene)
        default:
            skView.presentScene(scene)
        }
        if scenario == "pauseScene" { scene.isPaused = true }
        if scenario == "pauseView" { skView.isPaused = true }
        if scenario == "pressesWhilePaused" { scene.isPaused = true }

        if scenario == "viewFirstResponder" {
            skView.acceptsFirstResponder = true
            DispatchQueue.main.async { self.firstResponderResult = self.skView.becomeFirstResponder() }
        }

        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    private var firstResponderResult: Bool?

    // MARK: Focus

    /// Four focusable, interactive 80-point squares on the 400-point scene: `A` top left, `B` top
    /// right, `C` bottom left, `D` bottom right. With `-preferA true`, the view controller prefers `A`
    /// as its focus environment.
    private func startFocusScenario() {
        // One line keeps the state label from covering the squares.
        label.numberOfLines = 1
        child.removeFromParent()
        for (name, x, y) in [("A", 100, 300), ("B", 300, 300), ("C", 100, 100), ("D", 300, 100)] {
            let node = FocusProbeNode(color: .darkGray, size: CGSize(width: 80, height: 80))
            node.name = name
            node.position = CGPoint(x: x, y: y)
            node.focusBehavior = .focusable
            node.isUserInteractionEnabled = true
            scene.addChild(node)
        }
        skView.presentScene(scene)
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if argument("preferA") != nil, let a = scene.childNode(withName: "A") { return [a] }
        return super.preferredFocusEnvironments
    }

    /// The first issue `UIFocusDebugger` finds with focusing [name], or `none`.
    private func focusIssue(_ name: String) -> String {
        guard let node = scene.childNode(withName: name) else { return "" }
        let report = UIFocusDebugger.checkFocusability(for: node).description
        if report.contains("not visible onscreen") { return "notVisibleOnscreen" }
        return report.contains("ISSUE") ? "other" : "none"
    }

    // MARK: Mipmaps

    /// Shows two 100-point sprites of the same 1024-texel stripes (white, black, black, white,
    /// repeated) on black, shrunk below their size: left without mipmaps, right with. The texture
    /// is made from data, or with `-fromImage` from an image.
    private func startMipmapScenario() {
        label.textColor = .clear
        child.removeFromParent()
        scene.backgroundColor = .black
        var bytes: [UInt8] = []
        for _ in 0..<1024 {
            for x in 0..<1024 {
                bytes += x % 4 == 0 || x % 4 == 3 ? [255, 255, 255, 255] : [0, 0, 0, 255]
            }
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 1024), format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
            UIColor.white.setFill()
            for x in 0..<1024 where x % 4 == 0 || x % 4 == 3 { context.fill(CGRect(x: x, y: 0, width: 1, height: 1024)) }
        }
        for (x, mipmaps) in [(100, false), (300, true)] {
            let texture = ProcessInfo.processInfo.arguments.contains("-fromImage")
                ? SKTexture(image: image)
                : SKTexture(data: Data(bytes), size: CGSize(width: 1024, height: 1024))
            texture.usesMipmaps = mipmaps
            let sprite = SKSpriteNode(texture: texture, size: CGSize(width: 100, height: 100))
            sprite.position = CGPoint(x: x, y: 200)
            scene.addChild(sprite)
        }
        skView.presentScene(scene)
    }

    // MARK: Transitions

    /// The incoming scene of the `transition` scenario.
    private var incoming: ProbeScene?
    private var transitionStart: Date?

    /// How far into the transition `-pauseAt` paused the view.
    private var pausedMs: Int?

    private func argument(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-\(name)"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    private func quadrant(_ color: UIColor, _ x: CGFloat, _ y: CGFloat) -> SKSpriteNode {
        let node = SKSpriteNode(color: color, size: CGSize(width: 200, height: 200))
        node.anchorPoint = .zero
        node.position = CGPoint(x: x, y: y)
        return node
    }

    /// Presents an outgoing scene of four colored quadrants (red bottom left, green bottom right,
    /// magenta top left, yellow top right), then after a second transitions to a blue incoming
    /// scene with a cyan 100-point square in its middle. `-transition <name>` picks the effect
    /// (`-direction up|down|left|right` for the sliding ones), `-duration <seconds>` its length
    /// (default 8), and `-pausesIncoming`/`-pausesOutgoing true|false` override the transition's
    /// defaults. `-pauseAt <seconds>` pauses the view that long into the transition, freezing it
    /// on screen, and reports when in `pausedMs`.
    private func startTransitionScenario() {
        // The state stays readable to UI tests without covering the screen they read.
        label.textColor = .clear
        child.removeFromParent()
        scene.backgroundColor = .black
        scene.addChild(quadrant(.red, 0, 0))
        scene.addChild(quadrant(.green, 200, 0))
        scene.addChild(quadrant(.magenta, 0, 200))
        scene.addChild(quadrant(.yellow, 200, 200))
        skView.presentScene(scene)

        let next = ProbeScene(size: scene.size)
        next.backgroundColor = .blue
        let square = SKSpriteNode(color: .cyan, size: CGSize(width: 100, height: 100))
        square.position = CGPoint(x: 200, y: 200)
        next.addChild(square)
        incoming = next

        let duration = argument("duration").flatMap(Double.init) ?? 8
        let direction: SKTransitionDirection
        switch argument("direction") ?? "" {
        case "left": direction = .left
        case "up": direction = .up
        case "down": direction = .down
        default: direction = .right
        }
        let transition: SKTransition
        switch argument("transition") ?? "" {
        case "fade": transition = .fade(withDuration: duration)
        case "fadeWhite": transition = .fade(with: .white, duration: duration)
        case "moveIn": transition = .moveIn(with: direction, duration: duration)
        case "push": transition = .push(with: direction, duration: duration)
        case "reveal": transition = .reveal(with: direction, duration: duration)
        case "flipHorizontal": transition = .flipHorizontal(withDuration: duration)
        case "flipVertical": transition = .flipVertical(withDuration: duration)
        case "doorsOpenHorizontal": transition = .doorsOpenHorizontal(withDuration: duration)
        case "doorsOpenVertical": transition = .doorsOpenVertical(withDuration: duration)
        case "doorsCloseHorizontal": transition = .doorsCloseHorizontal(withDuration: duration)
        case "doorsCloseVertical": transition = .doorsCloseVertical(withDuration: duration)
        case "doorway": transition = .doorway(withDuration: duration)
        default: transition = .crossFade(withDuration: duration)
        }
        if let value = argument("pausesIncoming") { transition.pausesIncomingScene = value == "true" }
        if let value = argument("pausesOutgoing") { transition.pausesOutgoingScene = value == "true" }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            self.transitionStart = Date()
            self.skView.presentScene(next, transition: transition)
            if let pauseAt = self.argument("pauseAt").flatMap(Double.init) {
                DispatchQueue.main.asyncAfter(deadline: .now() + pauseAt) {
                    self.skView.isPaused = true
                    self.pausedMs = self.transitionStart.map { Int(Date().timeIntervalSince($0) * 1000) }
                }
            }
        }
    }

    /// Forwarding scenarios hand every press to the scene, the way a tvOS game's view controller
    /// has to (SpriteKit itself never delivers presses to a scene). A press the scene doesn't
    /// handle (`handlesPresses == false`) continues up the responder chain via `super`.
    private var forwardsPresses: Bool { scenario.hasPrefix("forwarded") }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if forwardsPresses { scene.pressesBegan(presses, with: event) }
        if !forwardsPresses || !scene.handlesPresses { super.pressesBegan(presses, with: event) }
    }

    override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if forwardsPresses { scene.pressesChanged(presses, with: event) }
        if !forwardsPresses || !scene.handlesPresses { super.pressesChanged(presses, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if forwardsPresses { scene.pressesEnded(presses, with: event) }
        if !forwardsPresses || !scene.handlesPresses { super.pressesEnded(presses, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if forwardsPresses { scene.pressesCancelled(presses, with: event) }
        if !forwardsPresses || !scene.handlesPresses { super.pressesCancelled(presses, with: event) }
    }

    private func refresh() {
        label.text = [
            "scenePaused=\(scene.isPaused)",
            "viewPaused=\(skView.isPaused)",
            "updates=\(scene.updates)",
            "presses=\(scene.pressLog.joined(separator: ","))",
            "childPresses=\(child.pressCount)",
            "becameFirstResponder=\(firstResponderResult.map(String.init) ?? "n/a")",
            "touches=\(scene.touchLog.joined(separator: ","))",
            "maxTimestampLagMs=\(scene.timestampLagsMs.max() ?? -1)",
            "minTimestampLagMs=\(scene.timestampLagsMs.min() ?? -1)",
            "forces=\(scene.forces.sorted().joined(separator: ","))",
            "incomingUpdates=\(incoming?.updates ?? -1)",
            "incomingPaused=\(incoming.map { String($0.isPaused) } ?? "n/a")",
            "presented=\(skView.scene === incoming ? "incoming" : "outgoing")",
            "transitionElapsedMs=\(transitionStart.map { Int(Date().timeIntervalSince($0) * 1000) } ?? -1)",
            "pausedMs=\(pausedMs ?? -1)",
            "focused=\(focusName(view.window?.windowScene?.focusSystem?.focusedItem))",
            "focusLog=\(scene.focusLog.joined(separator: ","))",
            "focusPresses=\(FocusProbeNode.pressLog.joined(separator: ","))",
            "focusIssueB=\(focusIssue("B"))",
            "focusItems=\((skView.focusItemContainer?.focusItems(in: skView.bounds) ?? []).map { focusName($0) }.joined(separator: ","))",
        ].joined(separator: " ")
    }
}
