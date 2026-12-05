//
//  Theme.swift
//  BP Player for iOS
//
//  逐值照搬 Android Theme.java 的四套主题。
//  所有色值、材质参数（glassBlur/RimStrength/Edge/Bend/Chroma/Tint）都相同。
//

import SwiftUI

// MARK: - 颜色工具

extension Color {
    /// 0xAARRGGBB → Color
    init(argb: UInt32) {
        let a = Double((argb >> 24) & 0xFF) / 255
        let r = Double((argb >> 16) & 0xFF) / 255
        let g = Double((argb >> 8) & 0xFF) / 255
        let b = Double(argb & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    /// 0xRRGGBB（不透明）
    init(rgb: UInt32) {
        self.init(argb: 0xFF000000 | (rgb & 0xFFFFFF))
    }

    /// 只取 RGB，忽略 alpha
    var rgbHex: UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (UInt32(r * 255) << 16) | (UInt32(g * 255) << 8) | UInt32(b * 255)
    }

    /// 取 alpha
    var alphaComponent: Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return Double(a)
    }
}

#if canImport(UIKit)
import UIKit
#endif

// MARK: - 主题预设

public enum ThemePreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case liquid = "液态玻璃"
    case frost = "磨砂玻璃"
    case monet = "莫奈取色"
    case cinema = "影院暗室"

    public var id: String { rawValue }

    /// Theme.java 里的 PRESET_* 常量
    var key: String {
        switch self {
        case .liquid: return "liquid"
        case .frost: return "frost"
        case .monet: return "monet"
        case .cinema: return "cinema"
        }
    }
}

// MARK: - 主题（对应 Theme.java）

/// 一个主题实例：色板 + 玻璃材质参数。
/// 字段名与 Theme.java 一一对应，方便日后比对。
public struct BPTheme: Sendable, Equatable {

    public var preset: ThemePreset
    public var isDay: Bool

    // MARK: 色板（Theme.java 1) 基准影院玻璃色板）
    public var bg: Color
    public var bgElev: Color
    public var surface: Color
    public var card: Color
    public var text: Color
    public var textDim: Color
    public var textMute: Color
    public var accent: Color
    public var accentText: Color
    public var line: Color

    // MARK: 玻璃材质（Theme.java 30~33 行）
    public var glass: Bool
    public var glassFrostColor: Bool      // glassFrost > 0.5 视为磨砂
    public var glassFrost: CGFloat
    public var glassRim: Bool
    public var glassRefract: Bool
    public var glassSpecular: Bool
    public var glassTint: Color
    public var glassBlur: CGFloat
    public var glassRadius: CGFloat
    public var glassOpacity: CGFloat
    public var glassRimStrength: CGFloat
    public var glassEdge: CGFloat
    public var glassBend: CGFloat
    public var glassChroma: CGFloat

    // MARK: 构造（对应 Theme(day, preset, ctx)）

    public init(preset: ThemePreset, isDay: Bool) {
        self.preset = preset
        self.isDay = isDay

        // 1) 基准色板
        bg        = Color(argb: isDay ? 0xFFF4F2EE : 0xFF0D0E12)
        bgElev    = Color(argb: isDay ? 0xFFFAF8F4 : 0xFF16181E)
        surface   = bgElev
        card      = Color(argb: isDay ? 0xFFFFFFFF : 0xFF1F222A)
        text      = Color(argb: isDay ? 0xFF1B1C20 : 0xFFF3F5FA)
        textDim   = Color(argb: isDay ? 0xFF5A564C : 0xFFCBD0DB)
        textMute  = Color(argb: isDay ? 0xFF7D786C : 0xFF8C92A3)
        accent    = Color(argb: isDay ? 0xFFFFBE43 : 0xFF99A3FF)
        accentText = Color(argb: isDay ? 0xFF755000 : 0xFF99A3FF)
        line      = Color(argb: isDay ? 0x225A564C : 0x224E5466)

        // 2) 默认玻璃参数
        glass = true
        glassRim = true
        glassRefract = true
        glassSpecular = true
        glassTint = Color(argb: 0x10EEF5FF)
        glassBlur = 0.18
        glassRadius = 31
        glassOpacity = 1
        glassRimStrength = 0.78
        glassEdge = 0.14
        glassBend = 0.72
        glassChroma = 0.18
        glassFrost = 0
        glassFrostColor = false

        // 3) 按预设覆盖（与 Theme.java 完全一致）
        switch preset {
        case .liquid:
            break

        case .frost:
            glassFrost = 0.90
            glassBlur = 0.48
            glassRefract = false
            glassSpecular = false
            glassRimStrength = 0.45
            glassTint = Color(argb: isDay ? 0x36FFFFFF : 0x361B1F2A)
            glassFrostColor = true

        case .monet:
            // Theme.applyMonet：Android 12+ 用系统取色，iOS 没有对应 API，
            // 用同色系的固定种子值，观感一致
            accent = Color(argb: isDay ? 0xFF4F6B94 : 0xFFAEC6FF)
            bg = Color(argb: isDay ? 0xFFF2F4F8 : 0xFF11141B)
            surface = Color(argb: isDay ? 0xFFFFFFFF : 0xFF1C212C)
            bgElev = surface
            card = Color(argb: isDay ? 0xFFE5EAF2 : 0xFF232936)
            accentText = accent
            glassRim = false
            glassTint = Color(argb: isDay ? 0xE6FFFFFF : 0xE6E5EAF2)

        case .cinema:
            bg        = Color(argb: isDay ? 0xFFEFECE6 : 0xFF08090C)
            bgElev    = Color(argb: isDay ? 0xFFF7F4EE : 0xFF121318)
            surface   = bgElev
            card      = Color(argb: isDay ? 0xFFFFFFFF : 0xFF191B22)
            accent    = Color(argb: isDay ? 0xFFD97724 : 0xFFE8B04B)
            accentText = Color(argb: isDay ? 0xFF8C460A : 0xFFE8B04B)
            glassFrost = 0.18
            glassBlur = 0.24
            glassRimStrength = 0.55
            glassChroma = 0.08
            glassTint = Color(argb: isDay ? 0x16FFF4E2 : 0x1415171E)
        }
    }

    // MARK: 派生尺寸（原版散布在 UiStyle / Glass 里）

    /// 玻璃圆角上限（Glass.roundedRadius）
    public func roundedRadius(_ requested: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
        let maxR = min(width, height) * 0.5
        return min(requested, maxR)
    }

    /// 磨砂孔径（Glass.frostAperturePx）
    public func frostAperturePx(minSide: CGFloat, density: CGFloat) -> CGFloat {
        let ratio = min(max(minSide * 0.16, 8 * density), 26 * density)
        return ratio
    }

    /// 边缘带宽（Glass.bounded(glassEdge, 0.04, 0.30)）
    public func edgeBand(minSide: CGFloat, density: CGFloat) -> CGFloat {
        let b = min(max(glassEdge, 0.04), 0.30) * minSide
        return min(max(b, 2.5 * density), minSide * 0.42)
    }

    // MARK: 两张固定变体（Theme.get / select）
    public static func current(_ preset: ThemePreset, day: Bool) -> BPTheme {
        BPTheme(preset: preset, isDay: day)
    }
}

// MARK: - 环境注入

private struct BPThemeKey: EnvironmentKey {
    static let defaultValue = BPTheme(preset: .liquid, isDay: false)
}

public extension EnvironmentValues {
    var bpTheme: BPTheme {
        get { self[BPThemeKey.self] }
        set { self[BPThemeKey.self] = newValue }
    }
}

// MARK: - 兼容旧代码的便捷访问

public extension BPTheme {
    var background: Color { bg }
    var primary: Color { text }
    var secondary: Color { textDim }
    var cardCorner: CGFloat { preset == .cinema ? 8 : 20 }
}
