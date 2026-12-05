//
//  ServerModel.swift
//  BP Player for iOS
//
//  服务器 / 多线路 / 秘密基地 / 地址解析。
//  对应 Android: Server.java, ServerAddress.java, ServerLineAddress.java, Vault.java, ServerConnections.java
//

import Foundation
import CryptoKit

// MARK: - 服务器地址解析（对应 ServerAddress.java）

public struct ServerAddress: Codable, Hashable, Identifiable, Sendable {
    public var scheme: String
    public var host: String
    public var port: Int?
    public var basePath: String

    public var id: String { absoluteString }

    public init(scheme: String = "http", host: String, port: Int? = nil, basePath: String = "") {
        self.scheme = scheme
        self.host = host
        self.port = port
        self.basePath = basePath
    }

    /// 从用户输入解析：`192.168.1.10:8096`、`https://emby.example.com/emby`、
    /// `[::1]:8096` 都要能认。
    public static func parse(_ raw: String) -> ServerAddress? {
        var input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return nil }

        // 没有 scheme 就补 http
        if !input.lowercased().hasPrefix("http://"), !input.lowercased().hasPrefix("https://") {
            input = "http://" + input
        }
        guard let comps = URLComponents(string: input),
              let host = comps.host, !host.isEmpty else { return nil }

        var path = comps.path
        while path.hasSuffix("/") { path.removeLast() }

        return ServerAddress(scheme: comps.scheme ?? "http",
                             host: host,
                             port: comps.port,
                             basePath: path)
    }

    public var absoluteString: String {
        var s = "\(scheme)://\(host)"
        if let port { s += ":\(port)" }
        s += basePath
        return s
    }

    public var displayHost: String {
        var s = host
        if let port { s += ":\(port)" }
        if !basePath.isEmpty { s += basePath }
        return s
    }

    public var url: URL? { URL(string: absoluteString) }
}

// MARK: - 线路（对应 Server.java 的 Line）

public struct ServerLine: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var address: ServerAddress
    public var label: String
    /// 上次探测结果
    public var healthy: Bool
    public var lastChecked: Date?
    public var latencyMs: Int?

    public init(address: ServerAddress, label: String = "", healthy: Bool = true) {
        self.id = address.absoluteString
        self.address = address
        self.label = label.isEmpty ? address.displayHost : label
        self.healthy = healthy
    }

    public var displayLabel: String { label }
}

// MARK: - 服务器（对应 Server.java）

public struct EmbyServer: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var lines: [ServerLine]
    public var activeLineIndex: Int

    public var user: EmbyUser?
    public var token: String
    public var deviceId: String

    /// 秘密基地里的服务器：正常列表不显示，聚合搜索也跳过
    public var isVault: Bool
    /// 备注
    public var note: String
    /// 自定义图标（本地文件相对路径）
    public var iconName: String?

    public var lastUsed: Date
    /// 是否参与聚合搜索
    public var includeInSearch: Bool

    public init(id: String, name: String, line: ServerLine, user: EmbyUser?,
                token: String, deviceId: String, isVault: Bool = false,
                note: String = "", iconName: String? = nil) {
        self.id = id
        self.name = name
        self.lines = [line]
        self.activeLineIndex = 0
        self.user = user
        self.token = token
        self.deviceId = deviceId
        self.isVault = isVault
        self.note = note
        self.iconName = iconName
        self.lastUsed = Date()
        self.includeInSearch = true
    }

    public var activeLine: ServerLine? {
        guard lines.indices.contains(activeLineIndex) else { return lines.first }
        return lines[activeLineIndex]
    }

    public var address: ServerAddress? { activeLine?.address }
    public var displayHost: String { activeLine?.address.displayHost ?? "" }
    public var displayName: String { name.isEmpty ? displayHost : name }

    /// 切到下一条可用线路，返回是否成功
    public mutating func failover() -> Bool {
        guard lines.count > 1 else { return false }
        let start = activeLineIndex
        for offset in 1...lines.count {
            let idx = (start + offset) % lines.count
            if lines[idx].healthy {
                activeLineIndex = idx
                return true
            }
        }
        // 全部不健康也换一条，至少换个尝试
        activeLineIndex = (start + 1) % lines.count
        return true
    }
}

// MARK: - 秘密基地（对应 Vault.java）

/// 密码保护的第二服务器列表。
/// Android 版用 salted SHA-256；iOS 这边用 PBKDF2 加一点迭代，比原版强，
/// 但同样明确：这是"挡住随手翻看的人"，不是加密存储。
public final class Vault {
    private static let prefsKeyHash = "bp.vault.hash"
    private static let prefsKeySalt = "bp.vault.salt"
    private static let prefsKeyIter = "bp.vault.iter"

    /// 进程内解锁状态；离开秘密基地页面时清除
    private static var _unlocked = false
    private static var _revealed: String?

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var hasPassword: Bool {
        !(defaults.string(forKey: Self.prefsKeyHash) ?? "").isEmpty
    }

    public func setPassword(_ password: String) {
        let salt = Self.randomSalt()
        let iterations = 120_000
        defaults.set(salt, forKey: Self.prefsKeySalt)
        defaults.set(iterations, forKey: Self.prefsKeyIter)
        defaults.set(Self.hash(password, salt: salt, iterations: iterations), forKey: Self.prefsKeyHash)
    }

    public func check(_ password: String) -> Bool {
        let salt = defaults.string(forKey: Self.prefsKeySalt) ?? ""
        let stored = defaults.string(forKey: Self.prefsKeyHash) ?? ""
        guard !stored.isEmpty else { return false }
        let iterations = defaults.integer(forKey: Self.prefsKeyIter)
        return stored == Self.hash(password, salt: salt, iterations: max(1, iterations))
    }

    public func clearPassword() {
        defaults.removeObject(forKey: Self.prefsKeyHash)
        defaults.removeObject(forKey: Self.prefsKeySalt)
        defaults.removeObject(forKey: Self.prefsKeyIter)
    }

    public var isUnlocked: Bool { Self._unlocked }
    public func unlock() { Self._unlocked = true }
    public func lock() { Self._unlocked = false; Self._revealed = nil }

    /// 从秘密基地页面打开的那台服务器，进程存活期间当作普通服务器对待
    public func reveal(_ serverId: String) { Self._revealed = serverId }
    public func isRevealed(_ serverId: String) -> Bool { Self._revealed == serverId }
    public func hideRevealed() { Self._revealed = nil }

    // MARK: 哈希

    private static func randomSalt() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// PBKDF2-HMAC-SHA256
    private static func hash(_ password: String, salt: String, iterations: Int) -> String {
        guard let pw = password.data(using: .utf8),
              let saltData = salt.data(using: .utf8) else { return "" }

        let key = SymmetricKey(data: pw)
        var derived = Data()
        var block: UInt32 = 1

        while derived.count < 32 {
            var msg = saltData
            withUnsafeBytes(of: block.bigEndian) { msg.append(contentsOf: $0) }
            var u = Data(HMAC<SHA256>.authenticationCode(for: msg, using: key))
            var t = u
            for _ in 1..<iterations {
                u = Data(HMAC<SHA256>.authenticationCode(for: u, using: key))
                for i in 0..<t.count { t[i] ^= u[i] }
            }
            derived.append(t)
            block += 1
        }
        return derived.prefix(32).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - 服务器地址剪贴板识别（对应 ServerClip.java）

public enum ServerClip {
    public struct Parsed {
        public var lines: [ServerAddress]
        public var username: String?
        public var password: String?
    }

    /// 从任意文本里捞出服务器地址 + 账号密码。
    /// 支持 `emby://user:pass@host:port`、`http://host:8096`、
    /// 以及多行粘贴（每行一个备用线路）。
    public static func parse(_ text: String) -> Parsed? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }

        var username: String?
        var password: String?
        var addresses: [ServerAddress] = []

        // emby:// 或 embypocket:// 形式，带 user:pass@
        if let range = raw.range(of: "://"),
           ["emby", "embypocket", "bp-player"].contains(raw[..<range.lowerBound].lowercased()) {
            let rest = String(raw[range.upperBound...])
            var hostPart = rest
            if let at = rest.lastIndex(of: "@") {
                let creds = String(rest[..<at])
                hostPart = String(rest[rest.index(after: at)...])
                let bits = creds.split(separator: ":", maxSplits: 1)
                username = bits.first.map(String.init)
                password = bits.count > 1 ? String(bits[1]) : nil
            }
            if let a = ServerAddress.parse(hostPart) { addresses.append(a) }
        }

        // 普通 URL / host:port
        if addresses.isEmpty {
            let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
            let ns = raw as NSString
            let range = NSRange(location: 0, length: ns.length)
            detector?.enumerateMatches(in: raw, range: range) { match, _, _ in
                guard let url = match?.url, let host = url.host else { return }
                let a = ServerAddress(scheme: url.scheme ?? "http",
                                      host: host,
                                      port: url.port,
                                      basePath: url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
                if !addresses.contains(where: { $0.absoluteString == a.absoluteString }) {
                    addresses.append(a)
                }
            }
        }

        // host:port 裸文本
        if addresses.isEmpty {
            for line in raw.split(whereSeparator: \.isNewline) {
                let token = line.trimmingCharacters(in: .whitespaces)
                if let a = ServerAddress.parse(token) { addresses.append(a) }
            }
        }

        // `user / pass` 两行
        if username == nil {
            let lines = raw.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            let candidates = lines.filter { !$0.isEmpty && ServerAddress.parse($0) == nil && !$0.contains("/") }
            if candidates.count >= 2 {
                username = candidates[0]
                password = candidates[1]
            }
        }

        guard !addresses.isEmpty || (username != nil && password != nil) else { return nil }
        return Parsed(lines: addresses, username: username, password: password)
    }
}
