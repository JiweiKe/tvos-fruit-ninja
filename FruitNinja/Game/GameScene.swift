// 改动记录：2026-12-22 iPhone 版：物理量按场景高度缩放、手指触摸划切（合并触摸点）、遥控器/校准代码条件编译隔离到 tvOS
// 改动记录：2026-12-19 11:32 转发手柄实时采样给校准页数值条
// 改动记录：2026-12-18 新建游戏场景（抛射/刀光轨迹/切判定/连击/扣命/炸弹）；同日接入合成音效与静音切换；同日加校准指引模式（暂停游戏、体感数据转发给指引页）；同日视觉升级：细刀光辉光丝带+果汁拖尾、木板墙背景、果汁飞溅粒子
// 改动记录：2026-12-19 转发 motion 诊断文本给校准页；无限生命不扣命不结束
// 改动记录：2026-12-19 体感灵敏度档位设置入口（低/中/高，记住选择）
// 改动记录：2026-12-19 10:25 连击窗口0.45s改3s（水果约1.1s一波，旧窗口连击永远保持不住，用户实机反馈）；漏掉/炸弹仍清零
import QuartzCore
import SpriteKit
import UIKit

/// 水果忍者主场景。逻辑坐标固定 1920×1080，aspectFill 适配电视。
///
/// 两种刀法共用 `addBladePoint`：
/// 1. 触控板滑动：touchesMoved 的间接触摸点映射到场景坐标；
/// 2. 遥控器挥动：RemoteMotionController 的虚拟刀尖坐标。
/// 刀光为最近若干点的折线，相邻两点连成的线段与水果圆做相交判定，
/// 且要求刀速超过阈值，避免慢慢蹭也算切。
final class GameScene: SKScene {
    weak var state: GameState?

    // MARK: - 常量（以 tvOS 1920×1080 为基准，iOS 竖屏按高度等比缩放）
    private var unit: CGFloat { size.height / 1080 }
    private var gravity: CGFloat { -1500 * unit }  // px/s²
    #if os(iOS)
    private var fruitRadius: CGFloat { size.width * 0.062 }
    private let minBladeSpeed: CGFloat = 650       // 手指划切阈值 px/s
    private let bladeScale: CGFloat = 1.5
    #else
    private let fruitRadius: CGFloat = 72
    private let minBladeSpeed: CGFloat = 900       // px/s，低于此速度不切
    private let bladeScale: CGFloat = 1
    #endif
    private let bladeTrailLifetime: TimeInterval = 0.16
    private let comboWindow: TimeInterval = 3.0  // 连击判定窗口（须大于刷果间隔~1.1s）

    // MARK: - 状态
    private var fruits: [FruitNode] = []
    private var halves: [SKNode] = []
    private var bladePoints: [(point: CGPoint, time: TimeInterval)] = []
    /// 刀光三层丝带：外辉光 / 果汁色拖尾 / 白芯
    private var bladeGlow = SKShapeNode()
    private var bladeJuice = SKShapeNode()
    private var bladeCore = SKShapeNode()
    private var juiceTrailColor = SKColor(red: 0.55, green: 0.90, blue: 1.0, alpha: 1)
    private var juiceTrailUntil: TimeInterval = 0
    private var lastUpdateTime: TimeInterval = 0
    private var spawnTimer: TimeInterval = 0
    private var nextSpawnInterval: TimeInterval = 1.1
    private var comboCount = 0
    private var lastSliceTime: TimeInterval = -10
    private var running = true
    /// 分数镜像：GameState 是 @MainActor，场景主循环里同步读它不合规，自己存一份
    private var scoreMirror = 0
#if os(tvOS)
    private let motion = RemoteMotionController()
#endif
    let sound = SoundEngine()
    /// 静音状态变化回调（界面按钮/遥控器播放暂停键触发时同步 UI）
    var onMuteChanged: ((Bool) -> Void)?
    /// 校准指引模式：游戏暂停，体感刀尖数据转发给指引页画光点/判挥动
    private(set) var guideActive = false
    #if os(tvOS)
    var onGuideMotion: ((_ tip: CGPoint, _ angularSpeed: Double) -> Void)?
    var onGuideCalibrated: (() -> Void)?
    /// motion 诊断文本转发（校准页小字）
    var onMotionDiagnostic: ((String) -> Void)?
    var onMotionSample: ((MotionSample) -> Void)?
    #endif

    /// 体感灵敏度 0=低 1=中 2=高，立即生效并记住
    func setMotionSensitivity(_ level: Int) {
        #if os(tvOS)
        motion.sensitivityLevel = level
        #endif
        UserDefaults.standard.set(level, forKey: "fruitNinjaMotionSensitivity")
    }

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
        backgroundColor = SKColor(red: 0.23, green: 0.14, blue: 0.08, alpha: 1)
        for (node, z) in [(bladeGlow, 98), (bladeJuice, 99), (bladeCore, 100)] {
            node.strokeColor = .clear
            node.lineWidth = 0
            node.zPosition = CGFloat(z)
            node.blendMode = .add
            addChild(node)
        }
        bladeGlow.fillColor = SKColor(red: 0.45, green: 0.85, blue: 1.0, alpha: 0.16)
        bladeJuice.fillColor = juiceTrailColor.withAlphaComponent(0.45)
        bladeCore.fillColor = SKColor(white: 1, alpha: 0.95)
        addBackdrop()

#if os(tvOS)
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
        motion.onMotionSample = { [weak self] sample in
            DispatchQueue.main.async { [weak self] in self?.onMotionSample?(sample) }
        }
        motion.onDiagnostic = { [weak self] text in
            DispatchQueue.main.async { [weak self] in self?.onMotionDiagnostic?(text) }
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
#endif
    }

    override func willMove(from view: SKView) {
        #if os(tvOS)
        motion.stop()
        #endif
    }

    private func addBackdrop() {
        let bg = SKSpriteNode(texture: Self.woodTexture(size: size), size: size)
        bg.position = CGPoint(x: size.width / 2, y: size.height / 2)
        bg.zPosition = -20
        addChild(bg)
        // 中央暖光晕，突出水果
        let glow = SKShapeNode(ellipseOf: CGSize(width: size.width * 0.95, height: size.height * 0.95))
        glow.fillColor = SKColor(red: 1.0, green: 0.80, blue: 0.50, alpha: 0.10)
        glow.strokeColor = .clear
        glow.position = CGPoint(x: size.width / 2, y: size.height / 2)
        glow.zPosition = -19
        glow.blendMode = .add
        addChild(glow)
    }

    /// 程序绘制木板墙：横向木板+木纹+节疤+暗角（参考正版道场背景）
    private static func woodTexture(size: CGSize) -> SKTexture {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let ctx = renderer.cgContext
            let plankH: CGFloat = 180
            var seed: UInt64 = 1234567
            func rnd() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat(seed >> 33) / CGFloat(1 << 31)
            }
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                let tone = 0.92 + rnd() * 0.16
                let base = UIColor(red: 0.42 * tone, green: 0.27 * tone, blue: 0.15 * tone, alpha: 1)
                ctx.setFillColor(base.cgColor)
                ctx.fill(CGRect(x: 0, y: y, width: size.width, height: plankH))
                // 木纹波浪线
                for _ in 0..<26 {
                    let gy = y + rnd() * plankH
                    let dark = rnd() > 0.5
                    ctx.setStrokeColor(UIColor(red: dark ? 0.26 : 0.55,
                                               green: dark ? 0.16 : 0.37,
                                               blue: dark ? 0.08 : 0.20,
                                               alpha: 0.16 + rnd() * 0.20).cgColor)
                    ctx.setLineWidth(1 + rnd() * 2.4)
                    ctx.move(to: CGPoint(x: 0, y: gy))
                    var x: CGFloat = 0
                    while x < size.width {
                        x += 160
                        ctx.addQuadCurve(to: CGPoint(x: x, y: gy + (rnd() - 0.5) * 14),
                                         control: CGPoint(x: x - 80, y: gy + (rnd() - 0.5) * 20))
                    }
                    ctx.strokePath()
                }
                // 节疤
                if rnd() > 0.45 {
                    let kx = rnd() * size.width, ky = y + plankH * (0.3 + rnd() * 0.4)
                    for ring in stride(from: 26.0, through: 6.0, by: -6.0) {
                        ctx.setStrokeColor(UIColor(red: 0.24, green: 0.14, blue: 0.07, alpha: 0.5).cgColor)
                        ctx.setLineWidth(2.4)
                        ctx.addEllipse(in: CGRect(x: kx - ring * 1.5, y: ky - ring,
                                                  width: ring * 3, height: ring * 2))
                        ctx.strokePath()
                    }
                    ctx.setFillColor(UIColor(red: 0.18, green: 0.10, blue: 0.05, alpha: 0.9).cgColor)
                    ctx.addEllipse(in: CGRect(x: kx - 7, y: ky - 5, width: 14, height: 10))
                    ctx.fillPath()
                }
                // 板缝+高光边
                ctx.setFillColor(UIColor(red: 0.12, green: 0.07, blue: 0.04, alpha: 1).cgColor)
                ctx.fill(CGRect(x: 0, y: y + plankH - 5, width: size.width, height: 5))
                ctx.setFillColor(UIColor(red: 0.62, green: 0.43, blue: 0.24, alpha: 0.55).cgColor)
                ctx.fill(CGRect(x: 0, y: y, width: size.width, height: 3))
                // 竖拼缝错开
                let jointX = (CGFloat(row % 3) * 0.31 + 0.18) * size.width
                ctx.setFillColor(UIColor(red: 0.12, green: 0.07, blue: 0.04, alpha: 0.85).cgColor)
                ctx.fill(CGRect(x: jointX, y: y, width: 5, height: plankH))
                y += plankH
                row += 1
            }
            // 暗角
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [UIColor(white: 0, alpha: 0).cgColor,
                                              UIColor(white: 0, alpha: 0.42).cgColor] as CFArray,
                                     locations: [0.55, 1.0]) {
                ctx.drawRadialGradient(grad,
                                       startCenter: CGPoint(x: size.width / 2, y: size.height / 2),
                                       startRadius: 0,
                                       endCenter: CGPoint(x: size.width / 2, y: size.height / 2),
                                       endRadius: size.width * 0.72, options: [])
            }
        }
        return SKTexture(image: image)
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
            let vy = CGFloat.random(in: 1250...1550) * unit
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
    #if os(iOS)
    /// 手指划切：落点起刀，移动用合并触摸点补齐轨迹，抬手收刀
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard running, let touch = touches.first else { return }
        bladePoints.removeAll()
        addBladePoint(touch.location(in: self), time: CACurrentMediaTime())
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard running, let touch = touches.first else { return }
        let coalesced = event?.coalescedTouches(for: touch) ?? [touch]
        for t in coalesced {
            addBladePoint(t.location(in: self),
                          time: CACurrentMediaTime())
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        bladePoints.removeAll()
        redrawBlade()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        bladePoints.removeAll()
        redrawBlade()
    }
    #else
    /// 触控板滑动（tvOS 间接触摸，location 已映射到场景坐标）
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard running, let touch = touches.first else { return }
        addBladePoint(touch.location(in: self), time: CACurrentMediaTime())
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        bladePoints.removeAll()
        redrawBlade()
    }
    #endif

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

    /// 刀光丝带：Catmull-Rom 平滑采样，宽度按年龄收细、两端尖，
    /// 三层叠加（外辉光/果汁色拖尾/白芯），参考正版细刀痕。
    private func redrawBlade() {
        guard bladePoints.count > 1 else {
            bladeGlow.path = nil
            bladeJuice.path = nil
            bladeCore.path = nil
            return
        }
        let now = bladePoints.last?.time ?? CACurrentMediaTime()
        let pts = bladePoints.map(\.point)
        // 平滑采样
        var samples: [(point: CGPoint, age: CGFloat)] = []
        let ages = bladePoints.map { CGFloat(now - $0.time) }
        if pts.count == 2 {
            samples = [(pts[0], ages[0]), (pts[1], ages[1])]
        } else {
            for i in 0..<(pts.count - 1) {
                let p0 = pts[max(i - 1, 0)], p1 = pts[i], p2 = pts[i + 1]
                let p3 = pts[min(i + 2, pts.count - 1)]
                let steps = 6
                for step in 0..<steps {
                    let t = CGFloat(step) / CGFloat(steps)
                    let t2 = t * t, t3 = t2 * t
                    func cr(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                        0.5 * ((2 * b) + (-a + c) * t
                               + (2 * a - 5 * b + 4 * c - d) * t2
                               + (-a + 3 * b - 3 * c + d) * t3)
                    }
                    samples.append((CGPoint(x: cr(p0.x, p1.x, p2.x, p3.x),
                                            y: cr(p0.y, p1.y, p2.y, p3.y)),
                                    ages[i] + (ages[i + 1] - ages[i]) * t))
                }
            }
            samples.append((pts[pts.count - 1], ages[ages.count - 1]))
        }
        func ribbon(maxWidth: CGFloat) -> CGPath {
            var left: [CGPoint] = []
            var right: [CGPoint] = []
            for i in samples.indices {
                let prev = samples[max(i - 1, 0)].point
                let next = samples[min(i + 1, samples.count - 1)].point
                var dx = next.x - prev.x, dy = next.y - prev.y
                let len = max(hypot(dx, dy), 0.001)
                dx /= len; dy /= len
                let life = max(0, 1 - samples[i].age / CGFloat(bladeTrailLifetime))
                // 头部（最新）最宽、尾部收尖；最前端再收一点成刀尖
                let headTaper: CGFloat = i == samples.count - 1 ? 0.25 : 1
                let w = maxWidth * life * headTaper
                let p = samples[i].point
                left.append(CGPoint(x: p.x - dy * w, y: p.y + dx * w))
                right.append(CGPoint(x: p.x + dy * w, y: p.y - dx * w))
            }
            let path = CGMutablePath()
            path.move(to: left[0])
            for pt in left.dropFirst() { path.addLine(to: pt) }
            for pt in right.reversed() { path.addLine(to: pt) }
            path.closeSubpath()
            return path
        }
        let juicy = CACurrentMediaTime() < juiceTrailUntil
        bladeJuice.fillColor = (juicy ? juiceTrailColor
                                : SKColor(red: 0.55, green: 0.90, blue: 1.0, alpha: 1))
            .withAlphaComponent(juicy ? 0.55 : 0.30)
        bladeGlow.path = ribbon(maxWidth: 13 * bladeScale)
        bladeJuice.path = ribbon(maxWidth: 6.5 * bladeScale)
        bladeCore.path = ribbon(maxWidth: 2.6 * bladeScale)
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
        juiceTrailColor = fruit.kind.discColor
        juiceTrailUntil = CACurrentMediaTime() + 0.45
        spawnJuice(at: fruit.position, color: fruit.kind.discColor, angle: bladeAngle)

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

    /// 果汁飞溅：沿刀光方向喷溅液滴+细雾+滴落，颜色随水果
    private func spawnJuice(at position: CGPoint, color: SKColor, angle: CGFloat) {
        // 主喷溅：液滴沿刀向两侧飞
        for _ in 0..<26 {
            let r = CGFloat.random(in: 3...10)
            let drop = SKShapeNode(circleOfRadius: r)
            drop.fillColor = color.withAlphaComponent(CGFloat.random(in: 0.55...0.95))
            drop.strokeColor = .clear
            drop.position = position
            drop.zPosition = 60
            addChild(drop)
            let spread = CGFloat.random(in: -0.9...0.9)
            let dir = angle + spread + (Bool.random() ? 0 : .pi)
            let speed = CGFloat.random(in: 220...780)
            let vx = cos(dir) * speed
            let vy = sin(dir) * speed + CGFloat.random(in: 60...300)
            let dur = TimeInterval.random(in: 0.45...0.85)
            // 抛物线：分两段 moveBy 模拟重力
            drop.run(.sequence([
                .group([
                    .sequence([
                        .moveBy(x: vx * CGFloat(dur) * 0.5, y: vy * CGFloat(dur) * 0.5,
                                duration: dur * 0.5),
                        .moveBy(x: vx * CGFloat(dur) * 0.5,
                                y: vy * CGFloat(dur) * 0.5 - 520 * CGFloat(dur),
                                duration: dur * 0.5),
                    ]),
                    .sequence([.scale(to: 1.25, duration: dur * 0.35),
                               .scale(to: 0.35, duration: dur * 0.65)]),
                    .fadeOut(withDuration: dur),
                ]),
                .removeFromParent(),
            ]))
        }
        // 细雾
        for _ in 0..<16 {
            let mist = SKShapeNode(circleOfRadius: CGFloat.random(in: 10...24))
            mist.fillColor = color.withAlphaComponent(0.16)
            mist.strokeColor = .clear
            mist.position = position
            mist.zPosition = 59
            mist.blendMode = .add
            addChild(mist)
            mist.run(.sequence([
                .group([
                    .moveBy(x: CGFloat.random(in: -190...190),
                            y: CGFloat.random(in: -60...220), duration: 0.5),
                    .scale(to: 1.9, duration: 0.5),
                    .fadeOut(withDuration: 0.5),
                ]),
                .removeFromParent(),
            ]))
        }
        // 滴落：大滴慢落拉长
        for _ in 0..<6 {
            let drip = SKShapeNode(ellipseOf: CGSize(width: CGFloat.random(in: 8...14),
                                                     height: CGFloat.random(in: 14...24)))
            drip.fillColor = color.withAlphaComponent(0.85)
            drip.strokeColor = .clear
            drip.position = CGPoint(x: position.x + CGFloat.random(in: -55...55),
                                    y: position.y + CGFloat.random(in: -25...45))
            drip.zPosition = 60
            addChild(drip)
            let dur = TimeInterval.random(in: 0.55...0.9)
            drip.run(.sequence([
                .group([
                    .moveBy(x: CGFloat.random(in: -40...40), y: -560, duration: dur),
                    .scaleY(to: 1.7, duration: dur),
                    .fadeOut(withDuration: dur),
                ]),
                .removeFromParent(),
            ]))
        }
        // 切面闪光
        let flash = SKShapeNode(circleOfRadius: 46)
        flash.fillColor = color.withAlphaComponent(0.35)
        flash.strokeColor = .clear
        flash.position = position
        flash.zPosition = 58
        flash.blendMode = .add
        addChild(flash)
        flash.run(.sequence([
            .group([.scale(to: 2.4, duration: 0.28), .fadeOut(withDuration: 0.28)]),
            .removeFromParent(),
        ]))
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
        if state.isInfiniteLives { return }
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
