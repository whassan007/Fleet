import Foundation

/// C19 Remote-Only Execution Policy Violations.
public enum RemoteExecutionPolicyViolation: Error, Codable, Sendable, Equatable, CustomStringConvertible {
    case localInferenceDenied(hostID: String, endpoint: String)
    case localWorkloadExecutionDenied(command: String)
    case unleasedWorkerExecutionDenied(workerID: String)
    case privateTaskEgressDenied(destination: String)

    public var description: String {
        switch self {
        case .localInferenceDenied(let hostID, let endpoint):
            return "C19 Remote-Only Policy Violation: Local inference denied for host '\(hostID)' at '\(endpoint)'."
        case .localWorkloadExecutionDenied(let command):
            return "C19 Remote-Only Policy Violation: Local workload execution denied on control-plane MacBook (\(command.prefix(120)))."
        case .unleasedWorkerExecutionDenied(let workerID):
            return "C27 Remote Execution Policy Violation: Worker '\(workerID)' has no valid fenced Wazir lease."
        case .privateTaskEgressDenied(let destination):
            return "C13 Privacy Policy Violation: 🔒 Private task blocked from egress to '\(destination)'."
        }
    }
}

public struct RemoteOnlyAuditEvent: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var timestamp: Date
    public var operationKind: String
    public var target: String
    public var allowed: Bool
    public var violationReason: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        operationKind: String,
        target: String,
        allowed: Bool,
        violationReason: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.operationKind = operationKind
        self.target = target
        self.allowed = allowed
        self.violationReason = violationReason
    }
}

/// Enforces C19 Remote-Only Execution across Fleet's control-plane MacBook.
/// Blocks local inference endpoints and local workload execution while permitting
/// sanctioned control-plane operations (SSH transport, git metadata reads, Wazir/DeepSeek supervision).
public actor RemoteOnlyExecutionPolicy {
    public static let shared = RemoteOnlyExecutionPolicy()

    private let storage: FleetStorage?
    private var auditEvents: [RemoteOnlyAuditEvent] = []
    public private(set) var remoteOnlyEnabled: Bool

    public init(storage: FleetStorage? = nil, remoteOnlyEnabled: Bool = true) {
        self.storage = storage
        self.remoteOnlyEnabled = remoteOnlyEnabled
    }

    public func setRemoteOnlyEnabled(_ enabled: Bool) {
        remoteOnlyEnabled = enabled
    }

    /// Validates an inference endpoint URL against C19 remote-only policy.
    public func validateInferenceEndpoint(url: URL, hostID: String? = nil, isLocalHost: Bool = false) throws {
        guard remoteOnlyEnabled else { return }
        let host = (url.host ?? "").lowercased()
        let isLoopback = host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "0.0.0.0"
        if isLocalHost || isLoopback || hostID == "macbook" {
            let violation = RemoteExecutionPolicyViolation.localInferenceDenied(
                hostID: hostID ?? (isLoopback ? "macbook-loopback" : "unknown"),
                endpoint: url.absoluteString
            )
            recordAudit(operationKind: "inference_endpoint", target: url.absoluteString, allowed: false, reason: violation.description)
            throw violation
        }
    }

    /// Validates a local shell/workload command against C19 remote-only policy.
    public func validateLocalExecution(command: String, hostID: String? = nil) throws {
        guard remoteOnlyEnabled else { return }
        let violation = RemoteExecutionPolicyViolation.localWorkloadExecutionDenied(command: command)
        recordAudit(operationKind: "local_shell_workload", target: hostID ?? "macbook", allowed: false, reason: violation.description)
        throw violation
    }

    /// Validates that a 🔒 private task only targets authorized LAN/Tailscale open-weight workers.
    public func validatePrivateTaskTarget(workerID: String, isCloudProvider: Bool, authorizedLocalClusterIDs: Set<String> = ["dgx", "jetson", "studio", "rtx", "gb10", "legion"]) throws {
        if isCloudProvider || !authorizedLocalClusterIDs.contains(workerID) {
            let violation = RemoteExecutionPolicyViolation.privateTaskEgressDenied(destination: workerID)
            recordAudit(operationKind: "private_task_egress", target: workerID, allowed: false, reason: violation.description)
            throw violation
        }
        recordAudit(operationKind: "private_task_egress", target: workerID, allowed: true, reason: nil)
    }

    public func allAuditEvents() -> [RemoteOnlyAuditEvent] {
        auditEvents
    }

    private func recordAudit(operationKind: String, target: String, allowed: Bool, reason: String?) {
        let ev = RemoteOnlyAuditEvent(
            operationKind: operationKind,
            target: target,
            allowed: allowed,
            violationReason: reason
        )
        auditEvents.append(ev)
        if auditEvents.count > 500 {
            auditEvents.removeFirst(auditEvents.count - 500)
        }
        if let storage {
            try? storage.save(ev, namespace: "remote_only_audit_events", id: ev.id.uuidString)
        }
    }
}
