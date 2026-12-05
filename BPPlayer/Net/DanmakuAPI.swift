//
//  DanmakuAPI.swift
//  BP Player for iOS
//
//  dandanplay 弹幕接口。对应 Android: DanmakuApi.java (529 行)
//
//  原版对服务器返回值做了严格校验（长度上限、控制字符、代理对、模式白名单、
//  颜色范围、时间范围、Bounded heap 取最早 N 条）。这里全部保留。
//

import Foundation
import CryptoKit

// MARK: - 数据结构

public struct DanmakuEpisode: Identifiable, Hashable, Sendable {
    public let id: Int64
    public let animeTitle: String
    public let episodeTitle: String
    public let episodeNumber: Int

    public var displayTitle: String {
        animeTitle.isEmpty ? episodeTitle : "\(animeTitle) · \(episodeTitle)"
    }
}

public struct DanmakuComment: Identifiable, Hashable, Sendable {
    public enum Mode: Int, Sendable {
        case scroll = 1      // 滚动
        case bottom = 4      // 底部
        case top = 5         // 顶部
    }

    public let id = UUID()
    public let timeMs: Int64
    public let mode: Mode
    public let color: Int          // 0xRRGGBB
    public let text: String

    public func hash(into hasher: inout Hasher) {
        hasher.combine(timeMs); hasher.combine(mode.rawValue)
        hasher.combine(color); hasher.combine(text)
    }
}

public struct DanmakuSearchResult: Sendable {
    public let episodes: [DanmakuEpisode]
    /// 服务器还有更多结果没取
    public let truncated: Bool
}

// MARK: - 错误

public enum DanmakuError: LocalizedError {
    case http(Int, String)
    case structure(String)
    case identityRequired
    case badURL(String)
    case tooLarge

    public var errorDescription: String? {
        switch self {
        case let .http(code, msg): return "弹幕接口 HTTP \(code)：\(msg)"
        case let .structure(msg): return "弹幕响应结构异常：\(msg)"
        case .identityRequired: return "官方弹幕 API 需要 AppId/AppSecret，请在设置中配置或改用自建服务"
        case let .badURL(msg): return "弹幕地址非法：\(msg)"
        case .tooLarge: return "弹幕响应过大"
        }
    }
}

// MARK: - 凭据

public struct DanmakuCredentials: Codable, Sendable {
    public var appId: String
    public var appSecret: String

    public init(appId: String, appSecret: String) {
        self.appId = appId
        self.appSecret = appSecret
    }
}

// MARK: - 客户端

public final class DanmakuAPI {

    public static let defaultBase = "https://api.dandanplay.net"
    public static let maxComments = 20_000
    public static let maxTextLength = 300
    public static let maxEpisodes = 1_500
    public static let maxTimeMs: Int64 = 24 * 60 * 60 * 1000
    public static let maxResponseBytes = 8 * 1024 * 1024

    private let baseURL: URL
    private let credentials: DanmakuCredentials?
    private let session: URLSession

    public init(base: String = DanmakuAPI.defaultBase,
                credentials: DanmakuCredentials? = nil) throws {
        guard let normalized = try? Self.normalizeBase(base), let url = URL(string: normalized) else {
            throw DanmakuError.badURL(base)
        }
        self.baseURL = url
        self.credentials = credentials
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 45
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg)
    }

    private var isOfficial: Bool {
        baseURL.host?.lowercased().contains("dandanplay") ?? false
    }

    // MARK: - 地址规范化

    public static func normalizeBase(_ input: String) throws -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { throw DanmakuError.badURL(input) }
        if !s.lowercased().hasPrefix("http://"), !s.lowercased().hasPrefix("https://") {
            s = "https://" + s
        }
        while s.hasSuffix("/") { s.removeLast() }
        guard let comps = URLComponents(string: s), let host = comps.host, !host.isEmpty else {
            throw DanmakuError.badURL(input)
        }
        return s
    }

    // MARK: - 请求

    private func request(_ path: String) async throws -> Data {
        guard var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw DanmakuError.badURL(path)
        }
        var base = comps.path
        while base.hasSuffix("/") { base.removeLast() }
        comps.path = base + path
        guard let url = comps.url else { throw DanmakuError.badURL(path) }

        if isOfficial {
            guard url.scheme?.lowercased() == "https" else {
                throw DanmakuError.http(0, "官方弹幕 API 必须走 HTTPS")
            }
            if credentials == nil { throw DanmakuError.identityRequired }
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("BaiPiaoPlayer", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        // 只在同源且 HTTPS 时附带身份签名，避免泄露到第三方
        if let creds = credentials,
           isOfficial || url.scheme?.lowercased() == "https" {
            let ts = Int64(Date().timeIntervalSince1970)
            req.setValue(creds.appId, forHTTPHeaderField: "X-AppId")
            req.setValue(String(ts), forHTTPHeaderField: "X-Timestamp")
            req.setValue(Self.signature(appId: creds.appId, timestamp: ts,
                                        path: url.path, secret: creds.appSecret),
                         forHTTPHeaderField: "X-Signature")
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw DanmakuError.http(0, "无 HTTP 响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw DanmakuError.http(http.statusCode, body)
        }
        guard data.count <= Self.maxResponseBytes else { throw DanmakuError.tooLarge }
        return data
    }

    /// SHA-256(appId + timestamp + path + appSecret) → Base64
    /// 必须自己拼 Base64，因为原版就是在字节层面做的（含补位语义）。
    public static func signature(appId: String, timestamp: Int64, path: String, secret: String) -> String {
        let raw = appId + String(timestamp) + path + secret
        let digest = SHA256.hash(data: Data(raw.utf8))
        return Data(digest).base64EncodedString()
    }

    // MARK: - 搜索番剧

    public func search(_ keyword: String) async throws -> DanmakuSearchResult {
        let clean = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 100 else {
            throw DanmakuError.structure("关键词为空或过长")
        }
        guard let encoded = clean.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed) else {
            throw DanmakuError.badURL(clean)
        }
        let data = try await request("/api/v2/search/episodes?anime=\(encoded)")
        return try Self.parseSearch(data)
    }

    public static func parseSearch(_ data: Data) throws -> DanmakuSearchResult {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DanmakuError.structure("根节点不是对象")
        }
        try checkSuccess(root)
        guard let animes = root["animes"] as? [[String: Any]] else {
            throw DanmakuError.structure("animes 字段缺失")
        }

        var seen = Set<Int64>()
        var result: [DanmakuEpisode] = []
        var truncated = (root["hasMore"] as? Bool) ?? false
        var inspected = 0

        outer: for anime in animes {
            let animeTitle = safeTitle(anime["animeTitle"])
            guard !animeTitle.isEmpty,
                  let episodes = anime["episodes"] as? [[String: Any]] else { continue }

            for ep in episodes {
                inspected += 1
                if inspected > 10_000 || result.count >= Self.maxEpisodes {
                    truncated = true
                    break outer
                }
                guard let id = (ep["episodeId"] as? NSNumber)?.int64Value, id > 0 else { continue }
                let epTitle = safeTitle(ep["episodeTitle"])
                guard !epTitle.isEmpty, seen.insert(id).inserted else { continue }

                result.append(DanmakuEpisode(id: id, animeTitle: animeTitle,
                                             episodeTitle: epTitle,
                                             episodeNumber: episodeNumber(epTitle)))
            }
        }
        return DanmakuSearchResult(episodes: result, truncated: truncated)
    }

    // MARK: - 拉取弹幕

    public func comments(episodeId: Int64) async throws -> [DanmakuComment] {
        let data = try await request("/api/v2/comment/\(episodeId)?withRelated=true&chConvert=0")
        return try Self.parseComments(data)
    }

    public static func parseComments(_ data: Data) throws -> [DanmakuComment] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DanmakuError.structure("根节点不是对象")
        }
        try checkSuccess(root)
        guard let array = root["comments"] as? [[String: Any]] else {
            throw DanmakuError.structure("comments 字段缺失")
        }

        // 按 (时间, 模式, 颜色, 文本) 排序，与 Android 版 Comparator 一致
        func ordered(_ a: DanmakuComment, _ b: DanmakuComment) -> Bool {
            if a.timeMs != b.timeMs { return a.timeMs < b.timeMs }
            if a.mode.rawValue != b.mode.rawValue { return a.mode.rawValue < b.mode.rawValue }
            if a.color != b.color { return a.color < b.color }
            return a.text < b.text
        }

        var collected: [DanmakuComment] = []
        collected.reserveCapacity(min(array.count, Self.maxComments))

        for item in array.prefix(100_000) {
            guard let packed = item["p"] as? String,
                  let message = item["m"] as? String else { continue }
            guard packed.count <= 256,
                  message.count <= Self.maxTextLength,
                  !message.trimmingCharacters(in: .whitespaces).isEmpty,
                  !invalidText(message) else { continue }

            let parts = packed.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count == 4 else { continue }
            let userId = parts[3].trimmingCharacters(in: .whitespaces)
            guard !userId.isEmpty, userId.count <= 128 else { continue }

            let secondsText = parts[0].trimmingCharacters(in: .whitespaces)
            guard secondsText.count <= 16,
                  secondsText.range(of: #"^[0-9]{1,6}(?:\.[0-9]{1,6})?$"#, options: .regularExpression) != nil,
                  let seconds = Double(secondsText),
                  seconds.isFinite, seconds >= 0,
                  seconds <= Double(Self.maxTimeMs) / 1000.0 else { continue }

            let modeText = parts[1].trimmingCharacters(in: .whitespaces)
            let colorText = parts[2].trimmingCharacters(in: .whitespaces)
            guard modeText.range(of: #"^[0-9]{1,5}$"#, options: .regularExpression) != nil,
                  colorText.range(of: #"^[0-9]{1,8}$"#, options: .regularExpression) != nil,
                  let modeValue = Int(modeText),
                  let colorValue = Int64(colorText),
                  let mode = DanmakuComment.Mode(rawValue: modeValue),
                  colorValue <= 0xFFFFFF else { continue }

            let comment = DanmakuComment(timeMs: Int64((seconds * 1000).rounded()),
                                         mode: mode, color: Int(colorValue), text: message)
            collected.append(comment)
        }

        // 只保留最早的 maxComments 条（服务器可能乱序）
        if collected.count > Self.maxComments {
            collected.sort(by: ordered)
            collected = Array(collected.prefix(Self.maxComments))
        }
        return collected.sorted(by: ordered)
    }

    // MARK: - 集数提取

    /// 从 "第3话" / "EP03" / "S01E03" / "3." 之类的标题里抓集数
    public static func episodeNumber(_ title: String) -> Int {
        var clean = title.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return 0 }

        // 去掉【字幕组】前缀
        clean = clean.replacingOccurrences(of: #"^[【\[][^】\]]*[】\]]\s*"#,
                                           with: "", options: .regularExpression)
        clean = clean.trimmingCharacters(in: .whitespaces)

        // "1.5" 这种是 SP/OVA，不算正片集数
        if clean.range(of: #"^(?:(?:EP(?:ISODE)?|E)\s*)?[0-9]+\.[0-9].*"#,
                       options: [.regularExpression, .caseInsensitive]) != nil {
            return 0
        }

        let pattern = #"^(?:第[0-9]{1,2}季\s*)?(?:(?:第|SEASON\s*[0-9]{1,2}\s*[-_·]?)\s*([0-9]{1,5})\s*[话話集回]|(?:EP(?:ISODE)?|E)\s*([0-9]{1,5})\b|([0-9]{1,5})(?:\s*[:：.、]|\s+|$))"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return 0
        }
        let ns = clean as NSString
        guard let match = regex.firstMatch(in: clean, range: NSRange(location: 0, length: ns.length)) else {
            return 0
        }
        for i in 1...3 {
            let r = match.range(at: i)
            guard r.location != NSNotFound, let value = Int(ns.substring(with: r)), value > 0 else { continue }
            return value
        }
        return 0
    }

    // MARK: - 校验辅助

    private static func checkSuccess(_ root: [String: Any]) throws {
        guard let code = (root["errorCode"] as? NSNumber)?.intValue else {
            throw DanmakuError.structure("errorCode 缺失")
        }
        guard code == 0 else {
            let msg = root["errorMessage"] as? String ?? "未知错误"
            throw DanmakuError.http(code, msg)
        }
    }

    private static func safeTitle(_ value: Any?) -> String {
        guard let s = value as? String else { return "" }
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.count > 512 || invalidText(t) ? "" : t
    }

    /// 拒绝控制字符和孤立代理对（防止渲染崩溃 / 注入）
    static func invalidText(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v < 32, v != 10, v != 13, v != 9 { return true }   // 控制字符
            if v == 127 { return true }
            if (0xD800...0xDFFF).contains(v) { return true }       // 代理区
        }
        return false
    }
}

// MARK: - 弹幕源管理（对应 DanmakuSources.java）

public struct DanmakuSource: Identifiable, Codable, Hashable, Sendable {
    public enum State: String, Codable, Sendable {
        case ok = "OK"
        case down = "DOWN"
        case unknown = "UNKNOWN"
    }

    public var id: String
    public var name: String
    public var baseURL: String
    public var appId: String?
    public var appSecret: String?
    public var state: State
    public var enabled: Bool

    public init(name: String, baseURL: String,
                appId: String? = nil, appSecret: String? = nil) {
        self.id = baseURL
        self.name = name
        self.baseURL = baseURL
        self.appId = appId
        self.appSecret = appSecret
        self.state = .unknown
        self.enabled = true
    }

    public var credentials: DanmakuCredentials? {
        guard let appId, let appSecret, !appId.isEmpty, !appSecret.isEmpty else { return nil }
        return DanmakuCredentials(appId: appId, appSecret: appSecret)
    }
}

@MainActor
public final class DanmakuSources: ObservableObject {
    @Published public private(set) var sources: [DanmakuSource] = []
    @Published public var activeId: String?

    private let defaults: UserDefaults
    private static let storageKey = "bp.danmaku.sources"
    private static let activeKey = "bp.danmaku.active"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    public var active: DanmakuSource? {
        if let activeId, let s = sources.first(where: { $0.id == activeId && $0.enabled }) {
            return s
        }
        return sources.first(where: { $0.enabled })
    }

    public func add(_ source: DanmakuSource) {
        if let idx = sources.firstIndex(where: { $0.id == source.id }) {
            sources[idx] = source
        } else {
            sources.append(source)
        }
        if activeId == nil { activeId = source.id }
        persist()
    }

    public func remove(_ id: String) {
        sources.removeAll { $0.id == id }
        if activeId == id { activeId = sources.first?.id }
        persist()
    }

    public func setEnabled(_ id: String, _ enabled: Bool) {
        guard let idx = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[idx].enabled = enabled
        persist()
    }

    public func setActive(_ id: String?) {
        activeId = id
        defaults.set(id, forKey: Self.activeKey)
    }

    /// 探测所有源，更新 state
    public func probeAll() async {
        for i in sources.indices {
            let src = sources[i]
            do {
                let api = try DanmakuAPI(base: src.baseURL, credentials: src.credentials)
                _ = try await api.search("test")
                sources[i].state = .ok
            } catch DanmakuError.identityRequired {
                // 需要凭据说明服务在线
                sources[i].state = .ok
            } catch {
                sources[i].state = .down
            }
        }
        persist()
    }

    private func load() {
        guard let data = defaults.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([DanmakuSource].self, from: data) else {
            sources = [DanmakuSource(name: "dandanplay", baseURL: DanmakuAPI.defaultBase)]
            activeId = sources.first?.id
            persist()
            return
        }
        sources = decoded
        activeId = defaults.string(forKey: Self.activeKey)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(sources) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
