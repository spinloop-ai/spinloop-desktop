import Foundation
import XCTest
import Yams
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

    private struct Drift: Error, CustomStringConvertible {
        let message: String
        var description: String { message }
    }

    private func dictionary(_ value: Any?) -> [String: Any]? {
        if let result = value as? [String: Any] { return result }
        if let result = value as? [AnyHashable: Any] {
            return result.reduce(into: [:]) { $0[String(describing: $1.key)] = $1.value }
        }
        return nil
    }

    private func array(_ value: Any?) -> [Any]? {
        value as? [Any]
    }

    private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw Drift(message: message) }
    }

    private func responseSchema(_ operation: [String: Any], route: String) throws -> String {
        guard let responses = dictionary(operation["responses"]),
              let success = dictionary(responses["200"]),
              let content = dictionary(success["content"]),
              let json = dictionary(content["application/json"]),
              let schema = dictionary(json["schema"]),
              let reference = schema["$ref"] as? String else {
            throw Drift(message: "\(route) has no JSON 200 response schema")
        }
        return reference
    }

    private func requestSchema(_ operation: [String: Any], route: String) throws -> String {
        guard let body = dictionary(operation["requestBody"]),
              let required = body["required"] as? Bool, required,
              let content = dictionary(body["content"]),
              let json = dictionary(content["application/json"]),
              let schema = dictionary(json["schema"]),
              let reference = schema["$ref"] as? String else {
            throw Drift(message: "\(route) has no required JSON request schema")
        }
        return reference
    }

    private func requiredFields(_ name: String, schemas: [String: Any]) throws -> Set<String> {
        guard let schema = dictionary(schemas[name]), let required = array(schema["required"]) else {
            throw Drift(message: "schema \(name) has no required field list")
        }
        return Set(required.compactMap { $0 as? String })
    }

    private func flattenedProperties(_ name: String, schemas: [String: Any], seen: Set<String> = []) throws -> [String: Any] {
        guard !seen.contains(name), let schema = dictionary(schemas[name]) else {
            throw Drift(message: "missing or cyclic schema \(name)")
        }
        var result = dictionary(schema["properties"]) ?? [:]
        var nextSeen = seen
        nextSeen.insert(name)
        if let members = array(schema["allOf"]) {
            for member in members {
                if let object = dictionary(member) {
                    result.merge(dictionary(object["properties"]) ?? [:]) { _, new in new }
                    if let reference = object["$ref"] as? String {
                        let child = try flattenedProperties(reference.replacingOccurrences(of: "#/components/schemas/", with: ""), schemas: schemas, seen: nextSeen)
                        result.merge(child) { _, new in new }
                    }
                }
            }
        }
        return result
    }

    private func validateContract(_ yaml: String) throws {
        guard let loaded = try Yams.load(yaml: yaml), let root = dictionary(loaded) else {
            throw Drift(message: "contract is not a YAML object")
        }
        guard let paths = dictionary(root["paths"]), let components = dictionary(root["components"]), let schemas = dictionary(components["schemas"]) else {
            throw Drift(message: "contract is missing paths or components.schemas")
        }

        let routes = [
            ("/v1/engines", "get", "#/components/schemas/EngineListResponse"),
            ("/v1/engines/{instanceId}", "get", "#/components/schemas/StatusResponse"),
            ("/v1/engines/{instanceId}/metrics", "get", "#/components/schemas/Stats"),
            ("/v1/start", "post", "#/components/schemas/StatusResponse"),
            ("/v1/stop", "post", "#/components/schemas/StopResponse")
        ]
        for (route, method, expectedSchema) in routes {
            guard let path = dictionary(paths[route]), let operation = dictionary(path[method]) else {
                throw Drift(message: "missing \(method.uppercased()) \(route)")
            }
            let actualSchema = try responseSchema(operation, route: "\(method.uppercased()) \(route)")
            try require(actualSchema == expectedSchema, "\(method.uppercased()) \(route) uses \(actualSchema), expected \(expectedSchema)")
        }
        for retired in ["/v1/status", "/v1/metrics", "/v1/logs", "/v1/deploy-config"] {
            try require(paths[retired] == nil, "retired route \(retired) is still present")
        }

        guard let startPath = dictionary(paths["/v1/start"]), let start = dictionary(startPath["post"]),
              let stopPath = dictionary(paths["/v1/stop"]), let stop = dictionary(stopPath["post"]) else {
            throw Drift(message: "start/stop POST operations are missing")
        }
        let startRequestSchema = try requestSchema(start, route: "POST /v1/start")
        let stopRequestSchema = try requestSchema(stop, route: "POST /v1/stop")
        try require(startRequestSchema == "#/components/schemas/StartRequest", "POST /v1/start has the wrong request schema")
        try require(stopRequestSchema == "#/components/schemas/StopRequest", "POST /v1/stop has the wrong request schema")

        let list = try flattenedProperties("EngineListResponse", schemas: schemas)
        try require(list["instances"] != nil, "EngineListResponse is missing instances")
        let listRequired = try requiredFields("EngineListResponse", schemas: schemas)
        try require(listRequired.contains("instances"), "EngineListResponse must require instances")
        let listSchema = dictionary(list["instances"])
        try require(listSchema?["type"] as? String == "array", "EngineListResponse.instances must be an array")
        let status = try flattenedProperties("StatusResponse", schemas: schemas)
        for field in ["instanceId", "state", "runner", "model"] {
            try require(status[field] != nil, "StatusResponse is missing \(field)")
        }
        let statusRequired = try requiredFields("StatusResponse", schemas: schemas)
        try require(statusRequired.contains("state"), "StatusResponse must require state")
        let stats = try flattenedProperties("Stats", schemas: schemas)
        for field in ["instanceId", "state", "tokens", "cpu", "memory"] {
            try require(stats[field] != nil, "Stats is missing \(field)")
        }
        let statsRequired = try requiredFields("Stats", schemas: schemas)
        try require(statsRequired.contains("state"), "Stats must require state")
        let startRequest = try flattenedProperties("StartRequest", schemas: schemas)
        for field in ["runner", "modelId", "quant", "contextSize", "parallel", "servedModelName", "serveArgs", "engineApiKey"] {
            try require(startRequest[field] != nil, "StartRequest is missing \(field)")
        }
        let deployRequired = try requiredFields("DeployConfig", schemas: schemas)
        try require(deployRequired.contains("runner"), "DeployConfig must require runner")
        let stopRequest = try flattenedProperties("StopRequest", schemas: schemas)
        try require(stopRequest["instanceId"] != nil && stopRequest["all"] != nil, "StopRequest must define instanceId and all")
        try require(dictionary(stopRequest["all"])?["type"] as? String == "boolean", "StopRequest.all must be a boolean")
        let stopResponse = try flattenedProperties("StopResponse", schemas: schemas)
        try require(stopResponse["all"] != nil && stopResponse["instances"] != nil, "StopResponse must define all and instances")
    }

    func testVendoredContractDefinesEveryRouteAndSchemaUsedByClient() throws {
        let contract = try String(contentsOf: contractURL, encoding: .utf8)
        XCTAssertNoThrow(try validateContract(contract))
    }

    func testContractDriftFixtureIsDetected() throws {
        let contract = try String(contentsOf: contractURL, encoding: .utf8)
        let routeDrift = contract.replacingOccurrences(of: "/v1/engines/{instanceId}/metrics:", with: "/v1/old-metrics:")
        XCTAssertThrowsError(try validateContract(routeDrift)) { error in
            XCTAssertTrue(String(describing: error).contains("GET /v1/engines/{instanceId}/metrics"))
        }

        let schemaDrift = contract.replacingOccurrences(
            of: "        instanceId:\n          type: string\n          description: The daemon engine instance ID, distinct from any EC2 instance ID.",
            with: "        instanceID:\n          type: string\n          description: The daemon engine instance ID, distinct from any EC2 instance ID."
        )
        XCTAssertNotEqual(schemaDrift, contract, "the schema drift fixture must change the contract")
        XCTAssertThrowsError(try validateContract(schemaDrift)) { error in
            XCTAssertTrue(String(describing: error).contains("StatusResponse is missing instanceId") || String(describing: error).contains("Stats is missing instanceId"))
        }
    }
}
