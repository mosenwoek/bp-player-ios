//
//  DetailView.swift
//  BP Player for iOS
//
//  详情页：多版本 / 音轨预选 / 剧集列表 / 相似推荐 / 演职人员。
//  对应原版 DetailActivity.java（2021 行）。
//

import SwiftUI

struct DetailView: View {
    @EnvironmentObject private var store: AppStore
    let itemId: String

    @State private var item: EmbyItem?
    @State private var similar: [EmbyItem] = []
    @State private var seasons: [EmbyItem] = []
    @State private var episodes: [EmbyItem] = []
    @State private var selectedSeason: String?
    @State private var selectedSource: Int = 0
    @State private var loading = true
    @State private var error: String?
    @State private var playerRequest: PlaybackRequest?
    @State private var route: ItemRoute?
    @Environment(\.bpTheme) private var theme
    @State private var showFullOverview = false
    @State private var downloading = false
    @State private var downloadMessage: String?

    var body: some View {
        ScrollView {
            if loading {
                ProgressView().padding(.top, 100)
            } else if let item {
                VStack(alignment: .leading, spacing: 0) {
                    backdrop(item)
                    titleBlock(item)
                    actionRow(item)
                    if item.isSeries { seriesBlock(item) }
                    overviewBlock(item)
                    if !similar.isEmpty { similarBlock }
                    creditsBlock(item)
                    footer
                }
            } else {
                ContentUnavailableView("加载失败", systemImage: "exclamationmark.triangle",
                                       description: Text(error ?? "未知错误"))
                    .padding(.top, 80)
            }
        }
        .background(store.theme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationDestination(item: $route) { r in
            DetailView(itemId: r.id).environmentObject(store)
        }
        .fullScreenCover(item: $playerRequest) { req in
            PlayerView(request: req).environmentObject(store)
        }
        .task { await load() }
    }

    // MARK: - 背景

    private func backdrop(_ item: EmbyItem) -> some View {
        ZStack(alignment: .bottom) {
            AsyncImage(url: store.backdropURL(item, width: 1400),
                       transaction: .init(animation: .easeOut(duration: 0.3))) { phase in
                if case let .success(img) = phase {
                    img.resizable().scaledToFill()
                } else {
                    Color.white.opacity(0.05)
                }
            }
            .frame(height: 260)
            .clipped()
            LinearGradient(colors: [.clear, store.theme.background.opacity(0.6), store.theme.background],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 260)
        }
        .frame(height: 260)
    }

    private func titleBlock(_ item: EmbyItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.displayName)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(store.theme.primary)
            HStack(spacing: 10) {
                if !item.yearText.isEmpty { chip(item.yearText) }
                if let r = item.officialRating { chip(r) }
                if let rating = item.communityRating {
                    Label(String(format: "%.1f", rating), systemImage: "star.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(store.theme.accent)
                }
                if !item.runtimeText.isEmpty {
                    Text(item.runtimeText).font(.system(size: 11)).foregroundStyle(store.theme.secondary)
                }
            }
            if let genres = item.genres, !genres.isEmpty {
                Text(genres.prefix(4).joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(store.theme.secondary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, -34)
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
            .foregroundStyle(store.theme.primary.opacity(0.85))
    }

    // MARK: - 操作区

    private func actionRow(_ item: EmbyItem) -> some View {
        VStack(spacing: 10) {
            Button {
                Task { await play(item) }
            } label: {
                HStack(spacing: 9) {
                    LucideGlyph(.play, size: 15, color: .black.opacity(0.85))
                    Text(item.progress > 0.01 ? "继续播放 · \(timeString(item.resumeSeconds))" : "播放")
                        .font(.system(size: 16, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    LinearGradient(colors: [store.theme.accent, store.theme.accent.opacity(0.75)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .foregroundStyle(.black.opacity(0.85))
            }
            .buttonStyle(PressableButtonStyle())

            HStack(spacing: 10) {
                secondaryButton(icon: "checkmark.circle",
                                label: (item.userData?.played ?? false) ? "已看" : "标记已看") {
                    Task { await store.markPlayed(item, played: !(item.userData?.played ?? false)) }
                }
                secondaryButton(icon: (item.userData?.isFavorite ?? false) ? "heart.fill" : "heart",
                                label: "收藏") {
                    Task { await store.toggleFavorite(item) }
                }
                secondaryButton(icon: "arrow.down.circle", label: downloading ? "下载中" : "下载") {
                    Task { await download(item) }
                }
                .disabled(downloading)
            }

            // 多版本选择（对应原版 MediaSource 预选）
            if let sources = item.mediaSources, sources.count > 1 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("播放版本").font(.system(size: 11, weight: .medium))
                        .foregroundStyle(store.theme.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(sources.indices, id: \.self) { idx in
                                let src = sources[idx]
                                Button { selectedSource = idx } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(src.displayName).font(.system(size: 11, weight: .semibold))
                                        Text(src.qualityText).font(.system(size: 9))
                                            .foregroundStyle(store.theme.secondary)
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9)
                                            .fill(selectedSource == idx ? store.theme.accent.opacity(0.2)
                                                                        : Color.white.opacity(0.06))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9)
                                            .strokeBorder(selectedSource == idx ? store.theme.accent.opacity(0.6)
                                                                                : Color.clear, lineWidth: 1)
                                    )
                                    .foregroundStyle(store.theme.primary)
                                }
                                .buttonStyle(PressableButtonStyle())
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
    }

    /// 旧代码传的是 SF Symbol 名，这里映射到 Lucide
    static func glyphFor(_ name: String) -> LucideIcon {
        switch name {
        case "checkmark.circle": return .check
        case "heart.fill", "heart": return .heart
        case "arrow.down.circle": return .download
        case "list.bullet": return .list
        default: return .info
        }
    }

    private func secondaryButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                LucideGlyph(Self.glyphFor(icon), size: 12, color: theme.text)
                Text(label).font(.system(size: 12, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11)
                .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.7))
            .foregroundStyle(store.theme.primary.opacity(0.9))
        }
        .buttonStyle(PressableButtonStyle())
    }

    // MARK: - 剧集

    private func seriesBlock(_ item: EmbyItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if seasons.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(seasons) { s in
                            Button {
                                selectedSeason = s.id
                                Task { await loadEpisodes(seriesId: item.id, seasonId: s.id) }
                            } label: {
                                Text(s.displayName)
                                    .font(.system(size: 12, weight: .medium))
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9)
                                            .fill(selectedSeason == s.id ? store.theme.accent.opacity(0.2)
                                                                        : Color.white.opacity(0.06))
                                    )
                                    .foregroundStyle(selectedSeason == s.id ? store.theme.accent
                                                                            : store.theme.primary.opacity(0.85))
                            }
                            .buttonStyle(PressableButtonStyle())
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }

            VStack(spacing: 8) {
                ForEach(episodes) { ep in
                    Button {
                        Task { await play(ep) }
                    } label: {
                        HStack(spacing: 11) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.08))
                                    .frame(width: 86, height: 50)
                                AsyncImage(url: store.posterURL(ep, width: 260)) { phase in
                                    if case let .success(img) = phase {
                                        img.resizable().scaledToFill()
                                            .frame(width: 86, height: 50)
                                            .clipShape(RoundedRectangle(cornerRadius: 7))
                                    }
                                }
                                if ep.progress > 0.01 {
                                    ProgressHairline(value: ep.progress, accent: store.theme.accent)
                                        .frame(width: 78).padding(.bottom, 4)
                                        .frame(maxHeight: .infinity, alignment: .bottom)
                                }
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(ep.episodeLabel.map { "\($0) · \(ep.displayName)" } ?? ep.displayName)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(store.theme.primary)
                                    .lineLimit(1)
                                if let ov = ep.overview, !ov.isEmpty {
                                    Text(ov).font(.system(size: 10))
                                        .foregroundStyle(store.theme.secondary)
                                        .lineLimit(2)
                                }
                                if !ep.runtimeText.isEmpty {
                                    Text(ep.runtimeText).font(.system(size: 9))
                                        .foregroundStyle(store.theme.secondary.opacity(0.8))
                                }
                            }
                            Spacer()
                            LucideGlyph(.play, size: 20, color: .orange)
                                .font(.system(size: 20))
                                .foregroundStyle(store.theme.accent.opacity(0.85))
                        }
                        .padding(9)
                        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
            .padding(.horizontal, 18)
        }
        .padding(.top, 20)
    }

    // MARK: - 简介

    private func overviewBlock(_ item: EmbyItem) -> some View {
        Group {
            if let ov = item.overview, !ov.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("简介").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(store.theme.primary)
                    Text(ov)
                        .font(.system(size: 12))
                        .foregroundStyle(store.theme.secondary)
                        .lineLimit(showFullOverview ? nil : 4)
                    Button(showFullOverview ? "收起" : "展开") {
                        withAnimation(.easeInOut(duration: 0.2)) { showFullOverview.toggle() }
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(store.theme.accent)
                }
                .padding(.horizontal, 18)
                .padding(.top, 22)
            }
        }
    }

    // MARK: - 相似推荐

    private var similarBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("相似推荐")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(similar) { s in
                        Button { route = ItemRoute(s.id) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                PosterImage(url: store.posterURL(s, width: 300), aspect: 2.0 / 3.0, corner: 11)
                                    .frame(width: 104)
                                Text(s.displayName).font(.system(size: 11))
                                    .foregroundStyle(store.theme.primary)
                                    .lineLimit(1).frame(width: 104, alignment: .leading)
                            }
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                }
                .padding(.horizontal, 18)
            }
        }
        .padding(.top, 24)
    }

    // MARK: - 演职人员

    private func creditsBlock(_ item: EmbyItem) -> some View {
        Group {
            if let people = item.people, !people.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader("演职人员")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(people.prefix(14)) { p in
                                VStack(spacing: 5) {
                                    ZStack {
                                        Circle().fill(Color.white.opacity(0.08)).frame(width: 56, height: 56)
                                        if let tag = p.primaryImageTag {
                                            AsyncImage(url: store.client?.imageURL(itemId: p.id, tag: tag,
                                                                                   maxWidth: 160)) { phase in
                                                if case let .success(img) = phase {
                                                    img.resizable().scaledToFill()
                                                        .frame(width: 56, height: 56)
                                                        .clipShape(Circle())
                                                }
                                            }
                                        } else {
                                            Text(String(p.displayName.prefix(1)))
                                                .font(.system(size: 20, weight: .medium))
                                                .foregroundStyle(store.theme.secondary)
                                        }
                                    }
                                    Text(p.displayName).font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(store.theme.primary)
                                        .lineLimit(1).frame(width: 66)
                                    if let role = p.role, !role.isEmpty {
                                        Text(role).font(.system(size: 9))
                                            .foregroundStyle(store.theme.secondary)
                                            .lineLimit(1).frame(width: 66)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                }
                .padding(.top, 24)
            }
        }
    }

    private var footer: some View {
        Text("BP PLAYER")
            .font(.system(size: 9))
            .foregroundStyle(store.theme.secondary.opacity(0.4))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 34)
    }

    // MARK: - 数据

    private func load() async {
        loading = true
        guard let detail = await store.detail(itemId) else {
            error = "无法获取详情"
            loading = false
            return
        }
        var resolved = detail
        // /Items/{id} 不一定带 MediaSources，这里用 PlaybackInfo 补一次
        if resolved.mediaSources?.isEmpty ?? true {
            resolved.mediaSources = await store.mediaSources(for: detail.id)
        }
        item = resolved
        async let sim = store.similar(itemId)
        if detail.isSeries {
            let ss = await store.seasons(seriesId: detail.id)
            seasons = ss
            let first = ss.first?.id
            selectedSeason = first
            async let eps = store.episodes(seriesId: detail.id, seasonId: first)
            episodes = await eps
        }
        similar = await sim
        loading = false
    }

    private func loadEpisodes(seriesId: String, seasonId: String) async {
        episodes = await store.episodes(seriesId: seriesId, seasonId: seasonId)
    }

    private func download(_ target: EmbyItem) async {
        guard let server = store.activeServer,
              store.userId != nil else { return }
        downloading = true
        defer { downloading = false }

        // 下载优先拿直连地址（转码流不适合离线保存）
        guard let req = await store.makePlaybackRequest(for: target, startAt: 0) else {
            downloadMessage = "无法获取下载地址"
            return
        }
        if req.isTranscoded {
            downloadMessage = "该片需要服务器转码，下载的是转码流"
        }
        _ = DownloadEngine.shared.enqueue(serverId: server.id, item: target,
                                          url: req.url, subtitles: [])
        downloadMessage = "已加入下载队列"
    }

    private func play(_ target: EmbyItem) async {
        let start = target.resumeSeconds
        if let req = await store.makePlaybackRequest(for: target, startAt: start,
                                                    preferSourceIndex: selectedSource) {
            playerRequest = req
        } else {
            error = "无法获取播放地址"
        }
    }
}
