import Foundation

extension AnalyticsEvent {
    /// Sent by the debug menu to check the whole path: the journal, the log and Firebase's DebugView. One parameter of
    /// each type.
    public static func debugTest(number: Int) -> Self {
        Self(
            "debug_test",
            [
                AnalyticsParameter("debug_text"): "Spacely",
                AnalyticsParameter("debug_number"): number,
                AnalyticsParameter("debug_decimal"): 0.5,
            ])
    }
}
