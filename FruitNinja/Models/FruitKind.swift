// 改动记录：2026-12-18 新建水果/炸弹种类模型（emoji+底色+分值）
import SpriteKit

/// 抛射物种类：6 种水果 + 炸弹。外观用 emoji 叠在圆形底上，不依赖图片素材。
enum FruitKind: CaseIterable {
    case watermelon
    case orange
    case apple
    case banana
    case strawberry
    case peach
    case bomb

    var emoji: String {
        switch self {
        case .watermelon: return "🍉"
        case .orange: return "🍊"
        case .apple: return "🍎"
        case .banana: return "🍌"
        case .strawberry: return "🍓"
        case .peach: return "🍑"
        case .bomb: return "💣"
        }
    }

    /// 圆形底色（emoji 边缘留一圈色，电视上更醒目）
    var discColor: SKColor {
        switch self {
        case .watermelon: return SKColor(red: 0.16, green: 0.55, blue: 0.25, alpha: 1)
        case .orange: return SKColor(red: 0.95, green: 0.55, blue: 0.10, alpha: 1)
        case .apple: return SKColor(red: 0.85, green: 0.20, blue: 0.20, alpha: 1)
        case .banana: return SKColor(red: 0.95, green: 0.85, blue: 0.25, alpha: 1)
        case .strawberry: return SKColor(red: 0.90, green: 0.30, blue: 0.45, alpha: 1)
        case .peach: return SKColor(red: 0.98, green: 0.65, blue: 0.55, alpha: 1)
        case .bomb: return SKColor(red: 0.15, green: 0.15, blue: 0.18, alpha: 1)
        }
    }

    var isBomb: Bool { self == .bomb }

    /// 切中得分（炸弹不走这里，单独扣命扣分）
    var points: Int {
        switch self {
        case .watermelon: return 10
        case .strawberry: return 15
        case .bomb: return 0
        default: return 10
        }
    }

    /// 随机一种：约 12% 炸弹，其余水果均分
    static func random() -> FruitKind {
        if Double.random(in: 0..<1) < 0.12 { return .bomb }
        let fruits: [FruitKind] = [.watermelon, .orange, .apple, .banana, .strawberry, .peach]
        return fruits.randomElement() ?? .apple
    }
}
