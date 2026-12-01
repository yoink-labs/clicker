import Foundation

/// Maps Clicker commands to Roku External Control Protocol (ECP) key names.
/// Key names come from Roku's ECP docs; they are case sensitive.
enum RokuKeyMapper {
    /// The `/keypress/<Key>` name for a single key, or nil when Roku has no
    /// matching key. Text and app launches use their own paths.
    static func key(for command: TVCommand) -> String? {
        switch command {
        case .up: "Up"
        case .down: "Down"
        case .left: "Left"
        case .right: "Right"
        case .select: "Select"
        case .back: "Back"
        case .home: "Home"
        // The * key opens the options menu, which is the closest thing to both.
        case .menu, .info: "Info"
        case .search: "Search"
        case .volumeUp: "VolumeUp"
        case .volumeDown: "VolumeDown"
        case .mute: "VolumeMute"
        case .channelUp: "ChannelUp"
        case .channelDown: "ChannelDown"
        // Roku has one play key and it toggles.
        case .playPause, .play, .pause: "Play"
        case .rewind: "Rev"
        case .fastForward: "Fwd"
        case .power: "Power"
        case .powerOff: "PowerOff"
        case .backspace: "Backspace"
        case .enter: "Enter"
        case .digit(let value):
            (0...9).contains(value) ? literalKey(for: Character(String(value))) : nil
        // No ECP key for these. Input has only direct keys (InputHDMI1 and
        // so on), not a cycle key; InstantReplay is a skip back, not previous.
        case .guide, .settings, .input, .stop, .previous, .next, .color:
            nil
        case .launchApp, .text:
            nil
        }
    }

    /// Whether the Roku can act on this command. `info` is nil before the
    /// first connect; then every mapped key counts as supported.
    static func supports(_ command: TVCommand, info: RokuDeviceInfo?) -> Bool {
        switch command {
        case .launchApp, .text:
            return true
        default:
            break
        }
        guard key(for: command) != nil else { return false }
        guard let info else { return true }

        switch command {
        case .volumeUp, .volumeDown, .mute, .channelUp, .channelDown, .digit:
            // Players hand volume to the TV over HDMI and have no tuner.
            return info.isTV
        case .power, .powerOff:
            return info.isTV || info.supportsSuspend
        default:
            return true
        }
    }

    /// `Lit_<char>` types one literal character. Non-ASCII and reserved
    /// characters are sent as percent-encoded UTF-8, as the ECP docs show.
    static func literalKey(for character: Character) -> String {
        "Lit_" + percentEncoded(String(character))
    }

    /// One keypress per character, in order.
    static func textKeys(_ text: String) -> [String] {
        text.map(literalKey(for:))
    }

    /// Encodes everything except RFC 3986 unreserved characters.
    static func percentEncoded(_ value: String) -> String {
        var result = ""
        for byte in value.utf8 {
            if isUnreserved(byte) {
                result.append(Character(UnicodeScalar(byte)))
            } else {
                result += String(format: "%%%02X", byte)
            }
        }
        return result
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "a")...UInt8(ascii: "z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
            true
        default:
            false
        }
    }
}
