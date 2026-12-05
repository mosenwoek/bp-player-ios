//
//  BPPlayerApp.swift
//  BP Player for iOS
//
//  应用入口 + 根路由。
//

import SwiftUI

@main
struct BPPlayerApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environment(\.bpTheme, store.theme)
                .environment(\.presetOverride, store.themePreset)
                .environment(\.dayOverride, store.isDay)
                .preferredColorScheme(store.isDay ? .light : .dark)
                .tint(store.theme.accent)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showSplash = true

    var body: some View {
        ZStack {
            store.theme.background.ignoresSafeArea()

            if store.isLoggedIn {
                MainShell()
                    .transition(.opacity)
            } else {
                ServerListView()
                    .transition(.opacity)
            }

            if showSplash {
                SplashView()
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: store.isLoggedIn)
        .task {
            try? await Task.sleep(nanoseconds: 900_000_000)
            withAnimation(.easeOut(duration: 0.4)) { showSplash = false }
        }
    }
}

// MARK: - 启动画面

private struct SplashView: View {
    @EnvironmentObject private var store: AppStore
    @State private var pulse = false

    var body: some View {
        ZStack {
            store.theme.background.ignoresSafeArea()
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(store.theme.accent.opacity(0.16))
                        .frame(width: 108, height: 108)
                        .scaleEffect(pulse ? 1.12 : 0.94)
                        .blur(radius: 12)
                    LucideGlyph(.circlePlay, size: 52, color: store.theme.accent, lineWidth: 1.6)
                }
                Text("BP PLAYER")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .tracking(3)
                    .foregroundStyle(store.theme.primary)
                Text("Emby 客户端 · iOS")
                    .font(.system(size: 12))
                    .foregroundStyle(store.theme.secondary)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}
