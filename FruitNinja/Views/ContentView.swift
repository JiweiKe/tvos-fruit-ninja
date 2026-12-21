// 改动记录：2026-12-22 新增 iPhone 竖屏界面（开始/HUD/暂停/结束重开，手指划切）；tvOS 界面条件编译隔离
// 改动记录：2026-12-19 11:32 校准页重做为手柄复杂校准（去遥控器步骤），传实时采样
// 改动记录：2026-12-18 新建主界面（SpriteKit 场景 + HUD + 游戏结束重开）；同日加静音按钮；同日加首次进入校准指引（UserDefaults 标记、HUD 可重进）
// 改动记录：2026-12-18 校准指引打开时隐藏 HUD 与底部事件文字，修与指引页文字重叠透出
// 改动记录：2026-12-19 motion 诊断文本状态，传校准页小字显示
// 改动记录：2026-12-19 一局结束自动聚焦「再来一局」；生命数选择 3/5/10/无限（HUD+结束页，记住，下局生效）
// 改动记录：2026-12-19 体感灵敏度低/中/高（HUD+校准页+结束页，立即生效并记住）
// 改动记录：2026-12-19 10:25 HUD重排（用户实机反馈）：标题/说明定宽不逐字换行、分数连击单行、灵敏度/生命框缩小与分数框等高、按钮改小胶囊样式防tvOS默认大按钮撑爆顶部栏；连击×1也显示
import SwiftUI
import UIKit
import SpriteKit

#if os(tvOS)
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
    @State private var motionSample = MotionSample()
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
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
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
                    sample: motionSample,
                    sensitivity: $sensitivity,
                    onSensitivityChange: { scene.setMotionSensitivity($0) },
                    onFinish: { closeGuide() },
                    onSkip: { closeGuide() }
                )
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true // 游戏全程防屏保
            scene.state = state
            scene.onMuteChanged = { muted in isMuted = muted }
            scene.onGuideMotion = { tip, speed in
                guideTip = tip
                guideAngularSpeed = speed
            }
            scene.onGuideCalibrated = { guideCalibratedTick += 1 }
            scene.onMotionDiagnostic = { motionDiagnostic = $0 }
            scene.onMotionSample = { motionSample = $0 }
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
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("🍉 水果忍者")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
                Text("触控板滑动切水果 · 手柄可挥动")
                    .font(.system(size: 22))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                    .fixedSize()
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            Button("🎯 校准") { openGuide() }
                .buttonStyle(SmallCapsuleButtonStyle())
            Button(isMuted ? "🔇 静音" : "🔊 音效") { scene.toggleMute() }
                .buttonStyle(SmallCapsuleButtonStyle())
            statCard(title: "分数", value: "\(state.score)")
            statCard(title: "连击", value: state.combo >= 1 ? "×\(state.combo)" : "—")
            sensitivityCard
            livesCard
        }
    }

    private var sensitivityCard: some View {
        VStack(spacing: 6) {
            Text("体感灵敏度")
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1).fixedSize()
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { level in
                    Button(["低", "中", "高"][level]) {
                        sensitivity = level
                        scene.setMotionSensitivity(level)
                    }
                    .buttonStyle(SmallCapsuleButtonStyle(selected: sensitivity == level))
                }
            }
        }
        .frame(width: 240, height: 96)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
    }

    private var livesCard: some View {
        VStack(spacing: 6) {
            Text("生命 \(state.isInfiniteLives ? "∞" : "❤️×\(state.lives)") · 下局生效")
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1).fixedSize()
            HStack(spacing: 6) {
                ForEach([3, 5, 10, 0], id: \.self) { v in
                    Button(v == 0 ? "无限" : "\(v)") { state.setLivesSetting(v) }
                        .buttonStyle(SmallCapsuleButtonStyle(selected: state.livesSetting == v))
                }
            }
        }
        .frame(width: 300, height: 96)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
    }

    private func statCard(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1).fixedSize()
            Text(value)
                .font(.system(size: 42, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(width: 150, height: 96)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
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

/// HUD 小胶囊按钮：避开 tvOS 默认按钮的大内边距撑爆顶部栏，聚焦时放大高亮
struct SmallCapsuleButtonStyle: ButtonStyle {
    var selected: Bool = true
    @Environment(\.isFocused) private var isFocused
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 24, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(.white.opacity(isFocused ? 0.45 : (selected ? 0.22 : 0.08)),
                        in: Capsule())
            .scaleEffect(isFocused ? 1.1 : 1)
            .opacity(selected || isFocused ? 1 : 0.55)
    }
}
#endif
