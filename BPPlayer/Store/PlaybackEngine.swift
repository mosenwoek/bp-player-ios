//
//  PlaybackEngine.swift
//  BP Player for iOS
//
//  AVPlayer 封装：进度上报、字幕轨道、后台音频、中断恢复。
//  Android 端是 ExoPlayer + libmpv 双内核；iOS 的 libmpv 需要自己编 ffmpeg/mpv
//  静态库并接入，这里先把 AVPlayer 这条路做扎实。
//

import Foundation
import AVFoundation
import SwiftUI
import Combine
#if canImport(UIKit)
import UIKit
#endif

@MainActor
public final class AVPlayerBackend: NSObject, PlaybackBackend, ObservableObject {

    public var kind: PlaybackBackendKind { .avplayer }
    public var view: AnyView? { nil }   // AVPlayerLayer 由 PlayerSurface 单独承载

    // MARK: 发布状态

    @Published public private(set) var isPlaying = false
    @Published public private(set) var position: Double = 0
    @Published public private(set) var duration: Double = 0
    @Published public private(set) var buffered: Double = 0
    @Published public private(set) var isBuffering = false
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var ready = false

    @Published public var rate: Float = 1.0 {
        didSet { player.rate = isPlaying ? rate : 0 }
    }
    @Published public var volume: Float = 1.0 {
        didSet { player.volume = volume }
    }

    // MARK: 内部

    public let player = AVPlayer()
    private var timeObserver: Any?
    private var statusCancellable: AnyCancellable?
    private var endObserver: NSObjectProtocol?
    private var progressTask: Task<Void, Never>?

    private var item: EmbyItem?
    private var sessionId: String?
    private var client: EmbyClient?
    private var userId: String?
    private var lastReported: Double = 0
    private var subtitleItem: AVPlayerItem?

    public override init() {
        super.init()
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = true
        installTimeObserver()
        configureAudioSession()
    }

    deinit {
        // deinit 是 nonisolated，不能访问 @MainActor 隔离的属性。
        // 观察者与定时器统一在 teardown() 里注销（视图 onDisappear 时调用）。
        progressTask?.cancel()
    }

    // MARK: - 音频会话

    private func configureAudioSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback,
                                 options: [.allowAirPlay, .allowBluetoothA2DP])
        try? session.setActive(true)
        #endif
    }

    // MARK: - 加载

    public func load(_ request: PlaybackRequest, client: EmbyClient, userId: String) async {
        teardown()
        self.item = request.item
        self.sessionId = request.sessionId
        self.client = client
        self.userId = userId
        self.duration = Ticks.seconds(request.item.runTimeTicks)

        let asset = AVURLAsset(url: request.url)
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.preferredForwardBufferDuration = 12
        subtitleItem = playerItem

        observe(playerItem)
        player.replaceCurrentItem(with: playerItem)

        if request.startSeconds > 1 {
            let time = CMTime(seconds: request.startSeconds, preferredTimescale: 600)
            await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        player.play()
        isPlaying = true
        ready = true
        startProgressReporting()
        NotificationCenter.default.post(name: .bpPlaybackStarted, object: nil)
    }

    private func observe(_ playerItem: AVPlayerItem) {
        statusCancellable = playerItem.publisher(for: \.status, options: [.new])
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                switch status {
                case .failed:
                    self.errorMessage = playerItem.error?.localizedDescription ?? "无法播放此媒体"
                    self.isPlaying = false
                case .readyToPlay:
                    let d = playerItem.duration.seconds
                    if d.isFinite, d > 0 { self.duration = d }
                    self.isBuffering = false
                default:
                    break
                }
            }

        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: playerItem, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.handlePlaybackEnded() }
        }
    }

    private func installTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        // 回调是 @Sendable 且不保证在主线程：先取出纯值，再跳回 MainActor 写 @Published。
        // 直接在闭包里改 isPlaying 会触发
        // "main actor-isolated property can not be mutated from a Sendable closure"。
        let player = self.player
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let seconds = time.seconds
            var bufferedEnd: Double?
            if let item = player.currentItem,
               let last = item.loadedTimeRanges.last?.timeRangeValue {
                let end = (last.start + last.duration).seconds
                if end.isFinite { bufferedEnd = end }
            }
            let status = player.timeControlStatus
            let rate = player.rate

            Task { @MainActor [weak self] in
                guard let self else { return }
                if seconds.isFinite { self.position = seconds }
                if let bufferedEnd { self.buffered = bufferedEnd }
                self.isBuffering = status == .waitingToPlayAtSpecifiedRate
                if status == .playing {
                    self.isPlaying = true
                } else if status == .paused, rate == 0 {
                    self.isPlaying = false
                }
            }
        }
    }

    // MARK: - 控制

    public func play() {
        if player.rate == 0 { player.play() }
        isPlaying = true
    }

    public func pause() {
        player.pause()
        isPlaying = false
    }

    public func toggle() { isPlaying ? pause() : play() }

    public func seek(to seconds: Double, precise: Bool = false) async {
        let clamped = max(0, min(seconds, max(0, duration - 0.5)))
        let time = CMTime(seconds: clamped, preferredTimescale: 600)
        await player.seek(to: time,
                          toleranceBefore: precise ? .zero : CMTime(seconds: 1, preferredTimescale: 600),
                          toleranceAfter: precise ? .zero : CMTime(seconds: 1, preferredTimescale: 600))
        position = clamped
    }

    public func skip(_ delta: Double) async {
        await seek(to: position + delta)
    }

    // MARK: - 字幕

    public enum SubtitleChoice: Hashable, Identifiable {
        case off
        case embedded(index: Int, label: String)

        public var id: String {
            switch self {
            case .off: return "off"
            case let .embedded(index, _): return "embed-\(index)"
            }
        }
        public var label: String {
            switch self {
            case .off: return "关闭字幕"
            case let .embedded(_, label): return label
            }
        }
    }

    public func availableSubtitles(_ streams: [MediaStream]) -> [SubtitleChoice] {
        [.off] + streams.map { SubtitleChoice.embedded(index: $0.index ?? 0, label: $0.label) }
    }

    /// AVPlayer 只能选择 mediaSelection，无法加载外部 srt。
    /// 外挂字幕需要走 AVPlayerItemLegibleOutput 或自绘叠加层，这里先支持内嵌轨道。
    ///
    /// iOS 16 起 `mediaSelectionGroup(forMediaCharacteristic:)` 与
    /// `availableMediaCharacteristicsWithMediaSelectionOptions` 已弃用，
    /// 统一走 async 的 `load(_:)`。
    public func selectSubtitle(_ choice: SubtitleChoice) async {
        guard let playerItem = subtitleItem else { return }
        let asset = playerItem.asset
        do {
            let characteristics = try await asset.load(.availableMediaCharacteristicsWithMediaSelectionOptions)
            guard let mediaGroup = try await asset.loadMediaSelectionGroup(for: .legible),
                  characteristics.contains(.legible) else { return }

            switch choice {
            case .off:
                playerItem.select(nil, in: mediaGroup)
            case let .embedded(index, _):
                let options = mediaGroup.options
                if index < options.count {
                    playerItem.select(options[index], in: mediaGroup)
                }
            }
        } catch {
            // 没有字幕轨道是正常情况，不报错
        }
    }

    // MARK: - 进度上报

    private func startProgressReporting() {
        progressTask?.cancel()
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10 * 1_000_000_000)
                guard let self else { return }
                await self.reportProgress()
            }
        }
    }

    private func reportProgress() async {
        guard let client, let userId, let item, position > 0 else { return }
        // 位置没动就不发，省流量
        guard abs(position - lastReported) > 2 else { return }
        lastReported = position
        await client.reportProgress(itemId: item.id, userId: userId,
                                    positionSeconds: position, isPaused: !isPlaying)
    }

    private func handlePlaybackEnded() async {
        isPlaying = false
        if let client, let userId, let item {
            await client.reportProgress(itemId: item.id, userId: userId,
                                        positionSeconds: duration, played: true)
        }
        NotificationCenter.default.post(name: .bpPlaybackEnded, object: nil)
    }

    // MARK: - 清理

    public func teardown() {
        progressTask?.cancel()
        progressTask = nil
        Task { await reportProgress() }
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
        statusCancellable = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        isPlaying = false
        ready = false
        position = 0
        buffered = 0
        errorMessage = nil
    }
}

// MARK: - 通知

public extension Notification.Name {
    static let bpPlaybackStarted = Notification.Name("bp.playback.started")
    static let bpPlaybackEnded = Notification.Name("bp.playback.ended")
}

// MARK: - AVURLAsset 头字段（AVFoundation 已提供 AVURLAssetHTTPHeaderFieldsKey，无需重复声明）

// MARK: - 时间格式

public extension CMTime {
    var displayText: String {
        let s = seconds
        guard s.isFinite, s >= 0 else { return "--:--" }
        return timeString(s)
    }
}


// MARK: - PlaybackBackend 协议适配

/// 把已有的 PlaybackRequest 加载路径包成协议要求的签名。
extension AVPlayerBackend {

    public func load(url: URL, startAt: Double) async {
        // 直接用 URL 构造一个最小请求，轨道信息由 PlayerSession 另外填
        let placeholder = EmbyItem(id: url.absoluteString, name: nil)
        let request = PlaybackRequest(url: url, item: placeholder, startSeconds: startAt,
                                      sessionId: nil, mediaSourceId: nil, isTranscoded: false,
                                      audioStreams: [], subtitleStreams: [])
        await load(request, client: EmbyClient(baseURL: url.deletingLastPathComponent()),
                   userId: "")
    }

    /// 协议要求：seek(to:)（单参数）。带默认参数的方法不算满足协议。
    public func seek(to seconds: Double) async {
        await seek(to: seconds, precise: false)
    }

    public func setRate(_ rate: Float) {
        self.rate = rate
    }

    public func setVolume(_ volume: Float) {
        self.volume = volume
    }

    public func audioTracks() -> [MPTrack] { [] }

    public func selectAudio(_ index: Int) {}

    public func subtitleTracks() -> [MPTrack] {
        // AVPlayer 的内嵌字幕轨道转换为统一模型
        guard let item = subtitleItem?.asset,
              let group = item.mediaSelectionGroup(forMediaCharacteristic: .legible) else { return [] }
        return group.options.enumerated().map { pair -> MPTrack in
            let (idx, option) = pair
            return MPTrack(id: idx, label: option.displayName,
                           language: option.extendedLanguageTag ?? option.locale?.identifier)
        }
    }

    public func addExternalSubtitle(_ url: URL) {
        // AVPlayer 不支持运行时加外挂字幕，需走自绘层（后续版本）
    }

    /// 协议要求：按轨道序号选字幕（nil = 关闭）
    public func selectSubtitle(_ index: Int?) {
        guard let index else {
            Task { await selectSubtitle(.off) }
            return
        }
        Task { await selectSubtitle(.embedded(index: index, label: "")) }
    }
}
