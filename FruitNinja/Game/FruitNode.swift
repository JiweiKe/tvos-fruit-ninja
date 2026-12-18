// 改动记录：2026-12-18 新建水果节点（圆形底+emoji、抛物线运动、切两半）；同日改程序绘制拟真水果纹理、切开露果肉
import SpriteKit

/// 一个抛射物：程序绘制拟真水果纹理。运动由 GameScene 每帧积分（不用物理引擎，手感可控）。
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
        let sprite = SKSpriteNode(texture: FruitArt.wholeTexture(kind: kind, radius: radius),
                                  size: CGSize(width: radius * 2, height: radius * 2))
        // 柔和投影，水果从木背景上浮起来
        let shadow = SKSpriteNode(texture: FruitArt.wholeTexture(kind: kind, radius: radius),
                                  size: CGSize(width: radius * 2, height: radius * 2))
        shadow.color = .black
        shadow.colorBlendFactor = 1
        shadow.alpha = 0.28
        shadow.position = CGPoint(x: radius * 0.10, y: -radius * 0.14)
        shadow.zPosition = -1
        let container = SKNode()
        container.addChild(shadow)
        container.addChild(sprite)
        return container
    }

    /// 切成两半：半果纹理露果肉，沿刀光法线飞开。切面与刀光方向对齐。
    /// - Parameter bladeAngle: 刀光方向角（弧度），两半沿其垂线分离。
    func makeHalves(bladeAngle: CGFloat) -> [SKNode] {
        isSliced = true
        let normal = CGVector(dx: -sin(bladeAngle), dy: cos(bladeAngle))
        let halves: [SKNode] = [-1, 1].map { side in
            let container = SKNode()
            let sprite = SKSpriteNode(texture: FruitArt.halfTexture(kind: kind, radius: radius),
                                      size: CGSize(width: radius * 2, height: radius * 2))
            // 半果纹理切面在左、弧在右；side=1 弧朝 +normal，side=-1 翻转
            sprite.xScale = CGFloat(side)
            container.addChild(sprite)
            container.position = position
            container.zRotation = atan2(normal.dy, normal.dx)
            container.zPosition = zPosition
            return container
        }
        // 给两半打上初速（存进 userData，GameScene 统一积分）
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
