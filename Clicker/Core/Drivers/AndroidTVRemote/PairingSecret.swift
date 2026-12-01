import CryptoKit
import Foundation
import Security

enum AndroidTVPairingError: Error, Equatable, Sendable {
    case notRSAKey
    case malformedKey
    case malformedCode
}

/// An RSA public key as the two unsigned big-endian integers the pairing
/// secret hashes. No sign byte, no leading zeros: a 2048-bit modulus is
/// exactly 256 bytes and 65537 is `01 00 01`.
struct RSAPublicComponents: Equatable, Sendable {
    let modulus: Data
    let exponent: Data

    init(modulus: Data, exponent: Data) {
        self.modulus = Self.stripped(modulus)
        self.exponent = Self.stripped(exponent)
    }

    /// Parses PKCS#1 `RSAPublicKey ::= SEQUENCE { modulus INTEGER,
    /// publicExponent INTEGER }`, which is what
    /// `SecKeyCopyExternalRepresentation` returns for an RSA public key.
    init(pkcs1 der: Data) throws {
        var reader = DERReader(der)
        var sequence = try reader.read(tag: 0x30)
        let modulus = try sequence.read(tag: 0x02)
        let exponent = try sequence.read(tag: 0x02)
        guard !modulus.isEmpty, !exponent.isEmpty else {
            throw AndroidTVPairingError.malformedKey
        }
        self.init(modulus: modulus.remaining, exponent: exponent.remaining)
    }

    init(publicKey: SecKey) throws {
        guard let attributes = SecKeyCopyAttributes(publicKey) as? [String: Any],
              let type = attributes[kSecAttrKeyType as String] as? String,
              type == (kSecAttrKeyTypeRSA as String)
        else {
            throw AndroidTVPairingError.notRSAKey
        }
        var error: Unmanaged<CFError>?
        guard let der = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            _ = error?.takeRetainedValue()
            throw AndroidTVPairingError.malformedKey
        }
        try self.init(pkcs1: der)
    }

    init(certificate: SecCertificate) throws {
        guard let key = SecCertificateCopyKey(certificate) else {
            throw AndroidTVPairingError.malformedKey
        }
        try self.init(publicKey: key)
    }

    private static func stripped(_ value: Data) -> Data {
        let bytes = [UInt8](value)
        guard let first = bytes.firstIndex(where: { $0 != 0 }) else {
            return Data([0])
        }
        return Data(bytes[first...])
    }
}

/// The polo pairing secret for a 6-character hex code shown by the TV.
///
/// `secret = SHA-256(client modulus ‖ client exponent ‖ server modulus ‖
/// server exponent ‖ code bytes 2…5)`. The first code byte is a check: it
/// must equal `secret[0]`, so a typo is caught before anything is sent.
enum AndroidTVPairingSecret {
    /// Three bytes from six hex characters, or nil. Spaces are ignored and
    /// case does not matter.
    static func codeBytes(_ code: String) -> [UInt8]? {
        let cleaned = code.filter { !$0.isWhitespace }
        guard cleaned.count == 6, cleaned.allSatisfy(\.isHexDigit) else { return nil }
        var bytes: [UInt8] = []
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return bytes
    }

    static func secret(
        client: RSAPublicComponents,
        server: RSAPublicComponents,
        code: String
    ) throws -> Data {
        guard let bytes = codeBytes(code) else {
            throw AndroidTVPairingError.malformedCode
        }
        var hash = SHA256()
        hash.update(data: client.modulus)
        hash.update(data: client.exponent)
        hash.update(data: server.modulus)
        hash.update(data: server.exponent)
        hash.update(data: Data(bytes[1...]))
        return Data(hash.finalize())
    }

    /// The local check: the code's first byte must match the hash.
    static func codeMatches(_ secret: Data, code: String) -> Bool {
        guard let bytes = codeBytes(code), let first = secret.first else { return false }
        return first == bytes[0]
    }
}
