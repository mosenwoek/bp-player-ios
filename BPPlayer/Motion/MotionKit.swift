//
//  MotionKit.swift
//  BP Player for iOS
//
//  bp-motion-kit 的 SwiftUI 移植。
//  所有曲线/角度/缩放数值与 Java 原版逐字对应，注释里标了原文件与函数。
//

import SwiftUI
import Darwin

// MARK: - CGFloat 数学重载（Darwin 只提供 Double 版本）

@inline(__always) private func chypot(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
    CGFloat(Darwin.hypot(Double(a), Double(b)))
}
@inline(__always) private func csin(_ v: CGFloat) -> CGFloat { CGFloat(Darwin.sin(Double(v))) }
@inline(__always) private func ccos(_ v: CGFloat) -> CGFloat { CGFloat(Darwin.cos(Double(v))) }
@inline(__always) private func catan2(_ y: CGFloat, _ x: CGFloat) -> CGFloat {
    CGFloat(Darwin.atan2(Double(y), Double(x)))
}

// MARK: - 全局配置（对应 MotionStyle.java）

public final class MotionStyle: ObservableObject {
    public static let shared = MotionStyle()

    @Published public var libraryCardWidth: CGFloat = 300
    @Published public var libraryCardHeight: CGFloat = 168
    @Published public var libraryStackOffset: CGFloat = 26
    @Published public var libraryStackLift: CGFloat = 10
    @Published public var libraryStackTilt: CGFloat = 3.2
    @Published public var pagePadding: CGFloat = 18
    /// 低电量 / 省电模式：所有动效直接跳终态
    @Published public var animated: Bool = true
    /// 0.5 ~ 2
    @Published public var animationSpeed: CGFloat = 1.0

    public init() {}

    public func clampSpeed(_ v: CGFloat) -> CGFloat { min(2, max(0.5, v)) }

    public var baseDuration: Double { 0.28 / Double(clampSpeed(animationSpeed)) }
}

// MARK: - 继续观看货架（对应 ResumeMotion.java + ResumeRail3D.java）

public struct ResumePose: Equatable {
    public var scale: CGFloat
    public var angle: CGFloat
    public var alpha: CGFloat

    /// ResumeMotion.pose(distance, enabled)
    /// ```
    /// amount  = min(1, |d|)
    /// eased   = amount²(3-2·amount)
    /// scale   = 1 - 0.24·eased
    /// angle   = -sign(d)·64°·eased
    /// alpha   = 1 - 0.16·amount
    /// ```
    public static func pose(distance: CGFloat, enabled: Bool = true) -> ResumePose {
        guard enabled else { return ResumePose(scale: 1, angle: 0, alpha: 1) }
        let d = min(1, max(-1, distance))
        let amount = abs(d)
        let eased = amount * amount * (3 - 2 * amount)
        return ResumePose(scale: 1 - 0.24 * eased,
                          angle: -sign(d) * 64 * eased,
                          alpha: 1 - 0.16 * amount)
    }

    /// ResumeMotion.destination(scroll, stride, count, velocity, minVelocity)
    public static func destination(scroll: CGFloat, stride: CGFloat, count: Int,
                                   velocity: CGFloat, minVelocity: CGFloat) -> Int {
        guard stride > 0, count > 0 else { return 0 }
        let position = scroll / stride
        var target = Int(position.rounded())
        if abs(velocity) > minVelocity {
            target = velocity > 0 ? Int(floor(position)) + 1 : Int(ceil(position)) - 1
        }
        return max(0, min(count - 1, target))
    }
}

private func sign(_ v: CGFloat) -> CGFloat { v < 0 ? -1 : (v > 0 ? 1 : 0) }

/// 3D 继续观看货架：中间正面全尺寸，两侧绕 Y 轴 64° 侧立。
public struct ResumeRail3D<Card: View>: View {
    public let items: [EmbyItem]
    public let cardWidth: CGFloat
    public let onTap: (EmbyItem, Int) -> Void
    public let cardBuilder: (EmbyItem, Bool) -> Card

    @State private var offset: CGFloat = 0
    @State private var dragStart: CGFloat = 0
    @State private var dragging = false
    @ObservedObject private var style = MotionStyle.shared

    /// 卡片步距 = 卡宽 × 0.68（ResumeRail3D: stride = Math.round(width*.68f)）
    private var stride: CGFloat { max(1, (cardWidth * 0.68).rounded()) }

    public init(items: [EmbyItem], cardWidth: CGFloat = 210,
                onTap: @escaping (EmbyItem, Int) -> Void,
                cardBuilder: @escaping (EmbyItem, Bool) -> Card) {
        self.items = items
        self.cardWidth = cardWidth
        self.onTap = onTap
        self.cardBuilder = cardBuilder
    }

    public var body: some View {
        GeometryReader { geo in
            let gutter = max(0, (geo.size.width - cardWidth) / 2)
            let maxOffset = max(0, CGFloat(max(0, items.count - 1)) * stride)

            ZStack(alignment: .leading) {
                ForEach(items.indices, id: \.self) { idx in
                    let item = items[idx]
                    let distance = (CGFloat(idx) * stride - offset) / max(1, stride)
                    let pose = ResumePose.pose(distance: distance, enabled: style.animated)
                    cardBuilder(item, abs(distance) < 0.35)
                        .frame(width: cardWidth)
                        .scaleEffect(pose.scale)
                        .rotation3DEffect(.degrees(Double(pose.angle)), axis: (x: 0, y: 1, z: 0),
                                          anchor: .center, perspective: 0.35)
                        .opacity(Double(pose.alpha))
                        .offset(x: gutter + CGFloat(idx) * stride - offset)
                        .zIndex(Double(1 - min(1, abs(distance))))
                        .onTapGesture {
                            if dragging { return }
                            let target = CGFloat(idx) * stride
                            if abs(offset - target) > max(2, stride * 0.06) {
                                settle(to: idx, max: maxOffset)
                            } else {
                                onTap(item, idx)
                            }
                        }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        dragging = true
                        offset = min(maxOffset, max(0, dragStart - value.translation.width))
                    }
                    .onEnded { value in
                        dragging = false
                        dragStart = offset
                        let predicted = value.predictedEndTranslation.width - value.translation.width
                        let velocity = -predicted * 6
                        let idx = ResumePose.destination(scroll: offset, stride: stride,
                                                        count: items.count,
                                                        velocity: velocity,
                                                        minVelocity: 80)
                        settle(to: idx, max: maxOffset)
                    }
            )
        }
        .frame(height: style.libraryCardHeight + 56)
    }

    /// 与 ResumeRail3D.snap(index) 一致：DecelerateInterpolator(1.4) + 280ms
    private func settle(to idx: Int, max maxOffset: CGFloat) {
        let target = min(maxOffset, max(0, CGFloat(idx) * stride))
        if style.animated {
            withAnimation(.timingCurve(0.15, 0.6, 0.2, 1, duration: style.baseDuration)) {
                offset = target
            }
        } else {
            offset = target
        }
        dragStart = target
    }
}

// MARK: - 媒体库立体堆叠（对应 CardDeckGeometry.java + LibraryDeck.java）

public struct DeckPose: Equatable {
    public var x: CGFloat
    public var y: CGFloat
    public var scale: CGFloat
    public var angle: CGFloat
    public var alpha: CGFloat
    public var depth: CGFloat

    /// CardDeckGeometry.pose(slot, width, step, lift, turn)
    public static func pose(slot: CGFloat, width: CGFloat, step: CGFloat,
                            lift: CGFloat, turn: CGFloat) -> DeckPose {
        if slot < 0 {
            let outgoing = min(1.3, -slot)
            return DeckPose(x: -outgoing * (width + step),
                            y: -lift * 0.45 * outgoing,
                            scale: 1 - outgoing * 0.035,
                            angle: -turn * outgoing,
                            alpha: max(0, 1 - outgoing * 0.35),
                            depth: 4 + outgoing)
        }
        let depth = min(4, slot)
        let scale = max(0.78, 1 - depth * 0.055)
        return DeckPose(x: step * depth + width * (1 - scale),
                        y: lift * depth,
                        scale: scale,
                        angle: turn * 0.18 * depth,
                        alpha: max(0, 1 - max(0, slot - 2) * 0.36),
                        depth: 4 - depth)
    }

    /// CardDeckGeometry.clampPosition(position, count)
    public static func clampPosition(_ position: CGFloat, count: Int) -> CGFloat {
        guard count > 1 else { return 0 }
        if position < 0 { return position * 0.25 }
        let last = CGFloat(count - 1)
        if position > last { return last + (position - last) * 0.25 }
        return position
    }
}

public struct LibraryDeck<Card: View>: View {
    public let items: [EmbyItem]
    public let onTap: (EmbyItem, Int) -> Void
    public let cardBuilder: (EmbyItem, Bool) -> Card

    @ObservedObject private var style = MotionStyle.shared
    @State private var position: CGFloat = 0
    @State private var dragStart: CGFloat = 0

    public init(items: [EmbyItem],
                onTap: @escaping (EmbyItem, Int) -> Void,
                cardBuilder: @escaping (EmbyItem, Bool) -> Card) {
        self.items = items
        self.onTap = onTap
        self.cardBuilder = cardBuilder
    }

    public var body: some View {
        let w = style.libraryCardWidth
        let h = style.libraryCardHeight
        let step = style.libraryStackOffset
        let lift = style.libraryStackLift
        let turn = style.libraryStackTilt

        ZStack {
            ForEach(items.indices, id: \.self) { idx in
                let item = items[idx]
                let slot = CGFloat(idx) - position
                let pose = DeckPose.pose(slot: slot, width: w, step: step, lift: lift, turn: turn)
                cardBuilder(item, abs(slot) < 0.5)
                    .frame(width: w, height: h)
                    .scaleEffect(pose.scale)
                    .rotation3DEffect(.degrees(Double(pose.angle)), axis: (x: 0, y: 1, z: 0),
                                      anchor: .center, perspective: 0.5)
                    .offset(x: pose.x, y: pose.y)
                    .opacity(Double(pose.alpha))
                    .zIndex(Double(400 - pose.depth))
                    .onTapGesture {
                        if abs(slot) < 0.5 { onTap(item, idx) }
                        else { settle(to: idx) }
                    }
            }
        }
        .frame(width: w, height: h + lift * 4)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { v in
                    position = DeckPose.clampPosition(dragStart - v.translation.width / max(1, w * 0.9),
                                                      count: items.count)
                }
                .onEnded { v in
                    let velocity = -(v.predictedEndTranslation.width - v.translation.width)
                    var target = Int(position.rounded())
                    if abs(velocity) > 60 {
                        target = velocity > 0 ? Int(floor(position)) + 1 : Int(ceil(position)) - 1
                    }
                    target = max(0, min(items.count - 1, target))
                    settle(to: target)
                }
        )
    }

    private func settle(to idx: Int) {
        let target = CGFloat(max(0, min(items.count - 1, idx)))
        if style.animated {
            withAnimation(.timingCurve(0.16, 0.6, 0.2, 1, duration: style.baseDuration * 1.1)) {
                position = target
            }
        } else {
            position = target
        }
        dragStart = target
    }
}

// MARK: - 深浅色动态开关（对应 LumenSwitch.java）

/// 按 Java 原版 canvas 逻辑 1:1 重绘：盖子、圆点、光晕都由同一个 p 相位驱动。
public struct LumenSwitchShape: View {
    public var progress: CGFloat   // 0 = 夜间, 1 = 白天

    private typealias RGB = (CGFloat, CGFloat, CGFloat)

    private static let trackNight: [RGB] = [(0.027, 0.027, 0.031), (0.012, 0.012, 0.016), (0.031, 0.031, 0.035)]
    private static let trackDay: [RGB] = [(0.847, 0.835, 0.820), (0.933, 0.922, 0.902), (0.875, 0.859, 0.835)]
    private static let capNight: [RGB] = [(0.259, 0.259, 0.298), (0.161, 0.161, 0.184), (0.137, 0.137, 0.173)]
    private static let capDay: [RGB] = [(0.980, 0.973, 0.957), (0.910, 0.894, 0.875), (0.953, 0.933, 0.902)]

    private static func mix(_ a: [RGB], _ b: [RGB], _ t: CGFloat) -> Gradient {
        let colors: [Color] = zip(a, b).map { pair -> Color in
            let (ca, cb) = pair
            return Color(.sRGB,
                         red: Double(ca.0 + (cb.0 - ca.0) * t),
                         green: Double(ca.1 + (cb.1 - ca.1) * t),
                         blue: Double(ca.2 + (cb.2 - ca.2) * t))
        }
        return Gradient(colors: colors)
    }

    public var body: some View {
        Canvas { ctx, size in
            let p = min(1, max(0, progress))
            // 460×248 外框，内部 440×228 画布（同 onMeasure）
            let s = min(size.width / 460, size.height / 248)
            let W: CGFloat = 440, H: CGFloat = 228
            let CW: CGFloat = W * 0.43, CH: CGFloat = H * 0.9
            let travel: CGFloat = CW * 1.21

            ctx.scaleBy(x: s, y: s)
            ctx.translateBy(x: (size.width / s - W) / 2, y: (size.height / s - H) / 2)

            // 轨道
            let trackRect = CGRect(x: 0, y: 0, width: W, height: H)
            ctx.fill(Path(roundedRect: trackRect, cornerRadius: 70),
                     with: .linearGradient(Self.mix(Self.trackNight, Self.trackDay, p),
                                           startPoint: .zero, endPoint: CGPoint(x: W, y: H)))

            // 盖子
            ctx.drawLayer { layer in
                layer.translateBy(x: W * 0.025 + p * travel, y: H * 0.05)
                let capRect = CGRect(x: 0, y: 0, width: CW, height: CH)
                let capPath = Path(roundedRect: capRect, cornerRadius: 53)
                layer.fill(capPath, with: .linearGradient(Self.mix(Self.capNight, Self.capDay, p),
                                                          startPoint: .zero,
                                                          endPoint: CGPoint(x: CW, y: CH)))
                layer.stroke(capPath, with: .color(Color.white.opacity(0.33)), lineWidth: 1.4)

                // 圆点阵列（原版在盖子中心，按 CW*0.54/200 缩放）
                layer.translateBy(x: CW * 0.5, y: CH * 0.5)
                let dotScale = CW * 0.54 / 200
                layer.scaleBy(x: dotScale, y: dotScale)
                Self.drawDots(&layer, p: p)
            }
        }
    }

    /// 原版 drawDots：21×21 网格，月亮 → 太阳按 p 插值，带哈希抖动。
    private static func drawDots(_ ctx: inout GraphicsContext, p: CGFloat) {
        let t = 4 * p * (1 - p)
        let k = 249 - 141 * p
        let dotColor = Color(.sRGB,
                             red: Double(k) / 255,
                             green: Double(k - 2) / 255,
                             blue: Double(k - 4) / 255)

        for y in -10...10 {
            for x in -10...10 {
                let fx = CGFloat(x), fy = CGFloat(y)

                var moon: CGFloat = 0
                if chypot(fx + 1, fy - 0.5) < 7.6 {
                    moon = chypot(fx - 2.6, fy + 2.6) > 6.5 ? 1 : 0.13
                }
                if (y == -8 && (7...9).contains(x)) ||
                    (x == 8 && (y == -9 || y == -7)) ||
                    (x == 4 && y == -10) ||
                    (x == 9 && y == -3) { moon = 0.76 }

                let r = chypot(fx, fy)
                let sunIsRay = r > 5.7 && r < 8.8 && abs(csin(4 * catan2(fy, fx))) < 0.22
                let sun: CGFloat = (r < 4.3 || sunIsRay) ? 1 : 0

                let alpha = moon + (sun - moon) * p
                if alpha < 0.01 { continue }

                let hash = Darwin.sin(Double(fx) * 23.31 + Double(fy) * 39.13) * 91
                let sx = CGFloat(Darwin.sin(hash))

                var dot = ctx
                dot.translateBy(x: fx * 9 + sx * 23 * t,
                                y: fy * 9 + CGFloat(Darwin.cos(hash)) * 23 * t)
                dot.rotate(by: .degrees(Double(t * sx * 1.7)))
                dot.fill(Path(CGRect(x: -3.9, y: -3.9, width: 7.8, height: 7.8)),
                         with: .color(dotColor.opacity(Double(alpha * (1 - 0.18 * t)))))
            }
        }
    }
}

public struct LumenSwitch: View {
    @Binding public var isDay: Bool
    @ObservedObject private var style = MotionStyle.shared
    @State private var p: CGFloat
    @State private var dragOrigin: CGFloat?
    @State private var isDragging = false

    private var travel: CGFloat { 440 * 0.43 * 1.21 }

    public init(isDay: Binding<Bool>, animatedFrom: CGFloat? = nil) {
        self._isDay = isDay
        self._p = State(initialValue: animatedFrom ?? (isDay.wrappedValue ? 1 : 0))
    }

    public var body: some View {
        LumenSwitchShape(progress: p)
            .aspectRatio(460.0 / 248.0, contentMode: .fit)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        isDragging = true
                        if dragOrigin == nil { dragOrigin = p }
                        p = min(1, max(0, (dragOrigin ?? p) + v.translation.width / travel))
                    }
                    .onEnded { v in
                        isDragging = false
                        dragOrigin = nil
                        // 位移太小视为点击
                        if abs(v.translation.width) < 4 {
                            commit(!isDay)
                        } else {
                            commit(p >= 0.5)
                        }
                    }
            )
            .onTapGesture { commit(!isDay) }
            .onChange(of: isDay) { _, newValue in
                guard !isDragging else { return }
                animate(to: newValue ? 1 : 0)
            }
            .accessibilityElement()
            .accessibilityLabel("亮色模式")
            .accessibilityAddTraits(isDay ? [.isButton, .isSelected] : [.isButton])
            .accessibilityValue(isDay ? "开" : "关")
    }

    private func commit(_ day: Bool) {
        animate(to: day ? 1 : 0)
        if isDay != day { isDay = day }
    }

    private func animate(to target: CGFloat) {
        // 原版：510ms × max(0.22, |Δ|)，smoothstep 曲线
        let duration = 0.51 * Double(max(0.22, abs(target - p))) / Double(style.clampSpeed(style.animationSpeed))
        if style.animated {
            withAnimation(.easeInOut(duration: duration)) { p = target }
        } else {
            p = target
        }
    }
}

// MARK: - Button style 复用

public struct PressableButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
