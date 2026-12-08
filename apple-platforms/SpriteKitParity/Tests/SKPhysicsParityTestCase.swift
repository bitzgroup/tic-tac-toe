import SpriteKit
import XCTest

/// A presented 400×400 scene with zero gravity for the physics probes, plus a helper to make named
/// bodies.
class SKPhysicsParityTestCase: SKViewParityTestCase {
    override class var viewSide: CGFloat { 400 }
    var world: SKPhysicsWorld { scene.physicsWorld }

    override func makeScene(size: CGSize) -> SKScene? {
        let scene = SKScene(size: size)
        scene.physicsWorld.gravity = .zero
        return scene
    }

    /// Adds a node named [name] at [position] carrying [body] to the scene.
    @discardableResult
    func add(_ name: String, _ body: SKPhysicsBody, at position: CGPoint, dynamic: Bool = true) -> SKNode {
        let node = SKNode()
        node.name = name
        node.position = position
        body.isDynamic = dynamic
        node.physicsBody = body
        scene.addChild(node)
        return node
    }

    func name(_ body: SKPhysicsBody?) -> String? { body?.node?.name }
}
