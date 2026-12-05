//
//  Models.swift
//  BP Player for iOS
//
//  Emby API 数据模型。只保留客户端真正用到的字段，全部 optional，
//  服务器版本差异不会因为少一个字段就解码失败。
//

import Foundation

// MARK: - 百分比 / 时间换算

public enum Ticks {
    public static let perSecond: Double = 10_000_000
    public static func seconds(_ ticks: Int64?) -> Double {
        guard let ticks, ticks > 0 else { return 0 }
        return Double(ticks) / perSecond
    }
    public static func from(seconds: Double) -> Int64 {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int64(seconds * perSecond)
    }
}

public func timeString(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let total = Int(seconds.rounded())
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s)
                 : String(format: "%d:%02d", m, s)
}

// MARK: - 用户与认证

public struct EmbyUser: Codable, Identifiable, Hashable {
    public var id: String
    public var name: String?
    public var serverId: String?
    public var primaryImageTag: String?
    public var hasPassword: Bool?
    public var policy: Policy?

    public struct Policy: Codable, Hashable {
        public var isAdministrator: Bool?
        public var isDisabled: Bool?
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case serverId = "ServerId"
        case primaryImageTag = "PrimaryImageTag"
        case hasPassword = "HasPassword"
        case policy = "Policy"
    }

    public var displayName: String { name ?? "未命名用户" }
}

public struct AuthResult: Codable {
    public var user: EmbyUser
    public var accessToken: String
    public var serverId: String?

    enum CodingKeys: String, CodingKey {
        case user = "User"
        case accessToken = "AccessToken"
        case serverId = "ServerId"
    }
}

// MARK: - 媒体条目

public struct EmbyItem: Codable, Identifiable, Hashable {
    public var id: String
    public var name: String?
    public var sortName: String?
    public var overview: String?
    public var type: String?
    public var mediaType: String?
    public var collectionType: String?
    public var imageTags: [String: String]?
    public var backdropImageTags: [String: String]?
    public var parentBackdropItemId: String?
    public var parentBackdropImageTags: [String]?
    public var runTimeTicks: Int64?
    public var productionYear: Int?
    public var indexNumber: Int?
    public var parentIndexNumber: Int?
    public var seriesName: String?
    public var seriesId: String?
    public var seasonId: String?
    public var albumArtist: String?
    public var artists: [String]?
    public var communityRating: Double?
    public var officialRating: String?
    public var genres: [String]?
    public var userData: UserData?
    public var mediaSources: [MediaSource]?
    public var people: [Person]?
    public var childCount: Int?
    public var recursiveItemCount: Int?

    public struct UserData: Codable, Hashable {
        public var playbackPositionTicks: Int64?
        public var playCount: Int?
        public var isFavorite: Bool?
        public var played: Bool?
        public var playedPercentage: Double?
        public var unplayedItemCount: Int?

        enum CodingKeys: String, CodingKey {
            case playbackPositionTicks = "PlaybackPositionTicks"
            case playCount = "PlayCount"
            case isFavorite = "IsFavorite"
            case played = "Played"
            case playedPercentage = "PlayedPercentage"
            case unplayedItemCount = "UnplayedItemCount"
        }

        public static let empty = UserData()
    }

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case sortName = "SortName"
        case overview = "Overview"
        case type = "Type"
        case mediaType = "MediaType"
        case collectionType = "CollectionType"
        case imageTags = "ImageTags"
        case backdropImageTags = "BackdropImageTags"
        case parentBackdropItemId = "ParentBackdropItemId"
        case parentBackdropImageTags = "ParentBackdropImageTags"
        case runTimeTicks = "RunTimeTicks"
        case productionYear = "ProductionYear"
        case indexNumber = "IndexNumber"
        case parentIndexNumber = "ParentIndexNumber"
        case seriesName = "SeriesName"
        case seriesId = "SeriesId"
        case seasonId = "SeasonId"
        case albumArtist = "AlbumArtist"
        case artists = "Artists"
        case communityRating = "CommunityRating"
        case officialRating = "OfficialRating"
        case genres = "Genres"
        case userData = "UserData"
        case mediaSources = "MediaSources"
        case people = "People"
        case childCount = "ChildCount"
        case recursiveItemCount = "RecursiveItemCount"
    }

    // MARK: 便捷属性

    public var displayName: String { name ?? "未命名" }

    public var yearText: String {
        if let productionYear { return String(productionYear) }
        return ""
    }

    /// "S1 E3" 之类的季度集数标签。
    public var episodeLabel: String? {
        guard type == "Episode" else { return nil }
        let s = parentIndexNumber.map { "S\($0)" }
        let e = indexNumber.map { "E\($0)" }
        switch (s, e) {
        case let (s?, e?): return "\(s) \(e)"
        case let (nil, e?): return "E\(e)"
        case let (s?, nil): return s
        default: return nil
        }
    }

    public var runtimeText: String {
        let s = Ticks.seconds(runTimeTicks)
        guard s > 60 else { return "" }
        return "\(Int((s / 60).rounded())) 分钟"
    }

    public var progress: Double {
        guard let ud = userData else { return 0 }
        if let pct = ud.playedPercentage { return min(1, max(0, pct / 100)) }
        let total = Ticks.seconds(runTimeTicks)
        guard total > 0 else { return 0 }
        return min(1, max(0, Ticks.seconds(ud.playbackPositionTicks) / total))
    }

    public var resumeSeconds: Double { Ticks.seconds(userData?.playbackPositionTicks) }

    public var isPlayable: Bool { mediaType == "Video" || mediaType == "Audio" }
    public var isFolderLike: Bool { mediaType == nil || type == "Folder" || type == "CollectionFolder" }
    public var isSeries: Bool { type == "Series" }
    public var isEpisode: Bool { type == "Episode" }
    public var isMovie: Bool { type == "Movie" }

    public var primaryTag: String? { imageTags?["Primary"] }
    public var backdropTag: String? {
        if let t = backdropImageTags?["0"] { return t }
        if let t = parentBackdropImageTags?.first { return t }
        return nil
    }
}

public struct Person: Codable, Hashable, Identifiable {
    public var id: String
    public var name: String?
    public var role: String?
    public var type: String?
    public var primaryImageTag: String?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case role = "Role"
        case type = "Type"
        case primaryImageTag = "PrimaryImageTag"
    }

    public var displayName: String { name ?? "" }
}

// MARK: - 播放源

public struct MediaSource: Codable, Identifiable, Hashable {
    public var id: String
    public var name: String?
    public var container: String?
    public var protocolName: String?
    public var runTimeTicks: Int64?
    public var bitrate: Int?
    public var directStreamUrl: String?
    public var transcodingUrl: String?
    public var supportsDirectPlay: Bool?
    public var supportsDirectStream: Bool?
    public var supportsTranscoding: Bool?
    public var mediaStreams: [MediaStream]?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case container = "Container"
        case protocolName = "Protocol"
        case runTimeTicks = "RunTimeTicks"
        case bitrate = "Bitrate"
        case directStreamUrl = "DirectStreamUrl"
        case transcodingUrl = "TranscodingUrl"
        case supportsDirectPlay = "SupportsDirectPlay"
        case supportsDirectStream = "SupportsDirectStream"
        case supportsTranscoding = "SupportsTranscoding"
        case mediaStreams = "MediaStreams"
    }

    public var displayName: String {
        let n = name?.isEmpty == false ? name! : "版本"
        if let c = container, !c.isEmpty { return "\(n) · \(c.uppercased())" }
        return n
    }

    public var qualityText: String {
        var bits: [String] = []
        if let bitrate, bitrate > 0 { bits.append("\(bitrate / 1_000_000) Mbps") }
        if let h = videoStream?.height { bits.append("\(h)p") }
        if let c = container, !c.isEmpty { bits.append(c.uppercased()) }
        return bits.joined(separator: " · ")
    }

    public var videoStream: MediaStream? { mediaStreams?.first { $0.type == "Video" } }
    public var audioStreams: [MediaStream] { mediaStreams?.filter { $0.type == "Audio" } ?? [] }
    public var subtitleStreams: [MediaStream] { mediaStreams?.filter { $0.type == "Subtitle" } ?? [] }
}

public struct MediaStream: Codable, Hashable, Identifiable {
    public var index: Int?
    public var type: String?
    public var codec: String?
    public var language: String?
    public var displayTitle: String?
    public var title: String?
    public var isDefault: Bool?
    public var isExternal: Bool?
    public var height: Int?
    public var width: Int?
    public var channels: Int?
    public var channelLayout: String?
    public var bitRate: Int?
    public var deliveryUrl: String?

    enum CodingKeys: String, CodingKey {
        case index = "Index"
        case type = "Type"
        case codec = "Codec"
        case language = "Language"
        case displayTitle = "DisplayTitle"
        case title = "Title"
        case isDefault = "IsDefault"
        case isExternal = "IsExternal"
        case height = "Height"
        case width = "Width"
        case channels = "Channels"
        case channelLayout = "ChannelLayout"
        case bitRate = "BitRate"
        case deliveryUrl = "DeliveryUrl"
    }

    public var id: Int { index ?? 0 }
    public var label: String {
        if let displayTitle, !displayTitle.isEmpty { return displayTitle }
        if let title, !title.isEmpty { return title }
        return language ?? codec ?? "音轨"
    }
    public var codecLabel: String {
        var parts: [String] = []
        if let codec { parts.append(codec.uppercased()) }
        if let channelLayout, !channelLayout.isEmpty { parts.append(channelLayout) }
        else if let channels { parts.append("\(channels)ch") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - 播放信息

public struct PlaybackInfo: Codable {
    public var mediaSources: [MediaSource]?
    public var playSessionId: String?
    public var errorCode: String?

    enum CodingKeys: String, CodingKey {
        case mediaSources = "MediaSources"
        case playSessionId = "PlaySessionId"
        case errorCode = "ErrorCode"
    }
}

// MARK: - 列表响应

public struct ItemsResponse: Codable {
    public var items: [EmbyItem]
    public var totalRecordCount: Int?

    enum CodingKeys: String, CodingKey {
        case items = "Items"
        case totalRecordCount = "TotalRecordCount"
    }

    public var safeItems: [EmbyItem] { items }
    public init(items: [EmbyItem] = [], totalRecordCount: Int? = nil) {
        self.items = items
        self.totalRecordCount = totalRecordCount
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = (try? c.decode([EmbyItem].self, forKey: .items)) ?? []
        totalRecordCount = try? c.decode(Int.self, forKey: .totalRecordCount)
    }
}

// MARK: - 服务器公开信息

public struct PublicSystemInfo: Codable {
    public var serverName: String?
    public var version: String?
    public var id: String?
    public var os: String?

    enum CodingKeys: String, CodingKey {
        case serverName = "ServerName"
        case version = "Version"
        case id = "Id"
        case os = "OperatingSystem"
    }
}

// MARK: - 导航跳转用的轻量标识

/// SwiftUI 的 `navigationDestination(item:)` 要求 Identifiable，String 不满足。
public struct ItemRoute: Identifiable, Hashable, Sendable {
    public let id: String
    public init(_ id: String) { self.id = id }
}

// MARK: - 已保存的服务器

public struct SavedServer: Identifiable, Codable, Hashable {
    public var id: String
    public var name: String
    public var host: String
    public var user: EmbyUser?
    public var token: String
    public var lastUsed: Date
    public var deviceId: String
    public var isPrimaryLine: Bool

    public var displayHost: String {
        host.replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
    }
}

// MARK: - 解码工具

public extension JSONDecoder {
    static var emby: JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .useDefaultKeys
        return d
    }
}
