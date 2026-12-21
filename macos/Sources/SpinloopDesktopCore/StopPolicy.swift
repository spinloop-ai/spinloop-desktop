import Foundation

public enum StopPolicyError: Error, Equatable, LocalizedError {
    case missingTarget
    case blankInstanceID
    case ambiguousTarget
    case confirmationRequired

    public var errorDescription: String? {
        switch self {
        case .missingTarget:
            return "Choose an engine instance or explicitly confirm Stop All Engines."
        case .blankInstanceID:
            return "An engine instance ID is required; refusing to send an empty stop request."
        case .ambiguousTarget:
            return "Choose exactly one instance ID or all:true, not both."
        case .confirmationRequired:
            return "Stop All Engines requires explicit confirmation."
        }
    }
}

/// The only two stop targets accepted by the multi-engine daemon contract.
/// `allConfirmed` is deliberately not encoded: it is a capability granted by
/// the explicit confirmation policy, not a daemon field.
public struct StopRequest: Codable, Equatable, Sendable {
    public let instanceId: String?
    public let all: Bool?
    public let allConfirmed: Bool

    public init(instanceId: String? = nil, all: Bool = false, confirmed: Bool = false) throws {
        if all && !confirmed {
            throw StopPolicyError.confirmationRequired
        }
        if all && instanceId != nil {
            throw StopPolicyError.ambiguousTarget
        }
        if all {
            self.instanceId = nil
            self.all = true
            self.allConfirmed = true
            return
        }
        let trimmed = instanceId?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty else {
            throw StopPolicyError.missingTarget
        }
        self.instanceId = trimmed
        self.all = nil
        self.allConfirmed = false
    }

    public enum CodingKeys: String, CodingKey {
        case instanceId
        case all
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Decode without granting confirmation. The client rejects an
        // unconfirmed all:true value instead of trusting wire input.
        self.instanceId = try container.decodeIfPresent(String.self, forKey: .instanceId)
        self.all = try container.decodeIfPresent(Bool.self, forKey: .all)
        self.allConfirmed = false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(instanceId, forKey: .instanceId)
        try container.encodeIfPresent(all, forKey: .all)
    }
}

public enum StopPolicy {
    /// `confirmed` applies only to all:true. Instance stops never require the
    /// all-engine confirmation, but always require a non-blank ID.
    public static func request(instanceId: String? = nil, all: Bool = false, confirmed: Bool = false) throws -> StopRequest {
        if all && !confirmed {
            throw StopPolicyError.confirmationRequired
        }
        if all && instanceId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            throw StopPolicyError.ambiguousTarget
        }
        if !all && instanceId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
            throw StopPolicyError.blankInstanceID
        }
        return try StopRequest(instanceId: instanceId, all: all, confirmed: confirmed)
    }
}
