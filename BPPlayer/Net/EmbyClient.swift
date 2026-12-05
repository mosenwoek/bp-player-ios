//
//  EmbyClient.swift
//  BP Player for iOS
//
//  Emby REST 客户端。async/await + URLSession，无第三方依赖。
//  认证走 X-Emby-Token，首次登录用 X-Emby-Authorization 头。
//

import Foundation
#if canImport(UIKit)
import UIKit
#endif

public enum EmbyError: LocalizedError {
    case badURL
    case http(Int, String?)
    case unauthorized
    case decoding(String)
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .badURL: return "服务器地址无效"
        case let .http(code, body):
            if code == 401 { return "认证失败，请检查用户名或密码" }
            if let body, !body.isEmpty { return "HTTP \(code) · \(body.prefix(160))" }
            return "HTTP \(code)"
        case .unauthorized: return "登录已失效，请重新登录"
        case let .decoding(msg): return "数据解析失败：\(msg)"
        case let .transport(msg): return "网络错误：\(msg)"
        }
    }
}

public struct DeviceIdentity: Sendable {
    public let deviceId: String
    public let deviceName: String
    public let clientName: String = "BP Player"
    public let version: String = "1.0.0"

    public init(deviceId: String, deviceName: String) {
        self.deviceId = deviceId
        self.deviceName = deviceName
    }

    /// 设备 ID 只在首次生成后写入 UserDefaults；用 nonisolated(unsafe) 标注
    /// 是因为它只在启动时初始化一次，之后只读。
    public static let current: DeviceIdentity = makeCurrent()

    private static func makeCurrent() -> DeviceIdentity {
        let key = "bp.deviceId"
        let existing = UserDefaults.standard.string(forKey: key)
        let id: String
        if let existing, !existing.isEmpty {
            id = existing
        } else {
            id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            UserDefaults.standard.set(id, forKey: key)
        }
        return DeviceIdentity(deviceId: id, deviceName: UIDeviceName.current)
    }

    /// MediaBrowser Client="x", Device="y", DeviceId="z", Version="v"
    public var authHeader: String {
        let safeClient = clientName.replacingOccurrences(of: "\"", with: "")
        let safeDevice = deviceName.replacingOccurrences(of: "\"", with: "")
        var parts = ["Client=\"\(safeClient)\""]
        if !safeDevice.isEmpty { parts.append("Device=\"\(safeDevice)\"") }
        parts.append("DeviceId=\"\(deviceId)\"")
        parts.append("Version=\"\(version)\"")
        return "MediaBrowser " + parts.joined(separator: ", ")
    }
}

enum UIDeviceName {
    static var current: String {
        #if canImport(UIKit)
        return UIDeviceName.platform
        #else
        return "BP Player"
        #endif
    }
    static var platform: String {
        #if canImport(UIKit)
        let device = UIDevice.current
        return "\(device.model)"
        #else
        return "BP Player"
        #endif
    }
}

public final class EmbyClient {
    public let baseURL: URL
    public private(set) var token: String?
    public let device: DeviceIdentity
    private let session: URLSession

    public init(baseURL: URL, token: String? = nil, device: DeviceIdentity = .current) {
        self.baseURL = baseURL
        self.token = token
        self.device = device
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 45
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.waitsForConnectivity = true
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - 底层请求

    public func url(_ path: String, query: [URLQueryItem] = []) -> URL? {
        var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        var base = comps?.path ?? ""
        while base.hasSuffix("/") { base.removeLast() }
        comps?.path = base + (path.hasPrefix("/") ? path : "/" + path)
        if !query.isEmpty { comps?.queryItems = query }
        return comps?.url
    }

    private func request<T: Decodable>(_ path: String,
                                       query: [URLQueryItem] = [],
                                       method: String = "GET",
                                       body: Any? = nil,
                                       as type: T.Type) async throws -> T {
        guard let url = url(path, query: query) else { throw EmbyError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Emby-Token") }
        if method != "GET" {
            req.setValue(device.authHeader, forHTTPHeaderField: "X-Emby-Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let body {
                req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            }
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw EmbyError.transport(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw EmbyError.transport("无 HTTP 响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { throw EmbyError.unauthorized }
            throw EmbyError.http(http.statusCode, String(data: data, encoding: .utf8))
        }
        do {
            return try JSONDecoder.emby.decode(T.self, from: data)
        } catch {
            throw EmbyError.decoding(error.localizedDescription)
        }
    }

    @discardableResult
    private func send(_ path: String,
                      query: [URLQueryItem] = [],
                      method: String = "POST",
                      body: Any? = nil) async throws -> Data {
        guard let url = url(path, query: query) else { throw EmbyError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Emby-Token") }
        if method != "GET" {
            req.setValue(device.authHeader, forHTTPHeaderField: "X-Emby-Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let body { req.httpBody = try? JSONSerialization.data(withJSONObject: body) }
        }
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                throw EmbyError.transport("无 HTTP 响应")
            }
            guard (200..<300).contains(http.statusCode) else {
                if http.statusCode == 401 { throw EmbyError.unauthorized }
                throw EmbyError.http(http.statusCode, String(data: data, encoding: .utf8))
            }
            return data
        } catch let e as EmbyError {
            throw e
        } catch {
            throw EmbyError.transport(error.localizedDescription)
        }
    }

    // MARK: - 认证

    public static func normalizeHost(_ raw: String) async throws -> URL {
        var input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { throw EmbyError.badURL }
        if !input.lowercased().hasPrefix("http") { input = "http://" + input }
        while input.hasSuffix("/") { input.removeLast() }
        guard var comps = URLComponents(string: input) else { throw EmbyError.badURL }
        guard let host = comps.host, !host.isEmpty else { throw EmbyError.badURL }
        comps.path = ""
        comps.query = nil
        guard let url = comps.url else { throw EmbyError.badURL }
        return url
    }

    /// 探测服务器，返回公开信息（用于添加服务器时校验地址）。
    public func systemInfo() async throws -> PublicSystemInfo {
        try await request("/System/Info/Public", as: PublicSystemInfo.self)
    }

    /// 用户名密码登录。
    public func authenticate(username: String, password: String) async throws -> AuthResult {
        let creds = ["Username": username, "Pw": password]
        guard let url = url("/Users/AuthenticateByName") else { throw EmbyError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(device.authHeader, forHTTPHeaderField: "X-Emby-Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: creds)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw EmbyError.transport(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if http.statusCode == 401 { throw EmbyError.unauthorized }
            throw EmbyError.http(http.statusCode, String(data: data, encoding: .utf8))
        }
        do {
            let result = try JSONDecoder.emby.decode(AuthResult.self, from: data)
            token = result.accessToken
            return result
        } catch {
            throw EmbyError.decoding(error.localizedDescription)
        }
    }

    /// 直接用 token 校验（记住登录状态时用）。
    public func currentUser(userId: String) async throws -> EmbyUser {
        try await request("/Users/\(userId)", as: EmbyUser.self)
    }

    // MARK: - 浏览

    public func views(userId: String) async throws -> [EmbyItem] {
        let r = try await request("/Users/\(userId)/Views", as: ItemsResponse.self)
        return r.items
    }

    public struct ItemsQuery {
        public var parentId: String?
        public var includeTypes: [String] = []
        public var sortBy: String = "SortName"
        public var sortOrder: String = "Ascending"
        public var startIndex: Int = 0
        public var limit: Int = 60
        public var searchTerm: String?
        public var recursive: Bool = true
        public var filters: [String] = []
        public var fields: [String] = ["Overview", "PrimaryImageAspectRatio", "RunTimeTicks",
                                      "ProductionYear", "Genres", "CommunityRating",
                                      "OfficialRating", "ChildCount", "RecursiveItemCount",
                                      "ParentIndexNumber", "IndexNumber", "SeriesName",
                                      "MediaSources"]
        public init() {}
    }

    public func items(userId: String, query: ItemsQuery) async throws -> [EmbyItem] {
        var q: [URLQueryItem] = [
            .init(name: "SortBy", value: query.sortBy),
            .init(name: "SortOrder", value: query.sortOrder),
            .init(name: "StartIndex", value: String(query.startIndex)),
            .init(name: "Limit", value: String(query.limit)),
            .init(name: "Recursive", value: query.recursive ? "true" : "false"),
            .init(name: "Fields", value: query.fields.joined(separator: ","))
        ]
        if let p = query.parentId { q.append(.init(name: "ParentId", value: p)) }
        if !query.includeTypes.isEmpty {
            q.append(.init(name: "IncludeItemTypes", value: query.includeTypes.joined(separator: ",")))
        }
        if let s = query.searchTerm, !s.isEmpty {
            q.append(.init(name: "SearchTerm", value: s))
        }
        if !query.filters.isEmpty {
            q.append(.init(name: "Filters", value: query.filters.joined(separator: ",")))
        }
        let r = try await request("/Users/\(userId)/Items", query: q, as: ItemsResponse.self)
        return r.items
    }

    /// 继续观看
    public func resumeItems(userId: String, limit: Int = 12) async throws -> [EmbyItem] {
        let q: [URLQueryItem] = [
            .init(name: "Limit", value: String(limit)),
            .init(name: "MediaTypes", value: "Video"),
            .init(name: "Fields", value: "Overview,RunTimeTicks,ProductionYear,SeriesName,ParentIndexNumber,IndexNumber,PrimaryImageAspectRatio"),
            .init(name: "EnableImages", value: "true")
        ]
        let r = try await request("/Users/\(userId)/Items/Resume", query: q, as: ItemsResponse.self)
        return r.items
    }

    /// 最新入库
    public func latestItems(userId: String, parentId: String?, limit: Int = 18) async throws -> [EmbyItem] {
        var q: [URLQueryItem] = [
            .init(name: "Limit", value: String(limit)),
            .init(name: "Fields", value: "Overview,RunTimeTicks,ProductionYear,PrimaryImageAspectRatio"),
            .init(name: "EnableImages", value: "true")
        ]
        if let parentId { q.append(.init(name: "ParentId", value: parentId)) }
        let r = try await request("/Users/\(userId)/Items/Latest", query: q, as: [EmbyItem].self)
        return r
    }

    public func itemDetail(id: String, userId: String) async throws -> EmbyItem {
        let q: [URLQueryItem] = [
            .init(name: "Fields", value: "Overview,People,Genres,MediaSources,MediaStreams,RunTimeTicks,ProductionYear,CommunityRating,OfficialRating,ProviderIds"),
            .init(name: "EnableImages", value: "true")
        ]
        _ = userId
        return try await request("/Items/\(id)", query: q, as: EmbyItem.self)
    }

    public func episodes(seriesId: String, userId: String, seasonId: String?) async throws -> [EmbyItem] {
        var q: [URLQueryItem] = [
            .init(name: "UserId", value: userId),
            .init(name: "Fields", value: "Overview,RunTimeTicks,ParentIndexNumber,IndexNumber,PrimaryImageAspectRatio"),
            .init(name: "EnableImages", value: "true")
        ]
        if let seasonId { q.append(.init(name: "SeasonId", value: seasonId)) }
        let r = try await request("/Shows/\(seriesId)/Episodes", query: q, as: ItemsResponse.self)
        return r.items
    }

    public func seasons(seriesId: String, userId: String) async throws -> [EmbyItem] {
        let q: [URLQueryItem] = [.init(name: "UserId", value: userId)]
        let r = try await request("/Shows/\(seriesId)/Seasons", query: q, as: ItemsResponse.self)
        return r.items
    }

    public func similarItems(itemId: String, userId: String, limit: Int = 12) async throws -> [EmbyItem] {
        let q: [URLQueryItem] = [
            .init(name: "UserId", value: userId),
            .init(name: "Limit", value: String(limit)),
            .init(name: "Fields", value: "ProductionYear,PrimaryImageAspectRatio")
        ]
        let r = try await request("/Items/\(itemId)/Similar", query: q, as: ItemsResponse.self)
        return r.items
    }

    public func search(term: String, userId: String, limit: Int = 40) async throws -> [EmbyItem] {
        let q: [URLQueryItem] = [
            .init(name: "SearchTerm", value: term),
            .init(name: "UserId", value: userId),
            .init(name: "Limit", value: String(limit)),
            .init(name: "IncludeItemTypes", value: "Movie,Series,Episode,BoxSet,MusicAlbum,Audio"),
            .init(name: "Recursive", value: "true"),
            .init(name: "Fields", value: "ProductionYear,RunTimeTicks,PrimaryImageAspectRatio")
        ]
        let r = try await request("/Users/\(userId)/Items", query: q, as: ItemsResponse.self)
        return r.items
    }

    // MARK: - 图片

    public func imageURL(itemId: String, tag: String?, type: String = "Primary",
                         maxWidth: Int? = nil, maxHeight: Int? = nil) -> URL? {
        var q: [URLQueryItem] = [.init(name: "quality", value: "90")]
        if let tag { q.append(.init(name: "tag", value: tag)) }
        if let maxWidth { q.append(.init(name: "maxWidth", value: String(maxWidth))) }
        if let maxHeight { q.append(.init(name: "maxHeight", value: String(maxHeight))) }
        if let token { q.append(.init(name: "api_key", value: token)) }
        return url("/Items/\(itemId)/Images/\(type)", query: q)
    }

    public func userImageURL(userId: String, tag: String?) -> URL? {
        var q: [URLQueryItem] = []
        if let tag { q.append(.init(name: "tag", value: tag)) }
        if let token { q.append(.init(name: "api_key", value: token)) }
        return url("/Users/\(userId)/Images/Primary", query: q)
    }

    // MARK: - 播放

    /// 申请播放地址。优先用服务器给的 HLS（AVPlayer 友好），否则回退直连。
    public func playbackInfo(itemId: String, userId: String,
                             startSeconds: Double = 0,
                             maxBitrate: Int = 120_000_000) async throws -> PlaybackInfo {
        let body: [String: Any] = [
            "UserId": userId,
            "StartTimeTicks": Ticks.from(seconds: startSeconds),
            "IsPlayback": true,
            "AutoOpenLiveStream": true,
            "MaxStreamingBitrate": maxBitrate,
            "DeviceProfile": DeviceProfile.hlsJSON
        ]
        guard let url = url("/Items/\(itemId)/PlaybackInfo",
                            query: [.init(name: "UserId", value: userId)]) else { throw EmbyError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(device.authHeader, forHTTPHeaderField: "X-Emby-Authorization")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Emby-Token") }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let data: Data
        do {
            (data, _) = try await session.data(for: req)
        } catch {
            throw EmbyError.transport(error.localizedDescription)
        }
        return try JSONDecoder.emby.decode(PlaybackInfo.self, from: data)
    }

    /// 把服务器返回的相对路径拼成绝对地址。
    public func absolute(_ path: String) -> URL? {
        if path.lowercased().hasPrefix("http"), let u = URL(string: path) { return u }
        guard let base = url(path) else { return nil }
        guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return base }
        if let token {
            var items = comps.queryItems ?? []
            if !items.contains(where: { $0.name == "api_key" }) {
                items.append(.init(name: "api_key", value: token))
                comps.queryItems = items
            }
        }
        return comps.url ?? base
    }

    /// 报告播放进度（每 10 秒一次）。
    public func reportProgress(itemId: String, userId: String, positionSeconds: Double,
                               isPaused: Bool = false, played: Bool = false) async {
        let body: [String: Any] = [
            "PlaybackPositionTicks": Ticks.from(seconds: positionSeconds),
            "CanSeek": true,
            "IsPaused": isPaused,
            "ItemId": itemId,
            "PlayMethod": "DirectStream",
            "RepeatMode": "RepeatNone",
            "PlaybackStartTimeTicks": 0
        ]
        _ = try? await send("/Sessions/Playing/Progress",
                            query: [.init(name: "UserId", value: userId)],
                            method: "POST", body: body)
        if played {
            _ = try? await send("/Users/\(userId)/PlayedItems/\(itemId)", method: "POST")
        }
    }

    public func markPlayed(itemId: String, userId: String, played: Bool) async {
        if played {
            _ = try? await send("/Users/\(userId)/PlayedItems/\(itemId)", method: "POST")
        } else {
            _ = try? await send("/Users/\(userId)/PlayedItems/\(itemId)", method: "DELETE")
        }
    }

    public func toggleFavorite(itemId: String, userId: String, favorite: Bool) async {
        let path = "/Users/\(userId)/FavoriteItems/\(itemId)"
        _ = try? await send(path, method: favorite ? "POST" : "DELETE")
    }
}

// MARK: - 设备能力描述（让服务器决定是否转码）

enum DeviceProfile {
    static let hlsJSON: [String: Any] = [
        "Name": "BP Player iOS",
        "MaxStreamingBitrate": 120_000_000,
        "MaxStaticBitrate": 120_000_000,
        "MusicStreamingTranscodingBitrate": 384_000,
        "DirectPlayProfiles": [
            ["Container": "mp4,mov,m4v", "Type": "Video", "VideoCodec": "h264,hevc", "AudioCodec": "aac,mp3,ac3,eac3,alac"],
            ["Container": "mp3,aac,m4a,flac", "Type": "Audio"]
        ],
        "TranscodingProfiles": [
            ["Container": "ts", "Type": "Video", "VideoCodec": "h264", "AudioCodec": "aac,mp3,ac3",
             "Protocol": "hls", "Context": "Streaming", "MaxAudioChannels": "6", "MinSegments": 1,
             "BreakOnNonKeyFrames": true],
            ["Container": "mp3", "Type": "Audio", "AudioCodec": "mp3", "Protocol": "http", "Context": "Streaming"]
        ],
        "CodecProfiles": [[String: Any]](),
        "SubtitleProfiles": [
            ["Format": "srt", "Method": "External"],
            ["Format": "vtt", "Method": "External"]
        ]
    ]
}
