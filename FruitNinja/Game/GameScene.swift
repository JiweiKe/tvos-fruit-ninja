// 改动记录：2026-12-18 新建游戏场景（抛射/刀光轨迹/切判定/连击/扣命/炸弹）；同日接入合成音效与静音切换；同日加校准指引模式（暂停游戏、体感数据转发给指引页）
import QuartzCore
import SpriteKit

/// 水果忍者主场景。逻辑坐标固定 1920×1080，aspectFill 适配电视。
///
/// 两种刀法共用 `addBladePoint`：
/// 1. 触控板滑动：touchesMoved 的间接触摸点映射到场景坐标；
/// 2. 遥控器挥动：RemoteMotionController 的虚拟刀尖坐标。
/// 刀光为最近若干点的折线，相邻两点连成的线段与水果圆做相交判定，
/// 且要求刀速超过阈值，避免慢慢蹭也算切。
final class GameScene: SKScene {
    weak var state: GameState?

    // MARK: - 常量
    private let gravity: CGFloat = -1500          // px/s²
    private let fruitRadius: CGFloat = 72
    private let minBladeSpeed: CGFloat = 900      // px/s，低于此速度不切
    private let bladeTrailLifetime: TimeInterval = 0.12
    private let comboWindow: TimeInterval = 0.45  // 连击判定窗口

    // MARK: - 状态
    private var fruits: [FruitNode] = []
    private var halves: [SKNode] = []
    private var bladePoints: [(point: CGPoint, time: TimeInterval)] = []
    private var bladeNode = SKShapeNode()
    private var lastUpdateTime: TimeInterval = 0
    private var spawnTimer: TimeInterval = 0
    private var nextSpawnInterval: TimeInterval = 1.1
    private var comboCount = 0
    private var lastSliceTime: TimeInterval = -10
    private var running = true
    /// 分数镜像：GameState 是 @MainActor，场景主循环里同步读它不合规，自己存一份
    private var scoreMirror = 0
    private let motion = RemoteMotionController()
    let sound = SoundEngine()
    /// 静音状态变化回调（界面按钮/遥控器播放暂停键触发时同步 UI）
    var onMuteChanged: ((Bool) -> Void)?
    /// 校准指引模式：游戏暂停，体感刀尖数据转发给指引页画光点/判挥动
    private(set) var guideActive = false
    var onGuideMotion: ((_ tip: CGPoint, _ angularSpeed: Double) -> Void)?
    var onGuideCalibrated: (() -> Void)?

    func setGuideActive(_ active: Bool) {
        guideActive = active
        if active {
            bladePoints.removeAll()
            redrawBlade()
        }
        // 指引结束且游戏已结束时不自动复活，等用户点「再来一局」
    }

    // MARK: - 生命周期
    override func didMove(to view: SKView) {
        backgroundColor = SKColor(red: 0.10, green: 0.16, blue: 0.28, alpha: 1)
        bladeNode.strokeColor = SKColor(white: 1, alpha: 0.95)
        bladeNode.lineWidth = 10
        bladeNode.lineCap = .round
        bladeNode.lineJoin = .round
        bladeNode.glowWidth = 14
        bladeNode.zPosition = 100
        addChild(bladeNode)
        addBackdrop()

        motion.onBladeMove = { [weak self] normalized, angularSpeed in
            // GCMotion 回调队列不保证主线程，场景操作切回主线程
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                // 指引模式：原始刀尖数据（含静止）转发给指引页，不产生刀光
                if self.guideActive {
                    self.onGuideMotion?(normalized, angularSpeed)
                    return
                }
                // 角速度太小视为静止/微抖，不产生刀光
                guard angularSpeed > 0.9 else { return }
                let p = CGPoint(x: normalized.x * self.size.width,
                                y: normalized.y * self.size.height)
                self.addBladePoint(p, time: CACurrentMediaTime())
            }
        }
        motion.onCalibrated = { [weak self] in
            guard let self else { return }
            if self.guideActive {
                DispatchQueue.main.async { [weak self] in self?.onGuideCalibrated?() }
            } else {
                self.reportEvent("已校准遥控器中心姿态")
            }
        }
        motion.onMuteToggle = { [weak self] in
            self?.toggleMute()
        }
        motion.start()
    }

    override func willMove(from view: SKView) {
        motion.stop()
    }

    private func addBackdrop() {
        // 底部草地条 + 顶部云朵，简单卡通风
        let ground = SKShapeNode(rectOf: CGSize(width: size.width, height: 70))
        ground.fillColor = SKColor(red: 0.25, green: 0.65, blue: 0.30, alpha: 1)
        ground.strokeColor = .clear
        ground.position = CGPoint(x: size.width / 2, y: 35)
        ground.zPosition = -10
        addChild(ground)
        for i in 0..<5 {
            let cloud = SKShapeNode(ellipseOf: CGSize(width: 340, height: 90))
            cloud.fillColor = SKColor(white: 1, alpha: 0.16)
            cloud.strokeColor = .clear
            cloud.position = CGPoint(x: 220 + CGFloat(i) * 400,
                                     y: size.height - 110 - CGFloat(i % 2) * 70)
            cloud.zPosition = -10
            addChild(cloud)
        }
    }

    func toggleMute() {
        sound.isMuted.toggle()
        let muted = sound.isMuted
        DispatchQueue.main.async { [weak self] in self?.onMuteChanged?(muted) }
        reportEvent(sound.isMuted ? "已静音（播放/暂停键或界面按钮恢复）" : "音效已开")
    }

    func restart() {
        fruits.forEach { $0.removeFromParent() }
        halves.forEach { $0.removeFromParent() }
        fruits.removeAll()
        halves.removeAll()
        bladePoints.removeAll()
        comboCount = 0
        spawnTimer = 0
        scoreMirror = 0
        running = true
        Task { @MainActor [weak self] in self?.state?.reset() }
    }

    // MARK: - 抛射
    private func spawnWave() {
        // 一波 1~3 个，分数越高波次越密（间隔在 update 里随分数收紧）
        let count = Int.random(in: 1...3)
        for _ in 0..<count {
            let kind = FruitKind.random()
            let x = CGFloat.random(in: size.width * 0.15...size.width * 0.85)
            // 初速向上，横向朝画面中心收拢，抛物线顶点约在屏幕上半部
            let vy = CGFloat.random(in: 1250...1550)
            let vx = (size.width / 2 - x) * CGFloat.random(in: 0.15...0.35)
            let fruit = FruitNode(kind: kind, radius: fruitRadius,
                                  velocity: CGVector(dx: vx, dy: vy))
            fruit.position = CGPoint(x: x, y: -fruitRadius)
            fruit.zPosition = 10
            addChild(fruit)
            fruits.append(fruit)
        }
    }

    // MARK: - 主循环
    override func update(_ currentTime: TimeInterval) {
        let dt: CGFloat
        if lastUpdateTime == 0 {
            dt = 1.0 / 60.0
        } else {
            dt = CGFloat(min(currentTime - lastUpdateTime, 1.0 / 30.0))
        }
        lastUpdateTime = currentTime
        guard running, !guideActive else { return }

        spawnTimer += TimeInterval(dt)
        if spawnTimer >= nextSpawnInterval {
            spawnTimer = 0
            spawnWave()
            nextSpawnInterval = max(0.55, 1.15 - Double(scoreMirror) / 4000.0)
                * Double.random(in: 0.8...1.2)
        }

        stepFruits(dt: dt)
        stepHalves(dt: dt)
        pruneBladeTrail(now: currentTime)
        // 连击窗口过期则清零显示
        if comboCount > 0, currentTime - lastSliceTime > comboWindow {
            comboCount = 0
            Task { @MainActor [weak self] in self?.state?.combo = 0 }
        }
    }

    private func stepFruits(dt: CGFloat) {
        var survivors: [FruitNode] = []
        for fruit in fruits {
            fruit.velocity.dy += gravity * dt
            fruit.position.x += fruit.velocity.dx * dt
            fruit.position.y += fruit.velocity.dy * dt
            fruit.zRotation += fruit.angularVelocity * dt
            if fruit.position.y > fruit.radius { fruit.hasEnteredScreen = true }

            let fellOut = fruit.hasEnteredScreen
                && fruit.position.y < -fruit.radius
                && fruit.velocity.dy < 0
            if fellOut {
                fruit.removeFromParent()
                if !fruit.kind.isBomb {
                    missFruit()
                }
            } else {
                survivors.append(fruit)
            }
        }
        fruits = survivors
    }

    private func stepHalves(dt: CGFloat) {
        var survivors: [SKNode] = []
        for half in halves {
            guard let data = half.userData,
                  let vx = data["vx"] as? CGFloat,
                  var vy = data["vy"] as? CGFloat,
                  let spin = data["spin"] as? CGFloat,
                  var age = data["age"] as? Double else { continue }
            vy += gravity * dt
            age += Double(dt)
            half.position.x += vx * dt
            half.position.y += vy * dt
            half.zRotation += spin * dt
            half.alpha = max(0, 1 - CGFloat(age) / 0.9)
            data["vx"] = vx
            data["vy"] = vy
            data["age"] = age
            if age < 0.9, half.position.y > -160 {
                survivors.append(half)
            } else {
                half.removeFromParent()
            }
        }
        halves = survivors
    }

    // MARK: - 刀光与切判定
    /// 触控板滑动（tvOS 间接触摸，location 已映射到场景坐标）
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard running, let touch = touches.first else { return }
        addBladePoint(touch.location(in: self), time: CACurrentMediaTime())
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        bladePoints.removeAll()
        redrawBlade()
    }

    private func addBladePoint(_ point: CGPoint, time: TimeInterval) {
        guard running, !guideActive else { return }
        if let last = bladePoints.last {
            let dist = hypot(point.x - last.point.x, point.y - last.point.y)
            let elapsed = max(time - last.time, 0.001)
            let speed = dist / CGFloat(elapsed)
            if speed >= minBladeSpeed, dist > 8 {
                sound.playWhoosh()
                let angle = atan2(point.y - last.point.y, point.x - last.point.x)
                sliceAlongSegment(from: last.point, to: point, angle: angle, time: time)
            }
        }
        bladePoints.append((point, time))
        pruneBladeTrail(now: time)
        redrawBlade()
    }

    private func pruneBladeTrail(now: TimeInterval) {
        bladePoints.removeAll { now - $0.time > bladeTrailLifetime }
        redrawBlade()
    }

    private func redrawBlade() {
        guard bladePoints.count > 1 else {
            bladeNode.path = nil
            return
        }
        let path = CGMutablePath()
        path.move(to: bladePoints[0].point)
        for entry in bladePoints.dropFirst() {
            path.addLine(to: entry.point)
        }
        bladeNode.path = path
    }

    private func sliceAlongSegment(from a: CGPoint, to b: CGPoint,
                                   angle: CGFloat, time: TimeInterval) {
        var survivors: [FruitNode] = []
        for fruit in fruits {
            if !fruit.isSliced,
               segment(a, b, intersectsCircleAt: fruit.position, radius: fruit.radius) {
                slice(fruit, bladeAngle: angle, time: time)
            } else {
                survivors.append(fruit)
            }
        }
        fruits = survivors
    }

    /// 线段与圆相交：圆心到线段的最短距离 <= 半径
    private func segment(_ a: CGPoint, _ b: CGPoint,
                         intersectsCircleAt center: CGPoint, radius: CGFloat) -> Bool {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let lengthSq = abx * abx + aby * aby
        let t: CGFloat
        if lengthSq == 0 {
            t = 0
        } else {
            t = max(0, min(1, ((center.x - a.x) * abx + (center.y - a.y) * aby) / lengthSq))
        }
        let closest = CGPoint(x: a.x + abx * t, y: a.y + aby * t)
        return hypot(center.x - closest.x, center.y - closest.y) <= radius
    }

    private func slice(_ fruit: FruitNode, bladeAngle: CGFloat, time: TimeInterval) {
        if fruit.kind.isBomb {
            explodeBomb(at: fruit.position)
            fruit.removeFromParent()
            return
        }
        for half in fruit.makeHalves(bladeAngle: bladeAngle) {
            addChild(half)
            halves.append(half)
        }
        fruit.removeFromParent()
        sound.playSplat()
        spawnJuice(at: fruit.position, color: fruit.kind.discColor)

        // 连击：窗口内连续切中累加，3 连起每刀额外 +连击数分
        if time - lastSliceTime <= comboWindow {
            comboCount += 1
        } else {
            comboCount = 1
        }
        lastSliceTime = time
        let comboBonus = comboCount >= 3 ? comboCount : 0
        let gained = fruit.kind.points + comboBonus
        scoreMirror += gained
        if comboCount >= 3 { sound.playCombo(level: comboCount) }
        let combo = comboCount
        Task { @MainActor [weak self] in
            guard let state = self?.state else { return }
            state.score += gained
            state.combo = combo
            state.bestCombo = max(state.bestCombo, combo)
            state.lastEvent = combo >= 3
                ? "\(combo) 连击！+\(gained)"
                : "切中\(fruit.kind.emoji) +\(gained)"
        }
    }

    private func spawnJuice(at position: CGPoint, color: SKColor) {
        for _ in 0..<10 {
            let drop = SKShapeNode(circleOfRadius: CGFloat.random(in: 5...11))
            drop.fillColor = color
            drop.strokeColor = .clear
            drop.position = position
            drop.zPosition = 50
            addChild(drop)
            let dx = CGFloat.random(in: -260...260)
            let dy = CGFloat.random(in: -60...320)
            drop.run(.sequence([
                .group([
                    .moveBy(x: dx, y: dy - 420, duration: 0.55),
                    .fadeOut(withDuration: 0.55),
                ]),
                .removeFromParent(),
            ]))
        }
    }

    private func explodeBomb(at position: CGPoint) {
        comboCount = 0
        sound.playExplosion()
        scoreMirror = max(0, scoreMirror - 50)
        // 闪光 + 冲击圈
        let flash = SKShapeNode(rectOf: size)
        flash.fillColor = SKColor(red: 1, green: 0.55, blue: 0.15, alpha: 0.55)
        flash.strokeColor = .clear
        flash.position = CGPoint(x: size.width / 2, y: size.height / 2)
        flash.zPosition = 90
        addChild(flash)
        flash.run(.sequence([.fadeOut(withDuration: 0.45), .removeFromParent()]))

        let ring = SKShapeNode(circleOfRadius: 40)
        ring.strokeColor = SKColor(red: 1, green: 0.6, blue: 0.2, alpha: 0.9)
        ring.lineWidth = 14
        ring.fillColor = .clear
        ring.position = position
        ring.zPosition = 91
        addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 6, duration: 0.45), .fadeOut(withDuration: 0.45)]),
            .removeFromParent(),
        ]))

        Task { @MainActor [weak self] in
            guard let self, let state = self.state else { return }
            state.score = max(0, state.score - 50)
            state.combo = 0
            state.lastEvent = "💣 切到炸弹！-50 分，扣 1 命"
            self.loseLife()
        }
    }

    private func missFruit() {
        comboCount = 0
        sound.playMiss()
        Task { @MainActor [weak self] in
            guard let self, let state = self.state else { return }
            state.combo = 0
            state.lastEvent = "漏掉一个，扣 1 命"
            self.loseLife()
        }
    }

    @MainActor
    private func loseLife() {
        guard let state, running else { return }
        state.lives -= 1
        if state.lives <= 0 {
            state.lives = 0
            state.isGameOver = true
            state.lastEvent = "游戏结束"
            running = false
            sound.playGameOver()
        }
    }

    private func reportEvent(_ text: String) {
        Task { @MainActor [weak self] in self?.state?.lastEvent = text }
    }
}
