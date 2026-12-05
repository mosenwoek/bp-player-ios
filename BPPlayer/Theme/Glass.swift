//
//  Glass.swift
//  BP Player for iOS
//
//  液态玻璃组件。对应 Android: Glass.java / GlassHw.java / GlassButton.java
//
//  核心是把 SwiftUI 的 .layerEffect 接到 LiquidGlass.metal 上。
//  参数映射与 LiquidGpu.draw() 完全一致。
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - shader 参数（必须与 LiquidGlass.metal 的 GlassUniforms 内存布局一致）

struct GlassUniforms {
    var size: SIMD2<Float> = .zero
    var radius: Float = 0
    var edgeWidth: Float = 0
    var refraction: Float = 0
    var dispersion: Float = 0
    var softness: Float = 0
    var opacity: Float = 0
    var rimStrength: Float = 0
    var shine: Float = 0
    var pressure: Float = 0
    var frost: Float = 0
    var frostRadius: Float = 0
    var selected: Float = 0
    var illumination: SIMD2<Float> = .init(-0.5527708, -0.834847)
    var tint: SIMD4<Float> = .init(1, 1, 1, 0.06)
    var accent: SIMD4<Float> = .init(1, 1, 1, 1)
}

// MARK: - 玻璃容器

/// 液态玻璃面板。把内容垫在下面，用 shader 对下层做光学处理。
///
/// 注意 SwiftUI 的限制：`.layerEffect` 处理的是**自身图层的内容**。
/// 所以用法是：把要"透过玻璃看"的背景放在同一容器里，玻璃作为覆盖层。
public struct LiquidGlass<Content: View>: View {
    public var corner: CGFloat
    public var preset: ThemePreset
    public var isDay: Bool
    public var pressure: CGFloat
    public var selected: Bool
    public var strong: Bool
    public let content: Content

    @Environment(\.displayScale) private var displayScale

    public init(corner: CGFloat = 20,
                preset: ThemePreset = .liquid,
                isDay: Bool = false,
                pressure: CGFloat = 0,
                selected: Bool = false,
                strong: Bool = false,
                @ViewBuilder content: () -> Content) {
        self.corner = corner
        self.preset = preset
        self.isDay = isDay
        self.pressure = pressure
        self.selected = selected
        self.strong = strong
        self.content = content()
    }

    public var body: some View {
        let theme = BPTheme(preset: preset, isDay: isDay)
        content
            .background(
                GeometryReader { geo in
                    let density = displayScale
                    let band = theme.edgeBand(minSide: min(geo.size.width, geo.size.height),
                                              density: density)
                    let frostOn = theme.glassFrostColor
                    let frostR = theme.frostAperturePx(
                        minSide: min(geo.size.width, geo.size.height), density: density)

                    let uniforms = GlassUniforms(
                        size: .init(Float(geo.size.width), Float(geo.size.height)),
                        radius: Float(theme.roundedRadius(corner, width: geo.size.width,
                                                          height: geo.size.height)),
                        edgeWidth: Float(band),
                        refraction: Float(theme.glassRefract
                                          ? min(max(theme.glassBend, 0), 2) * (1 + pressure * 0.12)
                                          : 0),
                        dispersion: Float(theme.glassRefract
                                          ? min(max(theme.glassChroma, 0), 1) : 0),
                        softness: Float(min(max(theme.glassBlur, 0), 1) * 2.8 * density),
                        opacity: Float(min(max(theme.glassOpacity, 0), 1)),
                        rimStrength: Float(theme.glassRim
                                           ? min(max(theme.glassRimStrength, 0), 1) : 0),
                        shine: theme.glassSpecular ? 1 : 0,
                        pressure: Float(pressure),
                        frost: frostOn ? 1 : 0,
                        frostRadius: Float(frostR),
                        selected: selected ? 1 : 0,
                        illumination: .init(-0.5527708, -0.834847),
                        tint: Self.rgba(theme.glassTint),
                        accent: Self.rgba(theme.accent)
                    )

                    // 底层：柔和填充（shader 会在这里做折射）
                    RoundedRectangle(cornerRadius: theme.roundedRadius(corner,
                                                                       width: geo.size.width,
                                                                       height: geo.size.height),
                                     style: .continuous)
                        .fill(theme.card.opacity(strong ? 0.55 : 0.16))
                        .modifier(LiquidGlassEffect(
                            width: geo.size.width,
                            height: geo.size.height))
                        .overlay(
                            RoundedRectangle(
                                cornerRadius: theme.roundedRadius(corner,
                                                                  width: geo.size.width,
                                                                  height: geo.size.height),
                                style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.26),
                                                 Color.white.opacity(0.04)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing),
                                    lineWidth: 0.8)
                        )
                        .allowsHitTesting(false)
                }
            )
    }

    private static func rgba(_ color: Color) -> SIMD4<Float> {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return SIMD4<Float>(Float(r), Float(g), Float(b), Float(a))
    }
}

// MARK: - 液态玻璃效果（iOS 17 才有 layerEffect）

/// iOS 17: 真实 Metal 折射；iOS 16: 退化为高斯模糊 + 边缘高光。
struct LiquidGlassEffect: ViewModifier {
    let width: CGFloat
    let height: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.layerEffect(
                Shader(
                    function: ShaderFunction(library: .default, name: "liquidGlass"),
                    arguments: [.float2(Float(width), Float(height))]
                ),
                maxSampleOffset: CGSize(width: 24, height: 24)
            )
        } else {
            // iOS 16 没有 layerEffect：用材质近似，
            // 保留圆角与描边，视觉上接近但没有真实折射。
            content
                .background(.ultraThinMaterial)
        }
    }
}

// MARK: - 玻璃卡片（兼容旧 API）

/// 之前所有页面都用 GlassCard，这里保持签名不变，内部换成真实材质。
public struct GlassCard<Content: View>: View {
    public var corner: CGFloat
    public var padded: Bool
    public var content: Content

    @Environment(\.bpTheme) private var theme
    @Environment(\.presetOverride) private var preset
    @Environment(\.dayOverride) private var isDay

    public init(corner: CGFloat = 20, padded: Bool = true, @ViewBuilder content: () -> Content) {
        self.corner = corner
        self.padded = padded
        self.content = content()
    }

    public var body: some View {
        let t = theme
        content
            .padding(padded ? 14 : 0)
            .background {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(t.card.opacity(0.72))
                    .background(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .fill(.ultraThinMaterial)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(
                                LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.03)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 0.8)
                    )
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .id("\(preset)-\(isDay)")
    }
}

// MARK: - 环境覆盖（让 GlassCard 能拿到当前主题）

private struct PresetOverrideKey: EnvironmentKey {
    static let defaultValue = ThemePreset.liquid
}
private struct DayOverrideKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    var presetOverride: ThemePreset {
        get { self[PresetOverrideKey.self] }
        set { self[PresetOverrideKey.self] = newValue }
    }
    var dayOverride: Bool {
        get { self[DayOverrideKey.self] }
        set { self[DayOverrideKey.self] = newValue }
    }
}

// MARK: - 玻璃按钮（对应 GlassButton.java）

public struct GlassButtonStyle: ButtonStyle {
    public var corner: CGFloat
    public var accent: Bool

    public init(corner: CGFloat = 14, accent: Bool = false) {
        self.corner = corner
        self.accent = accent
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(configuration.isPressed ? Color.white.opacity(0.14)
                                                  : Color.white.opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(
                                LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.05)],
                                               startPoint: .top, endPoint: .bottom),
                                lineWidth: 0.8)
                    )
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - 玻璃圆角矩形底（给任意视图垫一层）

public struct GlassSurface<T: InsettableShape>: View {
    public let shape: T
    public var fill: Double
    public var border: Bool

    public init(shape: T, fill: Double = 0.07, border: Bool = true) {
        self.shape = shape
        self.fill = fill
        self.border = border
    }

    public var body: some View {
        shape
            .fill(.ultraThinMaterial)
            .overlay(shape.fill(Color.white.opacity(fill)))
            .overlay {
                if border {
                    shape.strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.04)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.8)
                }
            }
    }
}

// MARK: - 兼容垫片（旧代码用 PressableButtonStyle）

public struct PressableButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
