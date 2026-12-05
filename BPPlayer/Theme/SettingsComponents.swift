//
//  SettingsComponents.swift
//  BP Player for iOS
//
//  设置页的自定义玻璃列表。
//
//  为什么不用系统 Form：
//    SwiftUI 的 Form/List 会强制使用系统的 grouped inset 样式，
//    深色模式下是 #1C1C1E 的实心灰块，和原版 SettingsPage 的
//    分卡片 + 玻璃底 + 20~28pt 圆角完全不是一个东西。
//
//  这里用 ScrollView + VStack + 自带背景重做同等结构。
//

import SwiftUI

// MARK: - 设置分组

public struct SettingsSection<Content: View>: View {
    public var title: String?
    public var footer: String?
    public let content: Content

    @Environment(\.bpTheme) private var theme

    public init(_ title: String? = nil, footer: String? = nil,
                @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(theme.isDay ? title : title.uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.1)
                    .foregroundStyle(theme.textMute)
                    .padding(.leading, 4)
            }

            VStack(spacing: 0) {
                content
            }
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(theme.card.opacity(theme.isDay ? 0.92 : 0.62))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(theme.isDay ? 0.5 : 0.06),
                                          lineWidth: 0.7)
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            if let footer {
                Text(footer)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.textMute)
                    .padding(.horizontal, 4)
                    .padding(.top, 1)
            }
        }
    }
}

// MARK: - 设置行

public struct SettingsRow<Trailing: View>: View {
    public var icon: LucideIcon?
    public var iconColor: Color?
    public var title: String
    public var subtitle: String?
    public var action: (() -> Void)?
    public var showsChevron: Bool
    @ViewBuilder public var trailing: () -> Trailing

    @Environment(\.bpTheme) private var theme

    public init(icon: LucideIcon? = nil,
                iconColor: Color? = nil,
                title: String,
                subtitle: String? = nil,
                showsChevron: Bool = false,
                action: (() -> Void)? = nil,
                @ViewBuilder trailing: @escaping () -> Trailing) {
        self.icon = icon
        self.iconColor = iconColor
        self.title = title
        self.subtitle = subtitle
        self.showsChevron = showsChevron
        self.action = action
        self.trailing = trailing
    }

    public var body: some View {
        let body = HStack(spacing: 11) {
            if let icon {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill((iconColor ?? theme.accent).opacity(0.16))
                        .frame(width: 28, height: 28)
                    LucideGlyph(icon, size: 15, color: iconColor ?? theme.accent, lineWidth: 1.9)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(theme.text)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(theme.textMute)
                }
            }
            Spacer(minLength: 8)
            trailing()
            if showsChevron {
                LucideGlyph(.chevronRight, size: 11, color: theme.textMute)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .contentShape(Rectangle())

        if let action {
            Button(action: action) { body }
                .buttonStyle(.plain)
        } else {
            body
        }
    }
}

// 无 trailing 的便捷构造：右侧显示一段值文本
public extension SettingsRow where Trailing == Text {
    init(icon: LucideIcon? = nil,
         iconColor: Color? = nil,
         title: String,
         subtitle: String? = nil,
         value: String = "",
         showsChevron: Bool = false,
         action: (() -> Void)? = nil) {
        self.init(icon: icon, iconColor: iconColor, title: title,
                  subtitle: subtitle, showsChevron: showsChevron, action: action) {
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }
}

// 完全为空右侧的构造
public extension SettingsRow where Trailing == EmptyView {
    init(icon: LucideIcon? = nil,
         iconColor: Color? = nil,
         title: String,
         subtitle: String? = nil,
         showsChevron: Bool = false,
         action: (() -> Void)? = nil) {
        self.init(icon: icon, iconColor: iconColor, title: title,
                  subtitle: subtitle, showsChevron: showsChevron, action: action) {
            EmptyView()
        }
    }
}

// MARK: - 分隔线

public struct SettingsDivider: View {
    @Environment(\.bpTheme) private var theme
    var inset: CGFloat = 13

    public init(inset: CGFloat = 13) { self.inset = inset }

    public var body: some View {
        Rectangle()
            .fill(theme.line)
            .frame(height: 0.7)
            .padding(.leading, inset)
    }
}

// MARK: - 玻璃开关（对应原版自定义 Toggle）

public struct GlassToggle: View {
    @Binding public var isOn: Bool
    public var accent: Color

    @Environment(\.bpTheme) private var theme

    public init(isOn: Binding<Bool>, accent: Color) {
        self._isOn = isOn
        self.accent = accent
    }

    public var body: some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? accent.opacity(0.85) : theme.textMute.opacity(0.28))
                    .frame(width: 44, height: 27)
                Circle()
                    .fill(Color.white)
                    .frame(width: 23, height: 23)
                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                    .padding(.horizontal, 2)
            }
        }
        .buttonStyle(.plain)
    }
}
