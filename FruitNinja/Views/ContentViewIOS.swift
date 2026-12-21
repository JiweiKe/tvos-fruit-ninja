// 改动记录：2026-12-22 新建 iPhone 竖屏界面：开始页/HUD（分数·连击·生命·静音·暂停）/结束重开，手指滑动划切
#if os(iOS)
import SwiftUI
import UIKit
import SpriteKit

struct ContentView: View {
    @StateObject private var state = GameState()
    @State private var isMuted = UserDefaults.standard.bool(forKey: "fruitNinjaMuted")
    @State private var started = false
    @State private var paused = false
    @State private var scene: GameScene = {
        // 竖屏逻辑坐标接近 iPhone 长宽比，aspectFill 不裁切玩法区
        let scene = GameScene(size: CGSize(width: 900, height: 1950))
        scene.scaleMode = .aspectFill
        scene.isPaused = true // 开始页期间不抛水果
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
                    .font(.headline.bold())
                    .foregroundStyle(.white)
                    .shadow(radius: 4)
                    .padding(.bottom, 12)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            if !started {
                startOverlay
            } else if paused && !state.isGameOver {
                pauseOverlay
            } else if state.isGameOver {
                gameOverOverlay
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true // 游戏全程防息屏
            scene.state = state
            scene.onMuteChanged = { muted in isMuted = muted }
        }
    }

    private var hud: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("得分 \(state.score)")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                Text(state.combo >= 1 ? "连击 ×\(state.combo)" : "连击 —")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white.opacity(0.8))
            }
            Spacer()
            Text(heartsText)
                .font(.system(size: 20))
            Button(isMuted ? "🔇" : "🔊") { scene.toggleMute() }
                .font(.system(size: 22))
                .padding(8)
                .background(.white.opacity(0.18), in: Circle())
            if started && !state.isGameOver {
                Button(paused ? "▶️" : "⏸️") { setPaused(!paused) }
                    .font(.system(size: 20))
                    .padding(8)
                    .background(.white.opacity(0.18), in: Circle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 18))
    }

    private var heartsText: String {
        if state.isInfiniteLives { return "❤️∞" }
        return String(repeating: "❤️", count: max(0, min(state.lives, 5)))
            + (state.lives > 5 ? "×\(state.lives)" : "")
    }

    private func setPaused(_ value: Bool) {
        paused = value
        scene.isPaused = value
    }

    private var livesPicker: some View {
        HStack(spacing: 10) {
            Text("生命").font(.headline).foregroundStyle(.white)
            ForEach([3, 5, 10, 0], id: \.self) { v in
                Button(v == 0 ? "无限" : "\(v)") { state.setLivesSetting(v) }
                    .font(.headline.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.white.opacity(state.livesSetting == v ? 0.4 : 0.14),
                                in: Capsule())
            }
        }
    }

    private var startOverlay: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 22) {
                Text("🍉 水果忍者")
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(.white)
                Text("手指滑动切水果\n漏掉或切到炸弹扣 1 命")
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.9))
                livesPicker
                Button("开始游戏") {
                    scene.restart()
                    started = true
                    setPaused(false)
                }
                .font(.title2.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 40)
                .padding(.vertical, 14)
                .background(.green.opacity(0.85), in: Capsule())
            }
            .padding(32)
        }
    }

    private var pauseOverlay: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 22) {
                Text("已暂停")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(.white)
                Button("继续") { setPaused(false) }
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 40)
                    .padding(.vertical, 14)
                    .background(.green.opacity(0.85), in: Capsule())
                Button("重新开始") {
                    scene.restart()
                    setPaused(false)
                }
                .font(.headline.bold())
                .foregroundStyle(.white.opacity(0.9))
            }
            .padding(32)
        }
    }

    private var gameOverOverlay: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(spacing: 22) {
                Text("游戏结束")
                    .font(.system(size: 42, weight: .bold))
                    .foregroundStyle(.white)
                Text("得分 \(state.score) · 最高连击 ×\(state.bestCombo)")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.9))
                livesPicker
                Button("再来一局") {
                    scene.restart()
                    setPaused(false)
                }
                .font(.title2.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 40)
                .padding(.vertical, 14)
                .background(.green.opacity(0.85), in: Capsule())
            }
            .padding(32)
        }
    }
}
#endif
