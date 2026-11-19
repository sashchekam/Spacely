import Foundation

/// Every remote config parameter. A feature reads one with `@SharedReader(.remoteConfig(\.demoLimit))`, other code with
/// `remoteConfig.snapshot()[\.demoLimit]`; the debug menu lists them all in this order.
///
/// A name keeps its meaning for good: installed older versions read it too, so a value of an incompatible shape gets a
/// new name (`demo_banner_v2`). Firebase names: Latin letters, digits and underscores, starting with a letter.
public struct RemoteConfigKeys: Sendable {
    // Demo parameters, one of each value type: they drive nothing and are there to try the plumbing and the debug menu
    // until real parameters replace them.
    public let demoEnabled = RemoteConfigKey("demo_enabled", default: false)
    public let demoTitle = RemoteConfigKey("demo_title", default: "Spacely")
    public let demoLimit = RemoteConfigKey("demo_limit", default: 10)
    public let demoRatio = RemoteConfigKey("demo_ratio", default: 0.5)
    public let demoBanner = RemoteConfigKey("demo_banner", default: DemoBanner())

    public init() { }

    static let catalog = RemoteConfigKeys()

    /// The stored properties above, found with `Mirror` so that a new key can't be left out of the debug menu.
    public static let all: [RemoteConfigKeyDescriptor] = Mirror(reflecting: catalog).children.compactMap {
        ($0.value as? any RemoteConfigKeyDescribing)?.descriptor
    }

    public static func descriptor(named name: String) -> RemoteConfigKeyDescriptor? {
        all.first { $0.name == name }
    }
}

extension RemoteConfigKeys {
    /// The demo `Codable` parameter.
    public struct DemoBanner: RemoteConfigCodable, Hashable {
        public var title: String
        public var url: URL?
        public var priority: Int

        public init(title: String = "", url: URL? = nil, priority: Int = 0) {
            self.title = title
            self.url = url
            self.priority = priority
        }

        private enum CodingKeys: String, CodingKey {
            case title, url, priority
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let defaults = DemoBanner()
            self.init(
                title: try container.decodeIfPresent(String.self, forKey: .title) ?? defaults.title,
                url: try container.decodeIfPresent(URL.self, forKey: .url) ?? defaults.url,
                priority: try container.decodeIfPresent(Int.self, forKey: .priority) ?? defaults.priority
            )
        }
    }
}
