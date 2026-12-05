//
//  PlayerPanels.swift
//  BP Player for iOS
//
//  播放页的两个面板：轨道选择 / 弹幕选择
//

import SwiftUI

// MARK: - 轨道面板

struct TrackSheet: View {
    @ObservedObject var session: PlayerSession
    let accent: Color
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("音轨") {
                    if session.audioTracks.isEmpty {
                        Text("无可用音轨信息")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        ForEach(session.audioTracks) { track in
                            Button {
                                session.selectAudio(track.id)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.label).font(.system(size: 13))
                                        if let codec = track.codec {
                                            Text(codec.uppercased())
                                                .font(.system(size: 10)).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    if session.selectedAudio == track.id {
                                        LucideGlyph(.check, size: 13, color: .accentColor).foregroundStyle(accent)
                                    }
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                }

                Section {
                    Button {
                        session.selectSubtitle(nil)
                    } label: {
                        HStack {
                            Text("关闭字幕").font(.system(size: 13))
                            Spacer()
                            if session.selectedSubtitle == nil {
                                LucideGlyph(.check, size: 13, color: .accentColor).foregroundStyle(accent)
                            }
                        }
                    }
                    .foregroundStyle(.primary)

                    ForEach(session.subtitleTracks) { track in
                        Button {
                            session.selectSubtitle(track.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.label).font(.system(size: 13))
                                    if let lang = track.language {
                                        Text(lang).font(.system(size: 10)).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if session.selectedSubtitle == track.id {
                                    LucideGlyph(.check, size: 13, color: .accentColor).foregroundStyle(accent)
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                } header: {
                    Text("字幕")
                } footer: {
                    if session.kind == .avplayer {
                        Text("系统播放器只支持内嵌字幕。切到 libmpv 可加载外挂 ASS/SRT。")
                    } else {
                        Text("libmpv 支持外挂字幕，可在文件 App 中打开字幕文件。")
                    }
                }

                Section("播放内核") {
                    ForEach(PlaybackBackendKind.allCases) { k in
                        Button {
                            guard k.isAvailable else { return }
                            store.engine = k
                            Task {
                                await session.switchBackend(to: k)
                                dismiss()
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(k.rawValue).font(.system(size: 13))
                                    Text(k.detail).font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if session.kind == k {
                                    LucideGlyph(.check, size: 13, color: .accentColor).foregroundStyle(accent)
                                }
                            }
                        }
                        .foregroundStyle(k.isAvailable ? .primary : .secondary)
                        .disabled(!k.isAvailable)
                    }
                }

                Section("源信息") {
                    LabeledContent("类型", value: session.kind.rawValue)
                    if let id = session.matchedEpisode?.id {
                        LabeledContent("弹幕集数", value: String(id))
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

// MARK: - 弹幕面板

struct DanmakuPickerView: View {
    @ObservedObject var session: PlayerSession
    let title: String

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var keyword = ""
    @State private var results: [DanmakuEpisode] = []
    @State private var searching = false
    @State private var errorText: String?
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("显示弹幕", isOn: $store.danmakuPrefs.enabled)
                        .tint(store.theme.accent)
                }

                Section("当前") {
                    if let ep = session.matchedEpisode {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ep.displayTitle).font(.system(size: 13))
                            Text("\(session.danmakuComments.count) 条弹幕")
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                        Button("清除弹幕") { session.clearDanmaku() }
                            .font(.system(size: 12)).foregroundStyle(.red)
                    } else {
                        Text(session.danmakuLoading ? "加载中…" : "还没有加载弹幕")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    if let err = session.danmakuError {
                        Text(err).font(.system(size: 11)).foregroundStyle(.orange)
                    }
                }

                Section("搜索番剧") {
                    HStack {
                        TextField("番剧名", text: $keyword)
                            .textInputAutocapitalization(.never)
                            .onSubmit { Task { await search() } }
                        Button {
                            Task { await search() }
                        } label: {
                            if searching { ProgressView().scaleEffect(0.7) }
                            else { LucideGlyph(.search, size: 17, color: .white) }
                        }
                        .disabled(searching || keyword.isEmpty)
                    }

                    ForEach(results) { ep in
                        Button {
                            Task {
                                let api = makeAPI()
                                await session.loadDanmaku(episode: ep, api: api)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ep.animeTitle).font(.system(size: 12, weight: .medium))
                                Text(ep.episodeTitle).font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }

                Section("弹幕设置") {
                    NavigationLink("显示参数") {
                        DanmakuSettingsView().environmentObject(store)
                    }
                    NavigationLink("弹幕源") {
                        DanmakuSourcesView().environmentObject(store)
                    }
                }

                if let err = errorText {
                    Section {
                        Text(err).font(.system(size: 11)).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("弹幕")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear { keyword = title }
        }
    }

    private func makeAPI() -> DanmakuAPI? {
        guard let src = store.danmakuSources.active else { return nil }
        return try? DanmakuAPI(base: src.baseURL, credentials: src.credentials)
    }

    private func search() async {
        guard let api = makeAPI() else {
            errorText = "没有可用的弹幕源"
            return
        }
        searching = true
        errorText = nil
        do {
            let result = try await api.search(keyword)
            results = result.episodes
            if results.isEmpty { errorText = "没找到「\(keyword)」" }
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        searching = false
    }
}

// MARK: - 弹幕参数

struct DanmakuSettingsView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("不透明度")
                    Slider(value: $store.danmakuPrefs.opacity, in: 0.2...1.0)
                }
                HStack {
                    Text("字号")
                    Slider(value: $store.danmakuPrefs.fontSize, in: 12...30, step: 1)
                }
                HStack {
                    Text("速度")
                    Slider(value: $store.danmakuPrefs.speedScale, in: 0.5...2.0, step: 0.1)
                }
                HStack {
                    Text("显示区域")
                    Slider(value: $store.danmakuPrefs.areaRatio, in: 0.2...0.9, step: 0.05)
                }
            } header: {
                Text("外观")
            }

            Section("类型") {
                Toggle("滚动弹幕", isOn: $store.danmakuPrefs.showScroll)
                Toggle("顶部弹幕", isOn: $store.danmakuPrefs.showTop)
                Toggle("底部弹幕", isOn: $store.danmakuPrefs.showBottom)
            }
            .tint(store.theme.accent)
        }
        .navigationTitle("弹幕参数")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 弹幕源管理

struct DanmakuSourcesView: View {
    @EnvironmentObject private var store: AppStore
    @State private var newURL = ""
    @State private var newAppId = ""
    @State private var newSecret = ""
    @State private var showAdd = false

    var body: some View {
        Form {
            Section {
                ForEach(store.danmakuSources.sources) { src in
                    Button {
                        store.danmakuSources.setActive(src.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(src.name).font(.system(size: 13))
                                Text(src.baseURL).font(.system(size: 10))
                                    .foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Circle()
                                .fill(stateColor(src.state))
                                .frame(width: 7, height: 7)
                            if store.danmakuSources.activeId == src.id {
                                LucideGlyph(.check, size: 13, color: .accentColor)
                                    .foregroundStyle(store.theme.accent)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { idx in
                    for i in idx { store.danmakuSources.remove(store.danmakuSources.sources[i].id) }
                }
            } header: {
                Text("弹幕源")
            } footer: {
                Text("绿点=可用，橙点=不可用。dandanplay 官方接口需要 AppId/AppSecret，可在下方添加。")
            }

            Section {
                Button("添加弹幕源") { showAdd.toggle() }
                Button {
                    Task { await store.danmakuSources.probeAll() }
                } label: {
                    Text("探测所有源")
                }
            }

            if showAdd {
                Section("新弹幕源") {
                    TextField("地址，如 https://api.dandanplay.net", text: $newURL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("AppId（可选）", text: $newAppId)
                        .textInputAutocapitalization(.never)
                    SecureField("AppSecret（可选）", text: $newSecret)
                    Button("添加") {
                        let name = URL(string: newURL)?.host ?? newURL
                        store.danmakuSources.add(DanmakuSource(
                            name: name, baseURL: newURL,
                            appId: newAppId.isEmpty ? nil : newAppId,
                            appSecret: newSecret.isEmpty ? nil : newSecret))
                        newURL = ""; newAppId = ""; newSecret = ""
                        showAdd = false
                    }
                    .disabled(newURL.isEmpty)
                }
            }
        }
        .navigationTitle("弹幕源")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func stateColor(_ state: DanmakuSource.State) -> Color {
        switch state {
        case .ok: return .green
        case .down: return .orange
        case .unknown: return .gray
        }
    }
}
