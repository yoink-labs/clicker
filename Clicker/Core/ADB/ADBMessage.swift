import Foundation

/// The 24-byte packet framing every ADB connection uses. Commands are four
/// ASCII bytes in little-endian order; the magic is the command inverted.
struct ADBMessage: Equatable, Sendable {
    enum Command: UInt32, Sendable {
        case cnxn = 0x4E58_4E43
        case auth = 0x4854_5541
        case open = 0x4E45_504F
        case okay = 0x5941_4B4F
        case clse = 0x4553_4C43
        case wrte = 0x4554_5257
    }

    struct Header: Equatable, Sendable {
        let command: Command
        let arg0: UInt32
        let arg1: UInt32
        let length: UInt32
        let checksum: UInt32
        let magic: UInt32
    }

    static let headerSize = 24
    static let version: UInt32 = 0x0100_0001
    static let maxPayload: UInt32 = 256 * 1024
    static let authToken: UInt32 = 1
    static let authSignature: UInt32 = 2
    static let authPublicKey: UInt32 = 3

    let command: Command
    let arg0: UInt32
    let arg1: UInt32
    let payload: Data

    var encoded: Data {
        var data = Data(capacity: Self.headerSize + payload.count)
        data.appendLittleEndian(command.rawValue)
        data.appendLittleEndian(arg0)
        data.appendLittleEndian(arg1)
        data.appendLittleEndian(UInt32(payload.count))
        data.appendLittleEndian(Self.checksum(payload))
        data.appendLittleEndian(command.rawValue ^ 0xFFFF_FFFF)
        data.append(payload)
        return data
    }

    static func checksum(_ payload: Data) -> UInt32 {
        payload.reduce(0) { $0 &+ UInt32($1) }
    }

    static func decodeHeader(_ data: Data) -> Header? {
        guard data.count >= headerSize else { return nil }
        let raw = data.uint32(at: 0)
        guard let command = Command(rawValue: raw) else { return nil }
        let header = Header(
            command: command,
            arg0: data.uint32(at: 4),
            arg1: data.uint32(at: 8),
            length: data.uint32(at: 12),
            checksum: data.uint32(at: 16),
            magic: data.uint32(at: 20)
        )
        guard header.magic == raw ^ 0xFFFF_FFFF else { return nil }
        guard header.length <= maxPayload else { return nil }
        return header
    }

    static func decode(_ data: Data) -> ADBMessage? {
        guard let header = decodeHeader(data) else { return nil }
        let end = headerSize + Int(header.length)
        guard data.count >= end else { return nil }
        let payload = Data(data[headerSize..<end])
        guard checksum(payload) == header.checksum else { return nil }
        return ADBMessage(
            command: header.command,
            arg0: header.arg0,
            arg1: header.arg1,
            payload: payload
        )
    }
}

extension Data {
    mutating func appendLittleEndian(_ value: UInt32) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }

    func uint32(at offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= count else { return 0 }
        return withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
        }
    }
}
