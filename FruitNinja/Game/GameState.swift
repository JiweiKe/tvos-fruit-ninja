// 改动记录：2026-12-18 新建游戏状态（分数/命/连击，供 SwiftUI HUD 观察）
// 改动记录：2026-12-22 iPhone 版提示文案（手指滑动）
// 改动记录：2026-12-19 生命数可调 3/5/10/无限，UserDefaults 记住，下局生效
import Foundation

/// HUD 状态。GameScene 在主线程回调里改这里，ContentView 观察刷新。
@MainActor
final class GameState: ObservableObject {
    @Published var score: Int = 0
    /// 生命设置：3/5/10，0=无限；记住选择，下局（reset）生效
    @Published var livesSetting: Int = {
        let v = UserDefaults.standard.integer(forKey: "fruitNinjaLives")
        return [0, 3, 5, 10].contains(v) && UserDefaults.standard.object(forKey: "fruitNinjaLives") != nil ? v : 3
    }()
    @Published var lives: Int = 3
    var isInfiniteLives: Bool { livesSetting == 0 }
    func setLivesSetting(_ v: Int) {
        livesSetting = v
        UserDefaults.standard.set(v, forKey: "fruitNinjaLives")
    }
    @Published var combo: Int = 0
    @Published var bestCombo: Int = 0
    @Published var isGameOver: Bool = false
    #if os(iOS)
    @Published var lastEvent: String = "手指滑动切水果，躲开炸弹！"
    #else
    @Published var lastEvent: String = "挥动遥控器或在触控板上滑动，切水果！"
    #endif

    func reset() {
        score = 0
        lives = isInfiniteLives ? Int.max / 2 : livesSetting
        combo = 0
        bestCombo = 0
        isGameOver = false
        #if os(iOS)
        lastEvent = "手指滑动切水果，躲开炸弹！"
        #else
        lastEvent = "挥动遥控器或在触控板上滑动，切水果！"
        #endif
    }
}
