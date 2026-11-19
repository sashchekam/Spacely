import Foundation

/// A remote config parameter: its name in the Firebase console and the value used when the parameter is missing or
/// isn't valid. Declared in `RemoteConfigKeys`.
public struct RemoteConfigKey<Value: RemoteConfigConvertible>: Sendable {
    public let name: String
    public let defaultValue: Value

    public init(_ name: String, default defaultValue: Value) {
        self.name = name
        self.defaultValue = defaultValue
    }
}

/// A parameter without its value type: for the debug menu and for checking fetched values.
public struct RemoteConfigKeyDescriptor: Identifiable, Sendable {
    public let name: String
    public let kind: RemoteConfigValueKind
    /// As text.
    public let defaultValue: String
    private let normalizeText: @Sendable (String) -> Result<String, RemoteConfigValueError>

    public var id: String { name }

    /// The canonical text of a valid value (`" 7 "` → `"7"`, JSON re-encoded compactly), or why it isn't valid.
    public func normalize(_ text: String) -> Result<String, RemoteConfigValueError> {
        normalizeText(text)
    }

    public func isValid(_ text: String) -> Bool {
        (try? normalize(text).get()) != nil
    }

    init<Value>(_ key: RemoteConfigKey<Value>) {
        name = key.name
        kind = Value.remoteConfigKind
        defaultValue = key.defaultValue.remoteConfigString
        normalizeText = { text in
            if let value = Value(remoteConfigString: text) {
                return .success(value.remoteConfigString)
            }
            let details = (Value.self as? any RemoteConfigCodable.Type)?.decodingProblem(in: text)
            return .failure(RemoteConfigValueError(kind: Value.remoteConfigKind, details: details))
        }
    }
}

public struct RemoteConfigValueError: Error, Equatable, Sendable {
    /// The kind the text should have been.
    public var kind: RemoteConfigValueKind
    /// For JSON: what's wrong and where, from the `DecodingError`.
    public var details: String?

    public init(kind: RemoteConfigValueKind, details: String? = nil) {
        self.kind = kind
        self.details = details
    }
}

/// Lets `RemoteConfigKeys.all` find the keys with `Mirror`.
protocol RemoteConfigKeyDescribing {
    var descriptor: RemoteConfigKeyDescriptor { get }
}

extension RemoteConfigKey: RemoteConfigKeyDescribing {
    var descriptor: RemoteConfigKeyDescriptor { RemoteConfigKeyDescriptor(self) }
}
