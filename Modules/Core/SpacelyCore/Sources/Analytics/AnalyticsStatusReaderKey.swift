import Dependencies
import Foundation
import Sharing

/// The analytics status from `AnalyticsClient.updates`, for the debug menu: `@SharedReader(.analyticsStatus)`.
public struct AnalyticsStatusReaderKey: SharedReaderKey {
    public let id = "analyticsStatus"
    private let client: AnalyticsClient

    init() {
        @Dependency(\.analytics)
        var client
        self.client = client
    }

    public func load(context: LoadContext<AnalyticsStatus>, continuation: LoadContinuation<AnalyticsStatus>) {
        continuation.resume(returning: client.status())
    }

    public func subscribe(
        context: LoadContext<AnalyticsStatus>, subscriber: SharedSubscriber<AnalyticsStatus>
    ) -> SharedSubscription {
        let task = Task { [client] in
            for await status in client.updates() {
                subscriber.yield(status)
            }
        }
        return SharedSubscription { task.cancel() }
    }
}

extension SharedReaderKey where Self == AnalyticsStatusReaderKey.Default {
    public static var analyticsStatus: Self {
        Self[AnalyticsStatusReaderKey(), default: AnalyticsStatus()]
    }
}
