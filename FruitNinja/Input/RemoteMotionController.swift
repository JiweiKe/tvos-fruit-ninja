// 改动记录：2026-12-19 11:32 手柄复杂校准：新增 MotionSample 实时 ua/rr/g 数值回调（20Hz节流）；手柄A键回中同时重置刀尖到中心
// 改动记录：2026-12-19 10:44 真机X轴反取反、垂直轴补强、降延迟（弹簧14->7/阻尼4.5->3/速度封顶6）
// 改动记录：2026-12-18 新建 Siri 遥控器体感输入（GameController GCMotion 姿态映射虚拟刀尖）；同日加播放/暂停键静音切换
// 改动记录：2026-12-18 修复编译错误：GCQuaternion 无 roll/pitch 成员，新增四元数转欧拉角扩展
// 改动记录：2026-12-18 体感没反应根因：2021 后 Siri Remote（2/3 代，含 2022 款 4K 配的）
//   已取消加速度计与陀螺仪，GCMotion.attitude 恒为 (0,0,0,1)、rotationRate 恒为 0，
//   旧版只读 attitude 故刀尖永远在中心。改为主路=触控板手指绝对位置映射刀尖
//   （microGamepad dpad reportsAbsoluteDpadValues，新遥控器可用），
//   辅路=体感 gravity 倾斜（老遥控器/带体感手柄，attitude 不可用时也行）；
//   同时监听全部已连接控制器，不再只取第一个带 motion 的。
// 改动记录：2026-12-19 山弯 Q34B 手柄 S 档挥动仍没反应：去掉 hasGravityAndUserAcceleration
//   门槛，只要有 motion 就挂回调并 sensorsActive=true（Switch 模式手柄可能只报
//   acceleration/rotationRate、不报 gravity 分解）；刀尖改 userAcceleration+rotationRate
//   积分映射（平移挥动也有反应），gravity 倾斜作回中弹簧；校准页加 motion 诊断小字。
// 改动记录：2026-12-19 10:30 平挥动作小、转动才灵敏：ua平移权重7.7->20.0（约2.6倍），ua死区0.03->0.015防吃小信号
// 改动记录：2026-12-19 真机挥动有反应但幅度小：ua/rr 积分增益提至约 3.5 倍
//   （ua 2.2->7.7、rr 0.55->1.93），阻尼放宽，灵敏度低/中/高三档可调并记住。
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
/// 手柄体感实时采样（校准页数值条用）
struct MotionSample {
    var controllerName = "未连接"
    var uax = 0.0, uay = 0.0, uaz = 0.0
    var rrx = 0.0, rry = 0.0, rrz = 0.0
    var gx = 0.0, gy = 0.0, gz = 0.0
}

final class RemoteMotionController {
    /// 刀尖移动回调：参数为归一化坐标（x/y 均 0...1，原点左下），由 GameScene 换算成场景坐标
    var onBladeMove: ((_ normalized: CGPoint, _ angularSpeed: Double) -> Void)?
    /// 按 Select 校准完成回调（可用来提示用户）
    var onCalibrated: (() -> Void)?
    /// 按播放/暂停键（microGamepad buttonX）静音切换回调
    var onMuteToggle: (() -> Void)?
    /// motion 诊断文本回调（校准页小字，节流约 4 次/秒）
    var onDiagnostic: ((String) -> Void)?
    /// 实时 ua/rr/g 采样回调（校准页数值条，节流约 20 次/秒）
    var onMotionSample: ((MotionSample) -> Void)?

    private var controllers: [GCController] = []
    private var observers: [NSObjectProtocol] = []
    /// 体感校准中心（gravity 向量），首次收到数据或按 Select 时记录
    private var centerGravity: GCAcceleration?
    /// 上一刀尖位置与时间，用于算等效角速度
    private var lastTip: CGPoint?
    private var lastTipTime: TimeInterval = 0

    /// 触控板灵敏度：手指到触控板边缘（±1）时刀尖超出屏幕边缘，保证能扫满全屏
    private let padGain: Double = 0.68
    /// 体感灵敏度：gravity 分量变化约 0.33g 对应刀尖从中心到边缘
    private let tiltGain: Double = 1.5
    /// 灵敏度档位 0=低 1=中（默认） 2=高，UserDefaults 记住；中档即新基准增益
    var sensitivityLevel: Int = {
        let v = UserDefaults.standard.integer(forKey: "fruitNinjaMotionSensitivity")
        return [0, 1, 2].contains(v)
            && UserDefaults.standard.object(forKey: "fruitNinjaMotionSensitivity") != nil ? v : 1
    }()
    private var sensitivityMultiplier: Double {
        [0.55, 1.0, 1.7][min(max(sensitivityLevel, 0), 2)]
    }
    /// 体感积分刀尖状态（归一化坐标与速度）
    private var motionTip = CGPoint(x: 0.5, y: 0.5)
    private var motionVel = CGPoint.zero
    private var lastMotionTime: TimeInterval = 0
    private var motionCallbackCount = 0
    private var lastDiagTime: TimeInterval = 0
    private var lastDiagText = "motion: 未连接"
    private var lastSampleTime: TimeInterval = 0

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
                self.motionTip = tip
                self.motionVel = .zero
                self.emit(tip)
            }
            // Select 键重新校准体感中心（触控板路不需要校准，回调照常发给指引页）
            micro.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed, let self else { return }
                if let m = c.motion {
                    self.centerGravity = m.gravity
                }
                self.motionTip = CGPoint(x: 0.5, y: 0.5)
                self.motionVel = .zero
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
            if let m = c.motion {
                self.centerGravity = m.gravity
            }
            self.motionTip = CGPoint(x: 0.5, y: 0.5)
            self.motionVel = .zero
            self.onCalibrated?()
        }

        // 辅路：体感 -> 刀尖。只要有 motion 就挂回调并开传感器，不设
        // hasGravityAndUserAcceleration 门槛：Switch 模式手柄（如山弯 Q34B S 档）
        // 可能只报 acceleration/rotationRate，该标志为 false 时旧版直接不挂回调，
        // 挥动毫无反应。新款遥控器 motion 为 nil 或全零，handle 里自然过滤。
        if let motion = c.motion {
            motion.sensorsActive = true
            motion.valueChangedHandler = { [weak self] m in
                self?.handle(motion: m, controller: c)
            }
        }
        emitDiagnostic(force: true)
    }

    private func detach(_ c: GCController) {
        clearHandlers(c)
        controllers.removeAll { $0 === c }
        emitDiagnostic(force: true)
    }

    private func clearHandlers(_ c: GCController) {
        c.motion?.valueChangedHandler = nil
        c.microGamepad?.dpad.valueChangedHandler = nil
        c.microGamepad?.buttonA.pressedChangedHandler = nil
        c.microGamepad?.buttonX.pressedChangedHandler = nil
        c.extendedGamepad?.buttonA.pressedChangedHandler = nil
    }

    private func handle(motion m: GCMotion, controller c: GCController) {
        motionCallbackCount += 1
        emitDiagnostic(controller: c, motion: m)
        let g = m.gravity
        let ua = m.userAcceleration
        let rr = m.rotationRate
        let hasGravity = g.x != 0 || g.y != 0 || g.z != 0
        // 全零说明该设备实际不报体感数据（新款遥控器），不产生刀尖
        guard hasGravity || ua.x != 0 || ua.y != 0 || ua.z != 0
                || rr.x != 0 || rr.y != 0 || rr.z != 0 else { return }
        if hasGravity, centerGravity == nil { centerGravity = g }
        let sampleNow = ProcessInfo.processInfo.systemUptime
        if sampleNow - lastSampleTime >= 0.05 {
            lastSampleTime = sampleNow
            onMotionSample?(MotionSample(
                controllerName: c.vendorName ?? c.productCategory,
                uax: ua.x, uay: ua.y, uaz: ua.z,
                rrx: rr.x, rry: rr.y, rrz: rr.z,
                gx: g.x, gy: g.y, gz: g.z))
        }

        // 积分映射：userAcceleration（平移挥动）+ rotationRate（转动挥动）
        // 共同驱动刀尖速度，gravity 倾斜作回中弹簧，松手/静止自动回中附近。
        let now = ProcessInfo.processInfo.systemUptime
        let dt = lastMotionTime == 0 ? 1.0 / 60.0 : min(max(now - lastMotionTime, 0.001), 0.05)
        lastMotionTime = now
        // 手柄坐标：x 右、y 上（前端）；yaw=绕 y 轴左右转，pitch=绕 x 轴上下转
        // 增益为旧版约 3.5 倍（真机幅度太小），小信号死区防放大静止噪声
        let gain = sensitivityMultiplier
        var ax = -(deadzone(ua.x, 0.015) * 20.0 + deadzone(rr.y, 0.05) * 1.93) * gain // 真机X反了取反
        var ay = (deadzone(ua.y, 0.015) * 28.0 + deadzone(ua.z, 0.015) * 12.0 - deadzone(rr.x, 0.03) * 3.2) * gain // 垂直补强ua.y/ua.z/rr.x
        if hasGravity, let center = centerGravity {
            // 倾斜目标点弹簧：左右倾腕目标左右移，前端抬起目标上移
            let tx = 0.5 - (g.x - center.x) * tiltGain * gain
            let ty = 0.5 - (g.y - center.y) * tiltGain * gain
            ax += (tx - Double(motionTip.x)) * 7.0
            ay += (ty - Double(motionTip.y)) * 7.0
        } else {
            // 无 gravity 分解时弱回中，防积分漂移钉边
            ax += (0.5 - Double(motionTip.x)) * 1.5
            ay += (0.5 - Double(motionTip.y)) * 3.0
        }
        motionVel.x += ax * dt
        motionVel.y += ay * dt
        // 速度封顶约 4 屏/秒，防猛挥刀尖瞬移跳过水果
        motionVel.x = min(max(motionVel.x, -6), 6)
        motionVel.y = min(max(motionVel.y, -6), 6)
        let damping = exp(-3.0 * dt) // 阻尼放宽，挥动行程更长
        motionVel.x *= damping
        motionVel.y *= damping
        motionTip.x = clamp01(Double(motionTip.x) + Double(motionVel.x) * dt)
        motionTip.y = clamp01(Double(motionTip.y) + Double(motionVel.y) * dt)
        if motionTip.x <= 0 || motionTip.x >= 1 { motionVel.x = 0 }
        if motionTip.y <= 0 || motionTip.y >= 1 { motionVel.y = 0 }
        emit(motionTip)
    }

    /// 诊断文本：每个控制器的 motion 能力与最近数据，校准页小字显示
    private func emitDiagnostic(controller c: GCController? = nil, motion m: GCMotion? = nil, force: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        guard force || now - lastDiagTime >= 0.25 else { return }
        lastDiagTime = now
        if controllers.isEmpty {
            lastDiagText = "motion诊断: 无控制器"
        } else {
            lastDiagText = controllers.map { ctl in
                let name = ctl.vendorName ?? ctl.productCategory
                guard let mo = ctl.motion else { return "\(name): motion=nil" }
                var line = "\(name): motion有 gravity分解=\(mo.hasGravityAndUserAcceleration ? "是" : "否") sensorsActive=\(mo.sensorsActive ? "是" : "否") 回调=\(motionCallbackCount)"
                if ctl === c, let mm = m {
                    line += String(format: " ua=(%.2f,%.2f,%.2f) rr=(%.2f,%.2f,%.2f) g=(%.2f,%.2f,%.2f)",
                                   mm.userAcceleration.x, mm.userAcceleration.y, mm.userAcceleration.z,
                                   mm.rotationRate.x, mm.rotationRate.y, mm.rotationRate.z,
                                   mm.gravity.x, mm.gravity.y, mm.gravity.z)
                }
                return line
            }.joined(separator: " | ")
        }
        onDiagnostic?(lastDiagText)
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
    private func deadzone(_ v: Double, _ threshold: Double) -> Double {
        abs(v) < threshold ? 0 : v
    }
}
