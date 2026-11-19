import Dependencies
import Foundation

/// An analytics event (Firebase Analytics): a name and parameters.
///
/// Events are declared only here, in SpacelyCore, as static factories grouped by area
/// (`AnalyticsEvent+Compression.swift`), so the catalog is in one place and features and Core modules share it. That's
/// why `init` is internal. Parameters come from the shared vocabulary `AnalyticsParameter`.
///
/// Never send what identifies a file or a person: asset identifiers, file names, dates and places of capture, free
/// text, error descriptions. Counts, sizes, durations and enum values are fine; an error goes as `Error.logSummary`.
public struct AnalyticsEvent: Equatable, Sendable {
    /// `snake_case`, an object and a past-tense verb: `compression_finished`.
    public let name: String
    public let parameters: [AnalyticsParameter: AnalyticsValue]

    /// A `nil` value leaves the parameter out. A name or parameter outside Firebase's limits is reported as an issue:
    /// a test that builds the event fails.
    init(_ name: String, _ parameters: [AnalyticsParameter: (any AnalyticsValueConvertible)?] = [:]) {
        self.name = name
        self.parameters = parameters.compactMapValues { $0?.analyticsValue }
        for problem in problems {
            reportIssue("Analytics event \(name): \(problem)")
        }
    }

    /// Why Firebase would drop the event or a parameter (limits from `FIRAnalytics.h`); empty if it's valid.
    var problems: [String] {
        var problems: [String] = []
        if let problem = AnalyticsNaming.problem(with: name, maxLength: 40) {
            problems.append(problem)
        } else if Self.reservedNames.contains(name) {
            problems.append("the name is reserved by Firebase")
        }
        if parameters.count > 25 {
            problems.append("\(parameters.count) parameters, at most 25")
        }
        for (parameter, value) in parameters {
            if let problem = AnalyticsNaming.problem(with: parameter.name, maxLength: 40) {
                problems.append("\(parameter.name): \(problem)")
            }
            if case .string(let text) = value, text.count > 100 {
                problems.append("\(parameter.name): \(text.count) characters, at most 100")
            }
        }
        return problems
    }

    /// Firebase drops these and logs an error event instead. `screen_view` isn't here: it's logged manually.
    private static let reservedNames: Set<String> = [
        "ad_activeview", "ad_click", "ad_exposure", "ad_query", "ad_reward", "adunit_exposure", "app_clear_data",
        "app_exception", "app_remove", "app_store_refund", "app_store_subscription_cancel",
        "app_store_subscription_convert", "app_store_subscription_renew", "app_update", "app_upgrade",
        "dynamic_link_app_open", "dynamic_link_app_update", "dynamic_link_first_open", "error", "firebase_campaign",
        "first_open", "first_visit", "notification_dismiss", "notification_foreground", "notification_open",
        "notification_receive", "os_update", "session_start", "session_start_with_rollout", "user_engagement",
    ]
}

/// An event parameter. Names are shared by all events: Google Analytics reports on a parameter only after it's
/// registered as a custom dimension or metric, and a property has about 50 of each.
public struct AnalyticsParameter: Hashable, Sendable {
    public let name: String

    init(_ name: String) {
        self.name = name
    }
}

/// The types Firebase accepts.
public enum AnalyticsValue: Hashable, Sendable {
    /// At most 100 characters.
    case string(String)
    case integer(Int)
    case decimal(Double)
}

/// As Firebase shows it: for the log, the debug menu and user properties.
extension AnalyticsValue: CustomStringConvertible {
    public var description: String {
        switch self {
        case .string(let text): text
        case .integer(let number): String(number)
        case .decimal(let number): String(number)
        }
    }
}

/// A value an event parameter can take. Enums with a stable `String` `rawValue` conform by declaring it:
/// `extension MediaCategory: AnalyticsValueConvertible { }`.
public protocol AnalyticsValueConvertible: Sendable {
    var analyticsValue: AnalyticsValue { get }
}

extension AnalyticsValueConvertible where Self: RawRepresentable, RawValue == String {
    public var analyticsValue: AnalyticsValue { .string(rawValue) }
}

extension String: AnalyticsValueConvertible {
    public var analyticsValue: AnalyticsValue { .string(self) }
}

extension Int: AnalyticsValueConvertible {
    public var analyticsValue: AnalyticsValue { .integer(self) }
}

extension Int64: AnalyticsValueConvertible {
    public var analyticsValue: AnalyticsValue { .integer(Int(clamping: self)) }
}

extension Double: AnalyticsValueConvertible {
    public var analyticsValue: AnalyticsValue { .decimal(self) }
}

/// 1 or 0: Firebase has no boolean type.
extension Bool: AnalyticsValueConvertible {
    public var analyticsValue: AnalyticsValue { .integer(self ? 1 : 0) }
}

/// In seconds, to a tenth.
extension Duration: AnalyticsValueConvertible {
    public var analyticsValue: AnalyticsValue {
        .decimal(((Double(components.seconds) + Double(components.attoseconds) / 1e18) * 10).rounded() / 10)
    }
}

extension MediaCategory: AnalyticsValueConvertible { }
extension MediaKind: AnalyticsValueConvertible { }
extension CompressionPreset: AnalyticsValueConvertible { }
extension SaveMode: AnalyticsValueConvertible { }
extension VideoCodec: AnalyticsValueConvertible { }

/// Firebase's rule for event, parameter and user property names.
enum AnalyticsNaming {
    static func problem(with name: String, maxLength: Int) -> String? {
        guard !name.isEmpty, name.count <= maxLength else {
            return "\(name.count) characters in the name, 1 to \(maxLength)"
        }
        guard let first = name.unicodeScalars.first, first.properties.isAlphabetic, first.isASCII,
            name.unicodeScalars.allSatisfy({ $0.isASCII && ($0 == "_" || CharacterSet.alphanumerics.contains($0)) })
        else {
            return "the name must start with a Latin letter and have only letters, digits and underscores"
        }
        if ["firebase_", "google_", "ga_"].contains(where: name.hasPrefix) {
            return "the firebase_, google_ and ga_ prefixes are reserved"
        }
        return nil
    }
}
