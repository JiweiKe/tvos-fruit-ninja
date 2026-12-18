// 改动记录：2026-12-18 新建 Siri 遥控器体感输入（GameController GCMotion 姿态映射虚拟刀尖）；同日加播放/暂停键静音切换
// 改动记录：2026-12-18 修复编译错误：GCQuaternion 无 roll/pitch 成员，新增四元数转欧拉角扩展
import Foundation
import GameController

/// Siri 遥控器挥动输入。
///
/// 原理：遥控器没有绝对位置，只有姿态。把姿态角（roll/pitch）相对校准中心
/// 映射到屏幕坐标得到"虚拟刀尖"，挥动时刀尖在屏幕上划出轨迹，与触控板滑动
/// 共用同一套切判定。按遥控器 Select（buttonA）重新校准中心姿态。
///
/// 注意：tvOS 上 Siri Remote 以 GCController 形式出现，motion 为 GCMotion；
/// 若连了游戏手柄且带 motion，同样可用。无体感设备时本类静默，触控板照常玩。
final class RemoteMotionController {
    /// 刀尖移动回调：参数为归一化坐标（x/y 均 0...1，原点左下），由 GameScene 换算成场景坐标
    var onBladeMove: ((_ normalized: CGPoint, _ angularSpeed: Double) -> Void)?
    /// 按 Select 校准完成回调（可用来提示用户）
    var onCalibrated: (() -> Void)?
    /// 按播放/暂停键（microGamepad buttonX）静音切换回调
    var onMuteToggle: (() -> Void)?

    private var controller: GCController?
    private var centerRoll: Double?
    private var centerPitch: Double?
    private var observers: [NSObjectProtocol] = []

    /// 姿态角映射范围：偏离中心 ±0.55 弧度约对应到屏幕边缘
    private let angleRange: Double = 0.55

    func start() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .GCControllerDidConnect, object: nil, queue: .main
        ) { [weak self] note in
            if let c = note.object as? GCController { self?.attach(c) }
        })
        observers.append(center.addObserver(
            forName: .GCControllerDidDisconnect, object: nil, queue: .main
        ) { [weak self] note in
            if let c = note.object as? GCController, c === self?.controller {
                self?.controller = nil
                self?.centerRoll = nil
                self?.centerPitch = nil
            }
        })
        // 已连接的（遥控器通常开机即连）
        for c in GCController.controllers() where c.motion != nil {
            attach(c)
            break
        }
    }

    func stop() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        controller?.motion?.valueChangedHandler = nil
        controller = nil
    }

    private func attach(_ c: GCController) {
        guard let motion = c.motion else { return }
        controller = c
        centerRoll = nil
        centerPitch = nil
        motion.sensorsActive = true
        motion.valueChangedHandler = { [weak self] m in
            self?.handle(motion: m)
        }
        // Select 键重新校准中心姿态（microGamepad 是 Siri 遥控器的形态）
        c.microGamepad?.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed, let self, let m = self.controller?.motion else { return }
            self.centerRoll = m.attitude.roll
            self.centerPitch = m.attitude.pitch
            self.onCalibrated?()
        }
        // 播放/暂停键切换静音（菜单键在 tvOS 是返回/退出系统行为，不占用）
        c.microGamepad?.buttonX.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            self?.onMuteToggle?()
        }
    }

    private func handle(motion m: GCMotion) {
        let roll = m.attitude.roll
        let pitch = m.attitude.pitch
        // 首次收到数据时以当前姿态为中心
        if centerRoll == nil { centerRoll = roll }
        if centerPitch == nil { centerPitch = pitch }
        guard let cr = centerRoll, let cp = centerPitch else { return }

        // roll 左右倾 -> x；pitch 前后倾 -> y（向前倾刀尖上移，符号按实机手感可翻）
        let nx = clamp01(0.5 + (roll - cr) / (2 * angleRange))
        let ny = clamp01(0.5 - (pitch - cp) / (2 * angleRange))

        let r = m.rotationRate
        let angularSpeed = sqrt(r.x * r.x + r.y * r.y + r.z * r.z)
        onBladeMove?(CGPoint(x: nx, y: ny), angularSpeed)
    }

    private func clamp01(_ v: Double) -> Double { min(1, max(0, v)) }
}

/// GCQuaternion 只有 x/y/z/w，欧拉角需自己换算（标准四元数转欧拉，ZYX 顺序）。
extension GCQuaternion {
    /// 绕 x 轴转角（前后倾），弧度
    var pitch: Double {
        let sinp = 2 * (w * y - z * x)
        if abs(sinp) >= 1 { return copysign(.pi / 2, sinp) }
        return asin(sinp)
    }
    /// 绕 z 轴转角（左右倾），弧度
    var roll: Double {
        atan2(2 * (w * z + x * y), 1 - 2 * (y * y + z * z))
    }
}
