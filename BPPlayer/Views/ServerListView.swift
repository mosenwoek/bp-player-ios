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
            LucideGlyph(.lock, size: 34, color: store.theme.accent)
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
            LucideGlyph(.unlock, size: 30, color: store.theme.accent)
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
