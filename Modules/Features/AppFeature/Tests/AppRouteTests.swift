import Foundation
import SpacelyCore
import Testing

@testable import AppFeature

struct AppRouteTests {
    @Test(arguments: [
        AppRoute.overview,
        .manualSelection,
        .onboarding,
        .browser(.videos),
        .browser(.largeVideos),
        .comparison(.photos, itemID: "ABC-123/L0/001"),
        .settings,
        .compressionSetup(nil),
        .compressionSetup(.raw),
        .compressionRun,
        .debugMenu(nil),
        .debugMenu(.remoteConfig),
        .debugMenu(.remoteConfigKey("demo_limit")),
        .debugMenu(.analytics),
    ])
    func urlRoundTrips(route: AppRoute) {
        #expect(DeepLink(url: route.url) == .route(route))
    }

    @Test func shortFormMatchesFullURL() {
        #expect(DeepLink(string: "browser/screenshots") == .route(.browser(.screenshots)))
        #expect(DeepLink(string: "spacely://browser/screenshots") == .route(.browser(.screenshots)))
        #expect(DeepLink(string: "compare/videos?item=sample") == .route(.comparison(.videos, itemID: "sample")))
    }

    @Test(arguments: [
        "browser", "browser/unknown", "compare/videos", "settings/extra", "nope", "https://example.com/browser/videos",
    ])
    func rejectsInvalidLinks(string: String) {
        #expect(DeepLink(string: string) == nil)
    }

    @Test func widgetLinksOpenRoutes() {
        #expect(DeepLink(url: AppLink.overview) == .route(.overview))
        #expect(DeepLink(url: AppLink.manualSelection) == .route(.manualSelection))
        for category in MediaCategory.allCases {
            #expect(DeepLink(url: AppLink.category(category)) == .route(.browser(category)))
            #expect(AppLink.category(category) == AppRoute.browser(category).url)
        }
    }

    @Test func debugLinksAreAvailableInDebug() {
        #expect(DeepLink(string: "debug/state") == .dumpState)
        #expect(DeepLink(string: "debug") == .route(.debugMenu(nil)))
        #expect(DeepLink(string: "debug/remote-config") == .route(.debugMenu(.remoteConfig)))
        #expect(DeepLink(string: "debug/analytics") == .route(.debugMenu(.analytics)))
        #expect(
            DeepLink(string: "debug/remote-config?key=demo_banner")
                == .route(.debugMenu(.remoteConfigKey("demo_banner"))))
        #expect(DeepLink(string: "debug/unknown") == nil)
    }
}
