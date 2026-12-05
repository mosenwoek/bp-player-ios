//
//  Theme.swift
//  BP Player for iOS
//
//  液态玻璃材质：对应原版 Glass.java / GlassHw.java 的观感。
//  iOS 走原生 .ultraThinMaterial + 边缘高光描边，不模拟 Android 的 Skia 渲染。
//

import SwiftUI

public enum BPTheme: String, CaseIterable, Identifiable, Codable {
    case liquid = "液态玻璃"
    case frosted = "磨砂玻璃"
    case monet = "莫奈取色"
    case cinema = "影院暗室"

    public var id: String { rawValue }

    public var accent: Color {
        switch self {
        case .liquid: return Color(red: 1.0, green: 0.745, blue: 0.263)   // 原版 ACCENT 0xFFFFBE43
        case .frosted: return Color(red: 0.62, green: 0.78, blue: 1.0)
        case .monet: return Color(red: 0.55, green: 0.85, blue: 0.78)
        case .cinema: return Color(red: 0.94, green: 0.38, blue: 0.32)
        }
    }

    public var background: Color {
        switch self {
        case .liquid, .frosted: return Color(red: 0.055, green: 0.059, blue: 0.075)
        case .monet: return Color(red: 0.075, green: 0.078, blue: 0.09)
        case .cinema: return Color(red: 0.02, green: 0.02, blue: 0.025)
        }
    }

    public var primary: Color { Color(red: 0.949, green: 0.961, blue: 0.980) }
    public var secondary: Color { Color.white.opacity(0.62) }

    public var cardCorner: CGFloat { self == .cinema ? 8 : 20 }
}

// MARK: - 玻璃卡片

public struct GlassCard<Content: View>: View {
    public var corner: CGFloat
    public var content: Content
    public var padded: Bool

    public init(corner: CGFloat = 20, padded: Bool = true, @ViewBuilder content: () -> Content) {
        self.corner = corner
        self.padded = padded
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padded ? 14 : 0)
            .background(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .fill(Color.white.opacity(0.045))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .strokeBorder(
                                LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 0.8)
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

// MARK: - 海报视图（带占位与渐隐）

public struct PosterImage: View {
    public let url: URL?
    public var aspect: CGFloat
    public var corner: CGFloat = 14

    public init(url: URL?, aspect: CGFloat = 2.0 / 3.0, corner: CGFloat = 14) {
        self.url = url
        self.aspect = aspect
        self.corner = corner
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Color.white.opacity(0.07))
            if let url {
                AsyncImage(url: url, transaction: .init(animation: .easeOut(duration: 0.22))) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                            .transition(.opacity)
                    case .failure:
                        placeholderIcon
                    default:
                        ProgressView().tint(.white.opacity(0.4))
                    }
                }
            } else {
                placeholderIcon
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.7)
        )
    }

    private var placeholderIcon: some View {
        Image(systemName: "film")
            .font(.system(size: 26, weight: .light))
            .foregroundStyle(.white.opacity(0.25))
    }
}

// MARK: - 进度条细线

public struct ProgressHairline: View {
    public var value: Double
    public var accent: Color

    public init(value: Double, accent: Color = .accentColor) {
        self.value = value
        self.accent = accent
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16))
                Capsule().fill(accent)
                    .frame(width: max(0, geo.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 3)
    }
}

// MARK: - 区块标题

public struct SectionHeader: View {
    public let title: String
    public var subtitle: String? = nil
    public var action: (() -> Void)? = nil
    public var actionLabel: String = "全部"

    public init(_ title: String, subtitle: String? = nil,
                action: (() -> Void)? = nil, actionLabel: String = "全部") {
        self.title = title
        self.subtitle = subtitle
        self.action = action
        self.actionLabel = actionLabel
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 20, weight: .semibold))
            if let subtitle {
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            if let action {
                Button(actionLabel, action: action)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
    }
}
