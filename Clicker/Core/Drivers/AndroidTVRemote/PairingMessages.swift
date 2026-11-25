import Foundation

// The pairing ("polo") messages on port 6467. Field numbers follow
// `polo.proto` from AOSP `external/google-tv-pairing-protocol` (Apache-2.0),
// as also used by androidtvremote2 (Apache-2.0). Every message is an
// `OuterMessage` with the payload in one optional field.
//
// Untested against real hardware: the bytes are checked against hand-computed
// encodings in the unit tests only.

enum PoloStatus: UInt64, Sendable {
    case ok = 200
    case error = 400
    case badConfiguration = 401
    case badSecret = 402
}

enum PoloEncodingType: UInt64, Sendable {
    case hexadecimal = 3
}

enum PoloRole: UInt64, Sendable {
    case input = 1
}

enum PoloMessages {
    /// What androidtvremote2 sends; the original polo library used 1.
    static let protocolVersion: UInt64 = 2
    static let codeLength: UInt64 = 6

    private enum Field {
        static let protocolVersion = 1
        static let status = 2
        static let pairingRequest = 10
        static let pairingRequestAck = 11
        static let options = 20
        static let configuration = 30
        static let configurationAck = 31
        static let secret = 40
        static let secretAck = 41
    }

    private static func outer(_ build: (inout ProtoWriter) -> Void) -> Data {
        var writer = ProtoWriter()
        writer.uint(Field.protocolVersion, protocolVersion)
        writer.uint(Field.status, PoloStatus.ok.rawValue)
        build(&writer)
        return writer.data
    }

    static func pairingRequest(serviceName: String, clientName: String) -> Data {
        outer { writer in
            writer.message(Field.pairingRequest) { request in
                request.string(1, serviceName)
                request.string(2, clientName)
            }
        }
    }

    /// We take the input role: the TV shows a 6-digit hex code, we type it.
    static func options() -> Data {
        outer { writer in
            writer.message(Field.options) { options in
                options.message(1) { encoding in  // input_encodings
                    encoding.uint(1, PoloEncodingType.hexadecimal.rawValue)
                    encoding.uint(2, codeLength)
                }
                options.uint(3, PoloRole.input.rawValue)  // preferred_role
            }
        }
    }

    static func configuration() -> Data {
        outer { writer in
            writer.message(Field.configuration) { configuration in
                configuration.message(1) { encoding in
                    encoding.uint(1, PoloEncodingType.hexadecimal.rawValue)
                    encoding.uint(2, codeLength)
                }
                configuration.uint(2, PoloRole.input.rawValue)  // client_role
            }
        }
    }

    static func secret(_ secret: Data) -> Data {
        outer { writer in
            writer.message(Field.secret) { message in
                message.bytes(1, secret)
            }
        }
    }

    enum Inbound: Equatable, Sendable {
        case pairingRequestAck(serverName: String?)
        case options
        case configurationAck
        case secretAck
        case other
    }

    struct Reply: Equatable, Sendable {
        /// The raw status; anything but 200 is a fault.
        let status: UInt64
        let message: Inbound

        var isOK: Bool { status == PoloStatus.ok.rawValue }
    }

    static func parse(_ data: Data) throws -> Reply {
        let outer = try ProtoMessage(data)
        let status = outer.uint(Field.status) ?? 0
        let message: Inbound
        if outer.has(Field.pairingRequestAck) {
            let ack = try outer.message(Field.pairingRequestAck)
            message = .pairingRequestAck(serverName: ack?.string(1))
        } else if outer.has(Field.options) {
            message = .options
        } else if outer.has(Field.configurationAck) {
            message = .configurationAck
        } else if outer.has(Field.secretAck) {
            message = .secretAck
        } else {
            message = .other
        }
        return Reply(status: status, message: message)
    }
}
