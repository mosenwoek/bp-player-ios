import SwiftUI

// MARK: - 海报视图

public struct PosterImage: View {
    public let url: URL?
    public var aspect: CGFloat
    public var corner: CGFloat = 14

    @Environment(\.bpTheme) private var theme

    public init(url: URL?, aspect: CGFloat = 2.0 / 3.0, corner: CGFloat = 14) {
        self.url = url
        self.aspect = aspect
        self.corner = corner
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(theme.card.opacity(0.9))
            if let url {
                AsyncImage(url: url, transaction: .init(animation: .easeOut(duration: 0.22))) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill().transition(.opacity)
                    case .failure:
                        placeholderIcon
                    default:
                        ProgressView().tint(theme.textMute)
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
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7)
        )
    }

    private var placeholderIcon: some View {
        LucideGlyph(.film, size: 26, color: theme.textMute, lineWidth: 1.6)
    }
}

// MARK: - 进度细线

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
                Capsule().fill(Color.white.opacity(0.18))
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

    @Environment(\.bpTheme) private var theme

    public init(_ title: String, subtitle: String? = nil,
                action: (() -> Void)? = nil, actionLabel: String = "全部") {
        self.title = title
        self.subtitle = subtitle
        self.action = action
        self.actionLabel = actionLabel
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 19, weight: .semibold)).foregroundStyle(theme.text)
            if let subtitle {
                Text(subtitle).font(.system(size: 11)).foregroundStyle(theme.textMute)
            }
            Spacer()
            if let action {
                Button(actionLabel, action: action)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textDim)
            }
        }
        .padding(.horizontal, 18)
    }
}
