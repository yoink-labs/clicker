import Foundation

// A minimal protobuf wire-format encoder and decoder: just what the Android TV
// Remote Service v2 messages need (varints and length-delimited fields,
// including nested messages). Written from the protobuf encoding spec
// (https://protobuf.dev/programming-guides/encoding/); no generated code.

enum ProtobufError: Error, Equatable, Sendable {
    case truncated
    case malformedVarint
    case unsupportedWireType(UInt8)
    case frameTooLarge(Int)
}

enum ProtoWireType: UInt8, Sendable {
    case varint = 0
    case fixed64 = 1
    case lengthDelimited = 2
    case fixed32 = 5
}

enum ProtoVarint {
    static func encode(_ value: UInt64) -> Data {
        var value = value
        var bytes = Data()
        while value >= 0x80 {
            bytes.append(UInt8(value & 0x7F) | 0x80)
            value >>= 7
        }
        bytes.append(UInt8(value))
        return bytes
    }

    /// Reads a varint at `index`, advancing it. Returns nil when the data ends
    /// mid-varint (more bytes may still arrive); throws when it can never be
    /// valid (longer than 10 bytes).
    static func decode(_ data: Data, at index: inout Int) throws -> UInt64? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        var cursor = index
        while true {
            guard cursor < data.endIndex else { return nil }
            let byte = data[cursor]
            cursor += 1
            if shift == 63, byte > 1 {
                throw ProtobufError.malformedVarint
            }
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 {
                index = cursor
                return result
            }
            shift += 7
            if shift > 63 {
                throw ProtobufError.malformedVarint
            }
        }
    }
}

/// Builds one message. Fields are written in call order; callers write them
/// in field-number order like a standard encoder would.
struct ProtoWriter: Sendable {
    private(set) var data = Data()

    init() {}

    private mutating func tag(_ field: Int, _ type: ProtoWireType) {
        data.append(ProtoVarint.encode(UInt64(field << 3) | UInt64(type.rawValue)))
    }

    /// Unsigned varint (uint32, uint64, enum with non-negative values).
    mutating func uint(_ field: Int, _ value: UInt64) {
        tag(field, .varint)
        data.append(ProtoVarint.encode(value))
    }

    /// `int32` / `int64`: negative values are sign-extended to 64 bits, as
    /// protobuf requires (10 bytes on the wire).
    mutating func int(_ field: Int, _ value: Int64) {
        uint(field, UInt64(bitPattern: value))
    }

    mutating func bool(_ field: Int, _ value: Bool) {
        uint(field, value ? 1 : 0)
    }

    mutating func bytes(_ field: Int, _ value: Data) {
        tag(field, .lengthDelimited)
        data.append(ProtoVarint.encode(UInt64(value.count)))
        data.append(value)
    }

    mutating func string(_ field: Int, _ value: String) {
        bytes(field, Data(value.utf8))
    }

    mutating func message(_ field: Int, _ build: (inout ProtoWriter) -> Void) {
        var nested = ProtoWriter()
        build(&nested)
        bytes(field, nested.data)
    }

    // proto3 omits fields that hold their default value.

    mutating func proto3Int(_ field: Int, _ value: Int64) {
        if value != 0 { int(field, value) }
    }

    mutating func proto3String(_ field: Int, _ value: String) {
        if !value.isEmpty { string(field, value) }
    }
}

enum ProtoValue: Equatable, Sendable {
    case varint(UInt64)
    case fixed64(UInt64)
    case lengthDelimited(Data)
    case fixed32(UInt32)
}

/// A decoded message: every field in wire order. Unknown fields are kept and
/// simply never asked for.
struct ProtoMessage: Equatable, Sendable {
    let fields: [(number: Int, value: ProtoValue)]

    static func == (lhs: ProtoMessage, rhs: ProtoMessage) -> Bool {
        lhs.fields.count == rhs.fields.count
            && zip(lhs.fields, rhs.fields).allSatisfy { $0.number == $1.number && $0.value == $1.value }
    }

    init(_ data: Data) throws {
        let data = Data(data)  // rebase indices to zero
        var fields: [(Int, ProtoValue)] = []
        var index = 0
        while index < data.count {
            guard let key = try ProtoVarint.decode(data, at: &index) else {
                throw ProtobufError.truncated
            }
            let number = Int(key >> 3)
            guard let type = ProtoWireType(rawValue: UInt8(key & 0x7)) else {
                throw ProtobufError.unsupportedWireType(UInt8(key & 0x7))
            }
            switch type {
            case .varint:
                guard let value = try ProtoVarint.decode(data, at: &index) else {
                    throw ProtobufError.truncated
                }
                fields.append((number, .varint(value)))
            case .fixed64:
                guard index + 8 <= data.count else { throw ProtobufError.truncated }
                var value: UInt64 = 0
                for offset in (0..<8).reversed() {
                    value = (value << 8) | UInt64(data[index + offset])
                }
                index += 8
                fields.append((number, .fixed64(value)))
            case .fixed32:
                guard index + 4 <= data.count else { throw ProtobufError.truncated }
                var value: UInt32 = 0
                for offset in (0..<4).reversed() {
                    value = (value << 8) | UInt32(data[index + offset])
                }
                index += 4
                fields.append((number, .fixed32(value)))
            case .lengthDelimited:
                guard let length = try ProtoVarint.decode(data, at: &index) else {
                    throw ProtobufError.truncated
                }
                guard length <= UInt64(data.count - index) else { throw ProtobufError.truncated }
                let end = index + Int(length)
                fields.append((number, .lengthDelimited(data.subdata(in: index..<end))))
                index = end
            }
        }
        self.fields = fields
    }

    func has(_ number: Int) -> Bool {
        fields.contains { $0.number == number }
    }

    /// The last occurrence wins, matching protobuf's rule for singular fields.
    private func last(_ number: Int) -> ProtoValue? {
        fields.last { $0.number == number }?.value
    }

    func uint(_ number: Int) -> UInt64? {
        if case .varint(let value) = last(number) { return value }
        return nil
    }

    /// `int32` field: truncates the 64-bit varint like protobuf does.
    func int32(_ number: Int) -> Int32? {
        uint(number).map { Int32(truncatingIfNeeded: Int64(bitPattern: $0)) }
    }

    func bool(_ number: Int) -> Bool? {
        uint(number).map { $0 != 0 }
    }

    func bytes(_ number: Int) -> Data? {
        if case .lengthDelimited(let value) = last(number) { return value }
        return nil
    }

    func string(_ number: Int) -> String? {
        bytes(number).map { String(decoding: $0, as: UTF8.self) }
    }

    func message(_ number: Int) throws -> ProtoMessage? {
        try bytes(number).map { try ProtoMessage($0) }
    }
}

/// Android TV Remote messages travel as `varint(length) || message`.
enum ProtoFrame {
    /// Messages here are tiny; anything bigger than this is a broken stream.
    static let maximumLength = 1 << 20

    static func frame(_ message: Data) -> Data {
        var framed = ProtoVarint.encode(UInt64(message.count))
        framed.append(message)
        return framed
    }
}

/// Collects bytes from the socket and hands out complete frames. A read can
/// end anywhere, including inside the length varint.
struct ProtoFrameBuffer: Sendable {
    private var buffer = Data()

    init() {}

    var bufferedByteCount: Int { buffer.count }

    mutating func append(_ data: Data) {
        buffer.append(data)
    }

    mutating func nextFrame() throws -> Data? {
        var index = 0
        guard let length = try ProtoVarint.decode(buffer, at: &index) else {
            return nil
        }
        guard length <= UInt64(ProtoFrame.maximumLength) else {
            throw ProtobufError.frameTooLarge(Int(clamping: length))
        }
        let end = index + Int(length)
        guard buffer.count >= end else { return nil }
        let frame = buffer.subdata(in: index..<end)
        buffer = buffer.subdata(in: end..<buffer.count)
        return frame
    }
}
