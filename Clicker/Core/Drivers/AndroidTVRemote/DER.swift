import Foundation

// Just enough ASN.1 DER to build one self-signed X.509 v3 certificate and to
// read an RSA public key back out (X.690 / RFC 5280).

enum DER {
    static func length(_ count: Int) -> Data {
        if count < 0x80 {
            return Data([UInt8(count)])
        }
        var bytes: [UInt8] = []
        var value = count
        while value > 0 {
            bytes.insert(UInt8(value & 0xFF), at: 0)
            value >>= 8
        }
        return Data([0x80 | UInt8(bytes.count)] + bytes)
    }

    static func tlv(_ tag: UInt8, _ content: Data) -> Data {
        var data = Data([tag])
        data.append(length(content.count))
        data.append(content)
        return data
    }

    static func sequence(_ items: [Data]) -> Data {
        tlv(0x30, items.reduce(into: Data()) { $0.append($1) })
    }

    static func set(_ items: [Data]) -> Data {
        tlv(0x31, items.reduce(into: Data()) { $0.append($1) })
    }

    /// A non-negative INTEGER from unsigned big-endian bytes: leading zeros
    /// trimmed, then one zero added back if the top bit is set.
    static func unsignedInteger(_ bytes: Data) -> Data {
        var trimmed = [UInt8](bytes.drop { $0 == 0 })
        if trimmed.isEmpty { trimmed = [0] }
        if trimmed[0] & 0x80 != 0 { trimmed.insert(0, at: 0) }
        return tlv(0x02, Data(trimmed))
    }

    static func integer(_ value: Int) -> Data {
        precondition(value >= 0)
        var bytes: [UInt8] = []
        var remaining = value
        repeat {
            bytes.insert(UInt8(remaining & 0xFF), at: 0)
            remaining >>= 8
        } while remaining > 0
        return unsignedInteger(Data(bytes))
    }

    static func objectIdentifier(_ arcs: [UInt64]) -> Data {
        precondition(arcs.count >= 2)
        var body = Data(base128(arcs[0] * 40 + arcs[1]))
        for arc in arcs.dropFirst(2) {
            body.append(contentsOf: base128(arc))
        }
        return tlv(0x06, body)
    }

    private static func base128(_ value: UInt64) -> [UInt8] {
        var bytes = [UInt8(value & 0x7F)]
        var remaining = value >> 7
        while remaining > 0 {
            bytes.insert(UInt8(remaining & 0x7F) | 0x80, at: 0)
            remaining >>= 7
        }
        return bytes
    }

    static let null = Data([0x05, 0x00])

    static func utf8String(_ value: String) -> Data {
        tlv(0x0C, Data(value.utf8))
    }

    static func bitString(_ bytes: Data) -> Data {
        var content = Data([0])  // no unused bits
        content.append(bytes)
        return tlv(0x03, content)
    }

    static func octetString(_ bytes: Data) -> Data {
        tlv(0x04, bytes)
    }

    static func boolean(_ value: Bool) -> Data {
        Data([0x01, 0x01, value ? 0xFF : 0x00])
    }

    /// `[n] EXPLICIT`, constructed context-specific.
    static func explicit(_ number: UInt8, _ content: Data) -> Data {
        tlv(0xA0 | number, content)
    }

    /// RFC 5280 §4.1.2.5: UTCTime through 2049, GeneralizedTime from 2050.
    static func time(_ date: Date) -> Data {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = parts.year ?? 1970
        let rest = [parts.month, parts.day, parts.hour, parts.minute, parts.second]
            .map { String(format: "%02d", $0 ?? 0) }
            .joined()
        if year < 2050 {
            return tlv(0x17, Data((String(format: "%02d", year % 100) + rest + "Z").utf8))
        }
        return tlv(0x18, Data((String(format: "%04d", year) + rest + "Z").utf8))
    }
}

/// Reads DER TLVs from a buffer.
struct DERReader {
    private let data: Data
    private var index: Int

    init(_ data: Data) {
        self.data = Data(data)
        self.index = 0
    }

    var isEmpty: Bool { index >= data.count }

    /// Everything not yet read.
    var remaining: Data { data.subdata(in: index..<data.count) }

    /// Reads one element with the given tag and returns a reader over its
    /// contents.
    mutating func read(tag: UInt8) throws -> DERReader {
        guard index < data.count, data[index] == tag else {
            throw AndroidTVPairingError.malformedKey
        }
        index += 1
        guard index < data.count else { throw AndroidTVPairingError.malformedKey }
        let first = data[index]
        index += 1
        var length = 0
        if first & 0x80 == 0 {
            length = Int(first)
        } else {
            let count = Int(first & 0x7F)
            guard count > 0, count <= 4, index + count <= data.count else {
                throw AndroidTVPairingError.malformedKey
            }
            for _ in 0..<count {
                length = (length << 8) | Int(data[index])
                index += 1
            }
        }
        guard length <= data.count - index else { throw AndroidTVPairingError.malformedKey }
        let content = data.subdata(in: index..<index + length)
        index += length
        return DERReader(content)
    }
}

/// A self-signed X.509 v3 certificate for an RSA key, subject = issuer =
/// `CN=<commonName>`, signed sha256WithRSAEncryption.
enum SelfSignedCertificate {
    static let sha256WithRSA = DER.sequence([DER.objectIdentifier([1, 2, 840, 113549, 1, 1, 11]), DER.null])
    static let rsaEncryption = DER.sequence([DER.objectIdentifier([1, 2, 840, 113549, 1, 1, 1]), DER.null])

    static func name(commonName: String) -> Data {
        DER.sequence([
            DER.set([
                DER.sequence([DER.objectIdentifier([2, 5, 4, 3]), DER.utf8String(commonName)])
            ])
        ])
    }

    /// The to-be-signed part. `publicKey` is the PKCS#1 `RSAPublicKey` DER.
    static func tbsCertificate(
        commonName: String,
        publicKey: Data,
        serial: Data,
        notBefore: Date,
        notAfter: Date
    ) -> Data {
        let subjectPublicKeyInfo = DER.sequence([rsaEncryption, DER.bitString(publicKey)])
        // basicConstraints (critical): not a CA.
        let basicConstraints = DER.sequence([
            DER.objectIdentifier([2, 5, 29, 19]),
            DER.boolean(true),
            DER.octetString(DER.sequence([]))
        ])
        return DER.sequence([
            DER.explicit(0, DER.integer(2)),  // v3
            DER.unsignedInteger(serial),
            sha256WithRSA,
            name(commonName: commonName),
            DER.sequence([DER.time(notBefore), DER.time(notAfter)]),
            name(commonName: commonName),
            subjectPublicKeyInfo,
            DER.explicit(3, DER.sequence([basicConstraints]))
        ])
    }

    static func certificate(tbs: Data, signature: Data) -> Data {
        DER.sequence([tbs, sha256WithRSA, DER.bitString(signature)])
    }
}
