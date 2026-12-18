// 改动记录：2026-12-18 新建水果节点（圆形底+emoji、抛物线运动、切两半）
import SpriteKit

/// 一个抛射物：圆形底 + emoji 标签。运动由 GameScene 每帧积分（不用物理引擎，手感可控）。
final class FruitNode: SKNode {
    let kind: FruitKind
    let radius: CGFloat
    var velocity: CGVector
    var angularVelocity: CGFloat
    private(set) var isSliced = false
    /// 是否已经升到过屏幕内（漏接判定只算真正进过场的）
    var hasEnteredScreen = false

    init(kind: FruitKind, radius: CGFloat, velocity: CGVector) {
        self.kind = kind
        self.radius = radius
        self.velocity = velocity
        self.angularVelocity = CGFloat.random(in: -2.2...2.2)
        super.init()
        addChild(Self.makeVisual(kind: kind, radius: radius))
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private static func makeVisual(kind: FruitKind, radius: CGFloat) -> SKNode {
        let container = SKNode()
        let disc = SKShapeNode(circleOfRadius: radius)
        disc.fillColor = kind.discColor
        disc.strokeColor = SKColor(white: 1, alpha: 0.35)
        disc.lineWidth = 3
        container.addChild(disc)

        // 左上高光，营造圆润感
        let gloss = SKShapeNode(ellipseOf: CGSize(width: radius * 0.9, height: radius * 0.45))
        gloss.fillColor = SKColor(white: 1, alpha: 0.28)
        gloss.strokeColor = .clear
        gloss.position = CGPoint(x: -radius * 0.32, y: radius * 0.45)
        gloss.zRotation = -0.6
        container.addChild(gloss)

        let label = SKLabelNode(text: kind.emoji)
        label.fontSize = radius * 1.45
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = CGPoint(x: 0, y: -radius * 0.06)
        container.addChild(label)
        return container
    }

    /// 切成两半：用 SKCropNode 分别遮住左/右半，沿刀光方向的法线飞开并旋转淡出。
    /// - Parameter bladeAngle: 刀光方向角（弧度），两半沿其垂线分离。
    func makeHalves(bladeAngle: CGFloat) -> [SKNode] {
        isSliced = true
        let halves: [SKNode] = [-1, 1].map { side in
            let crop = SKCropNode()
            crop.addChild(Self.makeVisual(kind: kind, radius: radius))
            let mask = SKShapeNode(rectOf: CGSize(width: radius, height: radius * 2.2))
            mask.fillColor = .white
            mask.strokeColor = .clear
            // side=-1 保留左半，side=1 保留右半
            mask.position = CGPoint(x: CGFloat(side) * radius / 2, y: 0)
            crop.maskNode = mask
            crop.position = position
            crop.zRotation = zRotation
            crop.zPosition = zPosition
            return crop
        }
        // 给两半打上初速（存进 userData，GameScene 统一积分）
        let normal = CGVector(dx: -sin(bladeAngle), dy: cos(bladeAngle))
        for (index, half) in halves.enumerated() {
            let side: CGFloat = index == 0 ? -1 : 1
            let v = CGVector(
                dx: velocity.dx + normal.dx * 260 * side,
                dy: velocity.dy + normal.dy * 260 * side + 60
            )
            half.userData = NSMutableDictionary(dictionary: [
                "vx": v.dx, "vy": v.dy,
                "spin": angularVelocity + side * 3.5,
                "age": 0.0,
            ])
        }
        return halves
    }
}
