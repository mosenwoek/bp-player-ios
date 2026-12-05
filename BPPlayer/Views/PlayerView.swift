//
//  PlayerView.swift
//  BP Player for iOS
//
//  播放页：AVPlayerLayer 渲染 + 手势 + 进度条 + 轨道切换。
//  手势对应原版 PlayerActivity.java：左滑亮度、右滑音量、横滑进度、长按倍速。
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

    @StateObject private var engine = PlaybackEngine()

    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrubbing = false
    @State private var scrubValue: Double = 0
    @State private var showTracks = false
    @State private var gestureMode: GestureMode = .none
    @State private var gestureValue: Double = 0
    @State private var brightness: Double = 0.5
    @State private var originalBrightness: Double = 0.5
    @State private var rateBeforeBoost: Float = 1

    enum GestureMode: Equatable { case none, seek, brightness, volume }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerSurface(player: engine.player)
                .ignoresSafeArea()

            // 手势层
            GeometryReader { geo in
                HStack(spacing: 0) {
                    Color.clear.contentShape(Rectangle())
                        .gesture(verticalGesture(geo: geo, isBrightness: true))
                    Color.clear.contentShape(Rectangle())
                        .gesture(seekGesture(geo: geo))
                    Color.clear.contentShape(Rectangle())
                        .gesture(verticalGesture(geo: geo, isBrightness: false))
                }
                .simultaneousGesture(
                    TapGesture().onEnded { toggleControls() }
                )
                .simultaneousGesture(
                    // 长按 2× 倍速（对应原版长按倍速手势）
                    LongPressGesture(minimumDuration: 0.35)
                        .onEnded { _ in beginBoost() }
                        .sequenced(before: DragGesture(minimumDistance: 0))
                        .onEnded { _ in endBoost() }
                )
            }

            // 手势反馈
            if gestureMode != .none {
                gestureHUD
            }

            // 控制层
            if controlsVisible {
                controls
                    .transition(.opacity)
            }

            if let err = engine.errorMessage {
                errorOverlay(err)
            }
        }
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            brightness = UIScreen.main.brightness
            originalBrightness = brightness
            Task {
                if let client = store.client, let uid = store.userId {
                    await engine.load(request, client: client, userId: uid)
                }
            }
            scheduleHide()
        }
        .onDisappear {
            engine.teardown()
            hideTask?.cancel()
            // 退出播放时恢复系统亮度，避免用户下次解锁一片漆黑
            UIScreen.main.brightness = CGFloat(originalBrightness)
        }
        .onChange(of: engine.isPlaying) { _, playing in
            if playing { scheduleHide() } else { showControls() }
        }
        .sheet(isPresented: $showTracks) {
            TrackSheet(engine: engine, request: request, accent: store.theme.accent)
                .presentationDetents([.medium, .large])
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
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.black.opacity(0.3), in: Circle())
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(request.item.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white).lineLimit(1)
                HStack(spacing: 6) {
                    Text(request.isTranscoded ? "转码" : "直连")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(request.isTranscoded ? Color.orange.opacity(0.3) : Color.green.opacity(0.3),
                                    in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.white)
                    Text(request.item.episodeLabel ?? request.item.yearText)
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
                }
            }
            Spacer()
            Button { showTracks = true } label: {
                Image(systemName: "captions.bubble")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.black.opacity(0.3), in: Circle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var centerControls: some View {
        HStack(spacing: 46) {
            Button { Task { await engine.skip(-10) } } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(.white.opacity(0.9))
            }
            Button { engine.toggle() } label: {
                ZStack {
                    Circle().fill(.white.opacity(0.14)).frame(width: 68, height: 68)
                    if engine.isBuffering {
                        ProgressView().tint(.white).scaleEffect(1.1)
                    } else {
                        Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white)
                            .offset(x: engine.isPlaying ? 0 : 2)
                    }
                }
            }
            Button { Task { await engine.skip(10) } } label: {
                Image(systemName: "goforward.10")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            // 进度
            VStack(spacing: 4) {
                GeometryReader { geo in
                    let total = max(engine.duration, 1)
                    let value = scrubbing ? scrubValue : engine.position
                    let frac = min(1, max(0, value / total))
                    let bufFrac = min(1, max(0, engine.buffered / total))
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2)).frame(height: scrubbing ? 6 : 4)
                        Capsule().fill(.white.opacity(0.35))
                            .frame(width: geo.size.width * bufFrac, height: scrubbing ? 6 : 4)
                        Capsule().fill(store.theme.accent)
                            .frame(width: geo.size.width * frac, height: scrubbing ? 6 : 4)
                        Circle().fill(store.theme.accent)
                            .frame(width: scrubbing ? 15 : 11, height: scrubbing ? 15 : 11)
                            .offset(x: geo.size.width * frac - (scrubbing ? 7.5 : 5.5))
                    }
                    .frame(height: 20)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                scrubbing = true
                                let pct = min(1, max(0, v.location.x / geo.size.width))
                                scrubValue = pct * total
                            }
                            .onEnded { v in
                                let pct = min(1, max(0, v.location.x / geo.size.width))
                                Task { await engine.seek(to: pct * total, precise: true) }
                                scrubbing = false
                            }
                    )
                }
                .frame(height: 20)

                HStack {
                    Text(timeString(scrubbing ? scrubValue : engine.position))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                    Spacer()
                    Text("-" + timeString(max(0, engine.duration - (scrubbing ? scrubValue : engine.position))))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                }
                .foregroundStyle(.white.opacity(0.7))
            }

            HStack(spacing: 20) {
                Button { cycleRate() } label: {
                    Text(engine.rate == 1 ? "1.0×" : String(format: "%.1f×", engine.rate))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.white.opacity(0.12), in: Capsule())
                }
                Spacer()
                Button { showTracks = true } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "waveform").font(.system(size: 11))
                        Text("音轨 / 字幕").font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
    }

    private func beginBoost() {
        guard engine.isPlaying else { return }
        rateBeforeBoost = engine.rate
        engine.rate = min(2, engine.rate * 2)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func endBoost() {
        guard rateBeforeBoost != 0 else { return }
        engine.rate = rateBeforeBoost
    }

    private func cycleRate() {
        let rates: [Float] = [1.0, 1.25, 1.5, 2.0, 0.75]
        let idx = rates.firstIndex(of: engine.rate) ?? 0
        engine.rate = rates[(idx + 1) % rates.count]
    }

    // MARK: - 手势

    private func seekGesture(geo: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in
                guard abs(v.translation.width) > abs(v.translation.height) else { return }
                gestureMode = .seek
                // 全屏宽度对应 ±90 秒
                let delta = Double(v.translation.width / geo.size.width) * 90
                gestureValue = min(engine.duration, max(0, engine.position + delta))
            }
            .onEnded { _ in
                if gestureMode == .seek {
                    Task { await engine.seek(to: gestureValue) }
                }
                gestureMode = .none
            }
    }

    private func verticalGesture(geo: GeometryProxy, isBrightness: Bool) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in
                guard abs(v.translation.height) > abs(v.translation.width) else { return }
                gestureMode = isBrightness ? .brightness : .volume
                let delta = Double(-v.translation.height / geo.size.height)
                if isBrightness {
                    brightness = min(1, max(0, brightness + delta * 0.01))
                    UIScreen.main.brightness = CGFloat(brightness)
                    gestureValue = brightness
                } else {
                    let target = Double(engine.volume) + delta * 0.01
                    engine.volume = Float(min(1, max(0, target)))
                    gestureValue = Double(engine.volume)
                }
            }
            .onEnded { _ in gestureMode = .none }
    }

    private var gestureHUD: some View {
        VStack(spacing: 8) {
            Image(systemName: hudIcon)
                .font(.system(size: 26, weight: .light))
            Text(hudText).font(.system(size: 13, weight: .semibold, design: .monospaced))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.vertical, 14)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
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
        case .brightness: return "\(Int(gestureValue * 100))%"
        case .volume: return "\(Int(gestureValue * 100))%"
        case .seek: return "\(timeString(gestureValue)) / \(timeString(engine.duration))"
        case .none: return ""
        }
    }

    // MARK: - 错误

    private func errorOverlay(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 32)).foregroundStyle(.orange)
            Text("播放失败").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
            Text(message).font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
            Button("关闭") { dismiss() }
                .padding(.horizontal, 22).padding(.vertical, 9)
                .background(.white.opacity(0.15), in: Capsule())
                .foregroundStyle(.white)
        }
        .padding(26)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - 控制显隐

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
            guard !Task.isCancelled, engine.isPlaying, !scrubbing else { return }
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
