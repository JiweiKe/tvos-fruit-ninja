// 改动记录：2026-12-18 新建 Siri 遥控器体感输入（GameController GCMotion 姿态映射虚拟刀尖）；同日加播放/暂停键静音切换
// 改动记录：2026-12-18 修复编译错误：GCQuaternion 无 roll/pitch 成员，新增四元数转欧拉角扩展
// 改动记录：2026-12-18 体感没反应根因：2021 后 Siri Remote（2/3 代，含 2022 款 4K 配的）
//   已取消加速度计与陀螺仪，GCMotion.attitude 恒为 (0,0,0,1)、rotationRate 恒为 0，
//   旧版只读 attitude 故刀尖永远在中心。改为主路=触控板手指绝对位置映射刀尖
//   （microGamepad dpad reportsAbsoluteDpadValues，新遥控器可用），
//   辅路=体感 gravity 倾斜（老遥控器/带体感手柄，attitude 不可用时也行）；
//   同时监听全部已连接控制器，不再只取第一个带 motion 的。
import Foundation
import GameController

/// 刀尖输入：触控板滑动为主，体感倾斜为辅。
///
/// 1. 触控板（新款 Siri Remote 无体感传感器，这是主路）：
///    microGamepad 的 dpad 开绝对值模式，手指在触控板上的位置（x/y 均 -1...1）
///    直接映射成屏幕刀尖，手指快速横扫即切。手指抬起时 dpad 回 (0,0)，
///    该事件忽略，避免刀尖跳回中心误切。
/// 2. 体感（老款 Siri Remote / DualShock 等带传感器设备）：
///    用 gravity 向量相对校准中心的倾斜映射刀尖——左右倾腕刀尖左右移，
///    前端抬起刀尖上移。attitude 在遥控器上不可用（恒为单位四元数），不用。
///    按 Select（buttonA）重新校准中心。
///
/// 两路共用 onBladeMove，angularSpeed 为刀尖归一化速度的等效角速度，
/// 供场景区分"挥刀"与"慢慢蹭"。无任何输入设备时本类静默。
final class RemoteMotionController {
    /// 刀尖移动回调：参数为归一化坐标（x/y 均 0...1，原点左下），由 GameScene 换算成场景坐标
    var onBladeMove: ((_ normalized: CGPoint, _ angularSpeed: Double) -> Void)?
    /// 按 Select 校准完成回调（可用来提示用户）
    var onCalibrated: (() -> Void)?
    /// 按播放/暂停键（microGamepad buttonX）静音切换回调
    var onMuteToggle: (() -> Void)?

    private var controllers: [GCController] = []
    private var observers: [NSObjectProtocol] = []
    /// 体感校准中心（gravity 向量），首次收到数据或按 Select 时记录
    private var centerGravity: GCAcceleration?
    /// 上一刀尖位置与时间，用于算等效角速度
    private var lastTip: CGPoint?
    private var lastTipTime: TimeInterval = 0

    /// 触控板灵敏度：手指到触控板边缘（±1）时刀尖超出屏幕边缘，保证能扫满全屏
    private let padGain: Double = 0.68
    /// 体感灵敏度：gravity 分量变化 0.45g 约对应刀尖从中心到边缘
    private let tiltGain: Double = 1.15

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
            if let c = note.object as? GCController { self?.detach(c) }
        })
        // 已连接的全部接上（遥控器开机即连；手柄可能同时连着，不能只取第一个）
        GCController.controllers().forEach { attach($0) }
        // 顺带发现尚未连接的蓝牙手柄（已配对的会自动连上并走 DidConnect）
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
    }

    func stop() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        controllers.forEach { clearHandlers($0) }
        controllers.removeAll()
    }

    private func attach(_ c: GCController) {
        guard !controllers.contains(where: { $0 === c }) else { return }
        controllers.append(c)

        // 主路：触控板手指绝对位置 -> 刀尖
        if let micro = c.microGamepad {
            micro.reportsAbsoluteDpadValues = true
            micro.allowsRotation = false
            micro.dpad.valueChangedHandler = { [weak self] _, x, y in
                // 手指抬起回 (0,0)，忽略，避免刀尖跳回中心
                guard x != 0 || y != 0 else { return }
                guard let self else { return }
                let tip = CGPoint(
                    x: self.clamp01(0.5 + Double(x) * self.padGain),
                    y: self.clamp01(0.5 + Double(y) * self.padGain)
                )
                self.emit(tip)
            }
            // Select 键重新校准体感中心（触控板路不需要校准，回调照常发给指引页）
            micro.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed, let self else { return }
                if let m = c.motion, m.hasGravityAndUserAcceleration {
                    self.centerGravity = m.gravity
                }
                self.onCalibrated?()
            }
            // 播放/暂停键切换静音（菜单键在 tvOS 是返回/退出系统行为，不占用）
            micro.buttonX.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                self?.onMuteToggle?()
            }
        }
        // 手柄 A 键同样校准
        c.extendedGamepad?.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed, let self else { return }
            if let m = c.motion, m.hasGravityAndUserAcceleration {
                self.centerGravity = m.gravity
            }
            self.onCalibrated?()
        }

        // 辅路：体感 gravity 倾斜 -> 刀尖（新款遥控器无传感器，motion 为 nil 或无数据）
        if let motion = c.motion, motion.hasGravityAndUserAcceleration {
            if motion.sensorsRequireManualActivation {
                motion.sensorsActive = true
            }
            motion.valueChangedHandler = { [weak self] m in
                self?.handle(motion: m)
            }
        }
    }

    private func detach(_ c: GCController) {
        clearHandlers(c)
        controllers.removeAll { $0 === c }
    }

    private func clearHandlers(_ c: GCController) {
        c.motion?.valueChangedHandler = nil
        c.microGamepad?.dpad.valueChangedHandler = nil
        c.microGamepad?.buttonA.pressedChangedHandler = nil
        c.microGamepad?.buttonX.pressedChangedHandler = nil
        c.extendedGamepad?.buttonA.pressedChangedHandler = nil
    }

    private func handle(motion m: GCMotion) {
        let g = m.gravity
        // 全零说明该设备实际不报体感数据（新款遥控器），不产生刀尖
        guard g.x != 0 || g.y != 0 || g.z != 0 else { return }
        if centerGravity == nil { centerGravity = g }
        guard let center = centerGravity else { return }

        // 左右倾腕：gravity.x 变化 -> 刀尖左右；前端抬起：gravity.y 变负 -> 刀尖上移
        let tip = CGPoint(
            x: clamp01(0.5 + (g.x - center.x) * tiltGain),
            y: clamp01(0.5 - (g.y - center.y) * tiltGain)
        )
        emit(tip)
    }

    /// 统一出口：算刀尖移动速度作为等效角速度（归一化距离/秒，横扫全屏约 3~6）
    private func emit(_ tip: CGPoint) {
        let now = ProcessInfo.processInfo.systemUptime
        var speed = 0.0
        if let last = lastTip {
            let dt = max(now - lastTipTime, 0.001)
            let dist = hypot(tip.x - last.x, tip.y - last.y)
            speed = Double(dist) / dt
        }
        lastTip = tip
        lastTipTime = now
        onBladeMove?(tip, speed)
    }

    private func clamp01(_ v: Double) -> Double { min(1, max(0, v)) }
}
