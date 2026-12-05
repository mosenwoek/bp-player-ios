//
//  LibraryView.swift
//  BP Player for iOS
//
//  媒体库网格。对应原版 LibraryActivity.java。
//

import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var store: AppStore
    let library: EmbyItem

    @State private var items: [EmbyItem] = []
    @State private var loading = true
    @State private var sort: SortMode = .dateDesc
    @State private var route: ItemRoute?

    enum SortMode: String, CaseIterable, Identifiable {
        case dateDesc = "最新"
        case name = "名称"
        case rating = "评分"
        var id: String { rawValue }
    }

    private let columns = [GridItem(.adaptive(minimum: 108, maximum: 160), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("排序", selection: $sort) {
                    ForEach(SortMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .onChange(of: sort) { _, _ in Task { await reload() } }

                if loading && items.isEmpty {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(0..<9, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.05))
                                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                        }
                    }
                    .padding(.horizontal, 16)
                } else if items.isEmpty {
                    Text("此媒体库为空")
                        .font(.system(size: 13))
                        .foregroundStyle(store.theme.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(sorted) { item in
                            Button { route = ItemRoute(item.id) } label: { gridCell(item) }
                                .buttonStyle(PressableButtonStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 10)
        }
        .background(store.theme.background.ignoresSafeArea())
        .navigationTitle(library.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $route) { r in
            DetailView(itemId: r.id).environmentObject(store)
        }
        .task { await reload() }
    }

    private var sorted: [EmbyItem] {
        switch sort {
        case .dateDesc: return items
        case .name: return items.sorted { $0.displayName.localizedCompare($1.displayName) == .orderedAscending }
        case .rating: return items.sorted { ($0.communityRating ?? 0) > ($1.communityRating ?? 0) }
        }
    }

    private func gridCell(_ item: EmbyItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack(alignment: .bottom) {
                PosterImage(url: store.posterURL(item, width: 340), aspect: 2.0 / 3.0, corner: 12)
                if item.progress > 0.01 {
                    ProgressHairline(value: item.progress, accent: store.theme.accent)
                        .padding(.horizontal, 6).padding(.bottom, 5)
                }
            }
            Text(item.displayName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(store.theme.primary)
                .lineLimit(1)
            Text(item.yearText.isEmpty ? (item.episodeLabel ?? "") : item.yearText)
                .font(.system(size: 10))
                .foregroundStyle(store.theme.secondary)
        }
    }

    private func reload() async {
        loading = true
        items = await store.items(in: library, limit: 200)
        loading = false
    }
}

// MARK: - 搜索（跨服务器聚合）

struct SearchView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var term = ""
    struct SearchGroup: Identifiable {
        var id: String { server.id }
        let server: EmbyServer
        let items: [EmbyItem]
    }
    @State private var groups: [SearchGroup] = []
    @State private var searching = false
    @State private var route: ItemRoute?

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                // 聚合结果：按服务器分组
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Circle().fill(store.theme.accent.opacity(0.7))
                                .frame(width: 5, height: 5)
                            Text(group.server.displayName)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(store.theme.secondary)
                            Text("\(group.items.count)")
                                .font(.system(size: 10))
                                .foregroundStyle(store.theme.secondary.opacity(0.6))
                        }
                        .padding(.horizontal, 14)

                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(group.items) { item in
                                Button {
                                    route = ItemRoute(item.id)
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        PosterImage(url: store.posterURL(item, width: 300),
                                                    aspect: 2.0 / 3.0, corner: 10)
                                        Text(item.displayName)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(store.theme.primary)
                                            .lineLimit(1)
                                        if let y = item.productionYear {
                                            Text(String(y)).font(.system(size: 9))
                                                .foregroundStyle(store.theme.secondary)
                                        }
                                    }
                                }
                                .buttonStyle(PressableButtonStyle())
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                    .padding(.vertical, 10)
                }

                if groups.isEmpty && !searching && !term.isEmpty {
                    ContentUnavailableView {
                        Label("没有结果", systemImage: "magnifyingglass")
                    } description: {
                        Text("换个关键词试试")
                    }
                    .padding(.top, 60)
                }

                if groups.isEmpty && term.isEmpty {
                    ContentUnavailableView {
                        Label("搜索所有服务器", systemImage: "magnifyingglass")
                    } description: {
                        Text("输入影片 / 剧集名称，会并行查询所有服务器")
                    }
                    .padding(.top, 60)
                }
            }
            .background(store.theme.background.ignoresSafeArea())
            .navigationTitle("搜索")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $term, prompt: "影片 / 剧集 / 专辑")
            .onSubmit(of: .search) { Task { await run() } }
            .onChange(of: term) { _, newValue in
                if newValue.isEmpty { groups = [] }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .navigationDestination(item: $route) { r in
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
