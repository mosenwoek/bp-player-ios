//
//  SettingsView.swift
//  BP Player for iOS
//
//  设置：外观、动效、播放、服务器。对应原版 SettingsPage.java（1596 行）的核心项。
//

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var animated: Bool = MotionStyle.shared.animated
    @State private var speed: Double = Double(MotionStyle.shared.animationSpeed)

    var body: some View {
        NavigationStack {
            Form {
                // MARK: 外观
                Section("外观") {
                    Picker("主题风格", selection: $store.theme) {
                        ForEach(BPTheme.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    Toggle("亮色模式", isOn: $store.isDay)
                        .tint(store.theme.accent)
                }

                // MARK: 动效
                Section {
                    Toggle("启用动效", isOn: $animated)
                        .onChange(of: animated) { _, v in
                            store.setAnimated(v)
                        }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("动画速度")
                            Spacer()
                            Text(String(format: "%.1f×", speed))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $speed, in: 0.5...2.0, step: 0.1) {
                            Text("速度")
                        }
                        .onChange(of: speed) { _, v in store.setSpeed(v) }
                    }
                    HStack {
                        Text("卡片尺寸")
                        Spacer()
                        Text("\(Int(MotionStyle.shared.libraryCardWidth))×\(Int(MotionStyle.shared.libraryCardHeight))")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("动效")
                } footer: {
                    Text("动效参数与 Android 版 bp-motion-kit 逐项对应：RotateY 64°、缩放 0.76、透明度 0.84。")
                }

                // MARK: 播放
                Section {
                    Picker("播放内核", selection: $store.engine) {
                        ForEach(AppStore.Engine.allCases) { e in
                            Text(e.rawValue).tag(e)
                        }
                    }
                    .disabled(true)
                } header: {
                    Text("播放")
                } footer: {
                    Text("iOS 版使用系统 AVPlayer 硬解。libmpv 需要自行编译 mpv/ffmpeg 静态库并接入，当前未集成。")
                }

                // MARK: 服务器
                Section("服务器") {
                    if let s = store.activeServer {
                        LabeledContent("名称", value: s.name)
                        LabeledContent("地址", value: s.displayHost)
                        LabeledContent("用户", value: s.user?.displayName ?? "-")
                    }
                    Button("切换 / 添加服务器") {
                        dismiss()
                    }
                    Button("退出登录", role: .destructive) {
                        store.signOut()
                        dismiss()
                    }
                }

                // MARK: 关于
                Section("关于") {
                    LabeledContent("版本", value: "1.0.0 (iOS 移植版)")
                    LabeledContent("来源", value: "mosenwoek/bp-player")
                    Link(destination: URL(string: "https://github.com/mosenwoek/bp-player")!) {
                        Text("开源仓库")
                    }
                    Link(destination: URL(string: "https://github.com/mosenwoek/bp-motion-kit")!) {
                        Text("动效组件")
                    }
                }

                Section {
                    Text("BP PLAYER 只提供客户端，不含任何服务器地址或账号凭据。请自行添加你的 Emby 服务器。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 音轨 / 字幕面板

struct TrackSheet: View {
    @ObservedObject var engine: PlaybackEngine
    let request: PlaybackRequest
    let accent: Color
    @Environment(\.dismiss) private var dismiss

    @State private var subtitleChoice: PlaybackEngine.SubtitleChoice = .off

    var body: some View {
        NavigationStack {
            List {
                Section("音轨") {
                    if request.audioStreams.isEmpty {
                        Text("无可用音轨信息").font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        ForEach(request.audioStreams) { s in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.label).font(.system(size: 13))
                                    Text(s.codecLabel).font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if s.isDefault == true {
                                    Image(systemName: "checkmark").foregroundStyle(accent)
                                }
                            }
                        }
                    }
                }

                Section {
                    ForEach(engine.availableSubtitles(request.subtitleStreams)) { choice in
                        Button {
                            subtitleChoice = choice
                            Task { await engine.selectSubtitle(choice) }
                        } label: {
                            HStack {
                                Text(choice.label).font(.system(size: 13))
                                Spacer()
                                if subtitleChoice == choice {
                                    Image(systemName: "checkmark").foregroundStyle(accent)
                                }
                            }
                        }
                    }
                } header: {
                    Text("字幕")
                } footer: {
                    Text("AVPlayer 目前只支持内嵌字幕轨道。外挂 srt/ass 需要额外渲染层。")
                }

                Section("源信息") {
                    LabeledContent("类型", value: request.isTranscoded ? "服务器转码 (HLS)" : "直连")
                    LabeledContent("媒体源", value: request.mediaSourceId ?? "-")
                    if let s = request.sessionId {
                        LabeledContent("会话", value: String(s.prefix(8)))
                    }
                }
            }
            .navigationTitle("轨道")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
