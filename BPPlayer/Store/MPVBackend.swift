//
//  MPVBackend.swift
//  BP Player for iOS
//
//  libmpv 播放内核。对应 Android: play/MpvBackend.java (847 行) + MPVLib.java
//
//  依赖 MPVKit (https://github.com/mpvkit/MPVKit)，通过 SPM 引入。
//  Metal 渲染走 gpu-next + vulkan + moltenvk + videotoolbox 硬解。
//
//  如果工程没启用 MPVKit（ENABLE_MPV 未定义），这个文件会退化成空实现，
//  AppStore 自动只用 AVPlayer，不会导致编译失败。
//

import Foundation
import AVFoundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

#if ENABLE_MPV
// MPVKit 只是个空壳 target，真正的 mpv C API 头文件在 Libmpv.xcframework 里
import Libmpv
#endif

// MARK: - 播放内核协议

/// 两个内核（AVPlayer / libmpv）的统一接口。
/// 播放页只认这个，切换内核时不改 UI 代码。
@MainActor
public protocol PlaybackBackend: AnyObject {
    var kind: PlaybackBackendKind { get }
    var isPlaying: Bool { get }
    var position: Double { get }
    var duration: Double { get }
    var buffered: Double { get }
    var isBuffering: Bool { get }
    var errorMessage: String? { get }

    /// 渲染层（AVPlayer 用 AVPlayerLayer，mpv 用 Metal 视图）
    var view: AnyView? { get }

    func load(url: URL, startAt: Double) async
    func play()
    func pause()
    func seek(to seconds: Double) async
    func setRate(_ rate: Float)
    func setVolume(_ volume: Float)
    func teardown()

    /// 轨道操作
    func audioTracks() -> [MPTrack]
    func selectAudio(_ index: Int)
    func subtitleTracks() -> [MPTrack]
    func selectSubtitle(_ index: Int?)
    func addExternalSubtitle(_ url: URL)
}

public enum PlaybackBackendKind: String, CaseIterable, Identifiable, Sendable {
    case avplayer = "系统播放器"
    case mpv = "libmpv"

    public var id: String { rawValue }

    public var isAvailable: Bool {
        switch self {
        case .avplayer: return true
        case .mpv: return MPVBackend.isSupported
        }
    }

    public var detail: String {
        switch self {
        case .avplayer: return "AVPlayer 硬解，支持 HLS / 杜比视界，功耗最低"
        case .mpv: return MPVBackend.isSupported
            ? "libmpv + VideoToolbox，支持 ASS 字幕、更多容器格式"
            : "未集成 MPVKit，需在工程设置中开启"
        }
    }
}

public struct MPTrack: Identifiable, Hashable, Sendable {
    public var id: Int
    public var label: String
    public var language: String?
    public var codec: String?
    public var isDefault: Bool

    public init(id: Int, label: String, language: String? = nil,
                codec: String? = nil, isDefault: Bool = false) {
        self.id = id
        self.label = label
        self.language = language
        self.codec = codec
        self.isDefault = isDefault
    }
}

// MARK: - libmpv 实现

@MainActor
public final class MPVBackend: NSObject, PlaybackBackend {

    public var kind: PlaybackBackendKind { .mpv }

    public private(set) var isPlaying = false
    public private(set) var position: Double = 0
    public private(set) var duration: Double = 0
    public private(set) var buffered: Double = 0
    public private(set) var isBuffering = false
    public private(set) var errorMessage: String?

    public var view: AnyView?

    #if ENABLE_MPV
    private var mpv: OpaquePointer?
    private var renderView: MPVMetalView?
    private var eventTask: Task<Void, Never>?
    #endif

    /// 编译时是否链接了 MPVKit（nonisolated：要在任何上下文里判断）
    public nonisolated static var isSupported: Bool {
        #if ENABLE_MPV
        return true
        #else
        return false
        #endif
    }

    public override init() {
        super.init()
    }

    // MARK: 加载

    public func load(url: URL, startAt: Double) async {
        #if ENABLE_MPV
        if mpv == nil {
            setupMPV()
        }
        guard let mpv else {
            errorMessage = "libmpv 初始化失败"
            return
        }

        if startAt > 0.5 {
            var opt = startAt
            mpv_set_option(mpv, "start", MPV_FORMAT_DOUBLE, &opt)
        }

        command(["loadfile", url.absoluteString])
        isPlaying = true
        startEventLoop()
        #else
        errorMessage = "本构建未集成 MPVKit（ENABLE_MPV 未定义）"
        #endif
    }

    #if ENABLE_MPV
    private func setupMPV() {
        guard let created = mpv_create() else {
            errorMessage = "mpv_create 失败"
            return
        }
        mpv = created

        // 渲染：Metal + Vulkan + MoltenVK
        check(mpv_set_option_string(created, "vo", "gpu-next"))
        check(mpv_set_option_string(created, "gpu-api", "vulkan"))
        check(mpv_set_option_string(created, "gpu-context", "moltenvk"))
        check(mpv_set_option_string(created, "hwdec", "videotoolbox"))
        check(mpv_set_option_string(created, "input-media-keys", "yes"))
        check(mpv_set_option_string(created, "subs-match-os-language", "yes"))
        check(mpv_set_option_string(created, "subs-fallback", "yes"))
        check(mpv_set_option_string(created, "osd-level", "0"))
        check(mpv_set_option_string(created, "keep-open", "yes"))

        // 把 Metal 层的地址给 mpv 当窗口
        if let rv = renderView {
            var ptr = rv.metalLayerPointer
            check(mpv_set_option(created, "wid", MPV_FORMAT_INT64, &ptr))
        }

        check(mpv_initialize(created))

        // 观察关键属性
        mpv_observe_property(created, 0, "time-pos", MPV_FORMAT_DOUBLE)
        mpv_observe_property(created, 0, "duration", MPV_FORMAT_DOUBLE)
        mpv_observe_property(created, 0, "pause", MPV_FORMAT_FLAG)
        mpv_observe_property(created, 0, "paused-for-cache", MPV_FORMAT_FLAG)
        mpv_observe_property(created, 0, "demuxer-cache-time", MPV_FORMAT_DOUBLE)

        mpv_set_wakeup_callback(created, { ctx in
            guard let ctx else { return }
            // 事件在 mpv 线程触发，转发到主线程处理
            let backend = Unmanaged<MPVBackend>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in backend.drainEvents() }
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    private func check(_ status: Int32) {
        guard status < 0, let msg = mpv_error_string(status) else { return }
        errorMessage = String(cString: msg)
    }

    private func startEventLoop() {
        eventTask?.cancel()
        eventTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.drainEvents()
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
    }

    private func drainEvents() {
        guard let mpv else { return }
        while true {
            guard let event = mpv_wait_event(mpv, 0) else { break }
            let id = event.pointee.event_id
            if id == MPV_EVENT_NONE { break }

            switch id {
            case MPV_EVENT_END_FILE:
                isPlaying = false
            case MPV_EVENT_FILE_LOADED:
                readProperty(mpv, "duration") { v in self.duration = v }
            case MPV_EVENT_PROPERTY_CHANGE:
                guard let data = event.pointee.data else { continue }
                let prop = data.assumingMemoryBound(to: mpv_event_property.self).pointee
                guard let namePtr = prop.name else { continue }
                let name = String(cString: namePtr)
                guard let raw = prop.data else { continue }
                switch name {
                case "time-pos":
                    position = raw.assumingMemoryBound(to: Double.self).pointee
                case "duration":
                    duration = raw.assumingMemoryBound(to: Double.self).pointee
                case "pause":
                    isPlaying = raw.assumingMemoryBound(to: Int32.self).pointee == 0
                case "paused-for-cache":
                    isBuffering = raw.assumingMemoryBound(to: Int32.self).pointee != 0
                case "demuxer-cache-time":
                    buffered = raw.assumingMemoryBound(to: Double.self).pointee + position
                default:
                    break
                }
            case MPV_EVENT_COMMAND_REPLY, MPV_EVENT_START_FILE, MPV_EVENT_PLAYBACK_RESTART:
                break
            default:
                break
            }
        }
    }

    private func readProperty(_ mpv: OpaquePointer, _ name: String, _ apply: (Double) -> Void) {
        var value: Double = 0
        if mpv_get_property(mpv, name, MPV_FORMAT_DOUBLE, &value) >= 0 {
            apply(value)
        }
    }

    private func command(_ args: [String]) {
        guard let mpv else { return }
        // mpv_command 要的是 UnsafePointer<UnsafePointer<CChar>?>
        var cArgs: [UnsafePointer<CChar>?] = args.map { arg in
            strdup(arg).map { UnsafePointer<CChar>($0) }
        }
        cArgs.append(nil)
        _ = cArgs.withUnsafeMutableBufferPointer { buf in
            mpv_command(mpv, buf.baseAddress)
        }
        // 释放 strdup 出来的内存
        for case let ptr? in cArgs.dropLast() {
            free(UnsafeMutablePointer(mutating: ptr))
        }
    }

    private func setOption(_ name: String, _ value: String) {
        guard let mpv else { return }
        _ = mpv_set_option_string(mpv, name, value)
    }
    #endif

    // MARK: 控制

    public func play() {
        #if ENABLE_MPV
        guard let mpv else { return }
        var flag: Int32 = 0
        mpv_set_property(mpv, "pause", MPV_FORMAT_FLAG, &flag)
        isPlaying = true
        #endif
    }

    public func pause() {
        #if ENABLE_MPV
        guard let mpv else { return }
        var flag: Int32 = 1
        mpv_set_property(mpv, "pause", MPV_FORMAT_FLAG, &flag)
        isPlaying = false
        #endif
    }

    public func seek(to seconds: Double) async {
        #if ENABLE_MPV
        command(["seek", String(format: "%.3f", seconds), "absolute+exact"])
        position = seconds
        #endif
    }

    public func setRate(_ rate: Float) {
        #if ENABLE_MPV
        setOption("speed", String(format: "%.3f", rate))
        #endif
    }

    public func setVolume(_ volume: Float) {
        #if ENABLE_MPV
        var v = Double(max(0, min(100, volume * 100)))
        guard let mpv else { return }
        mpv_set_property(mpv, "volume", MPV_FORMAT_DOUBLE, &v)
        #endif
    }

    // MARK: 轨道

    public func audioTracks() -> [MPTrack] {
        trackList(type: "audio")
    }

    public func subtitleTracks() -> [MPTrack] {
        trackList(type: "sub")
    }

    private func trackList(type: String) -> [MPTrack] {
        #if ENABLE_MPV
        guard let mpv,
              let countStr = getStringProperty(mpv, "track-list/count"),
              let count = Int(countStr) else { return [] }
        var out: [MPTrack] = []
        for i in 0..<count {
            let prefix = "track-list/\(i)"
            guard let t = getStringProperty(mpv, "\(prefix)/type"), t == type else { continue }
            let id = Int(getStringProperty(mpv, "\(prefix)/id") ?? "0") ?? 0
            let title = getStringProperty(mpv, "\(prefix)/title") ?? ""
            let lang = getStringProperty(mpv, "\(prefix)/lang")
            let codec = getStringProperty(mpv, "\(prefix)/codec")
            let def = getStringProperty(mpv, "\(prefix)/default") == "yes"
            let label = title.isEmpty ? (lang ?? codec ?? "轨道 \(id)") : title
            out.append(MPTrack(id: id, label: label, language: lang, codec: codec, isDefault: def))
        }
        return out
        #else
        return []
        #endif
    }

    #if ENABLE_MPV
    private func getStringProperty(_ mpv: OpaquePointer, _ name: String) -> String? {
        var cstr: UnsafeMutablePointer<CChar>?
        guard mpv_get_property(mpv, name, MPV_FORMAT_STRING, &cstr) >= 0,
              let cstr else { return nil }
        defer { mpv_free(cstr) }
        return String(cString: cstr)
    }
    #endif

    public func selectAudio(_ index: Int) {
        #if ENABLE_MPV
        setOption("aid", String(index))
        #endif
    }

    public func selectSubtitle(_ index: Int?) {
        #if ENABLE_MPV
        setOption("sid", index.map(String.init) ?? "no")
        #endif
    }

    public func addExternalSubtitle(_ url: URL) {
        #if ENABLE_MPV
        command(["sub-add", url.absoluteString, "select"])
        #endif
    }

    // MARK: 清理

    public func teardown() {
        #if ENABLE_MPV
        eventTask?.cancel()
        eventTask = nil
        if let mpv {
            command(["stop"])
            mpv_terminate_destroy(mpv)
        }
        mpv = nil
        #endif
        isPlaying = false
        position = 0
        buffered = 0
        errorMessage = nil
    }

    deinit {
        #if ENABLE_MPV
        eventTask?.cancel()
        #endif
    }
}

// MARK: - Metal 渲染视图（仅在启用 MPVKit 时编译）

#if ENABLE_MPV
/// CAMetalLayer 承载 mpv 的 gpu-next 输出
public final class MPVMetalView: UIView {
    public override class var layerClass: AnyClass { CAMetalLayer.self }

    public var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    /// mpv 的 wid 需要的是 layer 指针
    public var metalLayerPointer: Int64 {
        Int64(bitPattern: UInt64(UInt(bitPattern: Unmanaged.passUnretained(metalLayer).toOpaque())))
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        backgroundColor = .black
        metalLayer.device = MTLCreateSystemDefaultDevice()
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
    }
}
#endif
