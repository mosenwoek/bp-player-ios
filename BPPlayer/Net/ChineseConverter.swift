//
//  ChineseConverter.swift
//  BP Player for iOS
//
//  简繁转换。照搬 Android: ChineseConverter.java + assets/opencc/*.gz
//
//  四个词典文件（与 APK 完全一致）：
//    STCharacters.txt.gz  简 → 繁 单字
//    STPhrases.txt.gz     简 → 繁 词组
//    TSCharacters.txt.gz  繁 → 简 单字
//    TSPhrases.txt.gz     繁 → 简 词组
//
//  加载顺序与算法同原版：先按最长匹配替换词组，再逐字替换。
//

import Foundation

public enum ConversionMode: Int, Sendable {
    case none = 0
    case simplified = 1   // 转简体
    case traditional = 2  // 转繁体
}

public final class ChineseConverter {

    public static let shared = ChineseConverter()

    private var stChars: [String: String]?
    private var stPhrases: [String: String]?
    private var tsChars: [String: String]?
    private var tsPhrases: [String: String]?
    private var loaded = false
    private var maxPhraseLength = 1

    private init() {}

    /// 首次调用要放在后台线程（原版注释同样要求）
    public func loadIfNeeded() throws {
        guard !loaded else { return }
        try load(&stChars, "STCharacters")
        try load(&stPhrases, "STPhrases")
        try load(&tsChars, "TSCharacters")
        try load(&tsPhrases, "TSPhrases")

        maxPhraseLength = [stPhrases, tsPhrases]
            .compactMap { $0?.keys.map(\.count).max() }
            .max() ?? 1
        loaded = true
    }

    /// gz 文件解析：每行 "词 候选1 候选2"，取第一候选（原版同样只取首选）
    private func load(_ target: inout [String: String]?, _ name: String) throws {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt.gz",
                                        subdirectory: "AndroidAssets/opencc")
                ?? Bundle.main.url(forResource: name, withExtension: "txt.gz")
                ?? Bundle.main.url(forResource: name, withExtension: "txt",
                                   subdirectory: "AndroidAssets/opencc") else {
            throw ConversionError.missingDictionary(name)
        }

        var data = try Data(contentsOf: url)
        // gz 魔数 1f 8b
        if data.count > 2, data[0] == 0x1f, data[1] == 0x8b {
            data = try GzipDecoder.decompress(data)
        }

        guard let text = String(data: data, encoding: .utf8) else {
            throw ConversionError.badDictionary(name)
        }

        var map: [String: String] = [:]
        map.reserveCapacity(20_000)
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t")
            guard parts.count >= 2 else { continue }
            let key = String(parts[0]).trimmingCharacters(in: .whitespaces)
            let value = String(parts[1]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !value.isEmpty, key != value else { continue }
            map[key] = value
        }
        target = map
    }

    // MARK: 转换

    /// 按最长短语优先替换，再处理剩余单字
    public func convert(_ text: String, mode: ConversionMode) -> String {
        guard mode != .none, loaded, !text.isEmpty else { return text }
        let chars = mode == .simplified ? tsChars : stChars
        let phrases = mode == .simplified ? tsPhrases : stPhrases
        guard chars != nil || phrases != nil else { return text }

        var output = ""
        var index = text.startIndex

        while index < text.endIndex {
            var matched = false

            // 从最长候选长度往下试短语
            var length = min(maxPhraseLength, text.distance(from: index, to: text.endIndex))
            while length > 1 {
                let end = text.index(index, offsetBy: length)
                let candidate = String(text[index..<end])
                if let replacement = phrases?[candidate] {
                    output += replacement
                    index = end
                    matched = true
                    break
                }
                length -= 1
            }

            if !matched {
                let current = text[index]
                let key = String(current)
                if let replacement = chars?[key] {
                    output += replacement
                } else {
                    output += key
                }
                index = text.index(after: index)
            }
        }
        return output
    }

    public var isLoaded: Bool { loaded }

    public enum ConversionError: LocalizedError {
        case missingDictionary(String)
        case badDictionary(String)

        public var errorDescription: String? {
            switch self {
            case let .missingDictionary(n): return "缺少词典文件：\(n)"
            case let .badDictionary(n): return "词典解析失败：\(n)"
            }
        }
    }
}

// MARK: - gzip 解压

import zlib

enum GzipDecoder {
    /// gzip 有 header/trailer，用 zlib 的 inflateInit2(16+MAX_WBITS) 解
    static func decompress(_ data: Data) throws -> Data {
        guard !data.isEmpty else { return data }

        var stream = z_stream()
        var status = inflateInit2_(&stream, 16 + MAX_WBITS, ZLIB_VERSION,
                                   Int32(MemoryLayout<z_stream>.size))
        guard status == Z_OK else {
            throw NSError(domain: "BPGzip", code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "inflateInit2 失败"])
        }
        defer { inflateEnd(&stream) }

        var output = Data()
        let chunkSize = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let result: Data? = data.withUnsafeBytes { raw -> Data? in
            guard let src = raw.bindMemory(to: Bytef.self).baseAddress else { return nil }
            stream.next_in = UnsafeMutablePointer(mutating: src)
            stream.avail_in = uInt(data.count)

            repeat {
                let ok: Bool = buffer.withUnsafeMutableBytes { dst in
                    stream.next_out = dst.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    let r = inflate(&stream, Z_NO_FLUSH)
                    if r != Z_OK && r != Z_STREAM_END { return false }
                    let produced = chunkSize - Int(stream.avail_out)
                    if produced > 0 { output.append(contentsOf: dst.prefix(produced)) }
                    return r == Z_STREAM_END
                }
                if ok { return output }
            } while stream.avail_in > 0
            return output
        }

        guard let result, !result.isEmpty else {
            throw NSError(domain: "BPGzip", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "gzip 解压失败"])
        }
        return result
    }
}

// MARK: - 偏好

@MainActor
public final class ConversionPrefs: ObservableObject {
    @Published public var mode: ConversionMode {
        didSet { UserDefaults.standard.set(Int(mode.rawValue), forKey: "bp.conversion.mode") }
    }

    public init() {
        let raw = UserDefaults.standard.integer(forKey: "bp.conversion.mode")
        mode = ConversionMode(rawValue: raw) ?? .none
    }

    public func convert(_ text: String) -> String {
        ChineseConverter.shared.convert(text, mode: mode)
    }
}
