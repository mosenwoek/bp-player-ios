//
//  LucideIcons.swift
//  BP Player for iOS
//
//  Lucide 图标，24×24 网格。
//  路径数据逐字照搬 Android: LucideNavGlyph.java / DetailIcons.java /
//  PlayerIcons.java / SettingsGlyph.java 里的 Path 绘制调用。
//
//  Android 用 Canvas + Path 画，iOS 用 SwiftUI Path + Canvas 画，
//  坐标系数完全一致（24 单位网格）。
//

import SwiftUI

// MARK: - 路径构建器

/// 照搬 Android Path API 的构建器，一一对应：
///   moveTo / lineTo / cubicTo / close / addCircle / addRoundRect
struct IconPathBuilder {
    var path = Path()

    mutating func moveTo(_ x: CGFloat, _ y: CGFloat) {
        path.move(to: CGPoint(x: x, y: y))
    }

    mutating func lineTo(_ x: CGFloat, _ y: CGFloat) {
        path.addLine(to: CGPoint(x: x, y: y))
    }

    mutating func cubicTo(_ x1: CGFloat, _ y1: CGFloat,
                          _ x2: CGFloat, _ y2: CGFloat,
                          _ x: CGFloat, _ y: CGFloat) {
        path.addCurve(to: CGPoint(x: x, y: y),
                      control1: CGPoint(x: x1, y: y1),
                      control2: CGPoint(x: x2, y: y2))
    }

    mutating func close() { path.closeSubpath() }

    mutating func addCircle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
        path.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
    }

    mutating func addRoundRect(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat,
                               _ rx: CGFloat, _ ry: CGFloat) {
        path.addRoundedRect(in: CGRect(x: l, y: t, width: r - l, height: b - t),
                            cornerSize: CGSize(width: rx, height: ry))
    }
}

// MARK: - 图标定义

public enum LucideIcon: String, CaseIterable, Sendable {
    // 导航
    case house, circlePlay, server, settings, search
    // 详情
    case play, pause, heart, check, download, subtitles, share, list
    case star, clock, calendar, users, info, tag, film, tv, music
    // 播放器
    case volume2, volumeX, sunMedium, timer, gauge, arrowLeft, cast, pictureInPicture
    case skipBack10, skipForward10, maximize, rotateCcw
    // 设置
    case lock, unlock, cloud, cloudUpload, cloudDownload, wifi, cpu, palette, type
    case chevronRight, chevronDown, chevronLeft, xmark, plus, minus, trash, pencil
    case eye, eyeOff, refresh, more, filter, sort, grid, layers

    /// 24×24 路径。返回 nil 表示还没实现（用 fallback 圆点占位）。
    public var path: Path? {
        switch self {
        case .house: return Self.housePath
        case .server: return Self.serverPath
        case .search: return Self.searchPath
        case .settings: return Self.settingsPath
        case .circlePlay, .play: return Self.circlePlayPath
        case .chevronRight: return Self.chevronRightPath
        case .chevronDown: return Self.chevronDownPath
        case .chevronLeft: return Self.chevronLeftPath
        case .xmark: return Self.xmarkPath
        case .plus: return Self.plusPath
        default: return nil
        }
    }

    // MARK: house.svg（LucideNavGlyph.HOME）

    private static var housePath: Path {
        var b = IconPathBuilder()
        b.moveTo(15, 21); b.lineTo(15, 13)
        b.cubicTo(15, 12.4477, 14.5523, 12, 14, 12)
        b.lineTo(10, 12)
        b.cubicTo(9.4477, 12, 9, 12.4477, 9, 13)
        b.lineTo(9, 21)
        b.moveTo(3, 10)
        b.cubicTo(2.9999, 9.4111, 3.2592, 8.8521, 3.709, 8.472)
        b.lineTo(10.709, 2.472)
        b.cubicTo(11.4544, 1.842, 12.5456, 1.842, 13.291, 2.472)
        b.lineTo(20.291, 8.472)
        b.cubicTo(20.7408, 8.8521, 21.0001, 9.4111, 21, 10)
        b.lineTo(21, 19)
        b.cubicTo(21, 20.1046, 20.1046, 21, 19, 21)
        b.lineTo(5, 21)
        b.cubicTo(3.8954, 21, 3, 20.1046, 3, 19)
        b.lineTo(3, 10)
        b.close()
        return b.path
    }

    // MARK: circle-play.svg（LucideNavGlyph.WATCH）

    private static var circlePlayPath: Path {
        var b = IconPathBuilder()
        b.moveTo(9, 9.003)
        b.cubicTo(8.9989, 8.6417, 9.1928, 8.3078, 9.5073, 8.1298)
        b.cubicTo(9.8217, 7.9518, 10.2077, 7.9572, 10.517, 8.144)
        b.lineTo(15.514, 11.141)
        b.cubicTo(15.8166, 11.3214, 16.002, 11.6477, 16.002, 12)
        b.cubicTo(16.002, 12.3523, 15.8166, 12.6786, 15.514, 12.859)
        b.lineTo(10.517, 15.856)
        b.cubicTo(10.2075, 16.0429, 9.8213, 16.0482, 9.5068, 15.87)
        b.cubicTo(9.1923, 15.6917, 8.9985, 15.3575, 9, 14.996)
        b.lineTo(9, 9.003)
        b.close()
        b.addCircle(12, 12, 10)
        return b.path
    }

    // MARK: server.svg（LucideNavGlyph.SERVERS）

    private static var serverPath: Path {
        var b = IconPathBuilder()
        b.addRoundRect(2, 2, 22, 10, 2, 2)
        b.addRoundRect(2, 14, 22, 22, 2, 2)
        b.moveTo(6, 6); b.lineTo(6.01, 6)
        b.moveTo(6, 18); b.lineTo(6.01, 18)
        return b.path
    }

    // MARK: settings.svg（LucideNavGlyph.SETTINGS）

    private static var settingsPath: Path {
        var b = IconPathBuilder()
        b.moveTo(9.671, 4.136)
        b.cubicTo(9.7852, 2.9348, 10.7939, 2.0174, 12.0005, 2.0174)
        b.cubicTo(13.2071, 2.0174, 14.2158, 2.9348, 14.33, 4.136)
        b.cubicTo(14.3972, 4.8959, 14.8307, 5.5754, 15.4915, 5.9567)
        b.cubicTo(16.1523, 6.3379, 16.9574, 6.3731, 17.649, 6.051)
        b.cubicTo(18.7452, 5.5533, 20.0402, 5.9686, 20.6425, 7.0111)
        b.cubicTo(21.2448, 8.0536, 20.9577, 9.3829, 19.979, 10.084)
        b.cubicTo(19.3547, 10.522, 18.983, 11.2369, 18.983, 11.9995)
        b.cubicTo(18.983, 12.7621, 19.3547, 13.477, 19.979, 13.915)
        b.cubicTo(20.9577, 14.6161, 21.2448, 15.9454, 20.6425, 16.9879)
        b.cubicTo(20.0402, 18.0304, 18.7452, 18.4457, 17.649, 17.948)
        b.cubicTo(16.9574, 17.6259, 16.1523, 17.6611, 15.4915, 18.0423)
        b.cubicTo(14.8307, 18.4236, 14.3972, 19.1031, 14.33, 19.863)
        b.cubicTo(14.2158, 21.0642, 13.2071, 21.9816, 12.0005, 21.9816)
        b.cubicTo(10.7939, 21.9816, 9.7852, 21.0642, 9.671, 19.863)
        b.cubicTo(9.6039, 19.1028, 9.1703, 18.423, 8.5092, 18.0417)
        b.cubicTo(7.8481, 17.6604, 7.0427, 17.6254, 6.351, 17.948)
        b.cubicTo(5.2548, 18.4457, 3.9598, 18.0304, 3.3575, 16.9879)
        b.cubicTo(2.7552, 15.9454, 3.0423, 14.6161, 4.021, 13.915)
        b.cubicTo(4.6453, 13.477, 5.017, 12.7621, 5.017, 11.9995)
        b.cubicTo(5.017, 11.2369, 4.6453, 10.522, 4.021, 10.084)
        b.cubicTo(3.0437, 9.3826, 2.7574, 8.0544, 3.359, 7.0127)
        b.cubicTo(3.9606, 5.971, 5.254, 5.5551, 6.35, 6.051)
        b.cubicTo(7.0416, 6.3731, 7.8467, 6.3379, 8.5075, 5.9567)
        b.cubicTo(9.1683, 5.5754, 9.6018, 4.8959, 9.669, 4.136)
        b.addCircle(12, 12, 3)
        return b.path
    }

    // MARK: search.svg（LucideNavGlyph.SEARCH）

    private static var searchPath: Path {
        var b = IconPathBuilder()
        b.moveTo(21, 21)
        b.lineTo(16.66, 16.66)
        b.addCircle(11, 11, 8)
        return b.path
    }

    // MARK: 常用小图（Lucide 标准路径）

    private static var chevronRightPath: Path {
        var b = IconPathBuilder()
        b.moveTo(9, 18); b.lineTo(15, 12); b.lineTo(9, 6)
        return b.path
    }

    private static var chevronLeftPath: Path {
        var b = IconPathBuilder()
        b.moveTo(15, 18); b.lineTo(9, 12); b.lineTo(15, 6)
        return b.path
    }

    private static var chevronDownPath: Path {
        var b = IconPathBuilder()
        b.moveTo(6, 9); b.lineTo(12, 15); b.lineTo(18, 9)
        return b.path
    }

    private static var xmarkPath: Path {
        var b = IconPathBuilder()
        b.moveTo(18, 6); b.lineTo(6, 18)
        b.moveTo(6, 6); b.lineTo(18, 18)
        return b.path
    }

    private static var plusPath: Path {
        var b = IconPathBuilder()
        b.moveTo(12, 5); b.lineTo(12, 19)
        b.moveTo(5, 12); b.lineTo(19, 12)
        return b.path
    }
}

// MARK: - 图标视图

/// 按 Lucide 规范绘制：24 网格、stroke 2、圆头圆角。
public struct LucideGlyph: View {
    public let icon: LucideIcon
    public var size: CGFloat
    public var color: Color
    public var lineWidth: CGFloat
    /// 填充模式（默认描边，和 Lucide 一致）
    public var filled: Bool

    public init(_ icon: LucideIcon, size: CGFloat = 22,
                color: Color = .white, lineWidth: CGFloat = 2, filled: Bool = false) {
        self.icon = icon
        self.size = size
        self.color = color
        self.lineWidth = lineWidth
        self.filled = filled
    }

    public var body: some View {
        Canvas { ctx, canvasSize in
            guard let p = icon.path else { return }
            // 24 网格缩放到目标尺寸
            let scale = min(canvasSize.width, canvasSize.height) / 24
            let transform = CGAffineTransform(scaleX: scale, y: scale)
            let scaled = p.applying(transform)

            if filled {
                ctx.fill(scaled, with: .color(color))
            } else {
                ctx.stroke(scaled, with: .color(color),
                           style: StrokeStyle(lineWidth: lineWidth * scale / 1.0,
                                              lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 导航栏图标（对应 LucideNavGlyph）

public enum NavGlyphKind: Int, CaseIterable {
    case home = 0, watch = 1, servers = 2, settings = 3, search = 4

    public var icon: LucideIcon {
        switch self {
        case .home: return .house
        case .watch: return .circlePlay
        case .servers: return .server
        case .settings: return .settings
        case .search: return .search
        }
    }

    public var title: String {
        switch self {
        case .home: return "首页"
        case .watch: return "观看"
        case .servers: return "服务器"
        case .settings: return "设置"
        case .search: return "搜索"
        }
    }
}

// MARK: - 占位圆点（缺图标时）

struct MissingGlyph: View {
    var size: CGFloat = 22
    var color: Color = .white

    var body: some View {
        Circle()
            .strokeBorder(color, lineWidth: 2)
            .frame(width: size * 0.6, height: size * 0.6)
            .frame(width: size, height: size)
    }
}
