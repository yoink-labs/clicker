import Foundation
import Security

/// The public half in the format Android's adbd expects: a 524-byte
/// `RSAPublicKey` blob, base64 encoded, with a name and a trailing NUL on the
/// wire. The Montgomery `n0inv` is filled in; `rr` is zero because Android O
/// and later recompute it from the modulus.
struct ADBPublicKey: Equatable, Sendable {
    let blob: Data

    var base64: String { blob.base64EncodedString() }

    var wire: Data {
        var data = Data((base64 + " clicker@iphone").utf8)
        data.append(0)
        return data
    }

    init(der: Data) throws {
        var index = 0
        guard der.count > 2, der[0] == 0x30 else {
            throw ADBError.authFailed
        }
        index = 1
        _ = try Self.readLength(der, &index)

        guard index < der.count, der[index] == 0x02 else {
            throw ADBError.authFailed
        }
        index += 1
        let modulusLength = try Self.readLength(der, &index)
        guard modulusLength > 0, index + modulusLength <= der.count else {
            throw ADBError.authFailed
        }
        var modulus = Data(der[index..<index + modulusLength])
        index += modulusLength

        guard index < der.count, der[index] == 0x02 else {
            throw ADBError.authFailed
        }
        index += 1
        let exponentLength = try Self.readLength(der, &index)
        guard exponentLength > 0, exponentLength <= 4, index + exponentLength <= der.count else {
            throw ADBError.authFailed
        }

        var exponent: UInt32 = 0
        for byte in der[index..<index + exponentLength] {
            exponent = (exponent << 8) | UInt32(byte)
        }

        while modulus.first == 0 {
            modulus.removeFirst()
        }
        guard !modulus.isEmpty, modulus.count <= 256 else {
            throw ADBError.authFailed
        }

        var littleEndianModulus = Data(modulus.reversed())
        littleEndianModulus.append(
            contentsOf: [UInt8](repeating: 0, count: 256 - littleEndianModulus.count)
        )

        let n0 = littleEndianModulus.uint32(at: 0)
        let n0inv = Self.negativeInverseMod2_32(n0)

        var blob = Data(capacity: 524)
        blob.appendLittleEndian(64)
        blob.appendLittleEndian(n0inv)
        blob.append(littleEndianModulus)
        blob.append(Data(repeating: 0, count: 256))
        blob.appendLittleEndian(exponent)
        self.blob = blob
    }

    private static func readLength(_ data: Data, _ index: inout Int) throws -> Int {
        guard index < data.count else {
            throw ADBError.authFailed
        }
        let first = data[index]
        index += 1
        if first & 0x80 == 0 {
            return Int(first)
        }
        let byteCount = Int(first & 0x7F)
        guard byteCount > 0, byteCount <= 4, index + byteCount <= data.count else {
            throw ADBError.authFailed
        }
        var length = 0
        for _ in 0..<byteCount {
            length = (length << 8) | Int(data[index])
            index += 1
        }
        return length
    }

    /// `-(n0^-1) mod 2^32` for an odd `n0`, by Hensel lifting.
    private static func negativeInverseMod2_32(_ value: UInt32) -> UInt32 {
        var inverse = value
        for _ in 0..<4 {
            inverse = inverse &* (2 &- value &* inverse)
        }
        return 0 &- inverse
    }
}

/// The long-lived ADB identity. The private key lives in the Keychain, so the
/// TV only asks for permission once. The public half is derived on demand.
final class ADBKey: @unchecked Sendable {
    let privateKey: SecKey
    let publicKey: ADBPublicKey

    private static let tag = "dev.yoinklabs.clicker.adb.key"

    static func loadOrCreate() throws -> ADBKey {
        if let existing = load() {
            if let key = try? ADBKey(privateKey: existing) {
                return key
            }
            delete()
        }
        let created = try create()
        return try ADBKey(privateKey: created)
    }

    private init(privateKey: SecKey) throws {
        guard let publicSec = SecKeyCopyPublicKey(privateKey) else {
            throw ADBError.authFailed
        }
        var error: Unmanaged<CFError>?
        guard let derCF = SecKeyCopyExternalRepresentation(publicSec, &error) else {
            throw ADBError.keychain(
                error?.takeRetainedValue().localizedDescription ?? "No public key."
            )
        }
        self.privateKey = privateKey
        self.publicKey = try ADBPublicKey(der: derCF as Data)
    }

    func sign(_ token: Data) throws -> Data {
        let algorithm = SecKeyAlgorithm.rsaSignatureMessagePKCS1v15SHA1
        guard SecKeyIsAlgorithmSupported(privateKey, .sign, algorithm) else {
            throw ADBError.authFailed
        }
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            privateKey,
            algorithm,
            token as CFData,
            &error
        ) else {
            throw ADBError.authFailed
        }
        return signature as Data
    }

    // MARK: - Keychain

    private static var tagData: Data { Data(tag.utf8) }

    private static func load() -> SecKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tagData,
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecReturnRef as String: true
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let item
        else {
            return nil
        }
        return (item as! SecKey)
    }

    private static func create() throws -> SecKey {
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: tagData,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ]
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw ADBError.keychain(
                error?.takeRetainedValue().localizedDescription ?? "Could not create a key."
            )
        }
        return key
    }

    private static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tagData,
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA
        ]
        SecItemDelete(query as CFDictionary)
    }
}
