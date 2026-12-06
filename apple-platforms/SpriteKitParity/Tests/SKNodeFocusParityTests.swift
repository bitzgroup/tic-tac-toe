import SpriteKit
import XCTest

/// Records `SKNode.focusBehavior` (PARITY_GAP_PLAN.md I2) and which nodes a presenting `SKView`
/// offers the focus system, on iOS and tvOS alike. See `SKNodeFocusParityUITests` for what the
/// tvOS focus engine then does with them.
final class SKNodeFocusParityTests: XCTestCase {
    func testTheDefaultIsNoneAndOnlyFocusableNodesCanBecomeFocused() {
        let node = SKSpriteNode(color: .red, size: CGSize(width: 50, height: 50))
        XCTAssertEqual(SKNode().focusBehavior, .none)
        XCTAssertEqual(SKScene(size: CGSize(width: 10, height: 10)).focusBehavior, .none)
        XCTAssertEqual(node.focusBehavior, .none)
        XCTAssertFalse(node.canBecomeFocused)
        node.focusBehavior = .occluding
        XCTAssertFalse(node.canBecomeFocused)
        XCTAssertEqual((node.copy() as! SKNode).focusBehavior, .occluding)
        node.focusBehavior = .focusable
        // Whether the node is interactive plays no part here.
        XCTAssertTrue(node.canBecomeFocused)
        XCTAssertFalse(node.isFocused)
        XCTAssertFalse(SKScene(size: CGSize(width: 10, height: 10)).canBecomeFocused)
    }

    func testEachNodesFocusEnvironmentIsItsParentAndTheScenesIsTheView() {
        let scene = SKScene(size: CGSize(width: 400, height: 400))
        let parent = SKNode()
        let child = SKNode()
        scene.addChild(parent)
        parent.addChild(child)
        XCTAssertTrue(child.parentFocusEnvironment === parent)
        XCTAssertTrue(parent.parentFocusEnvironment === scene)
        XCTAssertNil(scene.parentFocusEnvironment)
        XCTAssertTrue(child.preferredFocusEnvironments.first === child)
        let view = SKView(frame: CGRect(x: 0, y: 0, width: 800, height: 800))
        view.presentScene(scene)
        XCTAssertTrue(scene.parentFocusEnvironment === view)
    }

    /// The nodes the view offers the focus system: focusable and occluding ones, only while
    /// interactive, visible and not transparent, whatever is drawn over them.
    func testTheViewOffersInteractiveVisibleFocusableAndOccludingNodes() {
        func offered(_ change: (SKSpriteNode, SKNode) -> Void) -> [String] {
            let scene = SKScene(size: CGSize(width: 400, height: 400))
            let group = SKNode()
            scene.addChild(group)
            let node = SKSpriteNode(color: .red, size: CGSize(width: 80, height: 80))
            node.name = "node"
            node.position = CGPoint(x: 100, y: 100)
            node.focusBehavior = .focusable
            node.isUserInteractionEnabled = true
            group.addChild(node)
            let cover = SKSpriteNode(color: .blue, size: CGSize(width: 120, height: 120))
            cover.name = "cover"
            cover.position = node.position
            cover.zPosition = 1
            cover.focusBehavior = .occluding
            cover.isUserInteractionEnabled = true
            scene.addChild(cover)
            change(node, group)
            let view = SKView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
            view.presentScene(scene)
            return (view.focusItemContainer?.focusItems(in: view.bounds) ?? []).compactMap { ($0 as? SKNode)?.name }.sorted()
        }
        XCTAssertEqual(offered { _, _ in }, ["cover", "node"])
        XCTAssertEqual(offered { node, _ in node.isUserInteractionEnabled = false }, ["cover"])
        XCTAssertEqual(offered { node, _ in node.isHidden = true }, ["cover"])
        XCTAssertEqual(offered { node, _ in node.alpha = 0 }, ["cover"])
        XCTAssertEqual(offered { node, _ in node.focusBehavior = .none }, ["cover"])
        XCTAssertEqual(offered { _, group in group.isHidden = true }, ["cover"])
        XCTAssertEqual(offered { _, group in group.alpha = 0 }, ["cover"])
        XCTAssertEqual(offered { node, _ in node.zPosition = 2 }, ["cover", "node"])
    }
}
