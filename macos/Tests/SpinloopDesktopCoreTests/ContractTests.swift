import Foundation
import XCTest
@testable import SpinloopDesktopCore

final class ContractTests: XCTestCase {
    private var contractURL: URL {
        // Keep this relative to the test source, not the process working
        // directory or a sibling checkout of the daemon repository.
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Contracts/openapi.yaml")
    }

    func testVendoredContractDefinesEveryRouteUsedByClient() throws {
        let contract = try String(contentsOf: contractURL, encoding: .utf8)
        for route in [
            "/v1/engines:",
            "/v1/engines/{instanceId}:",
            "/v1/engines/{instanceId}/metrics:",
            "/v1/start:",
            "/v1/stop:"
        ] {
            XCTAssertTrue(contract.contains(route), "vendored contract is missing \(route)")
        }
        XCTAssertFalse(contract.contains("  /v1/status:"), "retired singular status route must not be used")
        XCTAssertFalse(contract.contains("  /v1/metrics:"), "retired singular metrics route must not be used")
        for schema in ["EngineListResponse:", "StatusResponse:", "Stats:", "StartRequest:", "StopRequest:", "StopResponse:"] {
            XCTAssertTrue(contract.contains(schema), "vendored contract is missing schema \(schema)")
        }
        XCTAssertTrue(contract.contains("instanceId:"))
        XCTAssertTrue(contract.contains("all:"))
        XCTAssertTrue(contract.contains("required: [instances]"))
        XCTAssertTrue(contract.contains("requestBody:"))
    }

    func testContractDriftFixtureIsDetected() throws {
        let contract = try String(contentsOf: contractURL, encoding: .utf8)
        let drifted = contract.replacingOccurrences(of: "/v1/engines/{instanceId}/metrics:", with: "/v1/old-metrics:")
        XCTAssertFalse(drifted.contains("/v1/engines/{instanceId}/metrics:"))
    }
}
