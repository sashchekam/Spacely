import Foundation

/// How the debug menu edits a value.
public enum RemoteConfigValueKind: String, Sendable {
    case bool
    case string
    case integer
    case decimal
    case json
}

/// A type a remote config parameter can hold.
///
/// Values travel as text: Firebase keeps every parameter as a string (numbers and JSON too), and debug overrides are
/// typed in as text. Text that isn't a valid value decodes as `nil`, and the next source is used.
public protocol RemoteConfigConvertible: Equatable, Sendable {
    static var remoteConfigKind: RemoteConfigValueKind { get }
    init?(remoteConfigString: String)
    var remoteConfigString: String { get }
}

extension Bool: RemoteConfigConvertible {
    public static var remoteConfigKind: RemoteConfigValueKind { .bool }

    /// Stricter than Firebase's `boolValue`, which reads any unknown text as `false`: here it falls back to the default.
    public init?(remoteConfigString: String) {
        switch remoteConfigString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes", "on": self = true
        case "false", "0", "no", "off": self = false
        default: return nil
        }
    }

    public var remoteConfigString: String { self ? "true" : "false" }
}

extension String: RemoteConfigConvertible {
    public static var remoteConfigKind: RemoteConfigValueKind { .string }

    public init?(remoteConfigString: String) {
        self = remoteConfigString
    }

    public var remoteConfigString: String { self }
}

extension Int: RemoteConfigConvertible {
    public static var remoteConfigKind: RemoteConfigValueKind { .integer }

    public init?(remoteConfigString: String) {
        self.init(remoteConfigString.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public var remoteConfigString: String { String(self) }
}

extension Double: RemoteConfigConvertible {
    public static var remoteConfigKind: RemoteConfigValueKind { .decimal }

    /// A decimal point whatever the locale; a comma is accepted too, as a Russian keyboard types it.
    public init?(remoteConfigString: String) {
        let text = remoteConfigString.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(text), value.isFinite else { return nil }
        self = value
    }

    public var remoteConfigString: String { String(self) }
}

/// A `Codable` parameter, kept as JSON text. Plain `Codable` can't be the trigger: `String`, `Int` and `Bool` are
/// `Codable` too.
///
/// Decode a missing field as its default (`decodeIfPresent`): the server may send part of the object, and installed
/// versions must survive fields added later. A field of the wrong type should still fail, so the debug menu and the
/// log report it.
public protocol RemoteConfigCodable: RemoteConfigConvertible, Codable { }

extension RemoteConfigCodable {
    public static var remoteConfigKind: RemoteConfigValueKind { .json }

    public init?(remoteConfigString: String) {
        guard let value = try? Self(remoteConfigJSON: remoteConfigString) else { return nil }
        self = value
    }

    /// Throws the `DecodingError`, which the debug menu shows.
    public init(remoteConfigJSON: String) throws {
        self = try JSONDecoder().decode(Self.self, from: Data(remoteConfigJSON.utf8))
    }

    public var remoteConfigString: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self), let text = String(data: data, encoding: .utf8) else {
            preconditionFailure("\(Self.self) doesn't encode to JSON")
        }
        return text
    }

    static func decodingProblem(in text: String) -> String? {
        do {
            _ = try Self(remoteConfigJSON: text)
            return nil
        } catch let error as DecodingError {
            return error.remoteConfigSummary
        } catch {
            return error.localizedDescription
        }
    }
}

extension DecodingError {
    /// `items[0].priority: Expected to decode Int but found a string instead.`
    var remoteConfigSummary: String {
        let context: Context
        switch self {
        case .typeMismatch(_, let value), .valueNotFound(_, let value), .keyNotFound(_, let value),
            .dataCorrupted(let value):
            context = value
        @unknown default:
            return localizedDescription
        }
        var path = ""
        for key in context.codingPath {
            if let index = key.intValue {
                path += "[\(index)]"
            } else {
                path += path.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
        var message = context.debugDescription
        // Invalid JSON: JSONSerialization tells where ("Unexpected character '}' around line 1, column 12.").
        if let underlying = context.underlyingError as NSError?,
            let details = underlying.userInfo[NSDebugDescriptionErrorKey] as? String
        {
            message += " \(details)"
        }
        return path.isEmpty ? message : "\(path): \(message)"
    }
}
