//
//  WebDav.swift
//  BP Player for iOS
//
//  WebDAV 备份上传/还原。对应 Android: WebDav.java + DavClient.java
//
//  Android 版之所以手写 HTTP/1.1 socket 客户端，是因为 HttpURLConnection
//  不允许 PROPFIND 方法。iOS 的 URLSession 没有这个限制，所以这边直接用
//  URLSession 发 PROPFIND / MKCOL / PUT / GET。
//

import Foundation

// MARK: - 配置

public struct WebDavConfig: Codable, Hashable, Sendable {
    public var url: String
    public var username: String
    public var password: String
    public var directory: String

    public init(url: String = "", username: String = "",
                password: String = "", directory: String = "/BP-PLAYER") {
        self.url = url
        self.username = username
        self.password = password
        self.directory = directory
    }

    public var isConfigured: Bool { !url.isEmpty }

    public var baseURL: URL? {
        var s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.lowercased().hasPrefix("http") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        return URL(string: s)
    }

    /// 远端目录的完整 URL
    public var directoryURL: URL? {
        guard let base = baseURL else { return nil }
        var dir = directory.trimmingCharacters(in: .whitespaces)
        if !dir.hasPrefix("/") { dir = "/" + dir }
        return URL(string: base.absoluteString + dir)
    }
}

// MARK: - 错误

public enum WebDavError: LocalizedError {
    case notConfigured
    case auth
    case http(Int, String)
    case badURL

    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "WebDAV 未配置"
        case .auth: return "WebDAV 认证失败"
        case let .http(c, m): return "WebDAV HTTP \(c)：\(m)"
        case .badURL: return "WebDAV 地址无效"
        }
    }
}

// MARK: - 客户端

public final class WebDavClient {

    private let config: WebDavConfig
    private let session: URLSession
    private var authHeader: String?

    public init(config: WebDavConfig) {
        self.config = config
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: cfg)

        if !config.username.isEmpty {
            let raw = "\(config.username):\(config.password)"
            authHeader = "Basic " + Data(raw.utf8).base64EncodedString()
        }
    }

    // MARK: 基础请求

    private func makeRequest(_ method: String, url: URL, body: Data? = nil,
                             extraHeaders: [String: String] = [:]) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        if let authHeader { req.setValue(authHeader, forHTTPHeaderField: "Authorization") }
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = body
        if let body { req.setValue(String(body.count), forHTTPHeaderField: "Content-Length") }
        return req
    }

    private func send(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw WebDavError.http(0, "无 HTTP 响应")
        }
        if http.statusCode == 401 { throw WebDavError.auth }
        return (data, http)
    }

    // MARK: 探测

    /// 测试连接 + 认证
    public func ping() async throws {
        guard let base = config.baseURL else { throw WebDavError.badURL }
        var req = makeRequest("PROPFIND", url: base,
                              extraHeaders: ["Depth": "0"])
        req.httpBody = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>
        """.utf8)
        let (_, http) = try await send(req)
        guard (200..<300).contains(http.statusCode) else {
            throw WebDavError.http(http.statusCode, "PROPFIND 失败")
        }
    }

    /// 逐级创建目录
    public func ensureDirectory() async throws {
        guard let dirURL = config.directoryURL else { throw WebDavError.badURL }
        var path = dirURL.path
        var components: [String] = []
        for seg in path.split(separator: "/") where !seg.isEmpty { components.append(String(seg)) }

        guard let base = config.baseURL else { throw WebDavError.badURL }
        var current = base.absoluteString
        for seg in components {
            current += "/" + seg
            guard let u = URL(string: current) else { throw WebDavError.badURL }
            let req = makeRequest("MKCOL", url: u)
            let (_, http) = try await send(req)
            // 201 创建成功，405 已存在，301/302 也可能
            guard [201, 405, 301, 302, 200].contains(http.statusCode) else {
                throw WebDavError.http(http.statusCode, "MKCOL \(seg) 失败")
            }
        }
    }

    // MARK: 上传 / 下载

    public func upload(_ data: Data, filename: String) async throws -> URL {
        try await ensureDirectory()
        guard let dirURL = config.directoryURL,
              let target = URL(string: dirURL.absoluteString + "/" + filename) else {
            throw WebDavError.badURL
        }
        let req = makeRequest("PUT", url: target, body: data,
                              extraHeaders: ["Content-Type": "application/octet-stream"])
        let (_, http) = try await send(req)
        guard [200, 201, 204].contains(http.statusCode) else {
            throw WebDavError.http(http.statusCode, "PUT 失败")
        }
        return target
    }

    /// 列出目录下的备份文件
    public struct RemoteFile: Identifiable, Hashable, Sendable {
        public var id: String { name }
        public var name: String
        public var size: Int
        public var modified: Date?
        public var href: String
    }

    public func list() async throws -> [RemoteFile] {
        guard let dirURL = config.directoryURL else { throw WebDavError.badURL }
        var req = makeRequest("PROPFIND", url: dirURL, extraHeaders: ["Depth": "1"])
        req.httpBody = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:"><d:prop>
          <d:displayname/><d:getcontentlength/><d:getlastmodified/>
        </d:prop></d:propfind>
        """.utf8)
        req.setValue("application/xml", forHTTPHeaderField: "Content-Type")

        let (data, http) = try await send(req)
        guard (200..<300).contains(http.statusCode) else {
            throw WebDavError.http(http.statusCode, "PROPFIND 列表失败")
        }
        return Self.parseMultiStatus(data)
    }

    public func download(_ href: String) async throws -> Data {
        // href 可能是绝对地址（PROPFIND 返回的），也可能是相对路径
        let resolved: URL?
        if let absolute = URL(string: href), absolute.scheme != nil {
            resolved = absolute
        } else if let base = config.baseURL {
            var path = href.hasPrefix("/") ? href : "/" + href
            while path.hasPrefix("/") && base.path == "/" { path.removeFirst() }
            resolved = URL(string: base.absoluteString + path)
        } else {
            resolved = nil
        }
        guard let url = resolved else { throw WebDavError.badURL }
        let req = makeRequest("GET", url: url)
        let (data, http) = try await send(req)
        guard (200..<300).contains(http.statusCode) else {
            throw WebDavError.http(http.statusCode, "GET 失败")
        }
        return data
    }

    public func delete(_ href: String) async throws {
        guard let url = URL(string: href) else { throw WebDavError.badURL }
        let req = makeRequest("DELETE", url: url)
        let (_, http) = try await send(req)
        guard [200, 204, 404].contains(http.statusCode) else {
            throw WebDavError.http(http.statusCode, "DELETE 失败")
        }
    }

    // MARK: XML 解析（PROPFIND multistatus）

    static func parseMultiStatus(_ data: Data) -> [RemoteFile] {
        let parser = MultiStatusParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        return parser.files
    }
}

// MARK: - 极简 multistatus 解析

private final class MultiStatusParser: NSObject, XMLParserDelegate {
    var files: [WebDavClient.RemoteFile] = []

    private var inResponse = false
    private var inProp = false
    private var currentName = ""
    private var currentSize = 0
    private var currentHref = ""
    private var currentModified: Date?
    private var textBuffer = ""
    private var typeIsCollection = false

    private let dateFormats: [DateFormatter] = {
        ["EEE, dd MMM yyyy HH:mm:ss zzz", "yyyy-MM-dd'T'HH:mm:ssZ"].map { fmt in
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = fmt
            return f
        }
    }()

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes: [String: String]) {
        textBuffer = ""
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        switch local {
        case "response":
            inResponse = true
            currentHref = ""; currentName = ""; currentSize = 0
            currentModified = nil; typeIsCollection = false
        case "prop":
            inProp = true
        case "collection":
            typeIsCollection = true
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        let text = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)

        switch local {
        case "href":
            currentHref = text
        case "displayname":
            currentName = text
        case "getcontentlength":
            currentSize = Int(text) ?? 0
        case "getlastmodified":
            currentModified = dateFormats.compactMap { $0.date(from: text) }.first
        case "prop":
            inProp = false
        case "response":
            if inResponse, !typeIsCollection, !currentHref.isEmpty {
                let name = currentName.isEmpty
                    ? (currentHref.split(separator: "/").last.map(String.init) ?? currentHref)
                    : currentName
                if name.lowercased().hasSuffix(".bpbackup") || name.lowercased().hasSuffix(".json") {
                    files.append(WebDavClient.RemoteFile(name: name, size: currentSize,
                                                         modified: currentModified,
                                                         href: currentHref))
                }
            }
            inResponse = false
        default:
            break
        }
        textBuffer = ""
    }
}

// MARK: - 配置持久化

@MainActor
public final class WebDavStore: ObservableObject {
    @Published public private(set) var config: WebDavConfig

    private let defaults: UserDefaults
    private static let key = "bp.webdav.config"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(WebDavConfig.self, from: data) {
            config = decoded
        } else {
            config = WebDavConfig()
        }
    }

    public func save(_ newConfig: WebDavConfig) {
        config = newConfig
        if let data = try? JSONEncoder().encode(newConfig) {
            defaults.set(data, forKey: Self.key)
        }
    }

    public var client: WebDavClient? {
        config.isConfigured ? WebDavClient(config: config) : nil
    }
}
