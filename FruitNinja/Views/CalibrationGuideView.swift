// 改动记录：2026-12-19 11:32 校准重做（用户要求）：去掉遥控器校准步骤，改为手柄复杂校准单页——
//   实时刀尖光点+轨迹、上下左右/斜向 8 方向逐个引导打勾（须回中后测下一方向）、
//   灵敏度低/中/高实时调、ua/rr 实时数值条、按手柄 A 键回中校准。
// 改动记录：2026-12-18 新建首次进入校准指引；同日试刀改触控板横扫；2026-12-19 加诊断小字与灵敏度选择（旧版四步已废弃）
import SwiftUI

/// 手柄体感校准（全屏覆盖，游戏在后面暂停）。
///
/// 左侧测试区：刀尖光点实时跟随 + 最近轨迹，8 个方向目标逐个引导——
/// 当前方向高亮，挥到该方向打勾，刀尖回中后自动测下一方向。
/// 右侧：ua（平移加速度）/rr（转动角速度）六轴实时数值条。
/// 手柄指向屏幕中心按 A 键 = 回中校准（中心姿态+刀尖归中）。
/// 遥控器不需要校准，触控板滑动在游戏里直接可用；无手柄时点「完成」即可进游戏。
struct CalibrationGuideView: View {
    let tip: CGPoint
    let angularSpeed: Double
    let calibratedTick: Int
    let diagnostic: String
    let sample: MotionSample
    @Binding var sensitivity: Int
    let onSensitivityChange: (Int) -> Void
    let onFinish: () -> Void
    let onSkip: () -> Void

    /// 8 方向：名称、箭头、单位向量（tip 坐标原点左下，y 向上为正）
    private struct Direction: Identifiable {
        let id: Int
        let name: String
        let arrow: String
        let dx: Double
        let dy: Double
    }
    private let directions: [Direction] = [
        .init(id: 0, name: "右", arrow: "➡️", dx: 1, dy: 0),
        .init(id: 1, name: "左", arrow: "⬅️", dx: -1, dy: 0),
        .init(id: 2, name: "上", arrow: "⬆️", dx: 0, dy: 1),
        .init(id: 3, name: "下", arrow: "⬇️", dx: 0, dy: -1),
        .init(id: 4, name: "右上", arrow: "↗️", dx: 0.707, dy: 0.707),
        .init(id: 5, name: "左上", arrow: "↖️", dx: -0.707, dy: 0.707),
        .init(id: 6, name: "右下", arrow: "↘️", dx: 0.707, dy: -0.707),
        .init(id: 7, name: "左下", arrow: "↙️", dx: -0.707, dy: -0.707),
    ]

    @State private var done: Set<Int> = []
    @State private var current = 0
    @State private var needRecenter = false
    @State private var trail: [CGPoint] = []
    @State private var recenterFlash = false
    @FocusState private var focus: FocusTarget?
    private enum FocusTarget { case finish, restart, skip }

    private var allDone: Bool { done.count == directions.count }
    /// 挥到方向的判定：刀尖离中心距离够大且方向夹角够小（斜向门槛略低）
    private func reached(_ d: Direction, tip: CGPoint) -> Bool {
        let vx = Double(tip.x) - 0.5
        let vy = Double(tip.y) - 0.5
        let dist = hypot(vx, vy)
        let threshold = (d.dx != 0 && d.dy != 0) ? 0.20 : 0.26
        guard dist >= threshold else { return false }
        let dot = (vx * d.dx + vy * d.dy) / dist
        return dot > 0.82 // 夹角约 <35°
    }
    private var nearCenter: Bool {
        hypot(Double(tip.x) - 0.5, Double(tip.y) - 0.5) < 0.13
    }

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.07, blue: 0.16).ignoresSafeArea()
            VStack(spacing: 22) {
                HStack(spacing: 28) {
                    Text("🎮 手柄校准")
                        .font(.system(size: 48, weight: .bold))
                        .foregroundStyle(.white)
                    Text(instruction)
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(allDone ? .green : .yellow)
                    Spacer()
                    Text("进度 \(done.count)/8")
                        .font(.title2.bold())
                        .foregroundStyle(.white.opacity(0.85))
                }
                HStack(alignment: .top, spacing: 28) {
                    testArea
                    sidePanel
                }
                bottomBar
                Text(diagnostic)
                    .font(.system(size: 18, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 56)
            .padding(.vertical, 36)
        }
        .onAppear { focus = .finish }
        .onExitCommand { onSkip() }
        .onChange(of: calibratedTick) { _, _ in
            // 按 A 回中校准成功：闪一下提示，轨迹清空
            trail.removeAll()
            recenterFlash = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { recenterFlash = false }
        }
        .onChange(of: tip) { _, newTip in
            if trail.last.map({ hypot($0.x - newTip.x, $0.y - newTip.y) > 0.004 }) ?? true {
                trail.append(newTip)
                if trail.count > 45 { trail.removeFirst(trail.count - 45) }
            }
            guard !allDone else { return }
            if needRecenter {
                if nearCenter { needRecenter = false }
                return
            }
            let d = directions[current]
            if reached(d, tip: newTip) {
                done.insert(d.id)
                if let next = directions.first(where: { !done.contains($0.id) }) {
                    current = next.id
                    needRecenter = true
                }
            }
        }
    }

    private var instruction: String {
        if allDone { return "✅ 8 个方向全部通过！" }
        if needRecenter { return "刀尖回中后测下一方向…" }
        let d = directions[current]
        return "向\(d.name)挥 \(d.arrow)"
    }

    // MARK: - 左侧测试区：光点+轨迹+方向目标
    private var testArea: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 24).fill(Color.white.opacity(0.08))
                // 网格
                ForEach(1..<4, id: \.self) { i in
                    Rectangle().fill(Color.white.opacity(0.10))
                        .frame(width: 1.5, height: h)
                        .position(x: w * CGFloat(i) / 4, y: h / 2)
                    Rectangle().fill(Color.white.opacity(0.10))
                        .frame(width: w, height: 1.5)
                        .position(x: w / 2, y: h * CGFloat(i) / 4)
                }
                // 中心圈（回中判定区）
                Circle().stroke(Color.white.opacity(0.35), lineWidth: 2)
                    .frame(width: w * 0.26, height: w * 0.26)
                    .position(x: w / 2, y: h / 2)
                Text("中心").font(.callout).foregroundStyle(.white.opacity(0.5))
                    .position(x: w / 2, y: h / 2 + w * 0.16)
                // 8 方向目标
                ForEach(directions) { d in
                    targetChip(d)
                        .position(x: w * (0.5 + CGFloat(d.dx) * 0.42),
                                  y: h * (0.5 - CGFloat(d.dy) * 0.40))
                }
                // 轨迹
                Path { path in
                    guard let first = trail.first else { return }
                    path.move(to: CGPoint(x: w * first.x, y: h * (1 - first.y)))
                    for p in trail.dropFirst() {
                        path.addLine(to: CGPoint(x: w * p.x, y: h * (1 - p.y)))
                    }
                }
                .stroke(Color.cyan.opacity(0.75),
                        style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                // 刀尖光点
                Circle()
                    .fill(allDone ? Color.green : Color.yellow)
                    .frame(width: 36, height: 36)
                    .shadow(color: .yellow, radius: 18)
                    .position(x: w * tip.x, y: h * (1 - tip.y))
            }
        }
        .frame(width: 1180, height: 640)
    }

    private func targetChip(_ d: Direction) -> some View {
        let isDone = done.contains(d.id)
        let isCurrent = !allDone && current == d.id && !needRecenter
        return Text(isDone ? "✅" : d.arrow)
            .font(.system(size: 44))
            .frame(width: 92, height: 92)
            .background(
                (isDone ? Color.green.opacity(0.35)
                 : isCurrent ? Color.yellow.opacity(0.45)
                 : Color.white.opacity(0.12)),
                in: Circle())
            .overlay(Circle().stroke(isCurrent ? Color.yellow : .clear, lineWidth: 4))
            .scaleEffect(isCurrent ? 1.18 : 1)
    }

    // MARK: - 右侧面板：数值条+灵敏度+回中
    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(sample.controllerName)
                .font(.title3.bold()).foregroundStyle(.white)
                .lineLimit(1)
            Text("平移加速度 ua (g)").font(.callout.bold()).foregroundStyle(.white.opacity(0.7))
            valueBar("x", sample.uax, scale: 1.5, color: .cyan)
            valueBar("y", sample.uay, scale: 1.5, color: .cyan)
            valueBar("z", sample.uaz, scale: 1.5, color: .cyan)
            Text("转动角速度 rr (rad/s)").font(.callout.bold()).foregroundStyle(.white.opacity(0.7))
            valueBar("x", sample.rrx, scale: 6, color: .orange)
            valueBar("y", sample.rry, scale: 6, color: .orange)
            valueBar("z", sample.rrz, scale: 6, color: .orange)
            Text(String(format: "刀尖 (%.2f, %.2f) 速度 %.1f",
                        Double(tip.x), Double(tip.y), angularSpeed))
                .font(.system(size: 22, design: .monospaced))
                .foregroundStyle(.white.opacity(0.8))
            Divider().background(.white.opacity(0.3))
            Text(recenterFlash ? "✅ 已回中校准" : "手柄指向屏幕中心，按 A 键回中校准")
                .font(.title3.bold())
                .foregroundStyle(recenterFlash ? .green : .white)
            HStack(spacing: 12) {
                Text("灵敏度").font(.title3.bold()).foregroundStyle(.white)
                ForEach(0..<3, id: \.self) { level in
                    Button(["低", "中", "高"][level]) {
                        sensitivity = level
                        onSensitivityChange(level)
                    }
                    .font(.title3.bold())
                    .opacity(sensitivity == level ? 1 : 0.4)
                }
            }
            Text("挥不动/幅度小就调高；乱飘调低。\n遥控器不用校准，触控板滑动直接切。")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.65))
                .lineSpacing(6)
        }
        .padding(28)
        .frame(width: 520, height: 640, alignment: .topLeading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 24))
    }

    /// 双向数值条：中心为零，左右伸长
    private func valueBar(_ label: String, _ value: Double, scale: Double, color: Color) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 22, design: .monospaced).bold())
                .foregroundStyle(.white).frame(width: 26)
            GeometryReader { geo in
                let half = geo.size.width / 2
                let frac = min(max(value / scale, -1), 1)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.12))
                    Rectangle().fill(Color.white.opacity(0.4))
                        .frame(width: 2).offset(x: half - 1)
                    RoundedRectangle(cornerRadius: 6).fill(color)
                        .frame(width: abs(frac) * half)
                        .offset(x: frac >= 0 ? half : half - abs(frac) * half)
                }
            }
            .frame(height: 22)
            Text(String(format: "%+.2f", value))
                .font(.system(size: 22, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 92, alignment: .trailing)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 28) {
            Button(allDone ? "进入游戏 🍉" : "完成，进入游戏") { onFinish() }
                .font(.title2.bold())
                .focused($focus, equals: .finish)
            Button("重新测试") {
                done.removeAll()
                current = 0
                needRecenter = false
                trail.removeAll()
            }
            .font(.title3)
            .focused($focus, equals: .restart)
            Button("跳过") { onSkip() }
                .font(.title3)
                .focused($focus, equals: .skip)
            Spacer()
            Text("菜单键也可退出校准")
                .font(.callout).foregroundStyle(.white.opacity(0.55))
        }
    }
}
