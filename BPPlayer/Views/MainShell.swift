//
//  MainShell.swift
//  BP Player for iOS
//
//  底部导航 + 五个标签页。
//  照搬 Android: MainActivity.java (1005 行) 的页面结构。
//

import SwiftUI

struct MainShell: View {
    @EnvironmentObject private var store: AppStore

    @State private var tab: NavTab = .home
    @State private var showSearch = false

    var body: some View {
        ZStack(alignment: .bottom) {
            store.theme.bg.ignoresSafeArea()

            // 内容区
            Group {
                switch tab {
                case .home:
                    HomeView()
                case .watch:
                    WatchView()
                case .servers:
                    ServersTabView()
                case .search:
                    SearchTabView()
                case .settings:
                    SettingsView(embedded: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom) {
                // 给导航栏留出空间
                Color.clear.frame(height: 74)
            }

            // 悬浮导航
            NavChrome(selection: $tab) {
                showSearch = true
            }
            .padding(.bottom, 6)
        }
        .sheet(isPresented: $showSearch) {
            SearchView().environmentObject(store)
        }
    }
}

// MARK: - 观看（继续观看 + 历史）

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
                            .padding(.top, 60)
                    }

                    if !resumeItems.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader("继续观看")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 200),
                                                         spacing: 12)],
                                      spacing: 14) {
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
                                                         spacing: 10)],
                                      spacing: 12) {
                                ForEach(historyItems) { item in
                                    Button { route = ItemRoute(item.id) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            PosterImage(url: store.posterURL(item, width: 300),
                                                        aspect: 2.0 / 3.0, corner: 10)
                                            Text(item.displayName)
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(store.theme.text)
                                                .lineLimit(1)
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

// MARK: - 服务器标签

struct ServersTabView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if store.servers.visibleServers.isEmpty {
                        CompatEmptyState("还没有服务器", icon: .server,
                                         description: "点右上角添加你的 Emby 地址")
                            .padding(.top, 50)
                    } else {
                        ForEach(store.servers.visibleServers) { server in
                            serverRow(server)
                        }
                    }
                }
                .padding(16)
            }
            .background(store.theme.bg.ignoresSafeArea())
            .navigationTitle("服务器")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: {
                        LucideGlyph(.plus, size: 17, color: store.theme.accent)
                    }
                }
            }
            .sheet(isPresented: $showAdd) {
                AddServerView().environmentObject(store)
            }
        }
    }

    private func serverRow(_ server: EmbyServer) -> some View {
        Button { store.selectServer(server.id) } label: {
            HStack(spacing: 12) {
                ServerIconView(server: server, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(server.displayName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(store.theme.text)
                    Text("\(server.user?.displayName ?? "-") · \(server.displayHost)")
                        .font(.system(size: 10)).foregroundStyle(store.theme.textMute)
                        .lineLimit(1)
                }
                Spacer()
                if store.activeServer?.id == server.id {
                    LucideGlyph(.check, size: 15, color: store.theme.accent)
                } else {
                    LucideGlyph(.chevronRight, size: 12, color: store.theme.textMute)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(store.theme.card.opacity(0.6))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.7))
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 搜索标签

struct SearchTabView: View {
    @EnvironmentObject private var store: AppStore
    @State private var term = ""
    @State private var groups: [SearchGroup] = []
    @State private var searching = false
    @State private var route: ItemRoute?

    struct SearchGroup: Identifiable {
        var id: String { server.id }
        let server: EmbyServer
        let items: [EmbyItem]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if groups.isEmpty && !searching {
                    CompatEmptyState("搜索所有服务器", icon: .search,
                                     description: "输入影片 / 剧集名称，会并行查询所有服务器")
                        .padding(.top, 80)
                }
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Circle().fill(store.theme.accent.opacity(0.7))
                                .frame(width: 5, height: 5)
                            Text(group.server.displayName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(store.theme.textDim)
                        }
                        .padding(.horizontal, 16)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 140),
                                                     spacing: 10)],
                                  spacing: 12) {
                            ForEach(group.items) { item in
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
                    .padding(.vertical, 10)
                }
            }
            .background(store.theme.bg.ignoresSafeArea())
            .navigationTitle("搜索")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $term, prompt: "影片 / 剧集 / 专辑")
            .onSubmit(of: .search) { Task { await run() } }
            .compatNavigationDestination(item: $route) { r in
                DetailView(itemId: r.id).environmentObject(store)
            }
        }
    }

    private func run() async {
        searching = true
        let raw = await store.servers.aggregateSearch(term)
        groups = raw.map { SearchGroup(server: $0.server, items: $0.items) }
        searching = false
    }
}
