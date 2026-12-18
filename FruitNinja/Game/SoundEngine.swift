// 改动记录：2026-12-18 新建程序合成音效（AVAudioEngine 生成波形，无外部音频文件）
import AVFoundation
import Foundation
import QuartzCore

/// 全部音效用波形合成，不依赖任何音频素材文件：
/// - 挥刀 whoosh：带通噪声扫频
/// - 切水果 splat：噪声爆裂 + 音高下滑
/// - 炸弹爆炸：低通噪声 + 低频正弦衰减
/// - 漏掉：下行提示音
/// - 连击：上行琶音（连击越高音越高）
/// - 游戏结束：三音下行
/// 预生成 PCM buffer 后用一组 AVAudioPlayerNode 轮播，可重叠播放。
final class SoundEngine {
    private let engine = AVAudioEngine()
    private let sampleRate: Double = 44_100
    private lazy var format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var started = false
    private let lock = NSLock()

    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var lastWhooshAt: TimeInterval = 0

    /// 静音开关，持久化到 UserDefaults
    var isMuted: Bool {
        get { UserDefaults.standard.bool(forKey: "fruitNinjaMuted") }
        set { UserDefaults.standard.set(newValue, forKey: "fruitNinjaMuted") }
    }

    // MARK: - 启动
    private func ensureStarted() {
        lock.lock()
        defer { lock.unlock() }
        guard !started else { return }
        for _ in 0..<8 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
        do {
            try engine.start()
            started = true
            prepareBuffers()
        } catch {
            // 音频起不来就静默玩，不影响游戏
            started = false
        }
    }

    private func prepareBuffers() {
        buffers["whoosh"] = makeWhoosh()
        buffers["splat"] = makeSplat()
        buffers["explosion"] = makeExplosion()
        buffers["miss"] = makeTone(from: 440, to: 196, duration: 0.35, volume: 0.5)
        buffers["gameover"] = makeGameOver()
        for level in 3...8 {
            buffers["combo\(level)"] = makeCombo(level: level)
        }
    }

    private func play(_ name: String, volume: Float = 1.0) {
        guard !isMuted else { return }
        ensureStarted()
        lock.lock()
        defer { lock.unlock() }
        guard started, let buffer = buffers[name], !players.isEmpty else { return }
        let player = players[nextPlayer % players.count]
        nextPlayer += 1
        player.volume = volume
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !player.isPlaying { player.play() }
    }

    // MARK: - 对外接口
    /// 挥刀声：内部限流 140ms，避免刀光每帧都响
    func playWhoosh() {
        let now = CACurrentMediaTime()
        guard now - lastWhooshAt > 0.14 else { return }
        lastWhooshAt = now
        play("whoosh", volume: 0.55)
    }

    func playSplat() { play("splat", volume: 0.9) }
    func playExplosion() { play("explosion", volume: 1.0) }
    func playMiss() { play("miss", volume: 0.7) }
    func playGameOver() { play("gameover", volume: 0.9) }

    func playCombo(level: Int) {
        play("combo\(min(max(level, 3), 8))", volume: 0.8)
    }

    // MARK: - 波形合成
    private func makeBuffer(duration: Double,
                            _ sample: (Double) -> Float) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            channel[i] = max(-1, min(1, sample(t)))
        }
        return buffer
    }

    /// 确定性伪随机噪声（避免每次生成不同）
    private func noise(_ seed: inout UInt64) -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(Int64(bitPattern: seed >> 11)) / Double(Int64.max)
    }

    private func makeWhoosh() -> AVAudioPCMBuffer? {
        var seed: UInt64 = 0x1234_5678
        var lowState = 0.0
        var highState = 0.0
        let duration = 0.22
        return makeBuffer(duration: duration) { t in
            let progress = t / duration
            // 包络：中间最响
            let envelope = sin(progress * .pi)
            // 一阶低通系数随时间扫动，模拟带通扫频
            let coeff = 0.05 + 0.35 * sin(progress * .pi)
            let n = self.noise(&seed)
            lowState += coeff * (n - lowState)
            highState += 0.02 * (lowState - highState)
            return Float((lowState - highState) * envelope * 2.4)
        }
    }

    private func makeSplat() -> AVAudioPCMBuffer? {
        var seed: UInt64 = 0x9ABC_DEF0
        var lowState = 0.0
        let duration = 0.28
        return makeBuffer(duration: duration) { t in
            let envelope = exp(-t * 16)
            let n = self.noise(&seed)
            lowState += 0.25 * (n - lowState)
            // 音高从 320Hz 滑到 90Hz 的"啪"声底
            let freq = 320 * exp(-t * 6) + 70
            let tone = sin(2 * .pi * freq * t) * 0.5
            return Float((lowState * 1.6 + tone) * envelope)
        }
    }

    private func makeExplosion() -> AVAudioPCMBuffer? {
        var seed: UInt64 = 0x5555_AAAA
        var lowState = 0.0
        let duration = 0.9
        return makeBuffer(duration: duration) { t in
            let envelope = exp(-t * 4.5)
            let n = self.noise(&seed)
            lowState += 0.06 * (n - lowState)
            let boom = sin(2 * .pi * 52 * t) * exp(-t * 3)
            return Float((lowState * 3.2 + boom * 0.8) * envelope)
        }
    }

    private func makeTone(from startFreq: Double, to endFreq: Double,
                          duration: Double, volume: Double) -> AVAudioPCMBuffer? {
        var phase = 0.0
        return makeBuffer(duration: duration) { t in
            let progress = t / duration
            let freq = startFreq * pow(endFreq / startFreq, progress)
            phase += 2 * .pi * freq / self.sampleRate
            let envelope = sin(progress * .pi)
            return Float(sin(phase) * envelope * volume)
        }
    }

    private func makeCombo(level: Int) -> AVAudioPCMBuffer? {
        // 五声音阶上行三音，连击越高起始音越高
        let scale: [Double] = [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1174.66, 1318.51]
        let base = min(level - 3, scale.count - 3)
        let notes = [scale[base], scale[base + 1], scale[base + 2]]
        let noteDuration = 0.09
        return makeBuffer(duration: noteDuration * 3 + 0.08) { t in
            let index = min(Int(t / noteDuration), 2)
            let local = t - Double(index) * noteDuration
            let envelope = exp(-local * 18)
            let tone = sin(2 * .pi * notes[index] * t)
                + 0.3 * sin(4 * .pi * notes[index] * t)
            return Float(tone * envelope * 0.45)
        }
    }

    private func makeGameOver() -> AVAudioPCMBuffer? {
        let notes: [Double] = [392.0, 329.63, 261.63]
        let noteDuration = 0.28
        return makeBuffer(duration: noteDuration * 3 + 0.15) { t in
            let index = min(Int(t / noteDuration), 2)
            let local = t - Double(index) * noteDuration
            let envelope = min(1, local * 30) * exp(-local * 5)
            let tone = sin(2 * .pi * notes[index] * t)
                + 0.25 * sin(4 * .pi * notes[index] * t)
            return Float(tone * envelope * 0.5)
        }
    }
}
