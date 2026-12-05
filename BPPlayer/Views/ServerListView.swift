//
//  ServerListView.swift
//  BP Player for iOS
//
//  服务器管理。对应 Android: ServersPage.java (1234 行) + VaultActivity.java
//
//  多服务器 / 多线路 / 秘密基地 / 剪贴板识别 / 自定义图标 / 线路探测
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct ServerListView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var serverStore = ServerStoreHolder.shared

    @State private var showAdd = false
    @State private var editing: EmbyServer?
    @State private var showVault = false
    @State private var showProbeResult = false
    @State private var clipboardHint: ServerClip.Parsed?

    private var serverStoreRef: ServerStore { store.servers }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header

                    if let clip = clipboardHint {
                        clipboardCard(clip)
                    }

                    if serverStoreRef.visibleServers.isEmpty && serverStoreRef.vaultServers.isEmpty {
                        emptyState
                    } else {
                        serverList
                    }

                    addButton
                    vaultEntry
                    probeButton
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 24)
            }
            .background(store.theme.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    LumenSwitch(isDay: $store.isDay).frame(width: 74)
                }
            }
            .sheet(isPresented: $showAdd) {
                AddServerView().environmentObject(store)
            }
            .sheet(item: $editing) { server in
                AddServerView(existing: server).environmentObject(store)
            }
            .sheet(isPresented: $showVault) {
                VaultView().environmentObject(store)
            }
            .task {
                clipboardHint = ServerClip.parse(UIPasteboard.general.string ?? "")
            }
        }
    }

    // MARK: 头部

    private var header: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(store.theme.accent.opacity(0.14))
                    .frame(width: 76, height: 76).blur(radius: 8)
                Image(systemName: "server.rack")
                    .font(.system(size: 34)).foregroundStyle(store.theme.accent)
            }
            Text("BP PLAYER").font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(store.theme.primary)
            Text("连接你的 Emby 服务器")
                .font(.system(size: 12)).foregroundStyle(store.theme.secondary)
        }
        .padding(.top, 6)
    }

    // MARK: 剪贴板识别

    private func clipboardCard(_ clip: ServerClip.Parsed) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "doc.on.clipboard.fill")
                        .foregroundStyle(store.theme.accent)
                    Text("从剪贴板识别到").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(store.theme.primary)
                    Spacer()
                    Button { clipboardHint = nil } label: {
                        Image(systemName: "xmark").font(.system(size: 11))
                            .foregroundStyle(store.theme.secondary)
                    }
                }
                ForEach(clip.lines, id: \.absoluteString) { addr in
                    Text(addr.absoluteString).font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(store.theme.secondary)
                }
                if let u = clip.username {
                    Text("账号：\(u)\(clip.password != nil ? " / 已带密码" : "")")
                        .font(.system(size: 11)).foregroundStyle(store.theme.secondary)
                }
                Button {
                    showAdd = true
                } label: {
                    Text("用这些信息添加 →").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(store.theme.accent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: 列表

    private var emptyState: some View {
        GlassCard {
            VStack(spacing: 10) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(store.theme.secondary)
                Text("还没有服务器").font(.system(size: 15, weight: .medium))
                    .foregroundStyle(store.theme.primary)
                Text("添加 Emby 地址，例如 192.168.1.10:8096\n多行输入会自动成为备用线路")
                    .font(.system(size: 11)).foregroundStyle(store.theme.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
        }
    }

    private var serverList: some View {
        VStack(spacing: 10) {
            ForEach(serverStoreRef.visibleServers) { server in
                serverCard(server)
            }
        }
    }

    private func serverCard(_ server: EmbyServer) -> some View {
        Button { store.selectServer(server.id) } label: {
            HStack(spacing: 12) {
                serverIcon(server)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(server.displayName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(store.theme.primary)
                        if server.lines.count > 1 {
                            Text("\(server.lines.count) 线路")
                                .font(.system(size: 9, weight: .medium))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(store.theme.accent.opacity(0.2), in: Capsule())
                                .foregroundStyle(store.theme.accent)
                        }
                    }
                    HStack(spacing: 5) {
                        if let line = server.activeLine {
                            Circle()
                                .fill(line.healthy ? Color.green : Color.orange)
                                .frame(width: 5, height: 5)
                        }
                        Text("\(server.user?.displayName ?? "-") · \(server.displayHost)")
                            .font(.system(size: 10)).foregroundStyle(store.theme.secondary)
                            .lineLimit(1)
                    }
                    if !server.note.isEmpty {
                        Text(server.note).font(.system(size: 10))
                            .foregroundStyle(store.theme.secondary.opacity(0.8)).lineLimit(1)
                    }
                }
                Spacer()
                if store.activeServer?.id == server.id {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(store.theme.accent)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(store.theme.secondary)
                }
            }
        }
        .buttonStyle(PressableButtonStyle())
        .contextMenu {
            Button("编辑") { editing = server }
            if server.lines.count > 1 {
                Menu("切换线路") {
                    ForEach(server.lines.indices, id: \.self) { idx in
                        let line = server.lines[idx]
                        Button {
                            serverStoreRef.selectLine(serverId: server.id, lineIndex: idx)
                        } label: {
                            Text("\(line.displayLabel)\(line.healthy ? "" : "（不可用）")")
                        }
                    }
                }
            }
            Button(server.isVault ? "移出秘密基地" : "移入秘密基地") {
                serverStoreRef.moveToVault(server.id, vault: !server.isVault)
            }
            Divider()
            Button("删除", role: .destructive) { store.removeServer(server.id) }
        }
    }

    private func serverIcon(_ server: EmbyServer) -> some View {
        ZStack {
            Circle().fill(store.theme.accent.opacity(0.16)).frame(width: 42, height: 42)
            if let name = server.iconName,
               let img = ServerIconStorage.load(name) {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(width: 42, height: 42).clipShape(Circle())
            } else {
                Text(String(server.displayName.prefix(1)))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(store.theme.accent)
            }
        }
    }

    // MARK: 底部操作

    private var addButton: some View {
        Button { showAdd = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill")
                Text("添加服务器").font(.system(size: 14, weight: .semibold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(store.theme.accent.opacity(0.16))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(store.theme.accent.opacity(0.4), lineWidth: 0.8))
            )
            .foregroundStyle(store.theme.accent)
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var vaultEntry: some View {
        Button { showVault = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                Text(serverStoreRef.vault.hasPassword ? "秘密基地" : "设置秘密基地")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                if !serverStoreRef.vaultServers.isEmpty {
                    Text("\(serverStoreRef.vaultServers.count)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(store.theme.accent)
                }
                Image(systemName: "chevron.right").font(.system(size: 10))
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            .foregroundStyle(store.theme.primary.opacity(0.85))
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var probeButton: some View {
        Button {
            Task { await serverStoreRef.probeAllLines() }
        } label: {
            HStack(spacing: 7) {
                if serverStoreRef.probeRunning {
                    ProgressView().scaleEffect(0.7)
                } else {
                    Image(systemName: "wifi")
                }
                Text(serverStoreRef.probeRunning ? "探测中…" : "探测所有线路")
                    .font(.system(size: 12))
            }
            .foregroundStyle(store.theme.secondary)
        }
        .disabled(serverStoreRef.probeRunning)
    }
}

/// ServerStore 是 AppStore 持有的，这里只做个不变的包装避免重复 @StateObject
final class ServerStoreHolder: ObservableObject {
    static let shared = ServerStoreHolder()
    private init() {}
}

// MARK: - 添加服务器

struct AddServerView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var existing: EmbyServer? = nil

    @State private var hostText = ""
    @State private var username = ""
    @State private var password = ""
    @State private var alias = ""
    @State private var busy = false
    @State private var errorText: String?
    @State private var pasteFromClipboard = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $hostText)
                        .frame(minHeight: 60)
                        .font(.system(size: 13, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("服务器地址")
                } footer: {
                    Text("每行一个地址，第二行起作为备用线路。协议默认 http。")
                }

                Section("账号") {
                    TextField("用户名", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("密码", text: $password)
                }

                Section("备注") {
                    TextField("显示名称（可选）", text: $alias)
                }

                if let errorText {
                    Section {
                        Text(errorText).font(.system(size: 12)).foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        if let clip = ServerClip.parse(UIPasteboard.general.string ?? "") {
                            hostText = clip.lines.map(\.absoluteString).joined(separator: "\n")
                            if let u = clip.username { username = u }
                            if let p = clip.password { password = p }
                        }
                    } label: {
                        Label("从剪贴板填充", systemImage: "doc.on.clipboard")
                            .font(.system(size: 13))
                    }
                }
            }
            .navigationTitle(existing == nil ? "添加服务器" : "编辑服务器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if busy { ProgressView() } else { Text("连接") }
                    }
                    .disabled(busy || hostText.isEmpty || username.isEmpty)
                }
            }
            .overlay {
                if busy {
                    ProgressView("连接中…").padding(24)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .onAppear {
                if let e = existing {
                    hostText = e.lines.map(\.address.absoluteString).joined(separator: "\n")
                    username = e.user?.displayName ?? ""
                    alias = e.name
                }
            }
        }
    }

    private func submit() async {
        busy = true
        errorText = nil
        let hosts = hostText.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        if let existing {
            // 编辑：改名字/备注/线路
            var updated = existing
            updated.name = alias.isEmpty ? existing.displayName : alias
            updated.lines = hosts.compactMap { h in
                ServerAddress.parse(h).map { ServerLine(address: $0) }
            }
            if updated.lines.isEmpty { updated.lines = existing.lines }
            store.servers.upsert(server: updated)
            dismiss()
            busy = false
            return
        }

        do {
            _ = try await store.addServer(hosts: hosts, username: username,
                                          password: password,
                                          alias: alias.isEmpty ? nil : alias)
            dismiss()
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        busy = false
    }
}

// MARK: - 秘密基地

struct VaultView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var confirm = ""
    @State private var errorText: String?
    @State private var settingPassword = false

    private var vault: Vault { store.servers.vault }
    private var unlocked: Bool { vault.isUnlocked }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if unlocked {
                        unlockedContent
                    } else if vault.hasPassword {
                        unlockForm
                    } else {
                        setupForm
                    }
                }
                .padding(20)
            }
            .background(store.theme.background.ignoresSafeArea())
            .navigationTitle("秘密基地")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        vault.lock()
                        dismiss()
                    }
                }
            }
            .onDisappear { vault.lock() }
        }
    }

    private var setupForm: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield").font(.system(size: 36, weight: .light))
                .foregroundStyle(store.theme.accent)
            Text("设置一个密码").font(.system(size: 16, weight: .semibold))
                .foregroundStyle(store.theme.primary)
            Text("秘密基地里的服务器不会出现在正常列表，\n也不会进入聚合搜索。")
                .font(.system(size: 11)).foregroundStyle(store.theme.secondary)
                .multilineTextAlignment(.center)

            SecureField("密码", text: $password)
                .textFieldStyle(.roundedBorder)
            SecureField("再输一次", text: $confirm)
                .textFieldStyle(.roundedBorder)

            if let errorText {
                Text(errorText).font(.system(size: 11)).foregroundStyle(.red)
            }

            Button {
                guard password.count >= 4 else { errorText = "密码至少 4 位"; return }
                guard password == confirm else { errorText = "两次输入不一致"; return }
                vault.setPassword(password)
                vault.unlock()
                password = ""; confirm = ""
                errorText = nil
            } label: {
                Text("创建").font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(store.theme.accent.opacity(0.2),
                                in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(store.theme.accent)
            }
        }
        .padding(.top, 20)
    }

    private var unlockForm: some View {
        VStack(spacing: 14) {
            Image(systemName: "key.fill").font(.system(size: 32, weight: .light))
                .foregroundStyle(store.theme.accent)
            Text("输入密码解锁").font(.system(size: 15, weight: .medium))
                .foregroundStyle(store.theme.primary)
            SecureField("密码", text: $password)
                .textFieldStyle(.roundedBorder)
            if let errorText {
                Text(errorText).font(.system(size: 11)).foregroundStyle(.red)
            }
            Button {
                if vault.check(password) {
                    vault.unlock()
                    password = ""; errorText = nil
                } else {
                    errorText = "密码错误"
                }
            } label: {
                Text("解锁").font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(store.theme.accent.opacity(0.2),
                                in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(store.theme.accent)
            }
        }
        .padding(.top, 30)
    }

    private var unlockedContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("已解锁").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.green)

            let vaulted = store.servers.vaultServers
            if vaulted.isEmpty {
                Text("秘密基地是空的。\n在服务器长按菜单里选「移入秘密基地」。")
                    .font(.system(size: 12)).foregroundStyle(store.theme.secondary)
            } else {
                ForEach(vaulted) { s in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.displayName).font(.system(size: 13, weight: .medium))
                                .foregroundStyle(store.theme.primary)
                            Text(s.displayHost).font(.system(size: 10))
                                .foregroundStyle(store.theme.secondary)
                        }
                        Spacer()
                        Button {
                            vault.reveal(s.id)
                            store.selectServer(s.id)
                        } label: {
                            Text("进入").font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(store.theme.accent.opacity(0.18), in: Capsule())
                                .foregroundStyle(store.theme.accent)
                        }
                    }
                    .padding(11)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                }
            }

            Divider().padding(.vertical, 8)

            Button("清除密码并删除基地") {
                vault.clearPassword()
                for s in store.servers.vaultServers {
                    store.servers.moveToVault(s.id, vault: false)
                }
                vault.lock()
            }
            .font(.system(size: 12)).foregroundStyle(.red.opacity(0.8))
        }
    }
}

// MARK: - 服务器图标存储

enum ServerIconStorage {
    private static var directory: URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory,
                                                  in: .userDomainMask).first else { return nil }
        let dir = docs.appendingPathComponent("ServerIcons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func save(_ image: UIImage, for serverId: String) -> String? {
        guard let dir = directory,
              let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        let name = "\(serverId).jpg"
        try? data.write(to: dir.appendingPathComponent(name))
        return name
    }

    static func load(_ name: String) -> UIImage? {
        guard let dir = directory else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent(name).path)
    }
}
