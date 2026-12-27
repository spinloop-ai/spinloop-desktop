import Foundation
import Testing
import Yams
@testable import SpinloopDesktopCore

@Suite
struct ContractTests {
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
            ("/v1/ping", "get", "#/components/schemas/PingResponse"),
            ("/v1/aliases", "get", "#/components/schemas/AliasListResponse"),
            ("/v1/aliases/{alias}", "get", "#/components/schemas/AliasMetadataResponse"),
            ("/v1/aliases/{alias}/start", "post", "#/components/schemas/AliasStartResponse"),
            ("/v1/engines", "get", "#/components/schemas/EngineListResponse"),
            ("/v1/engines/{instanceId}", "get", "#/components/schemas/StatusResponse"),
            ("/v1/engines/{instanceId}/metrics", "get", "#/components/schemas/Stats"),
            ("/v1/engines/{instanceId}/logs", "get", "#/components/schemas/LogsResponse"),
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

        guard let aliasPath = dictionary(paths["/v1/aliases/{alias}"]),
              let metadataOperation = dictionary(aliasPath["get"]),
              let aliasStartPath = dictionary(paths["/v1/aliases/{alias}/start"]),
              let aliasStartOperation = dictionary(aliasStartPath["post"]) else {
            throw Drift(message: "alias metadata/start operations are missing")
        }
        for (operation, route) in [
            (metadataOperation, "GET /v1/aliases/{alias}"),
            (aliasStartOperation, "POST /v1/aliases/{alias}/start")
        ] {
            guard let security = array(operation["security"]),
                  let requirement = security.first.flatMap({ dictionary($0) }),
                  requirement["bearerAuth"] != nil else {
                throw Drift(message: "\(route) must require bearer authentication")
            }
            let description = (operation["description"] as? String ?? "")
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ")
            try require(
                description.contains("HTTPS") && description.contains("TLS") && description.contains("bearer authentication"),
                "\(route) must document HTTPS, bearer authentication, and TLS termination"
            )
            guard let parameters = array(operation["parameters"]),
                  let parameter = parameters.compactMap({ dictionary($0) }).first(where: { $0["name"] as? String == "alias" }),
                  parameter["in"] as? String == "path",
                  parameter["required"] as? Bool == true,
                  let parameterSchema = dictionary(parameter["schema"]),
                  parameterSchema["type"] as? String == "string",
                  parameterSchema["minLength"] as? Int == 1 else {
                throw Drift(message: "\(route) must require a non-empty alias path parameter")
            }
        }

        guard let aliasBody = dictionary(aliasStartOperation["requestBody"]),
              aliasBody["required"] as? Bool == false,
              let aliasContent = dictionary(aliasBody["content"]),
              let aliasJSON = dictionary(aliasContent["application/json"]),
              let emptyObject = dictionary(aliasJSON["schema"]),
              emptyObject["type"] as? String == "object",
              emptyObject["additionalProperties"] as? Bool == false,
              emptyObject["maxProperties"] as? Int == 0,
              dictionary(emptyObject["properties"]) == nil || dictionary(emptyObject["properties"])?.isEmpty == true else {
            throw Drift(message: "POST /v1/aliases/{alias}/start must accept only an optional empty JSON object")
        }
        let info = dictionary(root["info"])
        let infoDescription = (info?["description"] as? String ?? "")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        try require(
            infoDescription.contains("Remote access requires HTTPS and bearer authentication") && infoDescription.contains("TLS must be terminated"),
            "the contract must document remote HTTPS, bearer authentication, and TLS termination"
        )

        guard let pingSchema = dictionary(schemas["PingResponse"]),
              pingSchema["additionalProperties"] as? Bool == false else {
            throw Drift(message: "PingResponse must be a closed allow-listed object")
        }
        let ping = try flattenedProperties("PingResponse", schemas: schemas)
        try require(Set(ping.keys) == ["status", "version"], "PingResponse has the wrong fields")
        let pingRequired = try requiredFields("PingResponse", schemas: schemas)
        try require(pingRequired == ["status", "version"], "PingResponse must require status and version")
        let pingStatus = dictionary(ping["status"]) ?? [:]
        try require(array(pingStatus["enum"])?.compactMap { $0 as? String } == ["ok"], "PingResponse.status must be ok")
        for field in ["status", "version"] {
            try require(dictionary(ping[field])?["type"] as? String == "string", "PingResponse.\(field) must be a string")
        }

        guard let aliasListSchema = dictionary(schemas["AliasListResponse"]),
              aliasListSchema["additionalProperties"] as? Bool == false else {
            throw Drift(message: "AliasListResponse must be a closed allow-listed object")
        }
        let aliasList = try flattenedProperties("AliasListResponse", schemas: schemas)
        try require(aliasList["aliases"] != nil, "AliasListResponse is missing aliases")
        let aliasListRequired = try requiredFields("AliasListResponse", schemas: schemas)
        try require(aliasListRequired == ["aliases"], "AliasListResponse must require aliases")
        try require(dictionary(aliasList["aliases"])?["type"] as? String == "array", "AliasListResponse.aliases must be an array")
        guard let metadataSchema = dictionary(schemas["AliasMetadataResponse"]),
              metadataSchema["additionalProperties"] as? Bool == false else {
            throw Drift(message: "AliasMetadataResponse must be a closed allow-listed object")
        }
        let aliasMetadata = try flattenedProperties("AliasMetadataResponse", schemas: schemas)
        let expectedMetadataFields: Set<String> = ["alias", "sourceKind", "provider", "model", "servedName", "contextSize"]
        try require(Set(aliasMetadata.keys) == expectedMetadataFields, "AliasMetadataResponse has the wrong allow-listed fields")
        let metadataRequired = try requiredFields("AliasMetadataResponse", schemas: schemas)
        try require(metadataRequired == ["alias", "sourceKind", "provider", "model"], "AliasMetadataResponse has the wrong required fields")
        for (field, type) in [
            ("alias", "string"), ("sourceKind", "string"), ("provider", "string"),
            ("model", "string"), ("servedName", "string"), ("contextSize", "integer")
        ] {
            try require(dictionary(aliasMetadata[field])?["type"] as? String == type, "AliasMetadataResponse.\(field) must be \(type)")
        }

        let aliasEntry = try flattenedProperties("AliasListEntry", schemas: schemas)
        let expectedAliasFields: Set<String> = ["alias", "status", "sourceKind", "provider", "model", "servedName", "contextSize"]
        try require(Set(aliasEntry.keys) == expectedAliasFields, "AliasListEntry has the wrong allow-listed fields")
        let aliasEntryRequired = try requiredFields("AliasListEntry", schemas: schemas)
        try require(aliasEntryRequired == ["alias", "status"], "AliasListEntry must require alias and status")
        for (field, type) in [
            ("alias", "string"), ("status", "string"), ("sourceKind", "string"),
            ("provider", "string"), ("model", "string"), ("servedName", "string"), ("contextSize", "integer")
        ] {
            try require(dictionary(aliasEntry[field])?["type"] as? String == type, "AliasListEntry.\(field) must be \(type)")
        }

        guard let startSchema = dictionary(schemas["AliasStartResponse"]),
              startSchema["additionalProperties"] as? Bool == false else {
            throw Drift(message: "AliasStartResponse must be a closed allow-listed object")
        }
        let aliasStartResponse = try flattenedProperties("AliasStartResponse", schemas: schemas)
        let expectedStartFields: Set<String> = ["instanceId", "state", "runner", "model", "servedName", "contextSize"]
        try require(Set(aliasStartResponse.keys) == expectedStartFields, "AliasStartResponse has the wrong allow-listed fields")
        let startRequired = try requiredFields("AliasStartResponse", schemas: schemas)
        try require(startRequired == ["instanceId", "state"], "AliasStartResponse must require instanceId and state")
        for (field, type) in [
            ("instanceId", "string"), ("state", "string"), ("runner", "string"),
            ("model", "string"), ("servedName", "string"), ("contextSize", "integer")
        ] {
            try require(dictionary(aliasStartResponse[field])?["type"] as? String == type, "AliasStartResponse.\(field) must be \(type)")
        }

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
        for field in ["instanceId", "state", "tokens", "gpus", "cpu", "memory", "speed", "promptProgress", "history"] {
            try require(stats[field] != nil, "Stats is missing \(field)")
        }
        let statsRequired = try requiredFields("Stats", schemas: schemas)
        try require(statsRequired.contains("state"), "Stats must require state")
        let history = try flattenedProperties("HistorySample", schemas: schemas)
        for field in ["t", "c", "m", "s", "p", "g"] {
            try require(history[field] != nil, "HistorySample is missing \(field)")
        }
        let historyRequired = try requiredFields("HistorySample", schemas: schemas)
        try require(historyRequired == ["t"], "HistorySample must require only t")
        let historyGPU = try flattenedProperties("HistoryGPU", schemas: schemas)
        for field in ["i", "u", "m"] {
            try require(historyGPU[field] != nil, "HistoryGPU is missing \(field)")
        }
        let historyGPURequired = try requiredFields("HistoryGPU", schemas: schemas)
        try require(historyGPURequired == ["i", "u"], "HistoryGPU must require i and u")
        let logs = try flattenedProperties("LogsResponse", schemas: schemas)
        for field in ["content", "nextOffset", "size", "missing", "staleOffset", "path"] {
            try require(logs[field] != nil, "LogsResponse is missing \(field)")
        }
        let logsRequired = try requiredFields("LogsResponse", schemas: schemas)
        try require(logsRequired == ["content", "nextOffset", "size"], "LogsResponse has the wrong required fields")
        for (field, type) in [
            ("content", "string"), ("nextOffset", "integer"), ("size", "integer"),
            ("missing", "boolean"), ("staleOffset", "boolean"), ("path", "string")
        ] {
            try require(dictionary(logs[field])?["type"] as? String == type, "LogsResponse.\(field) must be \(type)")
        }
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

    @Test func testVendoredContractDefinesEveryRouteAndSchemaUsedByClient() throws {
        let contract = try String(contentsOf: contractURL, encoding: .utf8)
        #expect(throws: Never.self, performing: { try validateContract(contract) })
    }

    @Test func testContractDriftFixtureIsDetected() throws {
        let contract = try String(contentsOf: contractURL, encoding: .utf8)
        let routeDrift = contract.replacingOccurrences(of: "/v1/engines/{instanceId}/metrics:", with: "/v1/old-metrics:")
        let routeError = #expect(throws: Drift.self, performing: { try validateContract(routeDrift) })
        #expect(routeError?.description.contains("GET /v1/engines/{instanceId}/metrics") == true)

        let schemaDrift = contract.replacingOccurrences(
            of: "        instanceId:\n          type: string\n          description: The daemon engine instance ID, distinct from any EC2 instance ID.",
            with: "        instanceID:\n          type: string\n          description: The daemon engine instance ID, distinct from any EC2 instance ID."
        )
        #expect(schemaDrift != contract, "the schema drift fixture must change the contract")
        let schemaError = #expect(throws: Drift.self, performing: { try validateContract(schemaDrift) })
        #expect(
            schemaError?.description.contains("StatusResponse is missing instanceId") == true
                || schemaError?.description.contains("Stats is missing instanceId") == true
        )
    }

    @Test func testAliasContractDriftFixturesAreDetected() throws {
        let contract = try String(contentsOf: contractURL, encoding: .utf8)
        let fixtures = [
            (
                "missing alias route",
                "/v1/aliases/{alias}:",
                "/v1/retired-alias:",
                "missing GET /v1/aliases/{alias}"
            ),
            (
                "wrong alias response schema",
                "$ref: \"#/components/schemas/AliasMetadataResponse\"",
                "$ref: \"#/components/schemas/StatusResponse\"",
                "GET /v1/aliases/{alias} uses #/components/schemas/StatusResponse"
            ),
            (
                "non-empty alias start request",
                "maxProperties: 0",
                "maxProperties: 1",
                "POST /v1/aliases/{alias}/start must accept only an optional empty JSON object"
            ),
            (
                "wrong alias metadata fields",
                "        sourceKind:\n          type: string\n          enum: [local, remote]",
                "        sourceType:\n          type: string\n          enum: [local, remote]",
                "AliasMetadataResponse has the wrong allow-listed fields"
            ),
            (
                "missing alias start identity requirement",
                "required: [instanceId, state]",
                "required: [state]",
                "AliasStartResponse must require instanceId and state"
            )
        ]
        for (name, original, replacement, expectedError) in fixtures {
            let drift = contract.replacingOccurrences(of: original, with: replacement)
            #expect(drift != contract, "\(name) fixture must change the contract")
            let error = #expect(throws: Drift.self, "\(name)", performing: { try validateContract(drift) })
            #expect(
                error?.description.contains(expectedError) == true,
                "\(name): expected error containing \(expectedError), got \(error?.description ?? "no error")"
            )
        }
    }
}
