import XCTest

final class ScenarioUITests: XCTestCase {
    private struct Scenario: Decodable {
        let route: String
        let scenario: String?
        let language: String?
        let orientation: Orientation?
        let steps: [Step]
    }

    private enum Orientation: String, Decodable {
        case portrait
        case landscapeLeft
        case landscapeRight

        var deviceOrientation: UIDeviceOrientation {
            switch self {
            case .portrait: .portrait
            case .landscapeLeft: .landscapeLeft
            case .landscapeRight: .landscapeRight
            }
        }
    }

    private enum Step: Decodable {
        case tap(id: String)
        case waitFor(id: String)
        case assertText(id: String, prefix: String)
        case screenshot(name: String)

        var description: String {
            switch self {
            case .tap(let id): "tap \(id)"
            case .waitFor(let id): "waitFor \(id)"
            case .assertText(let id, _): "assertText \(id)"
            case .screenshot(let name): "screenshot \(name)"
            }
        }
    }

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testScenario() throws {
        let data: Data
        if let json = ProcessInfo.processInfo.environment["SPACELY_UI_SCENARIO"] {
            data = Data(json.utf8)
        } else {
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "interrupted-queue", withExtension: "json"))
            data = try Data(contentsOf: url)
        }
        let scenario = try JSONDecoder().decode(Scenario.self, from: data)
        XCTAssertFalse(scenario.steps.isEmpty)
        let previousOrientation = XCUIDevice.shared.orientation
        if let orientation = scenario.orientation {
            XCUIDevice.shared.orientation = orientation.deviceOrientation
        }
        defer {
            if scenario.orientation != nil {
                XCUIDevice.shared.orientation = previousOrientation
            }
        }
        let app = XCUIApplication.spacely(
            route: scenario.route, language: scenario.language ?? "ru", scenario: scenario.scenario)
        app.launch()

        for (index, step) in scenario.steps.enumerated() {
            XCTContext.runActivity(named: "\(index + 1). \(step.description)") { _ in
                run(step, in: app)
            }
        }
    }

    @MainActor
    private func run(_ step: Step, in app: XCUIApplication) {
        switch step {
        case .tap(let id):
            let element = app.descendants(matching: .any)[id]
            let predicate = NSPredicate(format: "exists == true AND isHittable == true AND isEnabled == true")
            let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
            XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 10), .completed, id)
            element.tap()
        case .waitFor(let id):
            XCTAssertTrue(app.descendants(matching: .any)[id].waitForExistence(timeout: 10), id)
        case .assertText(let id, let prefix):
            waitForLabel(of: app.descendants(matching: .any)[id], beginningWith: prefix, timeout: 10)
        case .screenshot(let name):
            screenshot(name, of: app)
        }
    }
}
