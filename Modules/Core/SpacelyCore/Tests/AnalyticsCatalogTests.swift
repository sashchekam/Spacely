import Foundation
import Testing

@testable import SpacelyCore

private final class CatalogBundle { }

private struct Catalog: Decodable {
    struct Event: Decodable {
        let required: [String]
        let optional: [String]?
    }

    let events: [String: Event]
    let parameters: [String: [String]]
}

@Test func analyticsFactoriesMatchPublishedCatalog() throws {
    let url = try #require(Bundle(for: CatalogBundle.self).url(forResource: "events", withExtension: "json"))
    let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    let batch = CompressionBatch(id: UUID(), createdAt: .now, settings: .init(), saveMode: .copy, jobs: [])
    let examples: [AnalyticsEvent] = [
        .compressionPaused(.overheated), .compressionResumed(.overheated),
        .comparisonPreviewReady(.video), .comparisonPreviewFailed(.photo, error: LibraryError.assetNotFound),
        .compressionStarted(batch), .compressionFinished(jobs: []), .originalsDeleted(count: 1),
        .screenView(.browser, category: .videos, source: .inApp),
        .screenView(.overview, category: nil, source: .widget),
        .libraryAccessResolved(.limited), .tutorialBegin, .tutorialComplete, .debugTest(number: 1),
    ]
    #expect(Set(examples.map(\.name)) == Set(catalog.events.keys))
    for (name, schema) in catalog.events {
        let variants = examples.filter { $0.name == name }
        var observed = Set<String>()
        for event in variants {
            #expect(event.problems.isEmpty)
            let names = Set(event.parameters.keys.map(\.name))
            observed.formUnion(names)
            #expect(Set(schema.required).isSubset(of: names))
            for (parameter, value) in event.parameters {
                let kind =
                    switch value {
                    case .integer: "integer"
                    case .decimal: "decimal"
                    case .string: "string"
                    }
                #expect(catalog.parameters[parameter.name]?.first == kind)
            }
        }
        #expect(observed == Set(schema.required + (schema.optional ?? [])))
    }
}
