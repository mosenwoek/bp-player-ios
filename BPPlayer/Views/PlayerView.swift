//
//  PlayerView.swift
//  BP Player for iOS
//
//  播放页。对应 Android: PlayerActivity.java (3172 行)
//
//  手势：左半屏上下 = 亮度，右半屏上下 = 音量，横滑 = 进度，长按 = 2 倍速
//  双内核：AVPlayer / libmpv，播放中可切
//  弹幕：叠加层 + 开关
//

import SwiftUI
import AVFoundation
#if canImport(UIKit)
import UIKit
import MediaPlayer
#endif

struct PlayerView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let request: PlaybackRequest

    @StateObject private var session = PlayerSession()

    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrubbing = false
    @State private var scrubValue: Double = 0
    @State private var showTracks = false
    @State private var showDanmakuPicker = false
    @State private var gestureMode: GestureMode = .none
    @State private var gestureValue: Double = 0
    @State private var brightness: Double = 0.5
    @State private var originalBrightness: Double = 0.5
    @State private var rateBeforeBoost: Float = 1
    @State private var showEngineMenu = false

    enum GestureMode: Equatable { case none, seek, brightness, volume }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // 视频层
            videoLayer
                .ignoresSafeArea()

            // 弹幕层
            if store.danmakuPrefs.enabled && !session.danmakuComments.isEmpty {
                DanmakuOverlay(
                    comments: store.danmakuPrefs.filtered(session.danmakuComments),
                    currentTime: session.position,
                    isPlaying: session.isPlaying,
                    opacity: store.danmakuPrefs.opacity,
                    fontSize: store.danmakuPrefs.fontSize,
                    speedScale: store.danmakuPrefs.speedScale,
                    areaRatio: store.danmakuPrefs.areaRatio
                )
                .ignoresSafeArea()
            }

            // 手势层
            gestureLayer

            if gestureMode != .none { gestureHUD }

            if controlsVisible {
                controls.transition(.opacity)
            }

            if let err = session.errorMessage { errorOverlay(err) }
        }
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(.hidden)
        .onAppear { start() }
        .onDisappear {
            session.teardown()
            hideTask?.cancel()
            UIScreen.main.brightness = CGFloat(originalBrightness)
        }
        .onChange(of: session.isPlaying) { _, playing in
            if playing { scheduleHide() } else { showControls() }
        }
        .sheet(isPresented: $showTracks) {
            TrackSheet(session: session, accent: store.theme.accent)
                .environmentObject(store)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showDanmakuPicker) {
            DanmakuPickerView(session: session, title: request.item.displayName)
                .environmentObject(store)
                .presentationDetents([.medium, .large])
        }
        .confirmationDialog("播放内核", isPresented: $showEngineMenu) {
            ForEach(PlaybackBackendKind.allCases) { k in
                Button(k.isAvailable ? k.rawValue : "\(k.rawValue)（未集成）") {
                    if k.isAvailable {
                        store.engine = k
                        Task { await session.switchBackend(to: k) }
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前：\(session.kind.rawValue)")
        }
    }

    // MARK: - 视频层

    @ViewBuilder
    private var videoLayer: some View {
        switch session.kind {
        case .avplayer:
            if let player = session.playerObject {
                PlayerSurface(player: player)
            } else {
                Color.black
            }
        case .mpv:
            if let view = session.mpvView {
                view
            } else {
                Color.black.overlay {
                    Text("libmpv 不可用").foregroundStyle(.white.opacity(0.6))
                }
            }
        }
    }

    // MARK: - 手势

    private var gestureLayer: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle())
                    .gesture(verticalGesture(geo: geo, isBrightness: true))
                Color.clear.contentShape(Rectangle())
                    .gesture(seekGesture(geo: geo))
                Color.clear.contentShape(Rectangle())
                    .gesture(verticalGesture(geo: geo, isBrightness: false))
            }
            .simultaneousGesture(TapGesture().onEnded { toggleControls() })
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.4)
                    .onEnded { _ in beginBoost() }
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .onEnded { _ in endBoost() }
            )
        }
    }

    private func seekGesture(geo: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in
                guard abs(v.translation.width) > abs(v.translation.height) else { return }
                gestureMode = .seek
                let delta = Double(v.translation.width / geo.size.width) * 90
                gestureValue = min(session.duration, max(0, session.position + delta))
            }
            .onEnded { _ in
                if gestureMode == .seek {
                    Task { await session.seek(to: gestureValue) }
                }
                gestureMode = .none
            }
    }

    private func verticalGesture(geo: GeometryProxy, isBrightness: Bool) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in
                guard abs(v.translation.height) > abs(v.translation.width) else { return }
                gestureMode = isBrightness ? .brightness : .volume
                let delta = Double(-v.translation.height / geo.size.height) * 0.8
                if isBrightness {
                    brightness = min(1, max(0, brightness + delta * 0.01))
                    UIScreen.main.brightness = CGFloat(brightness)
                    gestureValue = brightness
                } else {
                    session.volume = Float(min(1, max(0, Double(session.volume) + delta * 0.01)))
                    gestureValue = Double(session.volume)
                }
            }
            .onEnded { _ in gestureMode = .none }
    }

    private var gestureHUD: some View {
        VStack(spacing: 6) {
            Image(systemName: hudIcon).font(.system(size: 24, weight: .light))
            Text(hudText).font(.system(size: 12, weight: .semibold, design: .monospaced))
        }
        .foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 12)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
        .allowsHitTesting(false)
    }

    private var hudIcon: String {
        switch gestureMode {
        case .brightness: return "sun.max.fill"
        case .volume: return gestureValue > 0.01 ? "speaker.wave.2.fill" : "speaker.slash.fill"
        case .seek: return "timer"
        case .none: return ""
        }
    }

    private var hudText: String {
        switch gestureMode {
        case .brightness, .volume: return "\(Int(gestureValue * 100))%"
        case .seek: return "\(timeString(gestureValue)) / \(timeString(session.duration))"
        case .none: return ""
        }
    }

    // MARK: - 控制层

    private var controls: some View {
        VStack {
            topBar
            Spacer()
            centerControls
            Spacer()
            bottomBar
        }
        .background(
            LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.7)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        )
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 32, height: 32)
                    .background(.black.opacity(0.3), in: Circle())
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(request.item.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white).lineLimit(1)
                HStack(spacing: 5) {
                    Text(session.kind == .mpv ? "libmpv" : (request.isTranscoded ? "转码" : "直连"))
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(badgeColor.opacity(0.3), in: RoundedRectangle(cornerRadius: 3))
                        .foregroundStyle(.white)
                    if let label = request.item.episodeLabel {
                        Text(label).font(.system(size: 9)).foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            Spacer()
            Button { showEngineMenu = true } label: {
                Image(systemName: "cpu").foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(.black.opacity(0.3), in: Circle())
            }
            Button { showDanmakuPicker = true } label: {
                Image(systemName: store.danmakuPrefs.enabled ? "text.bubble.fill" : "text.bubble")
                    .foregroundStyle(store.danmakuPrefs.enabled ? store.theme.accent : .white)
                    .frame(width: 32, height: 32).background(.black.opacity(0.3), in: Circle())
            }
            Button { showTracks = true } label: {
                Image(systemName: "captions.bubble").foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(.black.opacity(0.3), in: Circle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
    }

    private var badgeColor: Color {
        if session.kind == .mpv { return .purple }
        return request.isTranscoded ? .orange : .green
    }

    private var centerControls: some View {
        HStack(spacing: 44) {
            Button { Task { await session.skip(-10) } } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: 28)).foregroundStyle(.white.opacity(0.9))
            }
            Button { session.toggle() } label: {
                ZStack {
                    Circle().fill(.white.opacity(0.14)).frame(width: 64, height: 64)
                    if session.isBuffering {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
                            .offset(x: session.isPlaying ? 0 : 2)
                    }
                }
            }
            Button { Task { await session.skip(10) } } label: {
                Image(systemName: "goforward.10")
                    .font(.system(size: 28)).foregroundStyle(.white.opacity(0.9))
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 9) {
            progressBar

            HStack(spacing: 18) {
                Button { cycleRate() } label: {
                    Text(session.rate == 1 ? "1.0×" : String(format: "%.2g×", session.rate))
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(.white.opacity(0.12), in: Capsule())
                }
                Button {
                    store.danmakuPrefs.enabled.toggle()
                } label: {
                    Image(systemName: store.danmakuPrefs.enabled ? "text.bubble.fill" : "text.bubble")
                        .font(.system(size: 13))
                        .foregroundStyle(store.danmakuPrefs.enabled ? store.theme.accent : .white.opacity(0.7))
                }
                if let ep = session.matchedEpisode {
                    Text(ep.displayTitle).font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
                Spacer()
                Image(systemName: session.volume > 0.01 ? "speaker.wave.1" : "speaker.slash")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
    }

    private var progressBar: some View {
        VStack(spacing: 3) {
            GeometryReader { geo in
                let total = max(session.duration, 1)
                let value = scrubbing ? scrubValue : session.position
                let frac = min(1, max(0, value / total))
                let bufFrac = min(1, max(0, session.buffered / total))
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2)).frame(height: scrubbing ? 6 : 4)
                    Capsule().fill(.white.opacity(0.32))
                        .frame(width: geo.size.width * bufFrac, height: scrubbing ? 6 : 4)
                    Capsule().fill(store.theme.accent)
                        .frame(width: geo.size.width * frac, height: scrubbing ? 6 : 4)
                    Circle().fill(store.theme.accent)
                        .frame(width: scrubbing ? 14 : 10, height: scrubbing ? 14 : 10)
                        .offset(x: geo.size.width * frac - (scrubbing ? 7 : 5))
                }
                .frame(height: 20).contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            scrubbing = true
                            scrubValue = min(1, max(0, v.location.x / geo.size.width)) * total
                        }
                        .onEnded { v in
                            let pct = min(1, max(0, v.location.x / geo.size.width))
                            Task { await session.seek(to: pct * total) }
                            scrubbing = false
                        }
                )
            }
            .frame(height: 20)

            HStack {
                Text(timeString(scrubbing ? scrubValue : session.position))
                    .font(.system(size: 10, design: .monospaced))
                Spacer()
                Text("-" + timeString(max(0, session.duration - (scrubbing ? scrubValue : session.position))))
                    .font(.system(size: 10, design: .monospaced))
            }
            .foregroundStyle(.white.opacity(0.65))
        }
    }

    private func errorOverlay(_ msg: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 28)).foregroundStyle(.orange)
            Text("播放失败").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            Text(msg).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center).padding(.horizontal, 24)
            HStack(spacing: 12) {
                Button("重试") { start() }
                    .padding(.horizontal, 18).padding(.vertical, 8)
                    .background(.white.opacity(0.18), in: Capsule()).foregroundStyle(.white)
                Button("关闭") { dismiss() }
                    .padding(.horizontal, 18).padding(.vertical, 8)
                    .background(.white.opacity(0.1), in: Capsule()).foregroundStyle(.white)
            }
        }
        .padding(22)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 行为

    private func start() {
        brightness = UIScreen.main.brightness
        originalBrightness = brightness
        Task {
            guard let client = store.client, let uid = store.userId else { return }
            await session.load(request, client: client, userId: uid, kind: store.engine)
            // 自动拉弹幕
            if store.danmakuPrefs.enabled, let src = store.danmakuSources.active {
                let api = try? DanmakuAPI(base: src.baseURL, credentials: src.credentials)
                await session.loadDanmaku(autoMatch: request.item.displayName, api: api)
            }
        }
        scheduleHide()
    }

    private func cycleRate() {
        let rates: [Float] = [1.0, 1.25, 1.5, 2.0, 0.75]
        let idx = rates.firstIndex(of: session.rate) ?? 0
        session.rate = rates[(idx + 1) % rates.count]
    }

    private func beginBoost() {
        guard session.isPlaying else { return }
        rateBeforeBoost = session.rate
        session.rate = min(2, session.rate * 2)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func endBoost() {
        guard rateBeforeBoost > 0 else { return }
        session.rate = rateBeforeBoost
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { controlsVisible.toggle() }
        if controlsVisible { scheduleHide() }
    }

    private func showControls() {
        withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = true }
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 4 * 1_000_000_000)
            guard !Task.isCancelled, session.isPlaying, !scrubbing else { return }
            withAnimation(.easeInOut(duration: 0.3)) { controlsVisible = false }
        }
    }
}

// MARK: - AVPlayerLayer 桥接

struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        v.backgroundColor = .black
        return v
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
