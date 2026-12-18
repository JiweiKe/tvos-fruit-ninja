// 改动记录：2026-12-18 新增程序绘制水果美术（参考正版水果忍者：整果拟真+切开露果肉，CoreGraphics 渲染纹理缓存）
import SpriteKit
import UIKit

/// 程序绘制的水果纹理：整果与切面（半果露果肉）各一张，渲染一次缓存复用。
/// 画布逻辑尺寸 2r×2r，2 倍像素渲染保证电视上清晰。
enum FruitArt {
    private static var cache: [String: SKTexture] = [:]

    static func wholeTexture(kind: FruitKind, radius: CGFloat) -> SKTexture {
        texture(key: "\(kind)-whole-\(Int(radius))", radius: radius) { ctx, r in
            drawWhole(kind: kind, ctx: ctx, r: r)
        }
    }

    /// 切面朝右的半果（平切面在左侧竖直边），使用时按刀光方向旋转
    static func halfTexture(kind: FruitKind, radius: CGFloat) -> SKTexture {
        texture(key: "\(kind)-half-\(Int(radius))", radius: radius) { ctx, r in
            drawHalf(kind: kind, ctx: ctx, r: r)
        }
    }

    private static func texture(key: String, radius: CGFloat,
                                draw: (CGContext, CGFloat) -> Void) -> SKTexture {
        if let cached = cache[key] { return cached }
        let side = radius * 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side),
                                            format: format).image { renderer in
            let ctx = renderer.cgContext
            // 翻转 y 轴为 SpriteKit 坐标（原点中心、y 向上）
            ctx.translateBy(x: radius, y: radius)
            ctx.scaleBy(x: 1, y: -1)
            draw(ctx, radius)
        }
        let tex = SKTexture(image: image)
        cache[key] = tex
        return tex
    }

    // MARK: - 基础工具
    private static func radialGradient(_ ctx: CGContext, center: CGPoint, radius: CGFloat,
                                       colors: [UIColor], locations: [CGFloat]? = nil) {
        let cg = colors.map(\.cgColor) as CFArray
        guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                    colors: cg, locations: locations) else { return }
        ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: radius, options: [])
    }

    private static func ellipsePath(_ rect: CGRect) -> CGPath {
        CGPath(ellipseIn: rect, transform: nil)
    }

    private static func gloss(_ ctx: CGContext, r: CGFloat, alpha: CGFloat = 0.35) {
        ctx.saveGState()
        ctx.translateBy(x: -r * 0.34, y: r * 0.42)
        ctx.rotate(by: -0.6)
        ctx.setFillColor(UIColor(white: 1, alpha: alpha).cgColor)
        ctx.addPath(ellipsePath(CGRect(x: -r * 0.34, y: -r * 0.16,
                                       width: r * 0.68, height: r * 0.32)))
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func leaf(_ ctx: CGContext, at p: CGPoint, size: CGFloat, angle: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        ctx.rotate(by: angle)
        let path = CGMutablePath()
        path.move(to: .zero)
        path.addQuadCurve(to: CGPoint(x: size, y: size * 0.28),
                          control: CGPoint(x: size * 0.45, y: size * 0.55))
        path.addQuadCurve(to: .zero, control: CGPoint(x: size * 0.5, y: -size * 0.18))
        ctx.addPath(path)
        ctx.setFillColor(UIColor(red: 0.22, green: 0.62, blue: 0.25, alpha: 1).cgColor)
        ctx.fillPath()
        ctx.setStrokeColor(UIColor(red: 0.12, green: 0.42, blue: 0.16, alpha: 1).cgColor)
        ctx.setLineWidth(size * 0.05)
        ctx.move(to: .zero)
        ctx.addLine(to: CGPoint(x: size * 0.92, y: size * 0.25))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func stem(_ ctx: CGContext, r: CGFloat) {
        ctx.setStrokeColor(UIColor(red: 0.35, green: 0.22, blue: 0.10, alpha: 1).cgColor)
        ctx.setLineWidth(r * 0.09)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 0, y: r * 0.78))
        ctx.addQuadCurve(to: CGPoint(x: r * 0.16, y: r * 1.02),
                         control: CGPoint(x: r * 0.02, y: r * 0.95))
        ctx.strokePath()
    }

    // MARK: - 整果
    private static func drawWhole(kind: FruitKind, ctx: CGContext, r: CGFloat) {
        switch kind {
        case .watermelon:
            let rect = CGRect(x: -r * 0.92, y: -r * 0.80, width: r * 1.84, height: r * 1.60)
            ctx.saveGState()
            ctx.addPath(ellipsePath(rect)); ctx.clip()
            radialGradient(ctx, center: CGPoint(x: -r * 0.3, y: r * 0.35), radius: r * 1.5,
                           colors: [UIColor(red: 0.45, green: 0.80, blue: 0.38, alpha: 1),
                                    UIColor(red: 0.13, green: 0.52, blue: 0.22, alpha: 1)])
            // 深绿波浪条纹
            ctx.setFillColor(UIColor(red: 0.06, green: 0.38, blue: 0.16, alpha: 0.85).cgColor)
            for i in -2...2 {
                let x = CGFloat(i) * r * 0.38
                let p = CGMutablePath()
                p.move(to: CGPoint(x: x - r * 0.09, y: r * 0.85))
                p.addCurve(to: CGPoint(x: x - r * 0.05, y: -r * 0.85),
                           control1: CGPoint(x: x + r * 0.16, y: r * 0.3),
                           control2: CGPoint(x: x - r * 0.20, y: -r * 0.3))
                p.addLine(to: CGPoint(x: x + r * 0.10, y: -r * 0.85))
                p.addCurve(to: CGPoint(x: x + r * 0.09, y: r * 0.85),
                           control1: CGPoint(x: x - r * 0.02, y: -r * 0.3),
                           control2: CGPoint(x: x + r * 0.30, y: r * 0.3))
                p.closeSubpath()
                ctx.addPath(p); ctx.fillPath()
            }
            ctx.restoreGState()
            gloss(ctx, r: r, alpha: 0.30)

        case .orange:
            let rect = CGRect(x: -r * 0.88, y: -r * 0.88, width: r * 1.76, height: r * 1.76)
            ctx.saveGState()
            ctx.addPath(ellipsePath(rect)); ctx.clip()
            radialGradient(ctx, center: CGPoint(x: -r * 0.3, y: r * 0.35), radius: r * 1.45,
                           colors: [UIColor(red: 1.0, green: 0.78, blue: 0.30, alpha: 1),
                                    UIColor(red: 0.96, green: 0.52, blue: 0.06, alpha: 1),
                                    UIColor(red: 0.85, green: 0.38, blue: 0.03, alpha: 1)])
            // 果皮毛孔
            ctx.setFillColor(UIColor(red: 0.80, green: 0.36, blue: 0.02, alpha: 0.35).cgColor)
            var seed: UInt64 = 42
            for _ in 0..<90 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let a = CGFloat(seed >> 33) / CGFloat(1 << 31) * 2 * .pi
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let d = sqrt(CGFloat(seed >> 33) / CGFloat(1 << 31)) * r * 0.82
                let px = cos(a) * d, py = sin(a) * d
                ctx.addPath(ellipsePath(CGRect(x: px - 2.2, y: py - 2.2, width: 4.4, height: 4.4)))
                ctx.fillPath()
            }
            ctx.restoreGState()
            stem(ctx, r: r * 0.92)
            leaf(ctx, at: CGPoint(x: r * 0.05, y: r * 0.88), size: r * 0.62, angle: 0.25)
            gloss(ctx, r: r, alpha: 0.28)

        case .apple:
            // 苹果轮廓：顶部凹陷
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: r * 0.72))
            p.addCurve(to: CGPoint(x: r * 0.88, y: r * 0.30),
                       control1: CGPoint(x: r * 0.30, y: r * 0.95),
                       control2: CGPoint(x: r * 0.85, y: r * 0.78))
            p.addCurve(to: CGPoint(x: 0, y: -r * 0.88),
                       control1: CGPoint(x: r * 0.95, y: -r * 0.35),
                       control2: CGPoint(x: r * 0.45, y: -r * 0.92))
            p.addCurve(to: CGPoint(x: -r * 0.88, y: r * 0.30),
                       control1: CGPoint(x: -r * 0.45, y: -r * 0.92),
                       control2: CGPoint(x: -r * 0.95, y: -r * 0.35))
            p.addCurve(to: CGPoint(x: 0, y: r * 0.72),
                       control1: CGPoint(x: -r * 0.85, y: r * 0.78),
                       control2: CGPoint(x: -r * 0.30, y: r * 0.95))
            ctx.saveGState()
            ctx.addPath(p); ctx.clip()
            radialGradient(ctx, center: CGPoint(x: -r * 0.32, y: r * 0.38), radius: r * 1.5,
                           colors: [UIColor(red: 1.0, green: 0.55, blue: 0.42, alpha: 1),
                                    UIColor(red: 0.88, green: 0.16, blue: 0.18, alpha: 1),
                                    UIColor(red: 0.62, green: 0.06, blue: 0.12, alpha: 1)])
            ctx.restoreGState()
            stem(ctx, r: r)
            leaf(ctx, at: CGPoint(x: r * 0.08, y: r * 0.92), size: r * 0.66, angle: 0.35)
            gloss(ctx, r: r, alpha: 0.42)

        case .banana:
            // 弯月形香蕉
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -r * 0.85, y: r * 0.75))
            p.addCurve(to: CGPoint(x: r * 0.80, y: r * 0.55),
                       control1: CGPoint(x: -r * 0.55, y: -r * 0.75),
                       control2: CGPoint(x: r * 0.35, y: -r * 0.95))
            p.addCurve(to: CGPoint(x: r * 0.62, y: r * 0.78),
                       control1: CGPoint(x: r * 0.88, y: r * 0.72),
                       control2: CGPoint(x: r * 0.78, y: r * 0.82))
            p.addCurve(to: CGPoint(x: -r * 0.62, y: r * 0.92),
                       control1: CGPoint(x: r * 0.20, y: -r * 0.45),
                       control2: CGPoint(x: -r * 0.45, y: -r * 0.30))
            p.closeSubpath()
            ctx.saveGState()
            ctx.addPath(p); ctx.clip()
            radialGradient(ctx, center: CGPoint(x: -r * 0.2, y: r * 0.2), radius: r * 1.6,
                           colors: [UIColor(red: 1.0, green: 0.92, blue: 0.45, alpha: 1),
                                    UIColor(red: 0.98, green: 0.80, blue: 0.16, alpha: 1),
                                    UIColor(red: 0.90, green: 0.64, blue: 0.08, alpha: 1)])
            // 棱线
            ctx.setStrokeColor(UIColor(red: 0.82, green: 0.58, blue: 0.06, alpha: 0.55).cgColor)
            ctx.setLineWidth(r * 0.045)
            for off in [-0.16, 0.10] {
                ctx.move(to: CGPoint(x: -r * 0.78, y: r * (0.82 + off)))
                ctx.addCurve(to: CGPoint(x: r * 0.72, y: r * (0.62 + off)),
                             control1: CGPoint(x: -r * 0.45, y: r * (-0.55 + off)),
                             control2: CGPoint(x: r * 0.30, y: r * (-0.78 + off)))
                ctx.strokePath()
            }
            ctx.restoreGState()
            // 蒂头
            ctx.setFillColor(UIColor(red: 0.45, green: 0.55, blue: 0.18, alpha: 1).cgColor)
            ctx.addPath(ellipsePath(CGRect(x: -r * 0.95, y: r * 0.72, width: r * 0.30, height: r * 0.24)))
            ctx.fillPath()

        case .strawberry:
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: -r * 0.95))
            p.addCurve(to: CGPoint(x: r * 0.82, y: r * 0.45),
                       control1: CGPoint(x: r * 0.55, y: -r * 0.55),
                       control2: CGPoint(x: r * 0.92, y: -r * 0.05))
            p.addCurve(to: CGPoint(x: -r * 0.82, y: r * 0.45),
                       control1: CGPoint(x: r * 0.55, y: r * 0.85),
                       control2: CGPoint(x: -r * 0.55, y: r * 0.85))
            p.addCurve(to: CGPoint(x: 0, y: -r * 0.95),
                       control1: CGPoint(x: -r * 0.92, y: -r * 0.05),
                       control2: CGPoint(x: -r * 0.55, y: -r * 0.55))
            ctx.saveGState()
            ctx.addPath(p); ctx.clip()
            radialGradient(ctx, center: CGPoint(x: -r * 0.28, y: r * 0.35), radius: r * 1.5,
                           colors: [UIColor(red: 1.0, green: 0.48, blue: 0.48, alpha: 1),
                                    UIColor(red: 0.92, green: 0.16, blue: 0.26, alpha: 1),
                                    UIColor(red: 0.70, green: 0.07, blue: 0.20, alpha: 1)])
            // 籽
            ctx.setFillColor(UIColor(red: 1.0, green: 0.92, blue: 0.65, alpha: 0.95).cgColor)
            for row in 0..<5 {
                let y = r * 0.45 - CGFloat(row) * r * 0.30
                let cols = 5 - abs(row - 1)
                for col in 0..<cols {
                    let x = (CGFloat(col) - CGFloat(cols - 1) / 2) * r * 0.30
                        + (row % 2 == 0 ? 0 : r * 0.08)
                    ctx.saveGState()
                    ctx.translateBy(x: x, y: y)
                    ctx.addPath(ellipsePath(CGRect(x: -r * 0.035, y: -r * 0.06,
                                                   width: r * 0.07, height: r * 0.12)))
                    ctx.fillPath()
                    ctx.restoreGState()
                }
            }
            ctx.restoreGState()
            // 萼片
            for i in -2...2 {
                leaf(ctx, at: CGPoint(x: CGFloat(i) * r * 0.16, y: r * 0.62),
                     size: r * 0.42, angle: .pi / 2 + CGFloat(i) * 0.45)
            }
            gloss(ctx, r: r, alpha: 0.30)

        case .peach:
            let rect = CGRect(x: -r * 0.86, y: -r * 0.86, width: r * 1.72, height: r * 1.72)
            ctx.saveGState()
            ctx.addPath(ellipsePath(rect)); ctx.clip()
            radialGradient(ctx, center: CGPoint(x: -r * 0.30, y: r * 0.35), radius: r * 1.45,
                           colors: [UIColor(red: 1.0, green: 0.85, blue: 0.55, alpha: 1),
                                    UIColor(red: 1.0, green: 0.62, blue: 0.42, alpha: 1),
                                    UIColor(red: 0.92, green: 0.38, blue: 0.38, alpha: 1)])
            // 纵沟
            ctx.setStrokeColor(UIColor(red: 0.85, green: 0.40, blue: 0.35, alpha: 0.55).cgColor)
            ctx.setLineWidth(r * 0.05)
            ctx.move(to: CGPoint(x: r * 0.05, y: r * 0.86))
            ctx.addQuadCurve(to: CGPoint(x: r * 0.02, y: -r * 0.86),
                             control: CGPoint(x: r * 0.38, y: 0))
            ctx.strokePath()
            ctx.restoreGState()
            leaf(ctx, at: CGPoint(x: r * 0.02, y: r * 0.84), size: r * 0.60, angle: 0.30)
            gloss(ctx, r: r, alpha: 0.32)

        case .bomb:
            let rect = CGRect(x: -r * 0.82, y: -r * 0.82, width: r * 1.64, height: r * 1.64)
            ctx.saveGState()
            ctx.addPath(ellipsePath(rect)); ctx.clip()
            radialGradient(ctx, center: CGPoint(x: -r * 0.30, y: r * 0.35), radius: r * 1.4,
                           colors: [UIColor(red: 0.45, green: 0.48, blue: 0.55, alpha: 1),
                                    UIColor(red: 0.16, green: 0.17, blue: 0.22, alpha: 1),
                                    UIColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1)])
            ctx.restoreGState()
            // 引线座+引线+火花
            ctx.setFillColor(UIColor(red: 0.30, green: 0.30, blue: 0.34, alpha: 1).cgColor)
            ctx.fill(CGRect(x: -r * 0.16, y: r * 0.74, width: r * 0.32, height: r * 0.20))
            ctx.setStrokeColor(UIColor(red: 0.72, green: 0.58, blue: 0.35, alpha: 1).cgColor)
            ctx.setLineWidth(r * 0.07)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: 0, y: r * 0.92))
            ctx.addQuadCurve(to: CGPoint(x: r * 0.42, y: r * 1.02),
                             control: CGPoint(x: r * 0.10, y: r * 1.12))
            ctx.strokePath()
            // 火花星
            ctx.setFillColor(UIColor(red: 1.0, green: 0.75, blue: 0.20, alpha: 1).cgColor)
            let c = CGPoint(x: r * 0.48, y: r * 1.02)
            let star = CGMutablePath()
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4
                let rad = i % 2 == 0 ? r * 0.20 : r * 0.08
                let pt = CGPoint(x: c.x + cos(a) * rad, y: c.y + sin(a) * rad)
                if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
            }
            star.closeSubpath()
            ctx.addPath(star); ctx.fillPath()
            gloss(ctx, r: r, alpha: 0.45)
        }
    }

    // MARK: - 切面半果（平切面在左、果皮弧在右）
    private static func drawHalf(kind: FruitKind, ctx: CGContext, r: CGFloat) {
        // 半圆路径
        func halfPath(radius: CGFloat) -> CGPath {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: -radius))
            p.addArc(center: .zero, radius: radius,
                     startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
            p.closeSubpath()
            return p
        }
        let skin: UIColor, flesh: [UIColor]
        switch kind {
        case .watermelon:
            skin = UIColor(red: 0.10, green: 0.45, blue: 0.20, alpha: 1)
            flesh = [UIColor(red: 1.0, green: 0.42, blue: 0.45, alpha: 1),
                     UIColor(red: 0.92, green: 0.18, blue: 0.28, alpha: 1)]
        case .orange:
            skin = UIColor(red: 0.95, green: 0.52, blue: 0.06, alpha: 1)
            flesh = [UIColor(red: 1.0, green: 0.72, blue: 0.28, alpha: 1),
                     UIColor(red: 0.98, green: 0.58, blue: 0.10, alpha: 1)]
        case .apple:
            skin = UIColor(red: 0.85, green: 0.14, blue: 0.18, alpha: 1)
            flesh = [UIColor(red: 1.0, green: 0.96, blue: 0.85, alpha: 1),
                     UIColor(red: 0.96, green: 0.88, blue: 0.70, alpha: 1)]
        case .banana:
            skin = UIColor(red: 0.96, green: 0.78, blue: 0.14, alpha: 1)
            flesh = [UIColor(red: 1.0, green: 0.97, blue: 0.82, alpha: 1),
                     UIColor(red: 0.97, green: 0.90, blue: 0.62, alpha: 1)]
        case .strawberry:
            skin = UIColor(red: 0.90, green: 0.15, blue: 0.25, alpha: 1)
            flesh = [UIColor(red: 1.0, green: 0.62, blue: 0.62, alpha: 1),
                     UIColor(red: 0.95, green: 0.32, blue: 0.40, alpha: 1)]
        case .peach:
            skin = UIColor(red: 0.98, green: 0.55, blue: 0.40, alpha: 1)
            flesh = [UIColor(red: 1.0, green: 0.85, blue: 0.52, alpha: 1),
                     UIColor(red: 1.0, green: 0.70, blue: 0.38, alpha: 1)]
        case .bomb:
            skin = UIColor(red: 0.12, green: 0.12, blue: 0.16, alpha: 1)
            flesh = [UIColor(red: 0.35, green: 0.35, blue: 0.40, alpha: 1),
                     UIColor(red: 0.15, green: 0.15, blue: 0.20, alpha: 1)]
        }
        // 果皮
        ctx.addPath(halfPath(radius: r * 0.92))
        ctx.setFillColor(skin.cgColor); ctx.fillPath()
        // 白瓤层（西瓜/橙子明显）
        if kind == .watermelon || kind == .orange {
            ctx.addPath(halfPath(radius: r * 0.82))
            ctx.setFillColor(UIColor(red: 0.96, green: 0.97, blue: 0.88, alpha: 1).cgColor)
            ctx.fillPath()
        }
        // 果肉
        ctx.saveGState()
        ctx.addPath(halfPath(radius: r * (kind == .watermelon || kind == .orange ? 0.74 : 0.80)))
        ctx.clip()
        radialGradient(ctx, center: CGPoint(x: r * 0.15, y: r * 0.25), radius: r * 1.1,
                       colors: flesh)
        ctx.restoreGState()
        // 细节
        switch kind {
        case .watermelon:
            ctx.setFillColor(UIColor(red: 0.10, green: 0.08, blue: 0.08, alpha: 0.9).cgColor)
            for (x, y) in [(0.22, 0.42), (0.45, 0.25), (0.30, 0.0), (0.52, -0.18),
                           (0.20, -0.40), (0.42, -0.45), (0.58, 0.08)] {
                ctx.saveGState()
                ctx.translateBy(x: r * CGFloat(x), y: r * CGFloat(y))
                ctx.rotate(by: 0.4)
                ctx.addPath(ellipsePath(CGRect(x: -r * 0.035, y: -r * 0.065,
                                               width: r * 0.07, height: r * 0.13)))
                ctx.fillPath()
                ctx.restoreGState()
            }
        case .orange:
            // 囊瓣分隔线
            ctx.setStrokeColor(UIColor(white: 1, alpha: 0.75).cgColor)
            ctx.setLineWidth(r * 0.035)
            for i in -3...3 {
                let a = CGFloat(i) * .pi / 8
                ctx.move(to: CGPoint(x: r * 0.06, y: 0))
                ctx.addLine(to: CGPoint(x: cos(a) * r * 0.72, y: sin(a) * r * 0.72))
                ctx.strokePath()
            }
        case .apple:
            // 果核+籽
            ctx.setFillColor(UIColor(red: 0.98, green: 0.92, blue: 0.72, alpha: 1).cgColor)
            ctx.addPath(ellipsePath(CGRect(x: -r * 0.05, y: -r * 0.30,
                                           width: r * 0.34, height: r * 0.60)))
            ctx.fillPath()
            ctx.setFillColor(UIColor(red: 0.35, green: 0.20, blue: 0.08, alpha: 1).cgColor)
            for y in [0.14, -0.14] {
                ctx.addPath(ellipsePath(CGRect(x: r * 0.08, y: r * CGFloat(y) - r * 0.07,
                                               width: r * 0.09, height: r * 0.14)))
                ctx.fillPath()
            }
        case .peach:
            // 桃核
            ctx.setFillColor(UIColor(red: 0.55, green: 0.32, blue: 0.16, alpha: 1).cgColor)
            ctx.addPath(ellipsePath(CGRect(x: -r * 0.02, y: -r * 0.34,
                                           width: r * 0.40, height: r * 0.68)))
            ctx.fillPath()
            ctx.setStrokeColor(UIColor(red: 0.40, green: 0.22, blue: 0.10, alpha: 0.8).cgColor)
            ctx.setLineWidth(r * 0.03)
            for i in -1...1 {
                ctx.move(to: CGPoint(x: r * (0.18 + CGFloat(i) * 0.09), y: -r * 0.28))
                ctx.addLine(to: CGPoint(x: r * (0.18 + CGFloat(i) * 0.09), y: r * 0.28))
                ctx.strokePath()
            }
        case .strawberry:
            ctx.setFillColor(UIColor(red: 1.0, green: 0.92, blue: 0.70, alpha: 0.9).cgColor)
            for (x, y) in [(0.25, 0.35), (0.48, 0.15), (0.30, -0.05), (0.50, -0.30), (0.22, -0.42)] {
                ctx.addPath(ellipsePath(CGRect(x: r * CGFloat(x), y: r * CGFloat(y),
                                               width: r * 0.07, height: r * 0.11)))
                ctx.fillPath()
            }
        default:
            break
        }
        // 切面高光（湿润感）
        ctx.saveGState()
        ctx.addPath(halfPath(radius: r * 0.80)); ctx.clip()
        gloss(ctx, r: r * 0.85, alpha: 0.22)
        ctx.restoreGState()
    }
}
