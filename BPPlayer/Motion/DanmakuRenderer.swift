//
//  DanmakuRenderer.swift
//  BP Player for iOS
//
//  弹幕渲染层。对应 Android: DanmakuView.java + DanmakuController.java (483 行)
//
//  核心是轨道调度：滚动弹幕按轨道分配，避免同轨道重叠；
//  顶部/底部固定弹幕按滞留时间占位。
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 轨道调度器

/// 纯逻辑，与渲染解耦，方便单测。
public struct DanmakuScheduler {

    /// 一条正在飞的弹幕
    public struct Active: Identifiable {
        public var id: UUID { _id }
        let _id: UUID
        public let comment: DanmakuComment
        public let lane: Int
        /// 进入时间（秒）
        public let startTime: Double
        /// 预计离开时间
        public let endTime: Double

        init(id: UUID, comment: DanmakuComment, lane: Int, startTime: Double, endTime: Double) {
            self._id = id; self.comment = comment; self.lane = lane
            self.startTime = startTime; self.endTime = endTime
        }
    }

    public var laneCount: Int
    public var laneHeight: CGFloat
    public var fontSize: CGFloat
    public var scrollDuration: Double = 8.0     // 一条滚动弹幕穿过屏幕的秒数
    public var fixedDuration: Double = 4.0      // 顶部/底部弹幕停留秒数
    public var displayArea: CGFloat = 0.45      // 屏幕上方多少比例留给弹幕
    public var opacity: Double = 0.9
    public var speedScale: Double = 1.0

    private var active: [Active] = []
    private var laneFreeAt: [Double] = []       // 每条轨道下次可用时间

    public init(laneCount: Int = 12, laneHeight: CGFloat = 22, fontSize: CGFloat = 17) {
        self.laneCount = laneCount
        self.laneHeight = laneHeight
        self.fontSize = fontSize
        reset()
    }

    public mutating func reset() {
        active.removeAll()
        laneFreeAt = Array(repeating: 0, count: max(1, laneCount))
    }

    public mutating func configure(laneCount: Int, laneHeight: CGFloat, fontSize: CGFloat) {
        self.laneCount = max(1, laneCount)
        self.laneHeight = laneHeight
        self.fontSize = fontSize
        reset()
    }

    /// 估算文本宽度（中文按字号宽，英文窄一些）
    private func estimatedWidth(_ text: String) -> CGFloat {
        var w: CGFloat = 0
        for scalar in text.unicodeScalars {
            if scalar.value < 128 {
                w += fontSize * 0.55
            } else if (0x4E00...0x9FFF).contains(scalar.value) {
                w += fontSize
            } else {
                w += fontSize * 0.85
            }
        }
        return max(w, fontSize * 2)
    }

    /// 提交一条弹幕，返回它的轨道与时间窗口；无可用轨道返回 nil（丢弃）。
    public mutating func submit(_ comment: DanmakuComment, at now: Double,
                                screenWidth: CGFloat) -> Active? {
        let duration: Double
        switch comment.mode {
        case .scroll: duration = scrollDuration / max(1, speedScale)
        case .top, .bottom: duration = fixedDuration
        }

        switch comment.mode {
        case .scroll:
            // 滚动：找最早可用的轨道；考虑弹幕速度，留出前一条离开屏幕的时间
            let textWidth = estimatedWidth(comment.text)
            let travelTime = duration
            // 前一条完全进入屏幕所需时间 ≈ (文字宽度 / (屏宽+文字宽)) * travelTime
            let entryTime = travelTime * Double(textWidth / (screenWidth + textWidth))
            for lane in 0..<laneCount {
                if laneFreeAt[lane] <= now {
                    laneFreeAt[lane] = now + entryTime + 0.25
                    let item = Active(id: UUID(), comment: comment, lane: lane,
                                      startTime: now, endTime: now + travelTime)
                    active.append(item)
                    return item
                }
            }
            return nil

        case .top, .bottom:
            // 固定弹幕：顶部从 0 往下，底部从末尾往上
            let range = comment.mode == .top ? Array(0..<laneCount) : Array((0..<laneCount).reversed())
            for lane in range {
                if laneFreeAt[lane] <= now {
                    laneFreeAt[lane] = now + duration
                    let item = Active(id: UUID(), comment: comment, lane: lane,
                                      startTime: now, endTime: now + duration)
                    active.append(item)
                    return item
                }
            }
            return nil
        }
    }

    /// 清理过期弹幕
    public mutating func tick(_ now: Double) {
        active.removeAll { $0.endTime <= now }
    }

    /// 当前正在显示的弹幕（含归一化进度 0…1）
    public func visible(at now: Double) -> [(active: Active, progress: Double)] {
        active.compactMap { item in
            guard now >= item.startTime, now <= item.endTime else { return nil }
            let span = max(0.001, item.endTime - item.startTime)
            return (item, (now - item.startTime) / span)
        }
    }

    public var activeCount: Int { active.count }
}

// MARK: - 渲染视图

public struct DanmakuOverlay: View {
    public let comments: [DanmakuComment]
    /// 与播放进度同步的当前时间（秒）
    public let currentTime: Double
    /// 暂停时不推进
    public let isPlaying: Bool
    public var opacity: Double
    public var fontSize: CGFloat
    public var speedScale: Double
    /// 显示区域占屏幕高度比例
    public var areaRatio: CGFloat

    @State private var scheduler = DanmakuScheduler()
    @State private var lastTime: Double = 0
    @State private var cursor = 0
    @State private var seeded = false

    public init(comments: [DanmakuComment], currentTime: Double, isPlaying: Bool,
                opacity: Double = 0.9, fontSize: CGFloat = 17,
                speedScale: Double = 1.0, areaRatio: CGFloat = 0.45) {
        self.comments = comments
        self.currentTime = currentTime
        self.isPlaying = isPlaying
        self.opacity = opacity
        self.fontSize = fontSize
        self.speedScale = speedScale
        self.areaRatio = areaRatio
    }

    public var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying)) { timeline in
                Canvas { ctx, size in
                    draw(ctx: &ctx, size: size, now: currentTime)
                }
            }
            .compatOnChange(of: currentTime) { _ in
                advance()
            }
            .compatOnChange(of: comments.count) { _ in
                reset()
            }
            .onAppear {
                configure(for: geo.size)
                reset()
                advance()
            }
            .compatOnChange(of: geo.size) { newSize in
                configure(for: newSize)
            }
        }
        .allowsHitTesting(false)
        .clipped()
    }

    private func configure(for size: CGSize) {
        let lineH = fontSize * 1.45
        let available = size.height * areaRatio
        let lanes = max(3, min(20, Int(available / lineH)))
        scheduler.configure(laneCount: lanes, laneHeight: lineH, fontSize: fontSize)
        scheduler.opacity = opacity
        scheduler.speedScale = speedScale
    }

    private func reset() {
        scheduler.reset()
        cursor = 0
        seeded = false
    }

    /// 把当前时间之前该出现的弹幕推进调度器
    private func advance() {
        guard !comments.isEmpty else { return }
        let now = currentTime

        // 跳播（快进/后退）：重排
        if now < lastTime - 1.0 || now > lastTime + 3.0 {
            scheduler.reset()
            cursor = 0
            seeded = true
            // 只补最近 4 秒内的，历史不补
            cursor = comments.firstIndex { $0.timeMs > Int64((now - 4) * 1000) } ?? comments.count
        }

        // 追赶
        while cursor < comments.count, Double(comments[cursor].timeMs) / 1000.0 <= now {
            let c = comments[cursor]
            let late = now - Double(c.timeMs) / 1000.0
            // 迟到超过 1.5 秒的丢弃，避免一堆弹幕瞬间涌出
            if late < 1.5 {
                _ = scheduler.submit(c, at: now, screenWidth: 400)
            }
            cursor += 1
        }
        scheduler.tick(now)
        lastTime = now
    }

    private func draw(ctx: inout GraphicsContext, size: CGSize, now: Double) {
        let items = scheduler.visible(at: now)
        guard !items.isEmpty else { return }

        for entry in items {
            let item = entry.active
            let progress = entry.progress
            var x: CGFloat
            var y: CGFloat

            switch item.comment.mode {
            case .scroll:
                let w = measuredWidth(item.comment.text)
                x = size.width - (size.width + w) * CGFloat(progress)
                y = CGFloat(item.lane) * scheduler.laneHeight + scheduler.laneHeight / 2

            case .top:
                x = size.width / 2
                y = CGFloat(item.lane) * scheduler.laneHeight + scheduler.laneHeight / 2

            case .bottom:
                x = size.width / 2
                let maxLane = scheduler.laneCount - 1
                let fromBottom = maxLane - item.lane
                y = size.height - CGFloat(fromBottom + 1) * scheduler.laneHeight + scheduler.laneHeight / 2
            }

            let color = Color(.sRGB,
                              red: Double((item.comment.color >> 16) & 0xFF) / 255,
                              green: Double((item.comment.color >> 8) & 0xFF) / 255,
                              blue: Double(item.comment.color & 0xFF) / 255)

            var resolved = ctx.resolve(
                Text(item.comment.text.isEmpty ? " " : item.comment.text)
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundColor(color)
            )
            resolved.shading = .color(color)

            // 描边：先画黑描边再画正文，保证浅色文字在亮背景上可读
            var stroke = ctx
            stroke.translateBy(x: x, y: y)
            stroke.draw(
                Text(item.comment.text.isEmpty ? " " : item.comment.text)
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundColor(.black),
                at: .zero,
                anchor: item.comment.mode == .scroll ? .leading : .center
            )

            ctx.draw(resolved, at: CGPoint(x: x, y: y),
                     anchor: item.comment.mode == .scroll ? .leading : .center)
        }
    }

    private func measuredWidth(_ text: String) -> CGFloat {
        var w: CGFloat = 0
        for scalar in text.unicodeScalars {
            if scalar.value < 128 { w += fontSize * 0.55 }
            else if (0x4E00...0x9FFF).contains(scalar.value) { w += fontSize }
            else { w += fontSize * 0.85 }
        }
        return max(w, fontSize * 2)
    }
}

// MARK: - 弹幕开关与偏好

@MainActor
public final class DanmakuPrefs: ObservableObject {
    @Published public var enabled: Bool { didSet { save() } }
    @Published public var opacity: Double { didSet { save() } }
    @Published public var fontSize: CGFloat { didSet { save() } }
    @Published public var speedScale: Double { didSet { save() } }
    @Published public var areaRatio: CGFloat { didSet { save() } }
    @Published public var showScroll: Bool { didSet { save() } }
    @Published public var showTop: Bool { didSet { save() } }
    @Published public var showBottom: Bool { didSet { save() } }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: "bp.danmaku.enabled") as? Bool ?? false
        opacity = defaults.object(forKey: "bp.danmaku.opacity") as? Double ?? 0.9
        fontSize = CGFloat(defaults.object(forKey: "bp.danmaku.fontSize") as? Double ?? 17)
        speedScale = defaults.object(forKey: "bp.danmaku.speed") as? Double ?? 1.0
        areaRatio = CGFloat(defaults.object(forKey: "bp.danmaku.area") as? Double ?? 0.45)
        showScroll = defaults.object(forKey: "bp.danmaku.scroll") as? Bool ?? true
        showTop = defaults.object(forKey: "bp.danmaku.top") as? Bool ?? true
        showBottom = defaults.object(forKey: "bp.danmaku.bottom") as? Bool ?? true
    }

    public func setDefaultsIfNeeded() {
        if defaults.object(forKey: "bp.danmaku.enabled") == nil { save() }
    }

    private func save() {
        defaults.set(enabled, forKey: "bp.danmaku.enabled")
        defaults.set(opacity, forKey: "bp.danmaku.opacity")
        defaults.set(Double(fontSize), forKey: "bp.danmaku.fontSize")
        defaults.set(speedScale, forKey: "bp.danmaku.speed")
        defaults.set(Double(areaRatio), forKey: "bp.danmaku.area")
        defaults.set(showScroll, forKey: "bp.danmaku.scroll")
        defaults.set(showTop, forKey: "bp.danmaku.top")
        defaults.set(showBottom, forKey: "bp.danmaku.bottom")
    }

    /// 按偏好过滤弹幕
    public func filtered(_ all: [DanmakuComment]) -> [DanmakuComment] {
        guard enabled else { return [] }
        return all.filter { c in
            switch c.mode {
            case .scroll: return showScroll
            case .top: return showTop
            case .bottom: return showBottom
            }
        }
    }
}
