import Dependencies
import Foundation

/// A user property: Firebase attaches it to every later event and keeps it between launches. Up to 25 names. Declared
/// as static factories here, like events.
public struct AnalyticsUserProperty: Equatable, Sendable {
    public let name: String
    /// `nil` removes the property.
    public let value: String?

    init(_ name: String, _ value: (any AnalyticsValueConvertible)?) {
        self.name = name
        self.value = value?.analyticsValue.description
        for problem in problems {
            reportIssue("Analytics user property \(name): \(problem)")
        }
    }

    /// Why Firebase would drop it (limits from `FIRAnalytics.h`); empty if it's valid.
    var problems: [String] {
        var problems: [String] = []
        if let problem = AnalyticsNaming.problem(with: name, maxLength: 24) {
            problems.append(problem)
        } else if ["first_open_time", "last_deep_link_referrer", "user_id"].contains(name) {
            problems.append("the name is reserved by Firebase")
        }
        if let value, value.count > 36 {
            problems.append("\(value.count) characters in the value, at most 36")
        }
        return problems
    }
}
