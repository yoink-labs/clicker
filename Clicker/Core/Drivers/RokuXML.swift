import Foundation

/// What `/query/device-info` says about a Roku.
struct RokuDeviceInfo: Equatable, Sendable {
    /// Every element under `<device-info>`, by tag name.
    let fields: [String: String]

    init(fields: [String: String]) {
        self.fields = fields
    }

    var friendlyDeviceName: String? { value("friendly-device-name") }
    var userDeviceName: String? { value("user-device-name") }
    var defaultDeviceName: String? { value("default-device-name") }
    var modelName: String? { value("model-name") }
    var modelNumber: String? { value("model-number") }
    var serialNumber: String? { value("serial-number") }
    var softwareVersion: String? { value("software-version") }
    /// `PowerOn`, `DisplayOff`, `Ready`, `Headless` and so on.
    var powerMode: String? { value("power-mode") }
    /// `default`, `limited`, `permissive` or `disabled` on newer firmware.
    var ecpSettingMode: String? { value("ecp-setting-mode") }

    var isTV: Bool { flag("is-tv") }
    var isStick: Bool { flag("is-stick") }
    var supportsSuspend: Bool { flag("supports-suspend") }
    var supportsFindRemote: Bool { flag("supports-find-remote") }
    var supportsPrivateListening: Bool { flag("supports-private-listening") }

    /// The name the person gave it, then Roku's own names.
    var displayName: String? {
        userDeviceName ?? friendlyDeviceName ?? defaultDeviceName
    }

    var isPoweredOn: Bool { powerMode == "PowerOn" }

    func value(_ tag: String) -> String? {
        guard let raw = fields[tag]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return raw
    }

    private func flag(_ tag: String) -> Bool {
        value(tag)?.lowercased() == "true"
    }
}

/// One `<app>` from `/query/apps`.
struct RokuAppEntry: Equatable, Sendable {
    let id: String
    let name: String
    /// `appl` for channels, `tvin` for TV inputs, `menu` for system screens.
    let type: String?
    let version: String?
}

enum RokuXMLError: Error, Equatable {
    case malformed
    case unexpectedRoot(String?)
}

enum RokuXML {
    static func deviceInfo(from data: Data) throws -> RokuDeviceInfo {
        let document = try parse(data)
        guard document.root == "device-info" else {
            throw RokuXMLError.unexpectedRoot(document.root)
        }
        var fields: [String: String] = [:]
        for element in document.children where fields[element.name] == nil {
            fields[element.name] = element.text
        }
        return RokuDeviceInfo(fields: fields)
    }

    static func apps(from data: Data) throws -> [RokuAppEntry] {
        let document = try parse(data)
        guard document.root == "apps" else {
            throw RokuXMLError.unexpectedRoot(document.root)
        }
        return document.children.compactMap { element in
            guard element.name == "app",
                  let id = element.attributes["id"], !id.isEmpty else { return nil }
            let name = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return RokuAppEntry(
                id: id,
                name: name.isEmpty ? id : name,
                type: element.attributes["type"],
                version: element.attributes["version"]
            )
        }
    }

    /// Roku replies are flat: one root and one level of children. That is
    /// all this reads.
    struct Document {
        var root: String?
        var children: [Element] = []
    }

    struct Element {
        let name: String
        let attributes: [String: String]
        var text: String
    }

    static func parse(_ data: Data) throws -> Document {
        let delegate = FlatXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { throw RokuXMLError.malformed }
        return delegate.document
    }

    private final class FlatXMLDelegate: NSObject, XMLParserDelegate {
        var document = Document()
        private var depth = 0
        private var current: Element?

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            depth += 1
            switch depth {
            case 1:
                document.root = elementName
            case 2:
                current = Element(name: elementName, attributes: attributeDict, text: "")
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if depth == 2 {
                current?.text += string
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            if depth == 2, let element = current {
                document.children.append(element)
                current = nil
            }
            depth -= 1
        }
    }
}

/// Known Roku channel ids, so the launcher can show real icons.
enum RokuAppCatalog {
    private struct Known {
        let ids: Set<String>
        let names: Set<String>
        let tint: TVAppTint
        let monogram: String
        let iconName: String
    }

    private static let known: [Known] = [
        Known(ids: ["12"], names: ["netflix"], tint: .red, monogram: "N", iconName: "applogo-netflix"),
        Known(ids: ["837"], names: ["youtube"], tint: .red, monogram: "Y", iconName: "applogo-youtube"),
        Known(ids: ["13"], names: ["prime video", "amazon prime video"], tint: .teal, monogram: "P", iconName: "applogo-primevideo"),
        Known(ids: ["2285"], names: ["hulu"], tint: .green, monogram: "H", iconName: "applogo-hulu"),
        Known(ids: ["291097"], names: ["disney+", "disney plus"], tint: .blue, monogram: "D+", iconName: "applogo-disneyplus"),
        Known(ids: ["13535"], names: ["plex", "plex - free movies & tv"], tint: .gold, monogram: "P", iconName: "applogo-plex"),
        Known(ids: ["22297"], names: ["spotify", "spotify music"], tint: .green, monogram: "S", iconName: "applogo-spotify"),
        Known(ids: ["61322"], names: ["max", "hbo max"], tint: .plum, monogram: "M", iconName: "applogo-hbomax"),
        Known(ids: ["551012"], names: ["apple tv", "apple tv+"], tint: .slate, monogram: "TV", iconName: "applogo-appletv"),
        Known(ids: [], names: ["twitch"], tint: .plum, monogram: "T", iconName: "applogo-twitch")
    ]

    /// Matches by channel id first, then by name, then falls back to a
    /// monogram tile with a stable tint.
    static func app(for entry: RokuAppEntry) -> TVApp {
        let name = entry.name.lowercased()
        let match = known.first { $0.ids.contains(entry.id) }
            ?? known.first { $0.names.contains(name) }
        if let match {
            return TVApp(id: entry.id, name: entry.name, tint: match.tint, monogram: match.monogram, iconName: match.iconName)
        }
        return TVApp(id: entry.id, name: entry.name, tint: stableTint(for: entry.id), monogram: nil)
    }

    /// Channels first, in the TV's order, then inputs. System menus are dropped.
    static func apps(from entries: [RokuAppEntry]) -> [TVApp] {
        let channels = entries.filter { $0.type == nil || $0.type == "appl" }
        let inputs = entries.filter { $0.type == "tvin" }
        return (channels + inputs).map(app(for:))
    }

    private static func stableTint(for id: String) -> TVAppTint {
        let palette = TVAppTint.allCases
        let sum = id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[sum % palette.count]
    }
}
