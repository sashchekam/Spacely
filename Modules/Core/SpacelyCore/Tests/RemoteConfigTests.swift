import Dependencies
import Foundation
import Sharing
import Testing

@testable import SpacelyCore

struct RemoteConfigValueTests {
    @Test func bool() {
        for text in ["true", "TRUE", " 1 ", "yes", "on"] {
            #expect(Bool(remoteConfigString: text) == true)
        }
        for text in ["false", "0", "no", "off"] {
            #expect(Bool(remoteConfigString: text) == false)
        }
        #expect(Bool(remoteConfigString: "maybe") == nil)
        #expect(Bool(remoteConfigString: "") == nil)
    }

    @Test func numbers() {
        #expect(Int(remoteConfigString: " 42\n") == 42)
        #expect(Int(remoteConfigString: "-3") == -3)
        #expect(Int(remoteConfigString: "4.5") == nil)
        #expect(Double(remoteConfigString: "0.25") == 0.25)
        #expect(Double(remoteConfigString: "0,25") == 0.25)
        #expect(Double(remoteConfigString: "7") == 7)
        #expect(Double(remoteConfigString: "nan") == nil)
        #expect(Double(remoteConfigString: "abc") == nil)
    }

    @Test func stringIsTakenAsIs() {
        #expect(String(remoteConfigString: " a b ") == " a b ")
    }

    /// A missing field takes its default; a field of the wrong type fails.
    @Test func codable() throws {
        let banner = try #require(
            RemoteConfigKeys.DemoBanner(remoteConfigString: #"{"title": "Hi", "url": "https://example.com/a"}"#))
        #expect(banner == RemoteConfigKeys.DemoBanner(title: "Hi", url: URL(string: "https://example.com/a")))
        #expect(RemoteConfigKeys.DemoBanner(remoteConfigString: #"{"priority": "high"}"#) == nil)
        #expect(RemoteConfigKeys.DemoBanner(remoteConfigString: "not json") == nil)
        #expect(
            RemoteConfigKeys.DemoBanner(remoteConfigString: banner.remoteConfigString) == banner)
    }
}

struct RemoteConfigKeysTests {
    @Test func catalogListsEveryKeyInOrder() {
        #expect(
            RemoteConfigKeys.all.map(\.name) == [
                "demo_enabled", "demo_title", "demo_limit", "demo_ratio", "demo_banner",
            ])
        #expect(RemoteConfigKeys.all.map(\.kind) == [.bool, .string, .integer, .decimal, .json])
    }

    /// Firebase parameter names: letters, digits and underscores, starting with a letter.
    @Test func namesAreUniqueAndValidInFirebase() throws {
        let names = RemoteConfigKeys.all.map(\.name)
        #expect(Set(names).count == names.count)
        let pattern = try Regex("^[a-z][a-z0-9_]*$")
        for name in names {
            #expect(name.wholeMatch(of: pattern) != nil, "\(name)")
        }
    }

    /// The default survives the text form unchanged, so the debug menu and the cache show what the code uses.
    @Test func defaultsRoundTrip() {
        for key in RemoteConfigKeys.all {
            #expect(key.normalize(key.defaultValue) == .success(key.defaultValue), "\(key.name)")
        }
    }

    @Test func normalizeExplainsInvalidJSON() throws {
        let banner = try #require(RemoteConfigKeys.descriptor(named: "demo_banner"))
        #expect(banner.normalize(#"{ "title" : "Hi" }"#) == .success(#"{"priority":0,"title":"Hi"}"#))
        guard case .failure(let error) = banner.normalize(#"{"priority": "high"}"#) else {
            Issue.record("A string priority must fail")
            return
        }
        #expect(error.kind == .json)
        #expect(error.details?.hasPrefix("priority:") == true)

        let limit = try #require(RemoteConfigKeys.descriptor(named: "demo_limit"))
        #expect(limit.normalize(" 7 ") == .success("7"))
        #expect(limit.normalize("seven") == .failure(RemoteConfigValueError(kind: .integer, details: nil)))
    }
}

struct RemoteConfigSnapshotTests {
    @Test func overrideThenRemoteThenDefault() {
        var snapshot = RemoteConfigSnapshot(remote: ["demo_limit": "20", "demo_title": "Remote"])
        #expect(snapshot[\.demoLimit] == 20)
        #expect(snapshot[\.demoTitle] == "Remote")
        #expect(snapshot[\.demoEnabled] == false)
        snapshot.override(\.demoLimit, 3)
        #expect(snapshot[\.demoLimit] == 3)
        #expect(snapshot.overrides == ["demo_limit": "3"])
        snapshot.override(\.demoLimit, nil)
        #expect(snapshot[\.demoLimit] == 20)
    }

    /// A value of the wrong type is skipped, not a crash: a typo in the Firebase console falls back to the default.
    @Test func invalidValuesFallThrough() throws {
        let snapshot = RemoteConfigSnapshot(
            remote: ["demo_limit": "many", "demo_ratio": "0.75"], overrides: ["demo_ratio": "half"])
        #expect(snapshot[\.demoLimit] == 10)
        #expect(snapshot[\.demoRatio] == 0.75)
        let ratio = try #require(RemoteConfigKeys.descriptor(named: "demo_ratio"))
        #expect(snapshot.resolved(ratio) == ("0.75", .remote))
        let limit = try #require(RemoteConfigKeys.descriptor(named: "demo_limit"))
        #expect(snapshot.resolved(limit) == ("10", .defaultValue))
    }

    @Test func textsFromJSON() {
        let texts = RemoteConfigSnapshot.texts(
            fromJSON: #"{"demo_limit": 3, "demo_enabled": true, "demo_title": "Hi", "demo_banner": {"title": "a/b"}}"#)
        #expect(
            texts == [
                "demo_limit": "3", "demo_enabled": "true", "demo_title": "Hi", "demo_banner": #"{"title":"a/b"}"#,
            ])
        #expect(RemoteConfigSnapshot.texts(fromJSON: "[1]") == nil)
        #expect(RemoteConfigSnapshot.texts(fromJSON: "demo_limit=3") == nil)
    }
}

struct RemoteConfigReaderKeyTests {
    @Test func sharedReaderFollowsOverrides() async throws {
        let client = RemoteConfigClient.inMemory()
        try await withDependencies {
            $0.remoteConfig = client
        } operation: {
            @SharedReader(.remoteConfig(\.demoLimit))
            var limit
            #expect(limit == 10)

            client.setOverride("demo_limit", "3")
            try await waitUntil { limit == 3 }

            // Another parameter's override doesn't touch this value.
            client.setOverride("demo_title", "Other")
            client.setOverride("demo_limit", nil)
            try await waitUntil { limit == 10 }
        }
    }

    @Test func readsTheCurrentValueAtCreation() {
        var snapshot = RemoteConfigSnapshot()
        snapshot.override(\.demoEnabled, true)
        withDependencies {
            $0.remoteConfig = .inMemory(snapshot)
        } operation: {
            @SharedReader(.remoteConfig(\.demoEnabled))
            var isEnabled
            #expect(isEnabled)
        }
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition())
    }
}
