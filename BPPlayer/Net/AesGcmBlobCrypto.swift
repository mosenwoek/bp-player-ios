//
//  AesGcmBlobCrypto.swift
//  BP Player for iOS
//
//  Capy/Yumilo 备份的 AES-GCM 解密。
//  对应 Android: CapyBackup.decryptWith() / decryptAny()
//
//  布局：nonce(12) || ciphertext || tag(16)，整体 base64。
//  密钥是项目里硬编码的固定 key（多组，逐个尝试）。
//

import Foundation
import CryptoKit

enum AesGcmBlobCrypto {

    /// CapyApp / Yumilo 用的固定密钥组
    private static let keys: [Data] = [
        "3059ec04e726ad0fc27808d4dfec227bedb21c930165bf3534a8eca89665f928",
        "c25e1563a935bf7be1a556438537bc91",
        "c2331b201e307aba9abdfce1cda18ac455d07d78ef48f2e70e536ddc3dd20961",
        "197022e432b77c3aea4f9e8c9e49e89f91c663dcbd2f7e56c3fd1511fd68a954"
    ].compactMap { Data(hexString: $0) }

    /// 解密，密钥逐个试
    static func decrypt(_ raw: Data) throws -> Data {
        guard raw.count > 12 + 16 else {
            throw BackupError.malformed("Capy: 密文长度不足")
        }
        let nonce = Data(raw.prefix(12))
        let body = raw.dropFirst(12)
        let ciphertext = Data(body.dropLast(16))
        let tag = Data(body.suffix(16))
        guard !ciphertext.isEmpty, tag.count == 16 else {
            throw BackupError.malformed("Capy: 密文切分失败")
        }

        var lastError: Error?
        for keyData in keys {
            // AES-128 / AES-256 都试
            for keyLen in [keyData.count, 16, 32] where keyLen <= keyData.count {
                let key = keyData.prefix(keyLen)
                guard let box = try? AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonce),
                                                       ciphertext: ciphertext, tag: tag),
                      let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key)) else {
                    continue
                }
                return plain
            }
        }
        throw lastError ?? BackupError.malformed("Capy: 所有密钥均解密失败")
    }
}
