//
//  ServerListView.swift
//  BP Player for iOS
//
//  登录 / 服务器管理。对应原版 ServersPage.java 的裁剪版：
//  多服务器列表、添加、切换、删除。
//

import SwiftUI

struct ServerListView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showAdd = false
    @State private var editingServer: SavedServer?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header

                    if store.servers.isEmpty {
                        emptyState
                    } else {
                        serverCards
                    }

                    addButton
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 28)
            }
            .background(store.theme.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    LumenSwitch(isDay: $store.isDay)
                        .frame(width: 74)
                }
            }
            .sheet(isPresented: $showAdd) {
                AddServerView()
                    .environmentObject(store)
            }
            .sheet(item: $editingServer) { server in
                AddServerView(existing: server)
                    .environmentObject(store)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(store.theme.accent.opacity(0.14)).frame(width: 76, height: 76).blur(radius: 8)
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(store.theme.accent)
            }
            Text("BP PLAYER").font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(store.theme.primary)
            Text("连接你的 Emby 服务器")
                .font(.system(size: 13))
                .foregroundStyle(store.theme.secondary)
        }
        .padding(.top, 12)
    }

    private var emptyState: some View {
        GlassCard {
            VStack(spacing: 10) {
                Image(systemName: "server.rack")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(store.theme.secondary)
                Text("还没有服务器")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(store.theme.primary)
                Text("添加一个 Emby 地址，例如 192.168.1.10:8096")
                    .font(.system(size: 12))
                    .foregroundStyle(store.theme.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
        }
    }

    private var serverCards: some View {
        VStack(spacing: 12) {
            ForEach(store.servers) { server in
                Button {
                    store.selectServer(server.id)
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().fill(store.theme.accent.opacity(0.16)).frame(width: 42, height: 42)
                            Text(String(server.name.prefix(1)))
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(store.theme.accent)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(server.name)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(store.theme.primary)
                            Text("\(server.user?.displayName ?? "-") · \(server.displayHost)")
                                .font(.system(size: 11))
                                .foregroundStyle(store.theme.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if store.activeServerId == server.id {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(store.theme.accent)
                        } else {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(store.theme.secondary)
                        }
                    }
                }
                .buttonStyle(PressableButtonStyle())
                .contextMenu {
                    Button("编辑") { editingServer = server }
                    Button("删除", role: .destructive) { store.removeServer(server.id) }
                }
            }
        }
    }

    private var addButton: some View {
        Button {
            showAdd = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill")
                Text("添加服务器").font(.system(size: 15, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(store.theme.accent.opacity(0.16))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(store.theme.accent.opacity(0.4), lineWidth: 0.8))
            )
            .foregroundStyle(store.theme.accent)
        }
        .buttonStyle(PressableButtonStyle())
    }
}

// MARK: - 添加服务器

struct AddServerView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    var existing: SavedServer? = nil

    @State private var host = ""
    @State private var username = ""
    @State private var password = ""
    @State private var alias = ""
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("服务器") {
                    TextField("192.168.1.10:8096", text: $host)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                    TextField("备注名（可选）", text: $alias)
                }
                Section("账号") {
                    TextField("用户名", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("密码", text: $password)
                }
                if let errorText {
                    Section {
                        Text(errorText).font(.system(size: 12)).foregroundStyle(.red)
                    }
                }
                Section {
                    Text("协议默认 http。HTTPS 服务器请写完整地址。")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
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
                    .disabled(busy || host.isEmpty || username.isEmpty)
                }
            }
            .overlay {
                if busy {
                    ProgressView("连接中…")
                        .padding(24)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .onAppear {
                if let e = existing {
                    host = e.host
                    username = e.user?.displayName ?? ""
                    alias = e.name
                }
            }
        }
    }

    private func submit() async {
        busy = true
        errorText = nil
        do {
            _ = try await store.addServer(host: host,
                                          username: username,
                                          password: password,
                                          alias: alias.isEmpty ? nil : alias)
            dismiss()
        } catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        busy = false
    }
}
