//
//  Compat.swift
//  BP Player for iOS
//
//  iOS 16.0 兼容层。
//
//  背景：工程最初把最低版本设成 17.0，用了 4 类 iOS 17 专属 API。
//  用 TrollStore 装到 16.6.1 上会直接闪退——TrollStore 绕过了版本检查，
//  但绕不过 dyld 找不到符号。
//
//  这里把 iOS 17 的写法全部包成 iOS 16 可用的等价实现。
//

import SwiftUI

// MARK: - ContentUnavailableView（iOS 17）

/// iOS 16 上的等价实现。
/// 用法与原版一致：图标 + 标题 + 说明。
public struct CompatEmptyState: View {
    public var title: String
    public var systemImage: String
    public var description: String?
    public var icon: LucideIcon?

    @Environment(\.bpTheme) private var theme

    public init(_ title: String, systemImage: String, description: String? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.description = description
        self.icon = nil
    }

    public init(_ title: String, icon: LucideIcon, description: String? = nil) {
        self.title = title
        self.systemImage = ""
        self.description = description
        self.icon = icon
    }

    public var body: some View {
        VStack(spacing: 10) {
            if let icon {
                LucideGlyph(icon, size: 34, color: theme.textMute, lineWidth: 1.6)
            } else {
                Image(systemName: systemImage)
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(theme.textMute)
            }
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(theme.text)
            if let description {
                Text(description)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textMute)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

// MARK: - navigationDestination(item:)（iOS 17）

/// iOS 16 的等价实现：用 `navigationDestination(isPresented:)` + 可选状态。
public extension View {
    func compatNavigationDestination<Item: Identifiable, Destination: View>(
        item: Binding<Item?>,
        @ViewBuilder destination: @escaping (Item) -> Destination
    ) -> some View {
        self.navigationDestination(isPresented: Binding(
            get: { item.wrappedValue != nil },
            set: { if !$0 { item.wrappedValue = nil } }
        )) {
            if let value = item.wrappedValue {
                destination(value)
            }
        }
    }
}

// MARK: - layerEffect（iOS 17）

/// iOS 16 上 `layerEffect` 不存在，退化成普通材质。
/// 视觉上接近，但没有真实折射/色散。
public extension View {
    @ViewBuilder
    func compatLayerEffect() -> some View {
        if #available(iOS 17.0, *) {
            self
        } else {
            self.overlay(
                RoundedRectangle(cornerRadius: 0)
                    .fill(.ultraThinMaterial)
                    .opacity(0.001)
                    .allowsHitTesting(false)
            )
        }
    }
}

// MARK: - onChange 单参数版本（iOS 16）

/// iOS 17 起 `onChange(of:)` 改成了双参数。
/// iOS 16 只支持单参数版本，这里统一封装。
public extension View {
    func compatOnChange<V: Equatable>(of value: V,
                                      perform action: @escaping (V) -> Void) -> some View {
        if #available(iOS 17.0, *) {
            return AnyView(self.onChange(of: value) { _, newValue in action(newValue) })
        } else {
            return AnyView(self.onChange(of: value, perform: action))
        }
    }
}

// MARK: - presentationBackground（iOS 16.4）

public extension View {
    @ViewBuilder
    func compatPresentationBackground(_ material: Material) -> some View {
        if #available(iOS 16.4, *) {
            self.presentationBackground(material)
        } else {
            self
        }
    }
}

// MARK: - 版本检查

public enum Runtime {
    public static var iOSVersion: String {
        UIDevice.current.systemVersion
    }

    public static var majorVersion: Int {
        Int(UIDevice.current.systemVersion.split(separator: ".").first ?? "0") ?? 0
    }

    /// iOS 17+ 才有的能力
    public static var supportsLayerEffect: Bool {
        if #available(iOS 17.0, *) { return true } else { return false }
    }

    public static var supportsSwiftUI17: Bool {
        if #available(iOS 17.0, *) { return true } else { return false }
    }
}

#if canImport(UIKit)
import UIKit
#endif
