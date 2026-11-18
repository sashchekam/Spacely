import Foundation
import Testing

@testable import SpacelyCore

struct BuildInfoTests {
    @Test(arguments: [("2601", "26.0.1"), ("1640", "16.4"), ("2610", "26.1"), ("0920", "9.2"), ("26", "26")])
    func xcodeVersion(code: String, version: String) {
        #expect(BuildInfo.xcodeVersion(from: code) == version)
    }

    @Test func readsInfoPlistAndStamp() {
        let date = Date(timeIntervalSince1970: 1_795_000_000)
        let info = BuildInfo(
            info: [
                "CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "7",
                "CFBundleIdentifier": "app.spacely.Spacely",
                "DTXcode": "2601", "DTXcodeBuild": "17A400", "DTSDKName": "iphoneos26.0", "MinimumOSVersion": "17.0",
            ],
            stamp: [
                "Configuration": "Release", "Commit": "a745197", "Branch": "main", "HasLocalChanges": true,
                "Date": date,
            ]
        )
        #expect(
            info
                == BuildInfo(
                    version: "0.1.0", build: "7", bundleID: "app.spacely.Spacely", configuration: "Release",
                    commit: "a745197", branch: "main", hasLocalChanges: true, date: date, xcode: "26.0.1 (17A400)",
                    sdk: "iphoneos26.0", minimumOS: "17.0"))
    }

    @Test func withoutStampOnlyInfoPlistIsKnown() {
        let info = BuildInfo(info: ["CFBundleShortVersionString": "0.1.0", "DTXcode": "2610"], stamp: [:])
        #expect(info == BuildInfo(version: "0.1.0", build: "—", bundleID: "—", xcode: "26.1"))
    }
}
