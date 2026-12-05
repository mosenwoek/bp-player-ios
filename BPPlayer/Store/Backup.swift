//
//  Backup.swift
//  BP Player for iOS
//
//  备份系统。对应 Android:
//    BackupCrypto.java (AES-GCM 加密信封)
//    BackupManager.java (本机备份 + 多格式导入)
//    HillsBackup / CapyBackup / YambyBackup (第三方格式互导)
//    WebDav / DavClient (WebDAV 上传)
//
//  加密格式与 Android 完全兼容（同一密码可在两端互读）。
//

import Foundation
import CryptoKit
import CommonCrypto

// MARK: - 加密信封（对应 BackupCrypto.java）

/// ```
/// {
///   "format": "bp-player-backup-enc",
///   "version": 2,
///   "kdf": "pbkdf2-sha256",
///   "iter": 210000,
///   "salt": "<base64>",
///   "nonce": "<base64>",
///   "ciphertext": "<base64>",
///   "tag": "<base64>"
/// }
/// ```
/// AAD = "bp-player-backup-enc|2|210000|saltBase64|nonceBase64"
public enum BackupCrypto {

    public static let format = "bp-player-backup-enc"
    public static let version = 2
    public static let kdf = "pbkdf2-sha256"
    public static let iterations = 210_000
    public static let saltBytes = 16
    public static let nonceBytes = 12

    // MARK: 加密

    public static func encrypt(_ plaintext: Data, password: String) throws -> Data {
        let iterations = BackupCrypto.iterations
        var salt = Data(count: saltBytes)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, saltBytes, $0.baseAddress!) }
        var nonce = Data(count: nonceBytes)
        _ = nonce.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, nonceBytes, $0.baseAddress!) }

        let key = try deriveKey(password: password, salt: salt, iterations: iterations)
        let aad = aadData(iterations: iterations, salt: salt, nonce: nonce)

        let sealed = try AES.GCM.seal(plaintext, using: key,
                                      nonce: AES.GCM.Nonce(data: nonce),
                                      authenticating: aad)

        let envelope: [String: Any] = [
            "format": format,
            "version": version,
            "kdf": kdf,
            "iter": iterations,
            "salt": salt.base64EncodedString(),
            "nonce": nonce.base64EncodedString(),
            "ciphertext": sealed.ciphertext.base64EncodedString(),
            "tag": sealed.tag.base64EncodedString()
        ]
        return try JSONSerialization.data(withJSONObject: envelope,
                                          options: [.prettyPrinted, .sortedKeys])
    }

    // MARK: 解密

    public static func decrypt(_ data: Data, password: String) throws -> Data {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BackupError.malformed("不是 JSON 对象")
        }
        guard (root["format"] as? String) == format else {
            throw BackupError.malformed("格式标记不匹配")
        }
        guard let saltB64 = root["salt"] as? String, let salt = Data(base64Encoded: saltB64),
              let nonceB64 = root["nonce"] as? String, let nonce = Data(base64Encoded: nonceB64),
              let ctB64 = root["ciphertext"] as? String, let ct = Data(base64Encoded: ctB64),
              let tagB64 = root["tag"] as? String, let tag = Data(base64Encoded: tagB64) else {
            throw BackupError.malformed("字段缺失或 base64 损坏")
        }
        let iter = (root["iter"] as? NSNumber)?.intValue ?? iterations
        guard iter > 0, iter <= 5_000_000 else { throw BackupError.malformed("迭代次数异常") }
        guard nonce.count == nonceBytes, salt.count >= 8, tag.count == 16 else {
            throw BackupError.malformed("salt/nonce/tag 长度异常")
        }

        let key = try deriveKey(password: password, salt: salt, iterations: iter)
        let aad = aadData(iterations: iter, salt: salt, nonce: nonce)
        do {
            let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonce),
                                            ciphertext: ct, tag: tag)
            return try AES.GCM.open(box, using: key, authenticating: aad)
        } catch {
            throw BackupError.badPassword
        }
    }

    /// 判断文本是不是本 app 的加密备份（只看格式标记，不解密）
    public static func matches(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return (root["format"] as? String) == format
    }

    // MARK: 内部

    private static func aadData(iterations: Int, salt: Data, nonce: Data) -> Data {
        let s = "\(format)|\(version)|\(iterations)|\(salt.base64EncodedString())|\(nonce.base64EncodedString())"
        return Data(s.utf8)
    }

    private static func deriveKey(password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        guard let pw = password.data(using: .utf8) else { throw BackupError.malformed("密码编码失败") }
        var derived = Data(count: 32)
        let status = derived.withUnsafeMutableBytes { outBuf in
            salt.withUnsafeBytes { saltBuf in
                pw.withUnsafeBytes { pwBuf in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        pwBuf.baseAddress?.assumingMemoryBound(to: Int8.self), pw.count,
                        saltBuf.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        outBuf.baseAddress?.assumingMemoryBound(to: UInt8.self), 32)
                }
            }
        }
        guard status == kCCSuccess else {
            throw BackupError.malformed("PBKDF2 失败：\(status)")
        }
        return SymmetricKey(data: derived)
    }
}

// MARK: - 错误

public enum BackupError: LocalizedError {
    case malformed(String)
    case badPassword
    case unsupported(String)
    case io(String)

    public var errorDescription: String? {
        switch self {
        case let .malformed(m): return "备份文件损坏：\(m)"
        case .badPassword: return "密码错误，或文件已被篡改"
        case let .unsupported(f): return "不支持的格式：\(f)"
        case let .io(m): return "读写失败：\(m)"
        }
    }
}

// MARK: - 备份数据模型

public struct BackupPayload: Codable, Sendable {
    public var format: String
    public var version: Int
    public var createdAt: Date
    public var appVersion: String
    public var servers: [EmbyServer]
    public var settings: [String: String]
    public var resumeHidden: [String]
    public var history: [String]

    public init(servers: [EmbyServer], settings: [String: String] = [:],
                resumeHidden: [String] = [], history: [String] = []) {
        self.format = "bp-player-backup"
        self.version = 1
        self.createdAt = Date()
        self.appVersion = "1.0.0-ios"
        self.servers = servers
        self.settings = settings
        self.resumeHidden = resumeHidden
        self.history = history
    }
}

// MARK: - 备份管理

public enum BackupManager {

    public static let fileExtension = "bpbackup"

    public static func suggestedName() -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        return "bp-player-\(fmt.string(from: Date())).\(fileExtension)"
    }

    /// 导出：有密码走加密信封，没密码直接明文 JSON
    public static func export(_ payload: BackupPayload, password: String?) throws -> Data {
        let plain = try JSONEncoder.backup.encode(payload)
        guard let password, !password.isEmpty else { return plain }
        return try BackupCrypto.encrypt(plain, password: password)
    }

    /// 导入：自动识别本 app 格式 / 加密 / 第三方格式
    public static func importAny(_ data: Data, password: String? = nil) throws -> BackupPayload {
        // 1. zip 里可能藏着第三方备份
        if let unzipped = try? ZipReader.entries(data) {
            for (name, content) in unzipped where name.lowercased().hasSuffix(".json")
                || name.lowercased().hasSuffix(".bak") {
                if let derived = try? importAny(content, password: password) {
                    return derived
                }
            }
        }

        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw BackupError.malformed("空文件") }

        // 2. 本 app 加密备份
        if BackupCrypto.matches(text) {
            guard let password, !password.isEmpty else { throw BackupError.malformed("需要密码") }
            let plain = try BackupCrypto.decrypt(data, password: password)
            return try decodeOwn(plain)
        }

        // 3. 本 app 明文备份
        if let payload = try? decodeOwn(data) { return payload }

        // 4. 第三方格式
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if root["data"] != nil, root["iv"] != nil || root["salt"] != nil {
                return try HillsBackup.parse(root)
            }
            if root["encrypted_data"] != nil {
                return try CapyBackup.parse(root)
            }
            if root["servers"] != nil || root["hosts"] != nil {
                return try YambyBackup.parse(root)
            }
        }

        throw BackupError.unsupported("无法识别的备份格式")
    }

    private static func decodeOwn(_ data: Data) throws -> BackupPayload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let payload = try? decoder.decode(BackupPayload.self, from: data) {
            return payload
        }
        throw BackupError.malformed("缺少 servers 字段或时间格式异常")
    }
}

public extension JSONEncoder {
    static var backup: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
}

// MARK: - Hills 备份（对应 HillsBackup.java）

/// Hills 用固定 AES-128-CBC key/iv，格式 {"data":"base64","iv":...}
public enum HillsBackup {
    private static let keyHex = "9d2729bd3afe5536669610e25b3ef6b3a7fd1efe2a065187101b144951617bce"
    private static let ivHex = "9c6b657f033c29275ca63c9f10ae8993"

    static func parse(_ root: [String: Any]) throws -> BackupPayload {
        guard let b64 = root["data"] as? String, let raw = Data(base64Encoded: b64) else {
            throw BackupError.malformed("Hills: data 字段解析失败")
        }
        guard let key = Data(hexString: keyHex), let iv = Data(hexString: ivHex) else {
            throw BackupError.malformed("Hills: 密钥解码失败")
        }
        let plain = try AESCBCCrypto.decrypt(raw, key: key, iv: iv)
        let text = String(decoding: plain, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw BackupError.malformed("Hills: 明文不是 JSON")
        }
        return try serversFromGenericJSON(json, source: "Hills")
    }

    public static func write(_ payload: BackupPayload) throws -> Data {
        let plain = try JSONEncoder.backup.encode(payload)
        guard let key = Data(hexString: keyHex), let iv = Data(hexString: ivHex) else {
            throw BackupError.malformed("Hills: 密钥解码失败")
        }
        let cipher = try AESCBCCrypto.encrypt(plain, key: key, iv: iv)
        let root: [String: Any] = ["data": cipher.base64EncodedString(),
                                   "iv": iv.base64EncodedString()]
        return try JSONSerialization.data(withJSONObject: root, options: .prettyPrinted)
    }
}

// MARK: - Capy 备份（对应 CapyBackup.java）

public enum CapyBackup {
    static func parse(_ root: [String: Any]) throws -> BackupPayload {
        guard let b64 = root["encrypted_data"] as? String, let raw = Data(base64Encoded: b64) else {
            throw BackupError.malformed("Capy: encrypted_data 解析失败")
        }
        // Capy 用 AES-GCM，nonce 在前 12 字节
        guard raw.count > 12 else { throw BackupError.malformed("Capy: 密文过短") }
        let plain = try AesGcmBlobCrypto.decrypt(raw)
        let text = String(decoding: plain, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw BackupError.malformed("Capy: 明文不是 JSON")
        }
        return try serversFromGenericJSON(json, source: "Capy")
    }
}

// MARK: - Yamby 备份（对应 YambyBackup.java）

public enum YambyBackup {
    static func parse(_ root: [String: Any]) throws -> BackupPayload {
        try serversFromGenericJSON(root, source: "Yamby")
    }
}

// MARK: - 通用解析：把别人的 servers 数组映射成我们的模型

private func serversFromGenericJSON(_ root: [String: Any], source: String) throws -> BackupPayload {
    let rawServers = (root["servers"] as? [[String: Any]])
        ?? (root["hosts"] as? [[String: Any]])
        ?? []
    guard !rawServers.isEmpty else {
        throw BackupError.malformed("\(source): 没有可导入的服务器")
    }

    var servers: [EmbyServer] = []
    let deviceId = DeviceIdentity.current.deviceId

    for raw in rawServers {
        let host = (raw["url"] as? String)
            ?? (raw["host"] as? String)
            ?? (raw["address"] as? String)
            ?? (raw["server"] as? String)
            ?? ""
        guard let address = ServerAddress.parse(host) else { continue }

        let name = (raw["name"] as? String) ?? (raw["alias"] as? String) ?? address.displayHost
        let token = (raw["token"] as? String) ?? (raw["accessToken"] as? String) ?? ""
        let user = (raw["user"] as? String) ?? (raw["username"] as? String) ?? (raw["userName"] as? String) ?? ""

        var embyUser: EmbyUser?
        if !user.isEmpty {
            let data = try? JSONSerialization.data(withJSONObject: [
                "Id": (raw["userId"] as? String) ?? UUID().uuidString,
                "Name": user
            ])
            if let data { embyUser = try? JSONDecoder().decode(EmbyUser.self, from: data) }
        }

        var server = EmbyServer(id: UUID().uuidString, name: name,
                                line: ServerLine(address: address),
                                user: embyUser, token: token, deviceId: deviceId)
        server.note = "从 \(source) 导入"
        if let extra = raw["lines"] as? [[String: Any]] {
            for l in extra {
                if let h = l["url"] as? String, let a = ServerAddress.parse(h) {
                    server.lines.append(ServerLine(address: a))
                }
            }
        }
        servers.append(server)
    }

    guard !servers.isEmpty else {
        throw BackupError.malformed("\(source): 服务器地址全部无效")
    }
    return BackupPayload(servers: servers)
}

// MARK: - AES 辅助

enum AESCBCCrypto {
    /// AES-CBC + PKCS7
    static func decrypt(_ data: Data, key: Data, iv: Data) throws -> Data {
        var out = Data(count: data.count + kCCBlockSizeAES128)
        var outLen = 0
        let status = out.withUnsafeMutableBytes { outBuf in
            data.withUnsafeBytes { dataBuf in
                key.withUnsafeBytes { keyBuf in
                    iv.withUnsafeBytes { ivBuf in
                        CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES128),
                                CCOptions(kCCOptionPKCS7Padding),
                                keyBuf.baseAddress, key.count,
                                ivBuf.baseAddress,
                                dataBuf.baseAddress, data.count,
                                outBuf.baseAddress, out.count, &outLen)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw BackupError.malformed("AES-CBC 解密失败：\(status)") }
        return out.prefix(outLen)
    }

    static func encrypt(_ data: Data, key: Data, iv: Data) throws -> Data {
        var out = Data(count: data.count + kCCBlockSizeAES128)
        var outLen = 0
        let status = out.withUnsafeMutableBytes { outBuf in
            data.withUnsafeBytes { dataBuf in
                key.withUnsafeBytes { keyBuf in
                    iv.withUnsafeBytes { ivBuf in
                        CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES128),
                                CCOptions(kCCOptionPKCS7Padding),
                                keyBuf.baseAddress, key.count,
                                ivBuf.baseAddress,
                                dataBuf.baseAddress, data.count,
                                outBuf.baseAddress, out.count, &outLen)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw BackupError.malformed("AES-CBC 加密失败：\(status)") }
        return out.prefix(outLen)
    }
}

// MARK: - 简单 zip 读取（用于第三方备份）

enum ZipReader {
    /// 用系统解压能力读 zip 条目（不引第三方库）
    static func entries(_ data: Data) throws -> [(String, Data)] {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("zip")
        try data.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dest) }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-qq", "-o", tmp.path, "-d", dest.path]
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else { throw BackupError.malformed("zip 解压失败") }

        var results: [(String, Data)] = []
        if let en = FileManager.default.enumerator(at: dest, includingPropertiesForKeys: nil) {
            for case let url as URL in en {
                guard let content = try? Data(contentsOf: url) else { continue }
                results.append((url.lastPathComponent, content))
            }
        }
        return results
    }
}

// MARK: - Hex 辅助

extension Data {
    init?(hexString: String) {
        let clean = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count % 2 == 0 else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(clean.count / 2)
        var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            guard let b = UInt8(clean[idx..<next], radix: 16) else { return nil }
            bytes.append(b)
            idx = next
        }
        self = Data(bytes)
    }
}
