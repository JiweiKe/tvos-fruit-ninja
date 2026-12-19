// 改动记录：2026-12-18 新建主界面（SpriteKit 场景 + HUD + 游戏结束重开）；同日加静音按钮；同日加首次进入校准指引（UserDefaults 标记、HUD 可重进）
// 改动记录：2026-12-18 校准指引打开时隐藏 HUD 与底部事件文字，修与指引页文字重叠透出
// 改动记录：2026-12-19 motion 诊断文本状态，传校准页小字显示
// 改动记录：2026-12-19 一局结束自动聚焦「再来一局」；生命数选择 3/5/10/无限（HUD+结束页，记住，下局生效）
// 改动记录：2026-12-19 体感灵敏度低/中/高（HUD+校准页+结束页，立即生效并记住）
import SwiftUI
import SpriteKit

struct ContentView: View {
    @StateObject private var state = GameState()
    @State private var isMuted = UserDefaults.standard.bool(forKey: "fruitNinjaMuted")
    /// 首次进入显示校准指引；完成/跳过后写标记，之后靠 HUD「校准」重进
    @State private var showGuide = !UserDefaults.standard.bool(forKey: "fruitNinjaGuideSeen")
    @State private var guideTip = CGPoint(x: 0.5, y: 0.5)
    @State private var guideAngularSpeed: Double = 0
    @State private var guideCalibratedTick = 0
    @FocusState private var gameOverFocus: Bool
    @State private var motionDiagnostic = "motion诊断: 等待控制器…"
    @State private var sensitivity: Int = {
        let v = UserDefaults.standard.integer(forKey: "fruitNinjaMotionSensitivity")
        return [0, 1, 2].contains(v)
            && UserDefaults.standard.object(forKey: "fruitNinjaMotionSensitivity") != nil ? v : 1
    }()
    @State private var scene: GameScene = {
        let scene = GameScene(size: CGSize(width: 1920, height: 1080))
        scene.scaleMode = .aspectFill
        return scene
    }()

    var body: some View {
        ZStack {
            SpriteView(scene: scene)
                .ignoresSafeArea()

            VStack {
                hud
                Spacer()
                Text(state.lastEvent)
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                    .shadow(radius: 4)
                    .padding(.bottom, 36)
            }
            .padding(48)
            .disabled(showGuide) // 指引打开时焦点只留在指引页按钮上
            .opacity(showGuide ? 0 : 1) // 指引打开时 HUD 不透出，避免文字重叠

            if state.isGameOver, !showGuide {
                gameOverOverlay
            }

            if showGuide {
                CalibrationGuideView(
                    tip: guideTip,
                    angularSpeed: guideAngularSpeed,
                    calibratedTick: guideCalibratedTick,
                    diagnostic: motionDiagnostic,
                    sensitivity: $sensitivity,
                    onSensitivityChange: { scene.setMotionSensitivity($0) },
                    onFinish: { closeGuide() },
                    onSkip: { closeGuide() }
                )
            }
        }
        .onAppear {
            scene.state = state
            scene.onMuteChanged = { muted in isMuted = muted }
            scene.onGuideMotion = { tip, speed in
                guideTip = tip
                guideAngularSpeed = speed
            }
            scene.onGuideCalibrated = { guideCalibratedTick += 1 }
            scene.onMotionDiagnostic = { motionDiagnostic = $0 }
            scene.setGuideActive(showGuide)
        }
        .onChange(of: state.isGameOver) { _, over in
            if over { gameOverFocus = true }
        }
    }

    private func openGuide() {
        scene.setGuideActive(true)
        showGuide = true
    }

    private func closeGuide() {
        UserDefaults.standard.set(true, forKey: "fruitNinjaGuideSeen")
        showGuide = false
        scene.setGuideActive(false)
    }

    private var hud: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text("🍉 水果忍者")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                Text("手指在触控板上快速滑动切水果 · 老款遥控器/手柄可倾斜挥动")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            Button("🎯 校准") { openGuide() }
                .font(.callout.bold())
            Button(isMuted ? "🔇 静音" : "🔊 音效") {
                scene.toggleMute()
            }
            .font(.callout.bold())
            statCard(title: "分数", value: "\(state.score)")
            statCard(title: "连击", value: state.combo >= 2 ? "×\(state.combo)" : "—")
            sensitivityCard
            livesCard
        }
    }

    private var sensitivityCard: some View {
        VStack(spacing: 4) {
            Text("体感灵敏度")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.7))
            HStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { level in
                    Button(["低", "中", "高"][level]) {
                        sensitivity = level
                        scene.setMotionSensitivity(level)
                    }
                    .font(.callout.bold())
                    .opacity(sensitivity == level ? 1 : 0.45)
                }
            }
            Text(["低", "中", "高"][sensitivity])
                .font(.title.bold())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 20))
    }

    private var livesCard: some View {
        VStack(spacing: 4) {
            Text("生命（下局生效）")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.7))
            HStack(spacing: 10) {
                ForEach([3, 5, 10, 0], id: \.self) { v in
                    Button(v == 0 ? "无限" : "\(v)") { state.setLivesSetting(v) }
                        .font(.callout.bold())
                        .opacity(state.livesSetting == v ? 1 : 0.45)
                }
            }
            Text(state.isInfiniteLives ? "∞" : "❤️×\(state.lives)")
                .font(.title.bold())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 20))
    }

    private func statCard(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.callout)
                .foregroundStyle(.white.opacity(0.7))
            Text(value)
                .font(.title.bold())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 20))
    }

    private var gameOverOverlay: some View {
        VStack(spacing: 24) {
            Text("游戏结束")
                .font(.system(size: 72, weight: .bold))
                .foregroundStyle(.white)
            Text("得分 \(state.score) · 最高连击 ×\(state.bestCombo)")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.85))
            HStack(spacing: 16) {
                Text("生命：").font(.title3.bold()).foregroundStyle(.white)
                ForEach([3, 5, 10, 0], id: \.self) { v in
                    Button(v == 0 ? "无限" : "\(v)") { state.setLivesSetting(v) }
                        .font(.title3.bold())
                        .opacity(state.livesSetting == v ? 1 : 0.45)
                }
            }
            HStack(spacing: 16) {
                Text("体感灵敏度：").font(.title3.bold()).foregroundStyle(.white)
                ForEach(0..<3, id: \.self) { level in
                    Button(["低", "中", "高"][level]) {
                        sensitivity = level
                        scene.setMotionSensitivity(level)
                    }
                    .font(.title3.bold())
                    .opacity(sensitivity == level ? 1 : 0.45)
                }
            }
            HStack(spacing: 32) {
                Button("再来一局") {
                    scene.restart()
                }
                .font(.title2.bold())
                .focused($gameOverFocus)
                .focused($gameOverFocus)
                Button("重新校准") { openGuide() }
                    .font(.title2.bold())
            }
        }
        .padding(56)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 32))
    }
}
