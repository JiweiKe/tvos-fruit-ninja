// 改动记录：2026-12-18 新建首次进入校准指引（指向中心→Select 校准→挥动试刀→完成，可跳过）
// 改动记录：2026-12-18 新款遥控器无体感传感器，试刀改触控板横扫为主（挥动体感设备同样有效）；
//   背景改不透明防 HUD 透出；试刀门槛下调
// 改动记录：2026-12-19 底部加 motion 诊断小字（控制器/motion能力/回调数/ua/rr/g）
// 改动记录：2026-12-19 加体感灵敏度低/中/高选择，试刀时可直接调并记住
import SwiftUI

/// 首次进入校准指引（全屏覆盖，游戏在后面暂停）。
///
/// 四步：1 握遥控器指向屏幕中心；2 按 Select 校准中心姿态；
/// 3 左右挥动试刀——虚拟刀尖光点实时跟随，挥幅够大自动打勾；
/// 4 完成进入游戏。菜单键或「跳过」随时退出；之后可从 HUD「校准」重进。
///
/// 数据由 ContentView 注入：tip 为归一化刀尖坐标（原点左下，与场景一致），
/// calibratedTick 每按一次 Select 校准 +1。无体感设备（模拟器）时光点不动，
/// 第 3 步可用「挥好了」按钮手动完成，不卡死。
struct CalibrationGuideView: View {
    let tip: CGPoint
    let angularSpeed: Double
    let calibratedTick: Int
    let diagnostic: String
    @Binding var sensitivity: Int
    let onSensitivityChange: (Int) -> Void
    let onFinish: () -> Void
    let onSkip: () -> Void

    @State private var step = 1
    @State private var swingDone = false
    @State private var minTipX: CGFloat = 0.5
    @State private var maxTipX: CGFloat = 0.5
    @FocusState private var focus: FocusTarget?

    private enum FocusTarget { case primary, skip }

    /// 试刀成功门槛：刀尖横向扫过半屏以上，且出现过明显挥动角速度
    private let swingRangeNeeded: CGFloat = 0.45
    private let swingSpeedNeeded: Double = 1.2
    @State private var sawFastSwing = false

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.07, blue: 0.16).ignoresSafeArea()
            VStack(spacing: 36) {
                Text("🎯 操作校准")
                    .font(.system(size: 56, weight: .bold))
                    .foregroundStyle(.white)
                stepDots
                stepContent
                    .frame(height: 430)
                HStack(spacing: 32) {
                    primaryButton
                    Button("跳过") { onSkip() }
                        .font(.title3)
                        .focused($focus, equals: .skip)
                }
                HStack(spacing: 16) {
                    Text("体感灵敏度：").font(.title3.bold()).foregroundStyle(.white)
                    ForEach(0..<3, id: \.self) { level in
                        Button(["低", "中", "高"][level]) {
                            sensitivity = level
                            onSensitivityChange(level)
                        }
                        .font(.title3.bold())
                        .opacity(sensitivity == level ? 1 : 0.45)
                    }
                }
                Text("按菜单键也可跳过 · 之后可在右上角「校准」重新进入")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.6))
                Text(diagnostic)
                    .font(.system(size: 20, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .padding(64)
        }
        .onAppear { focus = .primary }
        .onExitCommand { onSkip() }
        .onChange(of: calibratedTick) { _, _ in
            // 第 2 步按 Select 校准成功（RemoteMotionController 已记录中心姿态）
            if step == 2 { advance(to: 3) }
        }
        .onChange(of: tip) { _, newTip in
            guard step == 3, !swingDone else { return }
            minTipX = min(minTipX, newTip.x)
            maxTipX = max(maxTipX, newTip.x)
            if angularSpeed > swingSpeedNeeded { sawFastSwing = true }
            if sawFastSwing, maxTipX - minTipX >= swingRangeNeeded {
                swingDone = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    advance(to: 4)
                }
            }
        }
    }

    // MARK: - 步骤指示
    private var stepDots: some View {
        HStack(spacing: 16) {
            ForEach(1...4, id: \.self) { i in
                Circle()
                    .fill(i <= step ? Color.yellow : Color.white.opacity(0.3))
                    .frame(width: 18, height: 18)
            }
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case 1:
            guideCard(icon: "👆", title: "第 1 步：手指放上触控板",
                      detail: "新款遥控器没有体感传感器，用手指在触控板上滑动切水果\n手指位置就是刀尖位置，快速横扫就是一刀")
        case 2:
            guideCard(icon: "⏺️", title: "第 2 步：按 Select 继续",
                      detail: "按下遥控器触控板（Select）进入试刀\n老款遥控器/带体感手柄会同时校准倾斜中心")
        case 3:
            swingTest
        default:
            guideCard(icon: "✅", title: "校准完成！",
                      detail: "手指在触控板上快速滑动就能切水果\n老款遥控器/带体感手柄也可倾斜挥动")
        }
    }

    private func guideCard(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 28) {
            Text(icon).font(.system(size: 110))
            Text(title)
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(.white)
            Text(detail)
                .font(.title2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.85))
                .lineSpacing(10)
        }
    }

    // MARK: - 第 3 步试刀：光点跟随 + 挥幅进度
    private var swingTest: some View {
        VStack(spacing: 24) {
            Text(swingDone ? "✅ 挥动检测成功！" : "第 3 步：左右横扫试刀")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(swingDone ? .green : .white)
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 24)
                        .fill(Color.white.opacity(0.10))
                    // 中心十字参考
                    Rectangle().fill(Color.white.opacity(0.25))
                        .frame(width: 2, height: geo.size.height)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    Rectangle().fill(Color.white.opacity(0.25))
                        .frame(width: geo.size.width, height: 2)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    Text("🍉").font(.system(size: 64))
                        .position(x: geo.size.width * 0.22, y: geo.size.height * 0.5)
                    Text("🍊").font(.system(size: 64))
                        .position(x: geo.size.width * 0.78, y: geo.size.height * 0.5)
                    // 虚拟刀尖光点（tip 原点左下，SwiftUI 原点左上，y 翻转）
                    Circle()
                        .fill(swingDone ? Color.green : Color.yellow)
                        .frame(width: 34, height: 34)
                        .shadow(color: .yellow, radius: 16)
                        .position(x: geo.size.width * tip.x,
                                  y: geo.size.height * (1 - tip.y))
                }
            }
            .frame(width: 980, height: 300)
            Text(swingDone ? "刀尖跟随正常" : "光点是你的刀尖，手指在触控板上左右快速横扫切过两个水果")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    // MARK: - 主按钮（随步骤变化）
    @ViewBuilder
    private var primaryButton: some View {
        switch step {
        case 1:
            Button("指向好了，下一步") { advance(to: 2) }
                .font(.title2.bold())
                .focused($focus, equals: .primary)
        case 2:
            // 按 Select 时体感校准与按钮点击都会触发，任一路径进第 3 步（幂等）
            Button("按 Select 校准") { advance(to: 3) }
                .font(.title2.bold())
                .focused($focus, equals: .primary)
        case 3:
            Button(swingDone ? "完成" : "挥好了，完成") { advance(to: 4) }
                .font(.title2.bold())
                .focused($focus, equals: .primary)
        default:
            Button("进入游戏 🍉") { onFinish() }
                .font(.title2.bold())
                .focused($focus, equals: .primary)
        }
    }

    private func advance(to next: Int) {
        guard next > step else { return }
        if next == 3 {
            // 进试刀步时重置挥幅统计，从当前刀尖位置起算
            minTipX = tip.x
            maxTipX = tip.x
            sawFastSwing = false
            swingDone = false
        }
        withAnimation(.easeInOut(duration: 0.25)) { step = next }
        focus = .primary
    }
}
