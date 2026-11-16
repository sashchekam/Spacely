import Testing

@testable import ComparisonFeature

struct ComparisonFeatureTests {
    @Test func stateKeepsItemID() {
        #expect(ComparisonFeature.State(itemID: "A").itemID == "A")
    }
}
