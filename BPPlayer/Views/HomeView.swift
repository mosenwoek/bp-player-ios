//
//  HomeView.swift
//  BP Player for iOS
//
//  首页：剧场式轮播 + 3D 继续观看货架 + 媒体库立体堆叠 + 媒体库列表。
//  动效全部来自 MotionKit（bp-motion-kit 的 iOS 移植）。
//

import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showSettings = false
    @State private var showSearch = false
    @State private var route: Route?
    @State private var heroIndex = 0

    enum Route: Identifiable, Hashable {
        case library(EmbyItem)
        case detail(String)
        var id: String {
            switch self {
            case let .library(item): return "lib-\(item.id)"
            case let .detail(id): return "det-\(id)"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                store.theme.background.ignoresSafeArea()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        heroSection
                        resumeSection
                        deckSection
                        librariesSection
                        latestSection
                        footer
                    }
                    .padding(.vertical, 8)
                }
                .refreshable { await store.refresh() }
                .scrollIndicators(.hidden)
            }
            .compatNavigationDestination(item: $route) { r in
                switch r {
                case let .library(item):
                    LibraryView(library: item)
                        .environmentObject(store)
                case let .detail(id):
                    DetailView(itemId: id)
                        .environmentObject(store)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: {
                        LucideGlyph(.settings, size: 18, color: .white).foregroundStyle(store.theme.primary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        Button { showSearch = true } label: {
                            LucideGlyph(.search, size: 17, color: .white).foregroundStyle(store.theme.primary)
                        }
                        Button {
                            Task { await store.refresh() }
                        } label: {
                            LucideGlyph(.refresh, size: 16, color: .white).foregroundStyle(store.theme.primary)
                        }
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView().environmentObject(store)
            }
            .sheet(isPresented: $showSearch) {
                SearchView().environmentObject(store)
            }
        }
    }

    // MARK: - 剧场式轮播

    private var heroItems: [EmbyItem] {
        Array((store.resume + store.latest).prefix(6))
    }

    @ViewBuilder
    private var heroSection: some View {
        if heroItems.isEmpty {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white.opacity(0.05))
                .frame(height: 220)
                .overlay {
                    if store.isLoading { ProgressView() }
                    else { Text("还没有内容").foregroundStyle(store.theme.secondary) }
                }
                .padding(.horizontal, 14)
        } else {
            TabView(selection: $heroIndex) {
                ForEach(heroItems.indices, id: \.self) { idx in
                    let item = heroItems[idx]
                    HeroCard(item: item, accent: store.theme.accent) {
                        route = .detail(item.id)
                    }
                    .tag(idx)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 300)
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 5) {
                    ForEach(0..<min(heroItems.count, 8), id: \.self) { i in
                        Capsule()
                            .fill(i == heroIndex ? store.theme.accent : Color.white.opacity(0.22))
                            .frame(width: i == heroIndex ? 16 : 5, height: 5)
                            .animation(.easeOut(duration: 0.22), value: heroIndex)
                    }
                }
                .padding(.trailing, 26)
                .padding(.bottom, 16)
            }
        }
    }

    // MARK: - 继续观看（3D 货架）

    @ViewBuilder
    private var resumeSection: some View {
        if !store.resume.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("继续观看", subtitle: "\(store.resume.count) 个")
                ResumeRail3D(items: store.resume, cardWidth: 240) { item, _ in
                    route = .detail(item.id)
                } cardBuilder: { item, focused in
                    ResumeCard(item: item,
                               poster: store.posterURL(item, width: 520),
                               focused: focused,
                               accent: store.theme.accent)
                }
                .padding(.horizontal, 0)
            }
        }
    }

    // MARK: - 媒体库立体堆叠

    @ViewBuilder
    private var deckSection: some View {
        if store.latest.count >= 2 {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader("最近入库", subtitle: "拖动切换")
                HStack {
                    Spacer()
                    LibraryDeck(items: Array(store.latest.prefix(8))) { item, _ in
                        route = .detail(item.id)
                    } cardBuilder: { item, focused in
                        StackCard(item: item,
                                  poster: store.backdropURL(item, width: 700),
                                  focused: focused,
                                  accent: store.theme.accent)
                    }
                    Spacer()
                }
                .padding(.vertical, 8)
            }
        }
    }

    // MARK: - 媒体库

    private var librariesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("媒体库")
            if store.views.isEmpty {
                Text(store.isLoading ? "加载中…" : "未获取到媒体库")
                    .font(.system(size: 12))
                    .foregroundStyle(store.theme.secondary)
                    .padding(.horizontal, 18)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(store.views) { lib in
                            Button { route = .library(lib) } label: {
                                LibraryChip(lib: lib,
                                            art: store.posterURL(lib, width: 400),
                                            accent: store.theme.accent)
                            }
                            .buttonStyle(PressableButtonStyle())
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
        }
    }

    // MARK: - 最新列表

    private var latestSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("最新添加")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(store.latest) { item in
                        Button { route = .detail(item.id) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                PosterImage(url: store.posterURL(item, width: 340), aspect: 2.0 / 3.0)
                                    .frame(width: 118)
                                Text(item.displayName)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(store.theme.primary)
                                    .lineLimit(1)
                                    .frame(width: 118, alignment: .leading)
                                if !item.yearText.isEmpty {
                                    Text(item.yearText)
                                        .font(.system(size: 10))
                                        .foregroundStyle(store.theme.secondary)
                                }
                            }
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 6) {
            if let err = store.loadError {
                Text(err).font(.system(size: 11)).foregroundStyle(.red.opacity(0.8))
            }
            Text("BP PLAYER · iOS 1.0.0")
                .font(.system(size: 10))
                .foregroundStyle(store.theme.secondary.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
        .padding(.bottom, 30)
    }
}

// MARK: - 轮播卡片

struct HeroCard: View {
    let item: EmbyItem
    let accent: Color
    let onTap: () -> Void
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: store.backdropURL(item, width: 1400),
                           transaction: .init(animation: .easeOut(duration: 0.3))) { phase in
                    if case let .success(img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.06)
                    }
                }
                LinearGradient(colors: [.clear, .black.opacity(0.35), .black.opacity(0.88)],
                               startPoint: .top, endPoint: .bottom)

                VStack(alignment: .leading, spacing: 7) {
                    if let label = item.episodeLabel {
                        Text(label)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(accent.opacity(0.25), in: Capsule())
                            .foregroundStyle(accent)
                    }
                    Text(item.displayName)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        if !item.yearText.isEmpty {
                            Text(item.yearText).font(.system(size: 11))
                        }
                        if let rating = item.communityRating {
                            Label(String(format: "%.1f", rating), systemImage: "star.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(accent)
                        }
                        if !item.runtimeText.isEmpty {
                            Text(item.runtimeText).font(.system(size: 11))
                        }
                    }
                    .foregroundStyle(.white.opacity(0.7))

                    if item.progress > 0.01 {
                        ProgressHairline(value: item.progress, accent: accent)
                            .frame(width: 160)
                            .padding(.top, 2)
                    }
                }
                .padding(18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .buttonStyle(PressableButtonStyle())
    }
}

// MARK: - 继续观看卡片

struct ResumeCard: View {
    let item: EmbyItem
    let poster: URL?
    let focused: Bool
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottom) {
                PosterImage(url: poster, aspect: 16.0 / 9.0, corner: 16)
                LinearGradient(colors: [.clear, .black.opacity(0.75)],
                               startPoint: .center, endPoint: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if let label = item.episodeLabel {
                            Text(label).font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(accent.opacity(0.3), in: Capsule())
                                .foregroundStyle(accent)
                        }
                        Spacer()
                        Text(timeString(item.resumeSeconds))
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.4), in: Capsule())
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    Text(item.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    ProgressHairline(value: item.progress, accent: accent)
                }
                .padding(10)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(focused ? accent.opacity(0.55) : Color.white.opacity(0.1),
                                  lineWidth: focused ? 1.4 : 0.8)
            )
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        }
    }
}

// MARK: - 堆叠卡片

struct StackCard: View {
    let item: EmbyItem
    let poster: URL?
    let focused: Bool
    let accent: Color

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: poster, transaction: .init(animation: .easeOut(duration: 0.25))) { phase in
                if case let .success(img) = phase {
                    img.resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.04)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
            LinearGradient(colors: [.clear, .black.opacity(0.82)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.displayName)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if !item.yearText.isEmpty {
                        Text(item.yearText)
                    }
                    Text(item.type == "Series" ? "剧集" : (item.type == "Episode" ? "单集" : "影片"))
                }
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.65))
            }
            .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(focused ? accent.opacity(0.5) : Color.white.opacity(0.1),
                              lineWidth: focused ? 1.3 : 0.7)
        )
        .shadow(color: .black.opacity(focused ? 0.45 : 0.28), radius: focused ? 18 : 10, y: 8)
    }
}

// MARK: - 媒体库胶囊

struct LibraryChip: View {
    let lib: EmbyItem
    let art: URL?
    let accent: Color

    private var icon: String {
        switch lib.collectionType {
        case "movies": return "film"
        case "tvshows": return "tv"
        case "music": return "music.note.list"
        case "boxsets": return "square.stack"
        default: return "folder"
        }
    }

    static func glyphFor(_ name: String) -> LucideIcon {
        switch name {
        case "film": return .film
        case "tv": return .tv
        case "music.note.list": return .music
        case "square.stack": return .layers
        default: return .layers
        }
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: art, transaction: .init(animation: .easeOut(duration: 0.25))) { phase in
                if case let .success(img) = phase {
                    img.resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [Color.white.opacity(0.1), Color.white.opacity(0.03)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .center, endPoint: .bottom)
            HStack(spacing: 7) {
                LucideGlyph(Self.glyphFor(icon), size: 12, color: .white)
                Text(lib.displayName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(11)
        }
        .frame(width: 154, height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.7)
        )
    }
}
