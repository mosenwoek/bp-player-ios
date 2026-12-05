//
//  NavBar.swift
//  BP Player for iOS
//
//  底部导航栏。照搬 Android: NavBubbleStrip.java (259 行) +
//  NavChromeGeometry.java (48 行) + NavBubbleOptics.java (66 行)
//
//  核心是一个"水滴形"选中指示器：
//    - 圆头 + 拖尾，拖得越快尾巴越长（buildOutline）
//    - 拖拽时橡皮筋回弹（relax / trail）
//    - 松手吸附到最近的标签
//    - 圆角裁剪到轨道内（fitToRail）
//

import SwiftUI

// MARK: - 标签定义

public enum NavTab: Int, CaseIterable, Identifiable, Hashable {
    case home = 0
    case watch = 1
    case servers = 2
    case search = 3
    case settings = 4

    public var id: Int { rawValue }

    public var icon: LucideIcon {
        switch self {
        case .home: return .house
        case .watch: return .circlePlay
        case .servers: return .server
        case .search: return .search
        case .settings: return .settings
        }
    }

    public var title: String {
        switch self {
        case .home: return "首页"
        case .watch: return "观看"
        case .servers: return "服务器"
        case .search: return "搜索"
        case .settings: return "设置"
        }
    }
}

// MARK: - 几何（对应 NavChromeGeometry.java）

struct NavChromeGeometry {
    let expandedWidth: CGFloat
    let compactWidth: CGFloat
    let barHeight: CGFloat
    let barStart: CGFloat
    let barEnd: CGFloat
    let barBottom: CGFloat
    let searchSize: CGFloat
    let searchEnd: CGFloat
    let occupiedBottom: CGFloat

    init(density: CGFloat, width: CGFloat, systemStart: CGFloat, systemEnd: CGFloat,
         systemBottom: CGFloat, full: Bool, height: CGFloat, margin: CGFloat,
         bottom: CGFloat, tabCount: Int) {
        let available = max(2, width - systemStart - systemEnd)
        let gap = min(8 * density, available / 8)
        let endPad = full ? gap : 0

        // 保持等高，同时尽量留出 48dp 的标签宽度
        let minTab = 48 * density
        let usable = available - gap - endPad
        let allowedHeight = min(usable / 2,
                                max(minTab, usable - minTab * CGFloat(tabCount)))
        barHeight = min(max(48 * density, height * density), allowedHeight)
        compactWidth = barHeight
        searchSize = barHeight

        let reserve = searchSize + gap + endPad
        let wanted = max(compactWidth, minTab * CGFloat(tabCount))
        let side = full ? 0 : min(margin * density,
                                  max(0, (available - reserve - wanted) / 2))
        barStart = systemStart + side
        barEnd = systemEnd + side + reserve
        searchEnd = systemEnd + side + endPad
        expandedWidth = available - 2 * side - reserve
        barBottom = systemBottom + (full ? 0 : bottom * density)
        occupiedBottom = barBottom + barHeight
    }

    /// smoothstep（原版 ease）
    static func ease(_ phase: Double) -> Double {
        let t = min(1, max(0, phase))
        return t * t * (3 - 2 * t)
    }

    func opticalWidth(_ reveal: Double) -> CGFloat {
        compactWidth + (expandedWidth - compactWidth) * CGFloat(reveal)
    }
}

// MARK: - 水滴轮廓（对应 buildOutline）

/// 圆头 + 单侧拖尾的水滴形状。
/// `sign` 是拖尾方向，`length` 是拖尾长度。
struct BubbleShape: Shape {
    var center: CGFloat
    var half: CGFloat
    var height: CGFloat
    var tailLength: CGFloat
    var sign: CGFloat      // +1 向右拖，-1 向左拖
    var railHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let cy = railHeight * 0.5
        let h = height
        let px = center
        let tip = -half - tailLength
        let neck = -half * 0.48
        let k: CGFloat = 0.55228475

        p.move(to: CGPoint(x: px, y: cy - h))
        p.addCurve(to: CGPoint(x: px + sign * half, y: cy),
                   control1: CGPoint(x: px + sign * half * k, y: cy - h),
                   control2: CGPoint(x: px + sign * half, y: cy - h * k))
        p.addCurve(to: CGPoint(x: px, y: cy + h),
                   control1: CGPoint(x: px + sign * half, y: cy + h * k),
                   control2: CGPoint(x: px + sign * half * k, y: cy + h))

        if tailLength <= 0.5 {
            // 没有拖尾：完整圆头
            p.addCurve(to: CGPoint(x: px - sign * half, y: cy),
                       control1: CGPoint(x: px - sign * half * k, y: cy + h),
                       control2: CGPoint(x: px - sign * half, y: cy + h * k))
            p.addCurve(to: CGPoint(x: px, y: cy - h),
                       control1: CGPoint(x: px - sign * half, y: cy - h * k),
                       control2: CGPoint(x: px - sign * half * k, y: cy - h))
        } else {
            // 有拖尾：收窄成月牙
            let taper = min(1, tailLength / (half * 0.65))
            let fine = h * (0.48 - 0.41 * taper)
            p.addCurve(to: CGPoint(x: px + sign * tip, y: cy),
                       control1: CGPoint(x: px + sign * neck, y: cy + h),
                       control2: CGPoint(x: px + sign * (tip + tailLength * 0.34), y: cy + fine))
            p.addCurve(to: CGPoint(x: px, y: cy - h),
                       control1: CGPoint(x: px + sign * (tip + tailLength * 0.21), y: cy - fine * 0.65),
                       control2: CGPoint(x: px + sign * neck, y: cy - h))
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - 导航栏

public struct NavBar: View {
    @Binding public var selection: NavTab
    public var onSelect: (NavTab) -> Void

    @Environment(\.bpTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    // 状态（对应 NavBubbleStrip 的字段）
    @State private var center: CGFloat?
    @State private var trail: CGFloat = 0
    @State private var slideDirection: CGFloat = 1
    @State private var lift: CGFloat = 0
    @State private var dragging = false
    @State private var dragX: CGFloat = 0
    @State private var lastMoveTime: Date = .distantPast
    @State private var relaxTask: Task<Void, Never>?

    @State private var tabCenters: [CGFloat] = []
    @State private var tabWidths: [CGFloat] = []

    private let tabs = NavTab.allCases

    public init(selection: Binding<NavTab>, onSelect: @escaping (NavTab) -> Void = { _ in }) {
        self._selection = selection
        self.onSelect = onSelect
    }

    public var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let halfHeight = height * 0.5

            ZStack(alignment: .leading) {
                // 轨道底
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Capsule().fill(Color.white.opacity(theme.isDay ? 0.30 : 0.06))
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.06)],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 0.7)
                    )

                // 选中气泡
                bubble(height: height, halfHeight: halfHeight)
                    .fill(
                        LinearGradient(
                            colors: theme.glass
                                ? [Color.white.opacity(0.22), Color.white.opacity(0.10)]
                                : [theme.accent.opacity(theme.isDay ? 0.16 : 0.22),
                                   theme.accent.opacity(theme.isDay ? 0.12 : 0.16)],
                            startPoint: .top, endPoint: .bottom)
                    )
                    .overlay(
                        bubble(height: height, halfHeight: halfHeight)
                            .stroke(
                                LinearGradient(
                                    colors: [.white.opacity(0.68), .white.opacity(0.24),
                                             .white.opacity(0.48)],
                                    startPoint: .top, endPoint: .bottom),
                                lineWidth: 0.7)
                    )
                    .allowsHitTesting(false)

                // 图标
                HStack(spacing: 0) {
                    ForEach(tabs) { tab in
                        tabButton(tab, height: height)
                    }
                }
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
            .gesture(dragGesture(width: geo.size.width, height: height))
            .onAppear { measure(width: geo.size.width, height: height) }
            .onChange(of: geo.size.width) { w in
                measure(width: w, height: height)
            }
        }
        .frame(height: 58)
    }

    // MARK: 气泡

    private func bubble(height: CGFloat, halfHeight: CGFloat) -> BubbleShape {
        let activeIndex = tabIndex(nearest: center ?? currentCenter())
        let activeWidth = tabWidths.indices.contains(activeIndex)
            ? tabWidths[activeIndex] : 52
        let px = center ?? currentCenter()
        let half = min(max(halfHeight * 0.96, activeWidth * 0.38) + 5 * displayScale * lift,
                       UIScreen.main.bounds.width * 0.47)
        let clamped = max(half, min((tabCenters.last ?? 0) + half, px))
        let sign = slideDirection < 0 ? CGFloat(-1) : 1
        let room = sign > 0 ? clamped - half : (tabCenters.last ?? 0) - clamped + half
        let length = max(0, min(trail, room + 1.5 * displayScale * lift))
        let h = max(1, halfHeight + (-1.6 + 3.6 * lift) * displayScale)

        return BubbleShape(center: clamped, half: half, height: h,
                           tailLength: length, sign: sign, railHeight: height)
    }

    // MARK: 单个标签

    private func tabButton(_ tab: NavTab, height: CGFloat) -> some View {
        let isActive = (dragging ? hoverTab() : selection) == tab
        return Button {
            guard !dragging else { return }
            select(tab)
        } label: {
            LucideGlyph(tab.icon,
                        size: 20,
                        color: isActive ? theme.text : theme.textMute,
                        lineWidth: 1.9)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 手势

    private func dragGesture(width: CGFloat, height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .local)
            .onChanged { v in
                if !dragging {
                    dragging = true
                    center = currentCenter()
                    startRelax()
                }
                dragX = v.location.x
                let next = nearestTab(v.location.x)
                let nextCenter = tabCenters.indices.contains(next) ? tabCenters[next] : dragX
                let delta = nextCenter - (center ?? nextCenter)
                if abs(delta) > 1 {
                    slideDirection = delta < 0 ? -1 : 1
                }
                // 拖尾随速度增长
                let speed = abs(delta) / max(8, CGFloat(Date().timeIntervalSince(lastMoveTime)) * 1000)
                trail = trail * 0.73 + abs(delta) * 0.92 + speed * 53
                lastMoveTime = Date()
                lift = min(1, trail / (60 * displayScale))

                withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.86)) {
                    center = clampCenter(v.location.x, next: next)
                }
            }
            .onEnded { v in
                dragging = false
                stopRelax()
                let target = nearestTab(v.location.x)
                snapTo(target)
            }
    }

    private func startRelax() {
        relaxTask?.cancel()
        relaxTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 16_000_000)
                guard dragging else { return }
                if Date().timeIntervalSince(lastMoveTime) > 0.045, trail > 0.5 {
                    trail *= 0.93
                    lift = min(1, trail / (60 * displayScale))
                }
            }
        }
    }

    private func stopRelax() {
        relaxTask?.cancel()
        relaxTask = nil
    }

    // MARK: 吸附

    private func select(_ tab: NavTab) {
        guard tab != selection else { return }
        let from = currentCenter()
        selection = tab
        onSelect(tab)
        let to = tabCenters.indices.contains(tab.rawValue) ? tabCenters[tab.rawValue] : from
        slideDirection = to < from ? -1 : 1
        trail = abs(to - from)
        withAnimation(.timingCurve(0.22, 0.9, 0.24, 1, duration: 0.42)) {
            center = to
            trail = 0
            lift = 0
        }
    }

    private func snapTo(_ index: Int) {
        guard tabCenters.indices.contains(index) else { return }
        let to = tabCenters[index]
        let from = center ?? to
        slideDirection = to < from ? -1 : 1
        withAnimation(.timingCurve(0.22, 0.9, 0.24, 1, duration: 0.42)) {
            center = to
            trail = 0
            lift = 0
        }
        let tab = tabs[index]
        if tab != selection {
            selection = tab
            onSelect(tab)
        }
    }

    // MARK: 几何辅助

    private func measure(width: CGFloat, height: CGFloat) {
        let count = CGFloat(tabs.count)
        guard width > 0, count > 0 else { return }
        let itemW = width / count
        tabWidths = Array(repeating: itemW, count: tabs.count)
        tabCenters = (0..<tabs.count).map { itemW * (CGFloat($0) + 0.5) }
        if center == nil { center = currentCenter() }
    }

    private func currentCenter() -> CGFloat {
        tabCenters.indices.contains(selection.rawValue)
            ? tabCenters[selection.rawValue]
            : 0
    }

    private func nearestTab(_ x: CGFloat) -> Int {
        var best = 0
        var distance = CGFloat.greatestFiniteMagnitude
        for (i, c) in tabCenters.enumerated() {
            let d = abs(x - c)
            if d < distance { distance = d; best = i }
        }
        return best
    }

    private func hoverTab() -> NavTab {
        NavTab(rawValue: nearestTab(dragX)) ?? selection
    }

    /// 限制气泡中心，避免超出轨道（对应 clampCenter）
    private func clampCenter(_ position: CGFloat, next: Int) -> CGFloat {
        let width = tabCenters.last.map { $0 * 2 - (tabCenters.count > 1 ? tabCenters[tabCenters.count - 2] : 0) } ?? 0
        let half = min(width * 0.5,
                       (tabWidths.indices.contains(next) ? tabWidths[next] : 52) * 0.43)
        return min(width - half, max(half, position))
    }

    private func tabIndex(nearest center: CGFloat) -> Int {
        nearestTab(center)
    }
}

// MARK: - 悬浮搜索 + 导航（对应 NavChromeGeometry 的双控件布局）

public struct NavChrome: View {
    @Binding public var selection: NavTab
    public var onSearch: () -> Void

    @Environment(\.bpTheme) private var theme

    public init(selection: Binding<NavTab>, onSearch: @escaping () -> Void) {
        self._selection = selection
        self.onSearch = onSearch
    }

    public var body: some View {
        HStack(spacing: 8) {
            NavBar(selection: $selection)
                .frame(maxWidth: .infinity)

            Button(action: onSearch) {
                LucideGlyph(.search, size: 20, color: theme.text, lineWidth: 1.9)
                    .frame(width: 58, height: 58)
                    .background(
                        Circle()
                            .fill(.ultraThinMaterial)
                            .overlay(Circle().fill(Color.white.opacity(theme.isDay ? 0.30 : 0.06)))
                            .overlay(Circle().strokeBorder(
                                LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.06)],
                                               startPoint: .top, endPoint: .bottom),
                                lineWidth: 0.7))
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
    }
}
