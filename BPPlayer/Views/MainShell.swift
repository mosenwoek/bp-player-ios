//
//  MainShell.swift
//  BP Player for iOS
//
//  主界面外壳。照搬 Android: MainActivity.java 的结构。
//
//  关键：底部导航**常驻**，不论是否已登录。
//  未登录时，服务器标签页显示登录/添加界面，
//  首页和观看页显示空态并引导去服务器页。
//

import SwiftUI

struct MainShell: View {
    @EnvironmentObject private var store: AppStore

    @State private var tab: NavTab = .home
    @State private var showSearch = false

    var body: some View {
        ZStack(alignment: .bottom) {
            store.theme.bg.ignoresSafeArea()

            // 内容区：即使未登录也渲染对应标签页
            Group {
                switch tab {
                case .home:
                    if store.isLoggedIn {
                        HomeView()
                    } else {
                        NeedServerHint(title: "首页", icon: .house) {
                            tab = .servers
                        }
                    }
                case .watch:
                    if store.isLoggedIn {
                        WatchView()
                    } else {
                        NeedServerHint(title: "观看", icon: .circlePlay) {
                            tab = .servers
                        }
                    }
                case .servers:
                    ServersTabView()
                case .settings:
                    SettingsView(embedded: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: 76)
            }

            // 悬浮导航：始终存在
            NavChrome(selection: $tab) {
                showSearch = true
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
        .sheet(isPresented: $showSearch) {
            SearchView().environmentObject(store)
        }
    }
}

// MARK: - 未登录提示

private struct NeedServerHint: View {
    let title: String
    let icon: LucideIcon
    let onGoServers: () -> Void

    @Environment(\.bpTheme) private var theme

    var body: some View {
        ZStack {
            theme.bg.ignoresSafeArea()
            VStack(spacing: 14) {
                LucideGlyph(icon, size: 40, color: theme.textMute, lineWidth: 1.5)
                Text("还没有连接服务器")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.text)
                Text("先去「服务器」标签添加你的 Emby 地址")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textMute)
                Button(action: onGoServers) {
                    Text("去添加")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 20).padding(.vertical, 9)
                        .background(theme.accent.opacity(0.18),
                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 80)
        }
    }
}

// MARK: - 服务器标签（未登录时就是登录页）

struct ServersTabView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    header

                    if store.servers.visibleServers.isEmpty {
                        emptyCard
                    } else {
                        ForEach(store.servers.visibleServers) { server in
                            serverRow(server)
                        }
                    }

                    addButton

                    vaultRow

                    probeRow
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
            .background(store.theme.bg.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    LumenSwitch(isDay: $store.isDay).frame(width: 74)
                }
            }
            .sheet(isPresented: $showAdd) {
                AddServerView().environmentObject(store)
            }
            .sheet(isPresented: $showVault) {
                VaultView().environmentObject(store)
            }
        }
    }

    @State private var showVault = false

    // MARK: 头部

    private var header: some View {
        VStack(spacing: 9) {
            ZStack {
                Circle().fill(store.theme.accent.opacity(0.14))
                    .frame(width: 72, height: 72).blur(radius: 10)
                LucideGlyph(.server, size: 34, color: store.theme.accent, lineWidth: 1.8)
            }
            Text("BP PLAYER")
                .font(.system(size: 21, weight: .bold, design: .rounded))
                .foregroundStyle(store.theme.text)
            Text("连接你的 Emby 服务器")
                .font(.system(size: 12))
                .foregroundStyle(store.theme.textMute)
        }
        .padding(.vertical, 14)
    }

    // MARK: 空态

    private var emptyCard: some View {
        VStack(spacing: 9) {
            LucideGlyph(.wifi, size: 26, color: store.theme.textMute, lineWidth: 1.6)
            Text("还没有服务器")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(store.theme.text)
            Text("添加 Emby 地址，例如 192.168.1.10:8096\n多行输入会自动成为备用线路")
                .font(.system(size: 11))
                .foregroundStyle(store.theme.textMute)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(store.theme.card.opacity(store.theme.isDay ? 0.9 : 0.55))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(store.theme.isDay ? 0.45 : 0.06),
                                  lineWidth: 0.8))
        )
    }

    // MARK: 服务器行

    private func serverRow(_ server: EmbyServer) -> some View {
        Button { store.selectServer(server.id) } label: {
            HStack(spacing: 12) {
                ServerIconView(server: server, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(server.displayName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(store.theme.text)
                        if server.lines.count > 1 {
                            Text("\(server.lines.count) 线路")
                                .font(.system(size: 9, weight: .medium))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(store.theme.accent.opacity(0.2), in: Capsule())
                                .foregroundStyle(store.theme.accent)
                        }
                    }
                    HStack(spacing: 5) {
                        if let line = server.activeLine {
                            Circle().fill(line.healthy ? Color.green : Color.orange)
                                .frame(width: 5, height: 5)
                        }
                        Text("\(server.user?.displayName ?? "-") · \(server.displayHost)")
                            .font(.system(size: 10))
                            .foregroundStyle(store.theme.textMute)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if store.activeServer?.id == server.id {
                    LucideGlyph(.check, size: 16, color: store.theme.accent)
                } else {
                    LucideGlyph(.chevronRight, size: 12, color: store.theme.textMute)
                }
            }
            .padding(13)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(store.theme.card.opacity(store.theme.isDay ? 0.9 : 0.55))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(store.theme.isDay ? 0.45 : 0.06),
                                      lineWidth: 0.8))
            )
        }
        .buttonStyle(PressableButtonStyle())
        .contextMenu {
            Button("移入秘密基地") { store.servers.moveToVault(server.id, vault: true) }
            Button("删除", role: .destructive) { store.removeServer(server.id) }
        }
    }

    // MARK: 底部操作

    private var addButton: some View {
        Button { showAdd = true } label: {
            HStack(spacing: 8) {
                LucideGlyph(.plus, size: 15, color: store.theme.accent, lineWidth: 2.2)
                Text("添加服务器")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(store.theme.accent)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(store.theme.accent.opacity(0.14))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(store.theme.accent.opacity(0.35), lineWidth: 0.9))
            )
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var vaultRow: some View {
        Button { showVault = true } label: {
            HStack(spacing: 9) {
                LucideGlyph(.lock, size: 13, color: store.theme.textDim, lineWidth: 1.9)
                Text(store.servers.vault.hasPassword ? "秘密基地" : "设置秘密基地")
                    .font(.system(size: 13))
                    .foregroundStyle(store.theme.text)
                Spacer()
                if !store.servers.vaultServers.isEmpty {
                    Text("\(store.servers.vaultServers.count)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(store.theme.accent)
                }
                LucideGlyph(.chevronRight, size: 11, color: store.theme.textMute)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(store.theme.card.opacity(store.theme.isDay ? 0.9 : 0.45))
            )
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var probeRow: some View {
        Button {
            Task { await store.servers.probeAllLines() }
        } label: {
            HStack(spacing: 7) {
                if store.servers.probeRunning {
                    ProgressView().scaleEffect(0.7)
                } else {
                    LucideGlyph(.wifi, size: 13, color: store.theme.textMute, lineWidth: 1.8)
                }
                Text(store.servers.probeRunning ? "探测中…" : "探测所有线路")
                    .font(.system(size: 12))
                    .foregroundStyle(store.theme.textMute)
            }
            .padding(.vertical, 8)
        }
        .disabled(store.servers.probeRunning)
    }
}

// MARK: - 观看

struct WatchView: View {
    @EnvironmentObject private var store: AppStore
    @State private var route: ItemRoute?
    @State private var resumeItems: [EmbyItem] = []
    @State private var historyItems: [EmbyItem] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if resumeItems.isEmpty && historyItems.isEmpty {
                        CompatEmptyState("还没有观看记录", icon: .clock,
                                         description: "在首页选一部片子开始播放")
                            .padding(.top, 50)
                    }

                    if !resumeItems.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader("继续观看")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 200),
                                                         spacing: 12)], spacing: 14) {
                                ForEach(resumeItems) { item in
                                    watchCard(item)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }

                    if !historyItems.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader("最近播放")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 140),
                                                         spacing: 10)], spacing: 12) {
                                ForEach(historyItems) { item in
                                    Button { route = ItemRoute(item.id) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            PosterImage(url: store.posterURL(item, width: 300),
                                                        aspect: 2.0 / 3.0, corner: 10)
                                            Text(item.displayName)
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(store.theme.text).lineLimit(1)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .padding(.vertical, 12)
            }
            .background(store.theme.bg.ignoresSafeArea())
            .navigationTitle("观看")
            .navigationBarTitleDisplayMode(.large)
            .compatNavigationDestination(item: $route) { r in
                DetailView(itemId: r.id).environmentObject(store)
            }
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func watchCard(_ item: EmbyItem) -> some View {
        Button { route = ItemRoute(item.id) } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottom) {
                    PosterImage(url: store.posterURL(item, width: 420),
                                aspect: 16.0 / 9.0, corner: 12)
                    LinearGradient(colors: [.clear, .black.opacity(0.75)],
                                   startPoint: .center, endPoint: .bottom)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.displayName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white).lineLimit(1)
                        ProgressHairline(value: item.progress, accent: store.theme.accent)
                    }
                    .padding(9)
                }
                Text(timeString(item.resumeSeconds))
                    .font(.system(size: 10)).foregroundStyle(store.theme.textMute)
            }
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        guard let client = store.client, let uid = store.userId else { return }
        resumeItems = (try? await client.resumeItems(userId: uid, limit: 12)) ?? []
        var q = EmbyClient.ItemsQuery()
        q.sortBy = "DatePlayed"
        q.sortOrder = "Descending"
        q.limit = 30
        q.filters = ["IsPlayed"]
        historyItems = (try? await client.items(userId: uid, query: q)) ?? []
    }
}
