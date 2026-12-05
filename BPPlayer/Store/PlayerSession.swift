//
//  PlayerSession.swift
//  BP Player for iOS
//
//  播放会话：统一管理 AVPlayer / libmpv 两个内核、进度上报、
//  弹幕加载、Trakt scrobble。
//
//  对应 Android: PlayerActivity.java (3172 行) 的状态机部分。
//

import Foundation
import AVFoundation
import Combine
import SwiftUI

@MainActor
public final class PlayerSession: ObservableObject {

    // MARK: 发布状态

    @Published public private(set) var isPlaying = false
    @Published public private(set) var position: Double = 0
    @Published public private(set) var duration: Double = 0
    @Published public private(set) var buffered: Double = 0
    @Published public private(set) var isBuffering = false
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var ready = false

    @Published public private(set) var danmakuComments: [DanmakuComment] = []
    @Published public private(set) var danmakuLoading = false
    @Published public private(set) var danmakuError: String?
    @Published public private(set) var matchedEpisode: DanmakuEpisode?

    @Published public private(set) var audioTracks: [MPTrack] = []
    @Published public private(set) var subtitleTracks: [MPTrack] = []
    @Published public var selectedAudio: Int?
    @Published public var selectedSubtitle: Int?

    @Published public var rate: Float = 1.0 {
        didSet { backend?.setRate(rate) }
    }
    @Published public var volume: Float = 1.0 {
        didSet { backend?.setVolume(volume) }
    }

    // MARK: 内核

    private var backend: PlaybackBackend?
    private var avBackend: PlaybackBackend?
    private var mpvBackend: PlaybackBackend?

    public private(set) var kind: PlaybackBackendKind = .avplayer

    /// 给 PlayerView 渲染用
    public var playerObject: AVPlayer? {
        (backend as? AVPlayerBackend)?.player
    }
    public var mpvView: AnyView? { backend?.view }

    // MARK: 上下文

    private var request: PlaybackRequest?
    private var client: EmbyClient?
    private var userId: String?
    private var lastReported: Double = 0
    private var progressTask: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private var scrobbleStarted = false

    public init() {}

    // MARK: - 加载

    public func load(_ request: PlaybackRequest, client: EmbyClient, userId: String,
                     kind: PlaybackBackendKind) async {
        teardown()
        self.request = request
        self.client = client
        self.userId = userId
        self.kind = kind.isAvailable ? kind : .avplayer

        duration = Ticks.seconds(request.item.runTimeTicks)

        let backend: PlaybackBackend
        switch self.kind {
        case .avplayer:
            let b = avBackend ?? AVPlayerBackend()
            avBackend = b
            backend = b
        case .mpv:
            let b = mpvBackend ?? MPVBackend()
            mpvBackend = b
            backend = b
        }
        self.backend = backend

        await backend.load(url: request.url, startAt: request.startSeconds)
        ready = true
        startTicker()
        startProgressReporting()
        startScrobble()
    }

    // MARK: - 控制

    public func play() {
        backend?.play(); isPlaying = true
    }

    public func pause() {
        backend?.pause(); isPlaying = false
        reportProgress(paused: true)
        scrobble(paused: true)
    }

    public func toggle() {
        isPlaying ? pause() : play()
    }

    public func seek(to seconds: Double) async {
        let clamped = max(0, min(seconds, max(0, duration - 0.5)))
        await backend?.seek(to: clamped)
        position = clamped
    }

    public func skip(_ delta: Double) async {
        await seek(to: position + delta)
    }

    // MARK: - 轨道

    public func refreshTracks() {
        guard let backend else { return }
        audioTracks = backend.audioTracks()
        subtitleTracks = backend.subtitleTracks()
    }

    public func selectAudio(_ id: Int?) {
        selectedAudio = id
        backend?.selectAudio(id ?? 0)
    }

    public func selectSubtitle(_ id: Int?) {
        selectedSubtitle = id
        backend?.selectSubtitle(id)
    }

    public func addSubtitle(url: URL) {
        backend?.addExternalSubtitle(url)
        refreshTracks()
    }

    // MARK: - 弹幕

    /// 自动匹配：用文件名搜番剧，取第一集
    public func loadDanmaku(autoMatch title: String, api: DanmakuAPI?) async {
        guard let api else { return }
        danmakuLoading = true
        danmakuError = nil
        defer { danmakuLoading = false }

        do {
            let searchResult = try await api.search(title)
            guard let episode = searchResult.episodes.first else {
                danmakuError = "没找到匹配的番剧"
                return
            }
            matchedEpisode = episode
            let comments = try await api.comments(episodeId: episode.id)
            danmakuComments = comments
            if comments.isEmpty { danmakuError = "这一集没有弹幕" }
        } catch {
            danmakuError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// 手动指定集数
    public func loadDanmaku(episode: DanmakuEpisode, api: DanmakuAPI?) async {
        guard let api else { return }
        danmakuLoading = true
        danmakuError = nil
        matchedEpisode = episode
        defer { danmakuLoading = false }
        do {
            danmakuComments = try await api.comments(episodeId: episode.id)
        } catch {
            danmakuError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    public func clearDanmaku() {
        danmakuComments = []
        matchedEpisode = nil
        danmakuError = nil
    }

    // MARK: - 轮询

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self else { return }
                self.pullState()
            }
        }
    }

    private func pullState() {
        guard let backend else { return }
        position = backend.position
        duration = backend.duration > 0 ? backend.duration : duration
        buffered = backend.buffered
        isBuffering = backend.isBuffering
        isPlaying = backend.isPlaying
        if let err = backend.errorMessage, !err.isEmpty {
            errorMessage = err
        }
        // 首次加载后拉轨道
        if !audioTracks.isEmpty || !subtitleTracks.isEmpty { return }
        refreshTracks()
    }

    // MARK: - 进度上报

    private func startProgressReporting() {
        progressTask?.cancel()
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10 * 1_000_000_000)
                await MainActor.run { self?.reportProgress(paused: false) }
            }
        }
    }

    private func reportProgress(paused: Bool) {
        guard let client, let userId, let item = request?.item, position > 0 else { return }
        guard abs(position - lastReported) > 2 || paused else { return }
        lastReported = position
        Task {
            await client.reportProgress(itemId: item.id, userId: userId,
                                        positionSeconds: position, isPaused: paused)
        }
    }

    // MARK: - Trakt

    private func startScrobble() {
        guard !scrobbleStarted,
              let item = request?.item,
              let traktItem = TraktBridge.item(from: item) else { return }
        scrobbleStarted = true
        Task {
            await TraktSync.shared.scrobble(traktItem, progress: 0, action: .start)
        }
    }

    private func scrobble(paused: Bool) {
        guard let item = request?.item,
              let traktItem = TraktBridge.item(from: item) else { return }
        let pct = duration > 0 ? position / duration * 100 : 0
        Task {
            await TraktSync.shared.scrobble(traktItem, progress: pct,
                                            action: paused ? .pause : .stop)
        }
    }

    // MARK: - 清理

    public func teardown() {
        ticker?.cancel(); ticker = nil
        progressTask?.cancel(); progressTask = nil
        reportProgress(paused: true)
        if scrobbleStarted, let item = request?.item,
           let traktItem = TraktBridge.item(from: item) {
            let pct = duration > 0 ? position / duration * 100 : 0
            Task { await TraktSync.shared.scrobble(traktItem, progress: pct, action: .stop) }
        }
        backend?.teardown()
        backend = nil
        isPlaying = false; ready = false; position = 0; buffered = 0
        errorMessage = nil
        scrobbleStarted = false
    }

    /// 播放中切换内核，保留进度
    public func switchBackend(to kind: PlaybackBackendKind) async {
        guard kind.isAvailable, kind != self.kind, let request, let client, let userId else { return }
        let resumeAt = position
        var newRequest = request
        newRequest.startSeconds = resumeAt
        await load(newRequest, client: client, userId: userId, kind: kind)
    }
}

// MARK: - Emby ↔ Trakt 映射

enum TraktBridge {
    static func item(from item: EmbyItem) -> TraktItem? {
        // 只有知道 Trakt ID 才能 scrobble；这里用标题+年份当弱标识
        guard item.type == "Movie" || item.type == "Episode" else { return nil }
        return TraktItem(
            key: item.id,
            type: item.type == "Episode" ? "episode" : "movie",
            title: item.displayName,
            showTitle: item.seriesName ?? "",
            year: item.productionYear ?? 0,
            season: item.parentIndexNumber ?? 0,
            episode: item.indexNumber ?? 0,
            runtime: Int(Ticks.seconds(item.runTimeTicks) / 60),
            progress: item.progress,
            firstAired: "",
            overview: item.overview ?? ""
        )
    }
}
