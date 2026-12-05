//
//  ServerStore.swift
//  BP Player for iOS
//
//  服务器管理：多服务器、多线路故障切换、秘密基地、聚合搜索。
//  从 AppStore 里拆出来，避免单个文件膨胀。
//

import Foundation
import SwiftUI
import Combine

@MainActor
public final class ServerStore: ObservableObject {

    // MARK: 存储 key
    private enum Key {
        static let servers = "bp.servers.v2"
        static let active = "bp.activeServer.v2"
        static let probeResults = "bp.lineProbe"
    }

    @Published public private(set) var servers: [EmbyServer] = []
    @Published public private(set) var activeId: String?
    @Published public private(set) var probeRunning = false

    public let vault: Vault
    private let defaults: UserDefaults

    /// 每个服务器一份 client 缓存，避免反复建 URLSession
    private var clients: [String: EmbyClient] = [:]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.vault = Vault(defaults: defaults)
        load()
    }

    // MARK: - 可见服务器

    /// 正常列表能看到（秘密基地里的只有在解锁或已 reveal 时可见）
    public var visibleServers: [EmbyServer] {
        servers.filter { s in
            if !s.isVault { return true }
            return vault.isUnlocked || vault.isRevealed(s.id)
        }
    }

    public var vaultServers: [EmbyServer] {
        servers.filter { $0.isVault }
    }

    public var active: EmbyServer? {
        guard let activeId else { return visibleServers.first }
        return servers.first { $0.id == activeId } ?? visibleServers.first
    }

    public var userId: String? { active?.user?.id }
    public var currentUser: EmbyUser? { active?.user }
    public var isLoggedIn: Bool { active != nil }

    // MARK: - 客户端

    public func client(for server: EmbyServer) -> EmbyClient? {
        let key = "\(server.id)|\(server.activeLineIndex)|\(server.token)"
        if let cached = clients[key] { return cached }
        guard let line = server.activeLine,
              let url = line.address.url else { return nil }
        let fresh = EmbyClient(baseURL: url, token: server.token)
        clients[key] = fresh
        return fresh
    }

    /// 当前活动服务器的 client
    public var client: EmbyClient? {
        guard let s = active else { return nil }
        return client(for: s)
    }

    /// 按 id 取 client（聚合搜索要遍历所有服务器）
    public func client(forServerId id: String) -> EmbyClient? {
        guard let s = servers.first(where: { $0.id == id }) else { return nil }
        return client(for: s)
    }

    private func invalidateClients() {
        clients.removeAll()
    }

    // MARK: - 增删改

    /// 添加/更新服务器。多地址会自动变成备用线路。
    public func upsert(server newServer: EmbyServer) {
        if let idx = servers.firstIndex(where: { $0.id == newServer.id }) {
            // 合并线路：同一个地址不重复加
            var merged = newServer
            let existing = servers[idx].lines
            for line in existing where !merged.lines.contains(where: { $0.address == line.address }) {
                merged.lines.append(line)
            }
            servers[idx] = merged
        } else {
            servers.append(newServer)
        }
        invalidateClients()
        persist()
    }

    /// 登录并添加。host 可以是多行，每行一条线路。
    public func addServer(hosts: [String], username: String, password: String,
                          alias: String? = nil, isVault: Bool = false) async throws -> EmbyServer {
        guard let firstHost = hosts.first,
              let firstAddress = ServerAddress.parse(firstHost) else {
            throw EmbyError.badURL
        }

        let probe = EmbyClient(baseURL: firstAddress.url!)
        let info = try await probe.systemInfo()
        let auth = try await probe.authenticate(username: username, password: password)

        var lines: [ServerLine] = []
        for h in hosts {
            guard let a = ServerAddress.parse(h) else { continue }
            if !lines.contains(where: { $0.address == a }) {
                lines.append(ServerLine(address: a))
            }
        }

        let serverId = auth.serverId ?? info.id ?? UUID().uuidString
        var server = EmbyServer(id: serverId,
                                name: alias ?? info.serverName ?? firstAddress.displayHost,
                                line: lines.first ?? ServerLine(address: firstAddress),
                                user: auth.user,
                                token: auth.accessToken,
                                deviceId: DeviceIdentity.current.deviceId,
                                isVault: isVault)
        if lines.count > 1 {
            server.lines = lines
            server.activeLineIndex = 0
        }

        // 服务端返回的线路优先：如果地址和输入的健在不同端口，可能是备用
        upsert(server: server)
        if !isVault { activeId = server.id }
        persist()
        return server
    }

    public func remove(_ id: String) {
        servers.removeAll { $0.id == id }
        if activeId == id { activeId = visibleServers.first?.id }
        invalidateClients()
        persist()
    }

    public func select(_ id: String) {
        guard servers.contains(where: { $0.id == id }) else { return }
        activeId = id
        if let idx = servers.firstIndex(where: { $0.id == id }) {
            servers[idx].lastUsed = Date()
        }
        persist()
    }

    public func rename(_ id: String, name: String, note: String) {
        guard let idx = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[idx].name = name
        servers[idx].note = note
        persist()
    }

    public func setIcon(_ id: String, iconName: String?) {
        guard let idx = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[idx].iconName = iconName
        persist()
    }

    public func setIncludeInSearch(_ id: String, include: Bool) {
        guard let idx = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[idx].includeInSearch = include
        persist()
    }

    /// 移到秘密基地 / 移出秘密基地
    public func moveToVault(_ id: String, vault: Bool) {
        guard let idx = servers.firstIndex(where: { $0.id == id }) else { return }
        servers[idx].isVault = vault
        if vault, activeId == id { activeId = visibleServers.first?.id }
        persist()
    }

    // MARK: - 线路切换与探测

    /// 手动切到某条线路
    public func selectLine(serverId: String, lineIndex: Int) {
        guard let idx = servers.firstIndex(where: { $0.id == serverId }),
              servers[idx].lines.indices.contains(lineIndex) else { return }
        servers[idx].activeLineIndex = lineIndex
        invalidateClients()
        persist()
    }

    /// 当前线路失败了，自动换下一条
    @discardableResult
    public func failover(serverId: String) -> Bool {
        guard let idx = servers.firstIndex(where: { $0.id == serverId }) else { return false }
        var s = servers[idx]
        s.lines[s.activeLineIndex].healthy = false
        guard s.failover() else { return false }
        servers[idx] = s
        invalidateClients()
        persist()
        return true
    }

    /// 并发探测所有线路的可用性
    public func probeAllLines() async {
        guard !probeRunning else { return }
        probeRunning = true
        defer { probeRunning = false }

        for sIdx in servers.indices {
            let server = servers[sIdx]
            for lIdx in server.lines.indices {
                let line = server.lines[lIdx]
                guard let url = line.address.url else { continue }
                let probe = EmbyClient(baseURL: url)
                let start = Date()
                var ok = false
                do {
                    _ = try await probe.systemInfo()
                    ok = true
                } catch {
                    ok = false
                }
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                if servers.indices.contains(sIdx), servers[sIdx].lines.indices.contains(lIdx) {
                    servers[sIdx].lines[lIdx].healthy = ok
                    servers[sIdx].lines[lIdx].lastChecked = Date()
                    servers[sIdx].lines[lIdx].latencyMs = ok ? ms : nil
                }
            }
        }
        invalidateClients()
        persist()
    }

    // MARK: - 聚合搜索

    /// 并行搜所有服务器（秘密基地的跳过）
    public func aggregateSearch(_ term: String) async -> [(server: EmbyServer, items: [EmbyItem])] {
        let targets = servers.filter { s in
            guard s.includeInSearch else { return false }
            if s.isVault && !vault.isUnlocked && !vault.isRevealed(s.id) { return false }
            return true
        }
        guard !targets.isEmpty, !term.isEmpty else { return [] }

        return await withTaskGroup(of: (EmbyServer, [EmbyItem]).self) { group in
            for server in targets {
                group.addTask { [server] in
                    guard let uid = server.user?.id,
                          let c = await MainActor.run(body: { self.client(for: server) }) else {
                        return (server, [])
                    }
                    let items = (try? await c.search(term: term, userId: uid, limit: 30)) ?? []
                    return (server, items)
                }
            }
            var out: [(EmbyServer, [EmbyItem])] = []
            for await result in group {
                if !result.1.isEmpty { out.append(result) }
            }
            return out.sorted { $0.0.lastUsed > $1.0.lastUsed }
        }
    }

    // MARK: - 持久化

    private func persist() {
        if let data = try? JSONEncoder().encode(servers) {
            defaults.set(data, forKey: Key.servers)
        }
        defaults.set(activeId, forKey: Key.active)
    }

    private func load() {
        guard let data = defaults.data(forKey: Key.servers),
              let decoded = try? JSONDecoder().decode([EmbyServer].self, from: data) else {
            return
        }
        servers = decoded
        activeId = defaults.string(forKey: Key.active)
    }

    /// 导入备份时替换全部
    public func replaceAll(with newServers: [EmbyServer], keepVault: Bool = true) {
        if keepVault {
            let vaulted = servers.filter { $0.isVault }
            servers = newServers.map { s in
                var copy = s
                copy.isVault = copy.isVault || false
                return copy
            } + vaulted
        } else {
            servers = newServers
        }
        invalidateClients()
        persist()
    }

    public func signOut() {
        servers.removeAll()
        activeId = nil
        invalidateClients()
        persist()
    }
}
