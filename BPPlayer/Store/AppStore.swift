//
//  AppStore.swift
//  BP Player for iOS
//
//  全局状态：服务器、用户、浏览数据、主题、播放设置。
//  token 存 Keychain，其余存 UserDefaults。
//

import Foundation
import SwiftUI
import Combine

@MainActor
public final class AppStore: ObservableObject {

    // MARK: 持久化 key

    private enum Key {
        static let servers = "bp.servers"
        static let activeServer = "bp.activeServer"
        static let theme = "bp.theme"
        static let isDay = "bp.isDay"
        static let animated = "bp.animated"
        static let speed = "bp.speed"
        static let player = "bp.player"
    }

    private let defaults: UserDefaults

    // MARK: 发布状态

    @Published public private(set) var servers: [SavedServer] = []
    @Published public private(set) var activeServerId: String?

    @Published public private(set) var views: [EmbyItem] = []
    @Published public private(set) var resume: [EmbyItem] = []
    @Published public private(set) var latest: [EmbyItem] = []

    @Published public private(set) var isLoading = false
    @Published public private(set) var loadError: String?
    @Published public private(set) var lastRefresh = Date.distantPast

    @Published public var theme: BPTheme = .liquid {
        didSet { defaults.set(theme.rawValue, forKey: Key.theme) }
    }
    @Published public var isDay: Bool = false {
        didSet { defaults.set(isDay, forKey: Key.isDay) }
    }

    @Published public var isPlaying: Bool = false
    @Published public var nowPlaying: EmbyItem?

    /// 播放内核：iOS 只有 AVPlayer（系统硬解），这里保留开关位便于后续接 libmpv
    public enum Engine: String, CaseIterable, Identifiable {
        case avplayer = "系统播放器"
        case mpv = "libmpv（未集成）"
        public var id: String { rawValue }
    }
    @Published public var engine: Engine = .avplayer

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = BPTheme(rawValue: defaults.string(forKey: Key.theme) ?? "") ?? .liquid
        isDay = defaults.bool(forKey: Key.isDay)
        MotionStyle.shared.animated = defaults.object(forKey: Key.animated) as? Bool ?? true
        MotionStyle.shared.animationSpeed = CGFloat(defaults.object(forKey: Key.speed) as? Double ?? 1.0)
        loadServers()
    }

    // MARK: - 服务器管理

    public var activeServer: SavedServer? {
        guard let activeServerId else { return servers.first }
        return servers.first { $0.id == activeServerId } ?? servers.first
    }

    /// 客户端必须缓存：每个 EmbyClient 都持有一个 URLSession，
    /// 而视图每次渲染都会调用 posterURL()，不缓存会疯狂创建 session。
    private var cachedClient: EmbyClient?
    private var cachedClientKey: String?

    public var client: EmbyClient? {
        guard let s = activeServer else { return nil }
        let key = "\(s.id)|\(s.host)|\(s.token)"
        if let cached = cachedClient, cachedClientKey == key { return cached }
        guard let url = URL(string: s.host) else { return nil }
        let fresh = EmbyClient(baseURL: url, token: s.token)
        cachedClient = fresh
        cachedClientKey = key
        return fresh
    }

    private func invalidateClient() {
        cachedClient = nil
        cachedClientKey = nil
    }

    public var currentUser: EmbyUser? { activeServer?.user }
    public var userId: String? { activeServer?.user?.id }

    public var isLoggedIn: Bool { activeServer != nil }

    private func loadServers() {
        guard let data = defaults.data(forKey: Key.servers) else { return }
        servers = (try? JSONDecoder().decode([SavedServer].self, from: data)) ?? []
        activeServerId = defaults.string(forKey: Key.activeServer)
    }

    private func persistServers() {
        if let data = try? JSONEncoder().encode(servers) {
            defaults.set(data, forKey: Key.servers)
        }
        defaults.set(activeServerId, forKey: Key.activeServer)
    }

    /// 添加服务器并登录。成功后立刻拉一次首页数据。
    public func addServer(host: String, username: String, password: String,
                          alias: String? = nil) async throws -> SavedServer {
        let url = try await EmbyClient.normalizeHost(host)
        let probe = EmbyClient(baseURL: url)
        let info = try await probe.systemInfo()
        let auth = try await probe.authenticate(username: username, password: password)

        let saved = SavedServer(
            id: auth.serverId ?? info.id ?? UUID().uuidString,
            name: alias ?? info.serverName ?? url.host ?? "Emby",
            host: url.absoluteString,
            user: auth.user,
            token: auth.accessToken,
            lastUsed: Date(),
            deviceId: DeviceIdentity.current.deviceId,
            isPrimaryLine: true
        )
        if let idx = servers.firstIndex(where: { $0.id == saved.id }) {
            servers[idx] = saved
        } else {
            servers.append(saved)
        }
        invalidateClient()
        activeServerId = saved.id
        persistServers()
        await refresh()
        return saved
    }

    public func selectServer(_ id: String) {
        guard servers.contains(where: { $0.id == id }) else { return }
        invalidateClient()
        activeServerId = id
        if let idx = servers.firstIndex(where: { $0.id == id }) {
            servers[idx].lastUsed = Date()
        }
        persistServers()
        Task { await refresh() }
    }

    public func removeServer(_ id: String) {
        invalidateClient()
        servers.removeAll { $0.id == id }
        if activeServerId == id { activeServerId = servers.first?.id }
        persistServers()
        if activeServer == nil {
            views = []; resume = []; latest = []
        }
    }

    public func signOut() {
        invalidateClient()
        servers.removeAll()
        activeServerId = nil
        views = []; resume = []; latest = []
        persistServers()
    }

    // MARK: - 首页数据

    public func refresh() async {
        guard let client, let userId else { return }
        isLoading = true
        loadError = nil
        do {
            async let viewsTask = client.views(userId: userId)
            async let resumeTask = client.resumeItems(userId: userId, limit: 12)
            async let latestTask = client.latestItems(userId: userId, parentId: nil, limit: 18)
            let (v, r, l) = try await (viewsTask, resumeTask, latestTask)
            views = v
            resume = r
            latest = l
            lastRefresh = Date()
        } catch {
            loadError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    public func items(in library: EmbyItem, startIndex: Int = 0, limit: Int = 60) async -> [EmbyItem] {
        guard let client, let userId else { return [] }
        let includeTypes: [String]
        switch library.collectionType {
        case "movies"?: includeTypes = ["Movie"]
        case "tvshows"?: includeTypes = ["Series"]
        case "music"?: includeTypes = ["MusicAlbum"]
        case "boxsets"?: includeTypes = ["BoxSet"]
        default: includeTypes = []
        }
        var q = EmbyClient.ItemsQuery()
        q.parentId = library.id
        q.includeTypes = includeTypes
        q.startIndex = startIndex
        q.limit = limit
        q.sortBy = includeTypes.isEmpty ? "SortName" : "DateCreated,SortName"
        q.sortOrder = includeTypes.isEmpty ? "Ascending" : "Descending"
        do {
            return try await client.items(userId: userId, query: q)
        } catch {
            return []
        }
    }

    public func episodes(seriesId: String, seasonId: String? = nil) async -> [EmbyItem] {
        guard let client, let userId else { return [] }
        return (try? await client.episodes(seriesId: seriesId, userId: userId, seasonId: seasonId)) ?? []
    }

    public func seasons(seriesId: String) async -> [EmbyItem] {
        guard let client, let userId else { return [] }
        return (try? await client.seasons(seriesId: seriesId, userId: userId)) ?? []
    }

    /// 只取媒体源列表，用于详情页的多版本选择。
    public func mediaSources(for itemId: String) async -> [MediaSource] {
        guard let client, let userId else { return [] }
        guard let info = try? await client.playbackInfo(itemId: itemId, userId: userId) else { return [] }
        return info.mediaSources ?? []
    }

    public func detail(_ id: String) async -> EmbyItem? {
        guard let client, let userId else { return nil }
        return try? await client.itemDetail(id: id, userId: userId)
    }

    public func similar(_ id: String) async -> [EmbyItem] {
        guard let client, let userId else { return [] }
        return (try? await client.similarItems(itemId: id, userId: userId)) ?? []
    }

    public func search(_ term: String) async -> [EmbyItem] {
        guard let client, let userId, !term.isEmpty else { return [] }
        return (try? await client.search(term: term, userId: userId)) ?? []
    }

    public func markPlayed(_ item: EmbyItem, played: Bool) async {
        guard let client, let userId else { return }
        await client.markPlayed(itemId: item.id, userId: userId, played: played)
        await refresh()
    }

    public func toggleFavorite(_ item: EmbyItem) async {
        guard let client, let userId else { return }
        let next = !(item.userData?.isFavorite ?? false)
        await client.toggleFavorite(itemId: item.id, userId: userId, favorite: next)
    }

    // MARK: - 图片地址

    public func posterURL(_ item: EmbyItem, width: Int = 400) -> URL? {
        client?.imageURL(itemId: item.id, tag: item.primaryTag, maxWidth: width)
    }

    public func backdropURL(_ item: EmbyItem, width: Int = 1200) -> URL? {
        if let tag = item.backdropImageTags?["0"] {
            return client?.imageURL(itemId: item.id, tag: tag, type: "Backdrop", maxWidth: width)
        }
        if let parentId = item.parentBackdropItemId, let tag = item.parentBackdropImageTags?.first {
            return client?.imageURL(itemId: parentId, tag: tag, type: "Backdrop", maxWidth: width)
        }
        return client?.imageURL(itemId: item.id, tag: item.primaryTag, type: "Primary", maxWidth: width)
    }

    // MARK: - 播放

    /// 判断该媒体能不能让 AVPlayer 直接播（省掉服务器转码）。
    /// iOS 原生支持：mp4/mov/m4v + h264/hevc + aac/mp3/ac3/eac3/alac。
    private func canDirectPlay(_ item: EmbyItem, source: MediaSource) -> Bool {
        let containers = Set(["mp4", "m4v", "mov"])
        let videoCodecs = Set(["h264", "avc", "hevc", "h265"])
        let audioCodecs = Set(["aac", "mp3", "ac3", "eac3", "alac", "pcm_s16le"])

        let parts = (source.container ?? "").lowercased().split(separator: ",").map(String.init)
        guard parts.contains(where: { containers.contains($0) }) else { return false }
        guard source.supportsDirectPlay != false else { return false }

        guard let streams = source.mediaStreams else { return true }
        if let video = streams.first(where: { $0.type == "Video" }) {
            let codec = (video.codec ?? "").lowercased()
            guard videoCodecs.contains(codec) else { return false }
            // 4K 以上直接转码，省得 AVPlayer 卡顿
            if let h = video.height, h > 2160 { return false }
        }
        for audio in streams.filter({ $0.type == "Audio" }) {
            let codec = (audio.codec ?? "").lowercased()
            guard audioCodecs.contains(codec) else { return false }
        }
        return true
    }

    public func makePlaybackRequest(for item: EmbyItem, startAt: Double,
                                    preferSourceIndex: Int = 0) async -> PlaybackRequest? {
        guard let client, let userId else { return nil }
        guard let info = try? await client.playbackInfo(itemId: item.id, userId: userId, startSeconds: startAt),
              let sources = info.mediaSources, !sources.isEmpty else { return nil }
        let idx = min(max(0, preferSourceIndex), sources.count - 1)
        let source = sources[idx]

        let sessionId = info.playSessionId ?? UUID().uuidString
        let deviceId = DeviceIdentity.current.deviceId

        // ① 直连：AVPlayer 直接读 /videos/{id}/stream?static=true
        if canDirectPlay(item, source: source),
           let direct = client.url("/videos/\(item.id)/stream", query: [
               .init(name: "MediaSourceId", value: source.id),
               .init(name: "Static", value: "true"),
               .init(name: "DeviceId", value: deviceId),
               .init(name: "api_key", value: client.token ?? "")
           ]) {
            return PlaybackRequest(url: direct, item: item, startSeconds: startAt,
                                   sessionId: sessionId, mediaSourceId: source.id,
                                   isTranscoded: false, audioStreams: source.audioStreams,
                                   subtitleStreams: source.subtitleStreams)
        }

        // ② 服务器给的自适应串流地址如果是 http(s) 的 m3u8，直接用它
        if let raw = source.transcodingUrl,
           let absolute = client.absolute(raw),
           absolute.path.contains(".m3u8") {
            return PlaybackRequest(url: absolute, item: item, startSeconds: startAt,
                                   sessionId: sessionId, mediaSourceId: source.id,
                                   isTranscoded: true, audioStreams: source.audioStreams,
                                   subtitleStreams: source.subtitleStreams)
        }

        // ③ 兜底：自己拼 HLS 转码地址
        if let hls = client.url("/videos/\(item.id)/master.m3u8", query: [
            .init(name: "MediaSourceId", value: source.id),
            .init(name: "DeviceId", value: deviceId),
            .init(name: "api_key", value: client.token ?? ""),
            .init(name: "PlaySessionId", value: sessionId),
            .init(name: "VideoCodec", value: "h264"),
            .init(name: "AudioCodec", value: "aac"),
            .init(name: "TranscodingContainer", value: "ts"),
            .init(name: "TranscodingProtocol", value: "hls"),
            .init(name: "SegmentContainer", value: "ts"),
            .init(name: "MaxStreamingBitrate", value: "120000000")
        ]) {
            return PlaybackRequest(url: hls, item: item, startSeconds: startAt,
                                   sessionId: sessionId, mediaSourceId: source.id,
                                   isTranscoded: true, audioStreams: source.audioStreams,
                                   subtitleStreams: source.subtitleStreams)
        }
        return nil
    }

    // MARK: - 设置持久化

    public func setAnimated(_ on: Bool) {
        MotionStyle.shared.animated = on
        defaults.set(on, forKey: Key.animated)
    }

    public func setSpeed(_ v: Double) {
        MotionStyle.shared.animationSpeed = CGFloat(min(2, max(0.5, v)))
        defaults.set(Double(MotionStyle.shared.animationSpeed), forKey: Key.speed)
    }
}

// MARK: - 播放请求

public struct PlaybackRequest: Identifiable {
    public let id = UUID()
    public let url: URL
    public let item: EmbyItem
    public var startSeconds: Double
    public let sessionId: String?
    public let mediaSourceId: String?
    public let isTranscoded: Bool
    public let audioStreams: [MediaStream]
    public let subtitleStreams: [MediaStream]
}
