//
//  AESCBC.swift
//  BP Player for iOS
//
//  AES-CBC + PKCS7 加解密，用于第三方备份格式（Hills / Capy）。
//  对应 Android: HillsBackup 里的 Cipher.getInstance("AES/CBC/PKCS5Padding")
//
//  iOS 没有 Process / OpenSSL，CommonCrypto 就是标准答案。
//  注意：Data.withUnsafeMutableBytes 嵌套会触发独占访问（overlapping access），
//  所以这里先 allocate 裸指针，最后一次性构造 Data。
//

import Foundation
import CommonCrypto

enum AESCBCCrypto {

    static func decrypt(_ data: Data, key: Data, iv: Data) throws -> Data {
        try run(data: data, key: key, iv: iv, encrypt: false)
    }

    static func encrypt(_ data: Data, key: Data, iv: Data) throws -> Data {
        try run(data: data, key: key, iv: iv, encrypt: true)
    }

    private static func run(data: Data, key: Data, iv: Data, encrypt: Bool) throws -> Data {
        let capacity = data.count + kCCBlockSizeAES128
        let outPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { outPtr.deallocate() }
        var outLen = 0

        let status = data.withUnsafeBytes { dataBuf -> CCCryptorStatus in
            key.withUnsafeBytes { keyBuf -> CCCryptorStatus in
                iv.withUnsafeBytes { ivBuf -> CCCryptorStatus in
                    CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES128),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBuf.baseAddress, key.count,
                            ivBuf.baseAddress,
                            dataBuf.baseAddress, data.count,
                            outPtr, capacity, &outLen)
                }
            }
        }

        guard status == kCCSuccess else {
            throw BackupError.malformed(encrypt
                ? "AES-CBC 加密失败：\(status)"
                : "AES-CBC 解密失败：\(status)")
        }
        return Data(bytes: outPtr, count: outLen)
    }
}
