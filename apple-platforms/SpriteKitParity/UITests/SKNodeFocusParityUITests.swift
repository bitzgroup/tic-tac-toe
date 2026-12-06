#if os(tvOS)
import XCTest

/// Records how Apple's focus engine treats focusable nodes on tvOS (PARITY_GAP_PLAN.md I2). On the
/// tvOS 27.2 simulator the nodes register with the focus system, and one the view controller
/// prefers takes focus, but the engine reports every node "not visible onscreen" — although each
/// converts to the right place on screen — so the remote never moves focus between nodes, and the
/// focused node receives no presses. bitzgroup/SpriteKit follows Apple's documentation there
/// instead: see its API_COMPATIBILITY.md.
final class SKNodeFocusParityUITests: XCTestCase {
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "focus"] + arguments
        app.launch()
        sleep(1)
        return app
    }

    private func value(_ key: String, in app: XCUIApplication) -> String {
        let label = app.staticTexts["state"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        usleep(400_000)
        return label.label.split(separator: " ").first { $0.hasPrefix("\(key)=") }.map { String($0.dropFirst(key.count + 1)) } ?? ""
    }

    func testFocusableInteractiveNodesRegisterWithTheFocusSystem() {
        let app = launch()
        XCTAssertEqual(value("focusItems", in: app), "state,A,B,C,D")
        XCTAssertEqual(value("focusIssueB", in: app), "notVisibleOnscreen")
    }

    func testNothingTakesFocusByItself() {
        let app = launch()
        XCTAssertEqual(value("focused", in: app), "nil")
        XCUIRemote.shared.press(.right)
        XCTAssertEqual(value("focused", in: app), "nil")
    }

    func testAPreferredNodeTakesFocusButTheRemoteNeitherMovesItNorReachesIt() {
        let app = launch(["-preferA", "true"])
        XCTAssertEqual(value("focused", in: app), "A")
        XCTAssertEqual(value("focusLog", in: app), "nil>A")
        for button: XCUIRemote.Button in [.right, .down, .left, .up, .select] {
            XCUIRemote.shared.press(button)
        }
        XCTAssertEqual(value("focused", in: app), "A")
        XCTAssertEqual(value("focusPresses", in: app), "")
        XCTAssertEqual(value("presses", in: app), "")
    }
}
#endif
