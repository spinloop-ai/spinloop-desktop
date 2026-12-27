import Foundation

/// A daemon state value. The raw value is retained so a newer daemon can add a
/// state without making the app discard the whole response.
public struct EngineState: Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let idle = EngineState(rawValue: "idle")
    public static let running = EngineState(rawValue: "running")
    public static let stopped = EngineState(rawValue: "stopped")
    public static let crashed = EngineState(rawValue: "crashed")

    public var isRunning: Bool { rawValue == Self.running.rawValue }
}

extension EngineState: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct EngineEndpoint: Codable, Equatable, Sendable {
    public var host: String?
    public var port: Int?
    public var path: String?
    public var loopbackOnly: Bool?
    public var requiresKey: Bool?

    public init(host: String? = nil, port: Int? = nil, path: String? = nil, loopbackOnly: Bool? = nil, requiresKey: Bool? = nil) {
        self.host = host
        self.port = port
        self.path = path
        self.loopbackOnly = loopbackOnly
        self.requiresKey = requiresKey
    }
}

/// Status for one daemon engine instance. A missing ID is rendered unavailable
/// and cannot be used as a stop target.
public struct EngineInstance: Codable, Equatable, Sendable {
    public var instanceId: String?
    public var state: EngineState
    public var runner: String?
    public var model: String?
    public var servedName: String?
    public var contextSize: Int?
    public var uptimeSeconds: Int?
    public var lastActiveAt: String?
    public var idleSeconds: Int?
    public var ready: String?
    public var engine: EngineEndpoint?

    public init(
        instanceId: String?,
        state: EngineState,
        runner: String? = nil,
        model: String? = nil,
        servedName: String? = nil,
        contextSize: Int? = nil,
        uptimeSeconds: Int? = nil,
        lastActiveAt: String? = nil,
        idleSeconds: Int? = nil,
        ready: String? = nil,
        engine: EngineEndpoint? = nil
    ) {
        self.instanceId = instanceId
        self.state = state
        self.runner = runner
        self.model = model
        self.servedName = servedName
        self.contextSize = contextSize
        self.uptimeSeconds = uptimeSeconds
        self.lastActiveAt = lastActiveAt
        self.idleSeconds = idleSeconds
        self.ready = ready
        self.engine = engine
    }
}

public struct EngineListResponse: Codable, Equatable, Sendable {
    public var instances: [EngineInstance]

    public init(instances: [EngineInstance]) {
        self.instances = instances
    }
}

/// The daemon's read-only liveness and compatibility response.
public struct PingResponse: Codable, Equatable, Sendable {
    public var status: String
    public var version: String

    public init(status: String, version: String) {
        self.status = status
        self.version = version
    }
}

/// One allow-listed entry returned by the daemon's alias-list route.
public struct AliasListEntry: Codable, Equatable, Sendable {
    public var alias: String
    public var status: String
    public var sourceKind: String?
    public var provider: String?
    public var model: String?
    public var servedName: String?
    public var contextSize: Int?

    public init(
        alias: String,
        status: String,
        sourceKind: String? = nil,
        provider: String? = nil,
        model: String? = nil,
        servedName: String? = nil,
        contextSize: Int? = nil
    ) {
        self.alias = alias
        self.status = status
        self.sourceKind = sourceKind
        self.provider = provider
        self.model = model
        self.servedName = servedName
        self.contextSize = contextSize
    }
}

public struct AliasListResponse: Codable, Equatable, Sendable {
    public var aliases: [AliasListEntry]

    public init(aliases: [AliasListEntry]) {
        self.aliases = aliases
    }
}

/// The non-secret, allow-listed metadata returned for a daemon-local alias.
/// Source references, raw configuration, environment values, serve arguments,
/// and credentials are deliberately not represented here.
public struct AliasMetadataResponse: Codable, Equatable, Sendable {
    public var alias: String
    public var sourceKind: String
    public var provider: String
    public var model: String
    public var servedName: String?
    public var contextSize: Int?

    public init(
        alias: String,
        sourceKind: String,
        provider: String,
        model: String,
        servedName: String? = nil,
        contextSize: Int? = nil
    ) {
        self.alias = alias
        self.sourceKind = sourceKind
        self.provider = provider
        self.model = model
        self.servedName = servedName
        self.contextSize = contextSize
    }
}

/// The allow-listed initial status returned by an alias-derived start. This is
/// intentionally separate from EngineInstance: the latter can decode additional
/// status fields that the alias API does not expose.
public struct AliasStartResponse: Codable, Equatable, Sendable {
    public var instanceId: String?
    public var state: EngineState
    public var runner: String?
    public var model: String?
    public var servedName: String?
    public var contextSize: Int?

    public init(
        instanceId: String?,
        state: EngineState,
        runner: String? = nil,
        model: String? = nil,
        servedName: String? = nil,
        contextSize: Int? = nil
    ) {
        self.instanceId = instanceId
        self.state = state
        self.runner = runner
        self.model = model
        self.servedName = servedName
        self.contextSize = contextSize
    }
}

public struct TokenStats: Codable, Equatable, Sendable {
    public var running: Int?
    public var counter: Int?
    public var promptTokens: Int?
    public var generationTokens: Int?
    public var requests: Int?

    public init(running: Int? = nil, counter: Int? = nil, promptTokens: Int? = nil, generationTokens: Int? = nil, requests: Int? = nil) {
        self.running = running
        self.counter = counter
        self.promptTokens = promptTokens
        self.generationTokens = generationTokens
        self.requests = requests
    }
}

public struct GpuStat: Codable, Equatable, Sendable {
    public var index: Int?
    public var name: String?
    public var utilization: Int?
    public var memoryUsed: Int?
    public var memoryTotal: Int?
    public var temperature: Int?

    public init(index: Int? = nil, name: String? = nil, utilization: Int? = nil, memoryUsed: Int? = nil, memoryTotal: Int? = nil, temperature: Int? = nil) {
        self.index = index
        self.name = name
        self.utilization = utilization
        self.memoryUsed = memoryUsed
        self.memoryTotal = memoryTotal
        self.temperature = temperature
    }
}

public struct CpuStat: Codable, Equatable, Sendable {
    public var utilization: Double?

    public init(utilization: Double? = nil) {
        self.utilization = utilization
    }
}

public struct MemoryStat: Codable, Equatable, Sendable {
    public var total: Int?
    public var used: Int?

    public init(total: Int? = nil, used: Int? = nil) {
        self.total = total
        self.used = used
    }
}

public struct HistoryGPU: Codable, Equatable, Sendable {
    public var index: Int
    public var utilization: Int
    public var memoryPercent: Double?

    public init(index: Int, utilization: Int, memoryPercent: Double? = nil) {
        self.index = index
        self.utilization = utilization
        self.memoryPercent = memoryPercent
    }

    enum CodingKeys: String, CodingKey {
        case index = "i"
        case utilization = "u"
        case memoryPercent = "m"
    }
}

public struct HistorySample: Codable, Equatable, Sendable {
    public var time: Int64
    public var cpu: Double?
    public var memoryPercent: Double?
    public var speed: Double?
    public var prompt: Double?
    public var gpus: [HistoryGPU]?

    public init(
        time: Int64,
        cpu: Double? = nil,
        memoryPercent: Double? = nil,
        speed: Double? = nil,
        prompt: Double? = nil,
        gpus: [HistoryGPU]? = nil
    ) {
        self.time = time
        self.cpu = cpu
        self.memoryPercent = memoryPercent
        self.speed = speed
        self.prompt = prompt
        self.gpus = gpus
    }

    enum CodingKeys: String, CodingKey {
        case time = "t"
        case cpu = "c"
        case memoryPercent = "m"
        case speed = "s"
        case prompt = "p"
        case gpus = "g"
    }
}

/// Metrics are optional by contract. In particular, an omitted counter is not
/// a zero counter.
public struct EngineMetrics: Codable, Equatable, Sendable {
    public var state: EngineState?
    public var runner: String?
    public var modelId: String?
    public var servedName: String?
    public var contextSize: Int?
    public var uptimeSeconds: Int?
    public var tokens: TokenStats?
    public var gpus: [GpuStat]?
    public var cpu: CpuStat?
    public var memory: MemoryStat?
    public var speed: Double?
    public var promptProgress: Double?
    public var promptEtaSeconds: Double?
    public var errors: [String]?
    public var lastActiveAt: String?
    public var idleSeconds: Int?
    public var ready: String?
    public var instanceId: String?
    public var history: [HistorySample]?

    public init(
        state: EngineState? = nil,
        runner: String? = nil,
        modelId: String? = nil,
        servedName: String? = nil,
        contextSize: Int? = nil,
        uptimeSeconds: Int? = nil,
        tokens: TokenStats? = nil,
        gpus: [GpuStat]? = nil,
        cpu: CpuStat? = nil,
        memory: MemoryStat? = nil,
        speed: Double? = nil,
        promptProgress: Double? = nil,
        promptEtaSeconds: Double? = nil,
        errors: [String]? = nil,
        lastActiveAt: String? = nil,
        idleSeconds: Int? = nil,
        ready: String? = nil,
        instanceId: String? = nil,
        history: [HistorySample]? = nil
    ) {
        self.state = state
        self.runner = runner
        self.modelId = modelId
        self.servedName = servedName
        self.contextSize = contextSize
        self.uptimeSeconds = uptimeSeconds
        self.tokens = tokens
        self.gpus = gpus
        self.cpu = cpu
        self.memory = memory
        self.speed = speed
        self.promptProgress = promptProgress
        self.promptEtaSeconds = promptEtaSeconds
        self.errors = errors
        self.lastActiveAt = lastActiveAt
        self.idleSeconds = idleSeconds
        self.ready = ready
        self.instanceId = instanceId
        self.history = history
    }
}

/// A bounded slice of one instance's captured output. The daemon's local log
/// path is deliberately not modelled: the app displays log content, never the
/// file location or any other response field that could disclose host details.
public struct LogsResponse: Codable, Equatable, Sendable {
    public var content: String
    public var nextOffset: Int64
    public var size: Int64
    public var missing: Bool?
    public var staleOffset: Bool?

    public init(content: String, nextOffset: Int64, size: Int64, missing: Bool? = nil, staleOffset: Bool? = nil) {
        self.content = content
        self.nextOffset = nextOffset
        self.size = size
        self.missing = missing
        self.staleOffset = staleOffset
    }
}

public struct StartRequest: Codable, Equatable, Sendable {
    public var runner: String
    public var modelId: String?
    public var quant: String?
    public var contextSize: Int?
    public var parallel: Int?
    public var servedModelName: String?
    public var serveArgs: [String]?
    public var companions: [String: String]?
    public var spinloopVersion: String?
    public var instanceType: String?
    public var engineApiKey: String?

    public init(runner: String, modelId: String? = nil, quant: String? = nil, contextSize: Int? = nil, parallel: Int? = nil, servedModelName: String? = nil, serveArgs: [String]? = nil, companions: [String: String]? = nil, spinloopVersion: String? = nil, instanceType: String? = nil, engineApiKey: String? = nil) {
        self.runner = runner
        self.modelId = modelId
        self.quant = quant
        self.contextSize = contextSize
        self.parallel = parallel
        self.servedModelName = servedModelName
        self.serveArgs = serveArgs
        self.companions = companions
        self.spinloopVersion = spinloopVersion
        self.instanceType = instanceType
        self.engineApiKey = engineApiKey
    }
}

/// The start endpoint returns the new StatusResponse directly, including its
/// instanceId; there is no nested status envelope.
public typealias StartResponse = EngineInstance

public struct DaemonErrorPayload: Codable, Equatable, Sendable {
    public var error: String

    public init(error: String) {
        self.error = error
    }
}
