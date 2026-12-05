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

// MARK: - 搜索

struct SearchView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var term = ""
    @State private var results: [EmbyItem] = []
    @State private var searching = false
    @State private var route: ItemRoute?

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(results) { item in
                        Button { route = ItemRoute(item.id) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                PosterImage(url: store.posterURL(item, width: 300), aspect: 2.0 / 3.0, corner: 12)
                                Text(item.displayName)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(store.theme.primary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                }
                .padding(16)

                if results.isEmpty && !searching {
                    // ContentUnavailableView 的标题参数是 LocalizedStringKey，
                    // 三元表达式会退化成 String，因此这里用 Text 包装的重载。
                    ContentUnavailableView {
                        Label(term.isEmpty ? "输入关键词搜索" : "没有结果",
                              systemImage: "magnifyingglass")
                    } description: {
                        Text(term.isEmpty ? "影片 / 剧集 / 专辑" : "换个词试试")
                    }
                    .padding(.top, 50)
                }
            }
            .background(store.theme.background.ignoresSafeArea())
            .navigationTitle("搜索")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $term, prompt: "搜索媒体库")
            .onSubmit(of: .search) { Task { await run() } }
            .onChange(of: term) { _, newValue in
                guard newValue.isEmpty else { return }
                results = []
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
        results = await store.search(term)
        searching = false
    }
}
