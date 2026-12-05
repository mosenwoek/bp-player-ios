//
//  Trakt.swift
//  BP Player for iOS
//
//  Trakt 同步。对应 Android: TraktSync.java (426) + TraktStore.java + TraktModels.java
//
//  OAuth device code 流程 + scrobble（start/pause/stop）+ 收藏/已看同步。
//  token 存 Keychain，不用 UserDefaults。
//

import Foundation
import CryptoKit

// MARK: - 数据模型

public struct TraktItem: Codable, Hashable, Sendable {
    public var key: String          // 本地唯一键，用于去重
    public var type: String         // movie / episode
    public var title: String
    public var showTitle: String
    public var year: Int
    public var season: Int
    public var episode: Int
    public var runtime: Int
    public var progress: Double
    public var firstAired: String
    public var overview: String
    public var posterUrl: String
    public var traktId: Int64
    public var tmdbId: Int64
    public var imdbId: String
    public var playbackId: Int64

    public init(key: String = UUID().uuidString, type: String = "movie",
                title: String = "", showTitle: String = "", year: Int = 0,
                season: Int = 0, episode: Int = 0, runtime: Int = 0,
                progress: Double = 0, firstAired: String = "", overview: String = "",
                posterUrl: String = "", traktId: Int64 = 0, tmdbId: Int64 = 0,
                imdbId: String = "", playbackId: Int64 = 0) {
        self.key = key; self.type = type; self.title = title; self.showTitle = showTitle
        self.year = year; self.season = season; self.episode = episode
        self.runtime = runtime; self.progress = progress
        self.firstAired = firstAired; self.overview = overview
        self.posterUrl = posterUrl; self.traktId = traktId
        self.tmdbId = tmdbId; self.imdbId = imdbId; self.playbackId = playbackId
    }
}

public struct TraktDeviceCode: Sendable {
    public let deviceCode: String
    public let userCode: String
    public let verificationUrl: String
    public let expiresIn: Int
    public let interval: Int
}

public struct TraktTokens: Codable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date
    public var username: String

    public var isExpired: Bool { Date() >= expiresAt.addingTimeInterval(-60) }
}

// MARK: - 错误

public enum TraktError: LocalizedError {
    case notConfigured
    case notAuthorized
    case http(Int, String)
    case pending          // device code 还没被用户确认
    case slowDown
    case expired

    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "未配置 Trakt Client ID"
        case .notAuthorized: return "未授权 Trakt，请先登录"
        case let .http(c, m): return "Trakt HTTP \(c)：\(m)"
        case .pending: return "等待你在浏览器中确认授权"
        case .slowDown: return "请求过于频繁，请稍等"
        case .expired: return "授权码已过期，请重新登录"
        }
    }
}

// MARK: - Keychain 简单封装

final class KeychainStore {
    static func save(_ value: String, for key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func read(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - 客户端

@MainActor
public final class TraktSync: ObservableObject {

    // MARK: 发布状态
    @Published public private(set) var username: String = ""
    @Published public private(set) var isAuthorized = false
    @Published public private(set) var errorText: String = ""
    @Published public private(set) var userCode: String = ""
    @Published public private(set) var verificationUrl: String = ""
    @Published public private(set) var syncing = false
    @Published public private(set) var lastSync: Date?

    // MARK: 配置
    private let apiBase = "https://api.trakt.tv"
    private let clientIdKey = "bp.trakt.clientId"
    private let tokensKey = "bp.trakt.tokens"

    private var clientId: String = ""
    private var tokens: TraktTokens?
    private let session: URLSession
    private let defaults: UserDefaults

    public static let shared = TraktSync()

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 45
        cfg.httpAdditionalHeaders = ["Accept": "application/json"]
        self.session = URLSession(configuration: cfg)

        clientId = defaults.string(forKey: clientIdKey) ?? ""
        if let stored = KeychainStore.read(tokensKey),
           let data = stored.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(TraktTokens.self, from: data) {
            tokens = decoded
            username = decoded.username
            isAuthorized = !decoded.accessToken.isEmpty
        }
    }

    public func configure(clientId: String) {
        self.clientId = clientId.trimmingCharacters(in: .whitespaces)
        defaults.set(self.clientId, forKey: clientIdKey)
    }

    public var hasClientId: Bool { !clientId.isEmpty }

    // MARK: - 请求基础

    private func request(_ path: String, method: String = "GET",
                         body: [String: Any]? = nil,
                         authorized: Bool = true) async throws -> Data {
        guard !clientId.isEmpty else { throw TraktError.notConfigured }
        guard var comps = URLComponents(string: apiBase + path) else {
            throw TraktError.http(0, "地址拼接失败")
        }
        _ = comps
        guard let url = comps.url else { throw TraktError.http(0, "地址非法") }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(clientId, forHTTPHeaderField: "trakt-api-key")

        if authorized {
            if let token = tokens?.accessToken, !tokens!.isExpired {
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            } else if tokens?.refreshToken != nil {
                try await refreshIfNeeded()
                if let token = tokens?.accessToken {
                    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                }
            } else {
                throw TraktError.notAuthorized
            }
        }

        if let body {
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw TraktError.http(0, "无响应")
        }
        switch http.statusCode {
        case 401: throw TraktError.notAuthorized
        case 429: throw TraktError.slowDown
        case 200..<300: return data
        default:
            let msg = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw TraktError.http(http.statusCode, msg)
        }
    }

    // MARK: - OAuth device code

    public func startDeviceAuth() async throws -> TraktDeviceCode {
        guard !clientId.isEmpty else { throw TraktError.notConfigured }
        let body: [String: Any] = ["client_id": clientId]
        var req = URLRequest(url: URL(string: apiBase + "/oauth/device/code")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw TraktError.http(0, "无响应") }
        guard http.statusCode == 200 else {
            throw TraktError.http(http.statusCode, String(data: data.prefix(200), encoding: .utf8) ?? "")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let deviceCode = json["device_code"] as? String,
              let userCode = json["user_code"] as? String,
              let verification = json["verification_url"] as? String else {
            throw TraktError.http(0, "设备码响应结构异常")
        }

        let code = TraktDeviceCode(deviceCode: deviceCode, userCode: userCode,
                                   verificationUrl: verification,
                                   expiresIn: json["expires_in"] as? Int ?? 600,
                                   interval: json["interval"] as? Int ?? 5)
        self.userCode = userCode
        self.verificationUrl = verification
        return code
    }

    /// 轮询直到用户确认或超时
    public func pollForToken(_ code: TraktDeviceCode) async throws -> TraktTokens {
        let body: [String: Any] = [
            "code": code.deviceCode,
            "client_id": clientId,
            "client_secret": "",        // Trakt device flow 不需要 secret
        ]
        var req = URLRequest(url: URL(string: apiBase + "/oauth/device/token")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        let deadline = Date().addingTimeInterval(TimeInterval(code.expiresIn))
        while Date() < deadline {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw TraktError.http(0, "无响应") }

            switch http.statusCode {
            case 200:
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let access = json["access_token"] as? String,
                      let refresh = json["refresh_token"] as? String else {
                    throw TraktError.http(200, "token 响应结构异常")
                }
                let expiresIn = json["expires_in"] as? Int ?? 7_776_000
                let t = TraktTokens(accessToken: access, refreshToken: refresh,
                                    expiresAt: Date().addingTimeInterval(TimeInterval(expiresIn)),
                                    username: self.username)
                store(t)
                isAuthorized = true
                // 拉一次用户名
                await fetchUsername()
                return t
            case 400:
                throw TraktError.pending
            case 404:
                throw TraktError.expired
            case 409:
                throw TraktError.expired
            case 418:
                throw TraktError.expired      // 用户拒绝
            case 429:
                // 慢下来，等更久
                try await Task.sleep(nanoseconds: UInt64(max(1, code.interval + 2)) * 1_000_000_000)
                continue
            default:
                let msg = String(data: data.prefix(200), encoding: .utf8) ?? ""
                throw TraktError.http(http.statusCode, msg)
            }
            // 等待间隔
            try await Task.sleep(nanoseconds: UInt64(max(1, code.interval)) * 1_000_000_000)
            throw TraktError.pending
        }
        throw TraktError.expired
    }

    private func refreshIfNeeded() async throws {
        guard let tokens, tokens.refreshToken.count > 0 else { throw TraktError.notAuthorized }
        let body: [String: Any] = [
            "refresh_token": tokens.refreshToken,
            "client_id": clientId,
            "grant_type": "refresh_token"
        ]
        var req = URLRequest(url: URL(string: apiBase + "/oauth/token")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw TraktError.notAuthorized
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String,
              let refresh = json["refresh_token"] as? String else {
            throw TraktError.notAuthorized
        }
        let expiresIn = json["expires_in"] as? Int ?? 7_776_000
        store(TraktTokens(accessToken: access, refreshToken: refresh,
                          expiresAt: Date().addingTimeInterval(TimeInterval(expiresIn)),
                          username: username))
    }

    private func fetchUsername() async {
        guard let data = try? await request("/users/me") else { return }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let name = json["username"] as? String {
            username = name
            if var t = tokens {
                t.username = name
                store(t)
            }
        }
    }

    private func store(_ t: TraktTokens) {
        tokens = t
        if let data = try? JSONEncoder().encode(t),
           let s = String(data: data, encoding: .utf8) {
            KeychainStore.save(s, for: tokensKey)
        }
    }

    public func signOut() {
        tokens = nil
        username = ""
        isAuthorized = false
        userCode = ""
        verificationUrl = ""
        KeychainStore.delete(tokensKey)
    }

    // MARK: - Scrobble

    public enum ScrobbleAction: String {
        case start, pause, stop
    }

    /// 上报播放状态。
    /// `progress` 0…100
    public func scrobble(_ item: TraktItem, progress: Double,
                         action: ScrobbleAction) async {
        guard isAuthorized else { return }
        let path: String
        let body: [String: Any]
        let base: [String: Any]
        if item.type == "episode" {
            base = ["show": ["ids": ["trakt": item.traktId, "tmdb": item.tmdbId, "imdb": item.imdbId]],
                    "episode": ["season": item.season, "number": item.episode]]
        } else {
            base = ["movie": ["ids": ["trakt": item.traktId, "tmdb": item.tmdbId, "imdb": item.imdbId]]]
        }
        var payload = base
        payload["progress"] = max(0, min(100, progress))

        switch action {
        case .start:
            path = "/scrobble/start"
            body = payload
        case .pause:
            path = "/scrobble/pause"
            body = payload
        case .stop:
            path = "/scrobble/stop"
            body = payload
        }
        _ = try? await request(path, method: "POST", body: body)
    }

    // MARK: - 收藏 / 已看

    public func setWatched(_ item: TraktItem, watched: Bool) async throws {
        let path: String
        let payload: [String: Any]
        if item.type == "episode" {
            path = watched ? "/sync/history" : "/sync/history/remove"
            payload = ["episodes": [[
                "ids": ["trakt": 0],
                "season": item.season,
                "number": item.episode
            ]]]
        } else {
            path = watched ? "/sync/history" : "/sync/history/remove"
            payload = ["movies": [["ids": ["trakt": item.traktId, "tmdb": item.tmdbId, "imdb": item.imdbId]]]]
        }
        _ = try await request(path, method: "POST", body: payload)
    }

    public func setCollected(_ item: TraktItem, collected: Bool) async throws {
        let path = collected ? "/sync/collection" : "/sync/collection/remove"
        var payload: [String: Any] = [:]
        if item.type == "episode" {
            payload["episodes"] = [[
                "ids": ["trakt": 0],
                "season": item.season,
                "number": item.episode
            ]]
        } else {
            payload["movies"] = [["ids": ["trakt": item.traktId, "tmdb": item.tmdbId, "imdb": item.imdbId]]]
        }
        _ = try await request(path, method: "POST", body: payload)
    }

    // MARK: - 日历（追剧日历）

    public func calendar(days: Int = 14) async throws -> [TraktItem] {
        guard isAuthorized else { return [] }
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        let start = fmt.string(from: Date())
        let end = fmt.string(from: Date().addingTimeInterval(TimeInterval(days * 86400)))

        let data = try await request("/calendars/my/shows/\(start)/\(end)")
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return array.compactMap { entry -> TraktItem? in
            guard let show = entry["show"] as? [String: Any],
                  let episode = entry["episode"] as? [String: Any] else { return nil }
            let title = show["title"] as? String ?? ""
            let epTitle = episode["title"] as? String ?? ""
            let ids = show["ids"] as? [String: Any] ?? [:]
            return TraktItem(type: "episode", title: epTitle, showTitle: title,
                             year: 0,
                             season: episode["season"] as? Int ?? 0,
                             episode: episode["number"] as? Int ?? 0,
                             runtime: episode["runtime"] as? Int ?? 0,
                             firstAired: episode["first_aired"] as? String ?? "",
                             overview: episode["overview"] as? String ?? "",
                             traktId: (ids["trakt"] as? NSNumber)?.int64Value ?? 0,
                             tmdbId: (ids["tmdb"] as? NSNumber)?.int64Value ?? 0,
                             imdbId: ids["imdb"] as? String ?? "")
        }
    }
}
