//
//  SettingsView.swift
//  BP Player for iOS
//
//  设置中心。对应 Android: SettingsPage.java (1596 行)
//
//  外观 / 动效 / 播放 / 弹幕 / Trakt / 备份 / WebDAV / 下载 / 关于
//

import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    /// true 表示作为底部标签页嵌入（不自己开 NavigationStack）
    var embedded: Bool = false

    @State private var animated = MotionStyle.shared.animated
    @State private var speed = Double(MotionStyle.shared.animationSpeed)
    @State private var showBackup = false
    @State private var showRestore = false
    @State private var showTrakt = false
    @State private var showWebDav = false
    @State private var showDownloads = false
    @State private var showDanmakuSources = false
    @State private var showEngineInfo = false

    var body: some View {
        if embedded {
            NavigationStack {
                content
                    .navigationTitle("设置")
                    .navigationBarTitleDisplayMode(.large)
            }
        } else {
            NavigationStack {
                content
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

    @ViewBuilder
    private var content: some View {
        ScrollView {
            VStack(spacing: 18) {
                appearanceSection
                motionSection
                playbackSection
                danmakuSection
                accountSection
                dataSection
                aboutSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 90)
        }
        .background(store.theme.bg.ignoresSafeArea())
        .sheet(isPresented: $showTrakt) {
            TraktView().environmentObject(store).presentationDetents([.large])
        }
        .sheet(isPresented: $showWebDav) {
            WebDavView().environmentObject(store).presentationDetents([.large])
        }
        .sheet(isPresented: $showDownloads) {
            DownloadsView().environmentObject(store).presentationDetents([.large])
        }
        .navigationDestination(isPresented: $showDanmakuSources) {
            DanmakuSourcesView().environmentObject(store)
        }
        .sheet(isPresented: $showRestore) {
            RestoreView().environmentObject(store)
        }
        .sheet(isPresented: $showBackup) {
            BackupExportView().environmentObject(store)
        }
    }

    // MARK: 外观
    // MARK: 外观

    private var appearanceSection: some View {
        SettingsSection("外观") {
            SettingsRow(title: "主题风格", showsChevron: true) {
                Menu {
                    ForEach(ThemePreset.allCases) { p in
                        Button(p.rawValue) { store.themePreset = p }
                    }
                } label: {
                    Text(store.themePreset.rawValue)
                        .font(.system(size: 12))
                        .foregroundStyle(store.theme.textDim)
                }
            }
            SettingsDivider()
            SettingsRow(icon: .sunMedium, title: "亮色模式") {
                GlassToggle(isOn: $store.isDay, accent: store.theme.accent)
            }
        }
    }

    // MARK: 动效

    private var motionSection: some View {
        SettingsSection("动效",
                        footer: "参数与 bp-motion-kit 逐项对应：RotateY 64°、缩放 0.76、透明度 0.84。") {
            SettingsRow(icon: .gauge, title: "启用动效") {
                GlassToggle(isOn: $animated, accent: store.theme.accent)
                    .compatOnChange(of: animated) { v in store.setAnimated(v) }
            }
            SettingsDivider()
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("动画速度")
                        .font(.system(size: 14))
                        .foregroundStyle(store.theme.text)
                    Spacer()
                    Text(String(format: "%.1f×", speed))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(store.theme.textDim)
                }
                Slider(value: $speed, in: 0.5...2.0, step: 0.1)
                    .tint(store.theme.accent)
                    .compatOnChange(of: speed) { v in store.setSpeed(v) }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
        }
    }

    // MARK: 播放

    private var playbackSection: some View {
        SettingsSection("播放",
                        footer: MPVBackend.isSupported
                            ? "两个内核可在播放中切换，进度不丢。"
                            : "当前构建未集成 MPVKit。要启用 libmpv，用 CI 的 enable_mpv 开关。") {
            ForEach(Array(PlaybackBackendKind.allCases.enumerated()), id: \.offset) { pair in
                let kind = pair.element
                SettingsRow(icon: kind == .avplayer ? .play : .cpu,
                            title: kind.rawValue,
                            subtitle: kind.detail,
                            showsChevron: false) {
                    if store.engine == kind {
                        LucideGlyph(.check, size: 14, color: store.theme.accent)
                    }
                }
                .opacity(kind.isAvailable ? 1 : 0.4)
                .onTapGesture {
                    if kind.isAvailable { store.engine = kind }
                }
                if kind != PlaybackBackendKind.allCases.last {
                    SettingsDivider()
                }
            }
            SettingsDivider()
            SettingsRow(icon: .download, title: "离线下载",
                        subtitle: "\(DownloadEngine.shared.tasks.count) 个任务",
                        showsChevron: true) {
                EmptyView()
            }
            .onTapGesture { showDownloads = true }
        }
    }

    // MARK: 弹幕

    private var danmakuSection: some View {
        SettingsSection("弹幕",
                        footer: "弹幕来自 dandanplay 或自建服务。官方接口需要 AppId/AppSecret。") {
            SettingsRow(icon: .subtitles, title: "启用弹幕") {
                GlassToggle(isOn: $store.danmakuPrefs.enabled, accent: store.theme.accent)
            }
            SettingsDivider()
            NavigationLink {
                DanmakuSettingsView().environmentObject(store)
            } label: {
                SettingsRow(icon: .palette, title: "弹幕参数", showsChevron: true) { EmptyView() }
            }
            .buttonStyle(.plain)
            SettingsDivider()
            SettingsRow(icon: .cloud, title: "弹幕源", showsChevron: true) { EmptyView() }
                .onTapGesture { showDanmakuSources = true }
        }
    }

    // MARK: 账号

    private var accountSection: some View {
        SettingsSection("账号同步") {
            SettingsRow(icon: .check,
                        title: "Trakt",
                        subtitle: TraktSync.shared.isAuthorized
                            ? (TraktSync.shared.username.isEmpty ? "已连接" : TraktSync.shared.username)
                            : "未连接",
                        showsChevron: true) { EmptyView() }
                .onTapGesture { showTrakt = true }
        }
    }

    // MARK: 数据

    private var dataSection: some View {
        SettingsSection("数据") {
            SettingsRow(icon: .share, title: "导出备份", showsChevron: true) { EmptyView() }
                .onTapGesture { showBackup = true }
            SettingsDivider()
            SettingsRow(icon: .download, title: "导入备份", showsChevron: true) { EmptyView() }
                .onTapGesture { showRestore = true }
            SettingsDivider()
            SettingsRow(icon: .cloudUpload, title: "WebDAV",
                        subtitle: store.webdav.config.isConfigured ? "已配置" : "未配置",
                        showsChevron: true) { EmptyView() }
                .onTapGesture { showWebDav = true }
            SettingsDivider()
            SettingsRow(icon: .download, title: "下载管理",
                        subtitle: "\(DownloadEngine.shared.tasks.count)",
                        showsChevron: true) { EmptyView() }
                .onTapGesture { showDownloads = true }
        }
    }

    // MARK: 关于

    private var aboutSection: some View {
        SettingsSection("关于") {
            SettingsRow(title: "版本", value: "1.1.0 (iOS)")
            SettingsDivider(inset: 0)
            SettingsRow(title: "内核",
                        value: MPVBackend.isSupported ? "AVPlayer + libmpv" : "AVPlayer")
            SettingsDivider(inset: 0)
            SettingsRow(title: "来源", value: "mosenwoek/bp-player")
            if let s = store.activeServer {
                SettingsDivider(inset: 0)
                SettingsRow(title: "当前服务器", value: s.displayName)
                SettingsDivider(inset: 0)
                SettingsRow(title: "线路", value: "\(s.activeLineIndex + 1)/\(s.lines.count)")
            }
            SettingsDivider(inset: 0)
            SettingsRow(title: "退出登录") { EmptyView() }
                .onTapGesture {
                    store.signOut()
                    dismiss()
                }
        }
    }

    // MARK: 外观

    private var appearanceSection: some View {
        Section("外观") {
            Picker("主题风格", selection: $store.themePreset) {
                ForEach(ThemePreset.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("亮色模式", isOn: $store.isDay)
                .tint(store.theme.accent)
        }
    }

    // MARK: 动效

    private var motionSection: some View {
        Section {
            Toggle("启用动效", isOn: $animated)
                .compatOnChange(of: animated) { v in store.setAnimated(v) }
            HStack {
                Text("动画速度")
                Spacer()
                Text(String(format: "%.1f×", speed))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Slider(value: $speed, in: 0.5...2.0, step: 0.1)
                .compatOnChange(of: speed) { v in store.setSpeed(v) }
        } header: {
            Text("动效")
        } footer: {
            Text("参数与 bp-motion-kit 逐项对应：RotateY 64°、缩放 0.76、透明度 0.84。")
        }
    }

    // MARK: 播放

    private var playbackSection: some View {
        Section {
            ForEach(PlaybackBackendKind.allCases) { k in
                Button {
                    guard k.isAvailable else { return }
                    store.engine = k
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(k.rawValue).font(.system(size: 13))
                            Text(k.detail).font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if store.engine == k {
                            LucideGlyph(.check, size: 13, color: .accentColor).foregroundStyle(store.theme.accent)
                        }
                    }
                }
                .foregroundStyle(k.isAvailable ? .primary : .secondary)
                .disabled(!k.isAvailable)
            }
            NavigationLink("离线下载") { DownloadsView().environmentObject(store) }
        } header: {
            Text("播放")
        } footer: {
            if !MPVBackend.isSupported {
                Text("当前构建未集成 MPVKit。要启用 libmpv 内核，在工程里设置 ENABLE_MPV 编译条件并添加 MPVKit 依赖（见 README）。")
            }
        }
    }

    // MARK: 弹幕

    private var danmakuSection: some View {
        Section {
            Toggle("默认开启弹幕", isOn: $store.danmakuPrefs.enabled)
                .tint(store.theme.accent)
            NavigationLink("弹幕参数") { DanmakuSettingsView().environmentObject(store) }
            Button("弹幕源") { showDanmakuSources = true }
        } header: {
            Text("弹幕")
        } footer: {
            Text("弹幕来自 dandanplay 或自建服务。官方接口需要 AppId/AppSecret。")
        }
    }

    // MARK: 账号

    private var accountSection: some View {
        Section("账号同步") {
            Button {
                showTrakt = true
            } label: {
                HStack {
                    Label("Trakt", systemImage: "checkmark.seal")
                    Spacer()
                    Text(TraktSync.shared.isAuthorized
                         ? (TraktSync.shared.username.isEmpty ? "已连接" : TraktSync.shared.username)
                         : "未连接")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
        }
    }

    // MARK: 数据

    private var dataSection: some View {
        Section {
            Button {
                showBackup = true
            } label: {
                Label("导出备份", systemImage: "square.and.arrow.up")
            }
            .foregroundStyle(.primary)

            Button {
                showRestore = true
            } label: {
                Label("导入备份", systemImage: "square.and.arrow.down")
            }
            .foregroundStyle(.primary)

            Button {
                showWebDav = true
            } label: {
                HStack {
                    Label("WebDAV", systemImage: "cloud")
                    Spacer()
                    Text(store.webdav.config.isConfigured ? "已配置" : "未配置")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)

            Button {
                showDownloads = true
            } label: {
                HStack {
                    Label("下载管理", systemImage: "arrow.down.circle")
                    Spacer()
                    Text("\(DownloadEngine.shared.tasks.count)")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
        } header: {
            Text("数据")
        }
    }

    // MARK: 关于

    private var aboutSection: some View {
        Section("关于") {
            LabeledContent("版本", value: "1.0.0 (iOS)")
            LabeledContent("内核", value: MPVBackend.isSupported ? "AVPlayer + libmpv" : "AVPlayer")
            LabeledContent("来源", value: "mosenwoek/bp-player")

            if let s = store.activeServer {
                LabeledContent("当前服务器", value: s.displayName)
                LabeledContent("线路", value: "\(s.activeLineIndex + 1)/\(s.lines.count)")
            }

            Button("退出登录", role: .destructive) {
                store.signOut()
                dismiss()
            }
        }
    }
}

// MARK: - 导出备份

struct BackupExportView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var confirm = ""
    @State private var includeVault = false
    @State private var exportedURL: URL?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("密码（留空则不加密）", text: $password)
                    if !password.isEmpty {
                        SecureField("再输一次", text: $confirm)
                    }
                } footer: {
                    Text("加密用 PBKDF2-SHA256 + AES-256-GCM，与 Android 版格式互通。")
                }

                Section {
                    Toggle("包含秘密基地服务器", isOn: $includeVault)
                }

                if let errorText {
                    Section { Text(errorText).foregroundStyle(.red).font(.system(size: 12)) }
                }

                if let exportedURL {
                    Section {
                        ShareLink(item: exportedURL) {
                            Label("分享备份文件", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .navigationTitle("导出备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导出") { doExport() }
                        .disabled(!password.isEmpty && password != confirm)
                }
            }
        }
    }

    private func doExport() {
        let servers = includeVault
            ? store.servers.servers
            : store.servers.servers.filter { !$0.isVault }

        let payload = BackupPayload(
            servers: servers,
            settings: [
                "theme": store.themePreset.key,
                "isDay": store.isDay ? "1" : "0",
                "engine": store.engine.rawValue
            ]
        )

        do {
            let data = try BackupManager.export(payload,
                                                password: password.isEmpty ? nil : password)
            let name = BackupManager.suggestedName()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try data.write(to: url)
            exportedURL = url
            errorText = nil
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - 导入备份

struct RestoreView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var importing = false
    @State private var encryptedFile: Data?
    @State private var password = ""
    @State private var needsPassword = false
    @State private var errorText: String?
    @State private var preview: BackupPayload?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("选择备份文件") { importing = true }
                }

                if needsPassword {
                    Section("需要密码") {
                        SecureField("备份密码", text: $password)
                        Button("解密") {
                            guard let data = encryptedFile else { return }
                            doImport(data: data, password: password)
                        }
                        .disabled(password.isEmpty)
                    }
                }

                if let preview {
                    Section("预览") {
                        LabeledContent("服务器", value: "\(preview.servers.count) 台")
                        LabeledContent("创建时间", value: preview.createdAt.formatted())
                        LabeledContent("版本", value: preview.appVersion)
                        ForEach(preview.servers) { s in
                            Text(s.displayName).font(.system(size: 12))
                        }
                        Button("确认导入") { apply(preview) }
                    }
                }

                if let errorText {
                    Section { Text(errorText).foregroundStyle(.red).font(.system(size: 12)) }
                }
            }
            .navigationTitle("导入备份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
            .fileImporter(isPresented: $importing,
                          allowedContentTypes: [.data, .json, .zip],
                          allowsMultipleSelection: false) { result in
                switch result {
                case let .success(urls):
                    guard let url = urls.first else { return }
                    _ = url.startAccessingSecurityScopedResource()
                    defer { url.stopAccessingSecurityScopedResource() }
                    guard let data = try? Data(contentsOf: url) else {
                        errorText = "读取文件失败"
                        return
                    }
                    doImport(data: data, password: nil)
                case let .failure(err):
                    errorText = err.localizedDescription
                }
            }
        }
    }

    private func doImport(data: Data, password: String?) {
        do {
            preview = try BackupManager.importAny(data, password: password)
            needsPassword = false
            errorText = nil
        } catch BackupError.malformed(let msg) where msg.contains("密码") {
            encryptedFile = data
            needsPassword = true
        } catch BackupError.badPassword {
            errorText = "密码错误"
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func apply(_ payload: BackupPayload) {
        store.servers.replaceAll(with: payload.servers)
        if let theme = payload.settings["theme"],
           let t = ThemePreset.allCases.first(where: { $0.key == theme || $0.rawValue == theme }) {
            store.themePreset = t
        }
        if let day = payload.settings["isDay"] {
            store.isDay = (day == "1")
        }
        dismiss()
    }
}

// MARK: - Trakt

struct TraktView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @ObservedObject private var trakt = TraktSync.shared
    @State private var clientId = ""
    @State private var deviceCode: TraktDeviceCode?
    @State private var polling = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                if trakt.isAuthorized {
                    Section("已连接") {
                        LabeledContent("用户", value: trakt.username.isEmpty ? "-" : trakt.username)
                        Button("断开连接", role: .destructive) { trakt.signOut() }
                    }
                    Section {
                        Button("立即同步收藏/已看") {
                            Task {
                                for s in store.servers.visibleServers {
                                    if let c = store.servers.client(for: s), let uid = s.user?.id {
                                        _ = try? await c.items(userId: uid, query: {
                                            var q = EmbyClient.ItemsQuery()
                                            q.limit = 20
                                            q.filters = ["IsFavorite"]
                                            return q
                                        }())
                                    }
                                }
                            }
                        }
                    }
                } else {
                    Section {
                        TextField("Trakt Client ID", text: $clientId)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("保存 Client ID") {
                            trakt.configure(clientId: clientId)
                        }
                        .disabled(clientId.isEmpty)
                    } header: {
                        Text("配置")
                    } footer: {
                        Text("在 trakt.tv 创建应用后获取 Client ID。免费。")
                    }

                    Section("设备授权") {
                        if let code = deviceCode {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("1. 打开 \(code.verificationUrl)")
                                    .font(.system(size: 12))
                                Text("2. 输入代码：").font(.system(size: 12))
                                Text(code.userCode)
                                    .font(.system(size: 24, weight: .bold, design: .monospaced))
                                    .foregroundStyle(store.theme.accent)
                                Text("3. 等在下方点「我已完成」")
                                    .font(.system(size: 12))
                            }
                            .padding(.vertical, 4)
                            Button {
                                Task { await poll(code) }
                            } label: {
                                if polling { ProgressView() } else { Text("我已完成授权") }
                            }
                            .disabled(polling)
                            if let code = deviceCode,
                               let url = URL(string: code.verificationUrl) {
                                Link("打开授权页面", destination: url)
                            }
                        } else {
                            Button("开始设备授权") {
                                Task { await startAuth() }
                            }
                            .disabled(!trakt.hasClientId)
                        }
                    }
                }

                if let err = errorText ?? (trakt.errorText.isEmpty ? nil : trakt.errorText) {
                    Section {
                        Text(err).font(.system(size: 11)).foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("Trakt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .onAppear { clientId = "" }
        }
    }

    private func startAuth() async {
        errorText = nil
        do {
            deviceCode = try await trakt.startDeviceAuth()
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func poll(_ code: TraktDeviceCode) async {
        polling = true
        defer { polling = false }
        do {
            _ = try await trakt.pollForToken(code)
            deviceCode = nil
            errorText = nil
        } catch TraktError.pending {
            errorText = "还没确认，稍等几秒再点一次"
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - WebDAV

struct WebDavView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var url = ""
    @State private var user = ""
    @State private var pass = ""
    @State private var dir = "/BP-PLAYER"
    @State private var testing = false
    @State private var testResult: String?
    @State private var remoteFiles: [WebDavClient.RemoteFile] = []
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("连接") {
                    TextField("地址，如 https://dav.example.com/webdav", text: $url)
                        .textInputAutocapitalization(.never)
                    TextField("用户名", text: $user)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("密码", text: $pass)
                    TextField("目录", text: $dir)
                }

                Section {
                    Button {
                        saveConfig()
                        Task { await test() }
                    } label: {
                        if testing { ProgressView() } else { Text("保存并测试") }
                    }
                    .disabled(url.isEmpty || testing)

                    if let r = testResult {
                        Text(r).font(.system(size: 12))
                            .foregroundStyle(r.hasPrefix("✓") ? .green : .red)
                    }
                }

                Section("备份到云端") {
                    Button("上传当前备份") {
                        Task { await upload() }
                    }
                    .disabled(busy)

                    Button("刷新云端列表") {
                        Task { await refreshList() }
                    }
                    .disabled(busy)

                    ForEach(remoteFiles) { f in
                        Button {
                            Task { await restore(f) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.name).font(.system(size: 12))
                                Text("\(f.size / 1024) KB")
                                    .font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .navigationTitle("WebDAV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .onAppear {
                let c = store.webdav.config
                url = c.url; user = c.username; pass = c.password; dir = c.directory
            }
        }
    }

    private func saveConfig() {
        store.webdav.save(WebDavConfig(url: url, username: user,
                                       password: pass, directory: dir))
    }

    private func test() async {
        testing = true
        testResult = nil
        do {
            guard let client = store.webdav.client else { throw WebDavError.notConfigured }
            try await client.ping()
            testResult = "✓ 连接成功"
        } catch {
            testResult = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        testing = false
    }

    private func upload() async {
        busy = true
        defer { busy = false }
        do {
            let payload = BackupPayload(servers: store.servers.servers)
            let data = try BackupManager.export(payload, password: nil)
            guard let client = store.webdav.client else { return }
            let url = try await client.upload(data, filename: BackupManager.suggestedName())
            testResult = "✓ 已上传到 \(url.lastPathComponent)"
            await refreshList()
        } catch {
            testResult = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func refreshList() async {
        guard let client = store.webdav.client else { return }
        do {
            remoteFiles = try await client.list()
        } catch {
            testResult = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func restore(_ file: WebDavClient.RemoteFile) async {
        busy = true
        defer { busy = false }
        do {
            guard let client = store.webdav.client else { return }
            let data = try await client.download(file.href)
            let payload = try BackupManager.importAny(data)
            store.servers.replaceAll(with: payload.servers)
            testResult = "✓ 已恢复 \(payload.servers.count) 台服务器"
        } catch {
            testResult = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - 下载管理

struct DownloadsView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var engine = DownloadEngine.shared

    var body: some View {
        NavigationStack {
            List {
                if engine.tasks.isEmpty {
                    CompatEmptyState("没有下载任务", icon: .download,
                                     description: "在详情页点「下载」把影片存到本地")
                } else {
                    ForEach(engine.tasks) { task in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(task.name).font(.system(size: 13, weight: .medium))
                                    .lineLimit(1)
                                Spacer()
                                Text(stateLabel(task.state))
                                    .font(.system(size: 10))
                                    .foregroundStyle(stateColor(task.state))
                            }
                            ProgressView(value: task.progress)
                                .tint(store.theme.accent)
                            HStack {
                                Text("\(bytes(task.receivedBytes)) / \(bytes(task.totalBytes))")
                                    .font(.system(size: 9)).foregroundStyle(.secondary)
                                Spacer()
                                if task.speedBytesPerSec > 0, task.state == .running {
                                    Text("\(bytes(Int64(task.speedBytesPerSec)))/s")
                                        .font(.system(size: 9)).foregroundStyle(.secondary)
                                }
                            }
                            HStack(spacing: 14) {
                                switch task.state {
                                case .running:
                                    Button("暂停") { engine.pause(task) }
                                case .paused, .error:
                                    Button("继续") { engine.resume(task) }
                                case .done:
                                    if let url = task.fileURL, FileManager.default.fileExists(atPath: url.path) {
                                        ShareLink(item: url) { Text("分享") }
                                    }
                                case .queued:
                                    Text("排队中").foregroundStyle(.secondary)
                                }
                                Button("删除", role: .destructive) {
                                    engine.cancel(task)
                                }
                            }
                            .font(.system(size: 11))
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("下载")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func stateLabel(_ s: DownloadTask.State) -> String {
        switch s {
        case .queued: return "排队"
        case .running: return "下载中"
        case .paused: return "已暂停"
        case .done: return "完成"
        case .error: return "出错"
        }
    }

    private func stateColor(_ s: DownloadTask.State) -> Color {
        switch s {
        case .running: return .green
        case .done: return .blue
        case .error: return .red
        default: return .secondary
        }
    }

    private func bytes(_ n: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f.string(fromByteCount: n)
    }
}
