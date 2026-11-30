import FleetCore
import Foundation

/// Connects Flow / orchestration workers to the shared resource state: atomic reservations before dispatch
/// and real outcomes after, which feed usage charts, the scheduler's history and Learning.
@MainActor
final class ResourceExecutionGate {
    private let center: ResourceCenter
    private let projectID: String?
    private let learning: (@MainActor (ResourceUsageRecord) -> Void)?

    init(center: ResourceCenter, projectID: String?, learning: (@MainActor (ResourceUsageRecord) -> Void)? = nil) {
        self.center = center
        self.projectID = projectID
        self.learning = learning
    }

    static func profileID(for w: FleetWorker) -> String {
        if let p = w.cloudProviderID {
            switch p {
            case "agy": return "cli-antigravity"
            case "claude": return "cli-claude-code"
            case "codex": return "cli-codex"
            default: return "cli-\(p)"
            }
        }
        return "\(w.host)-\(w.kind.rawValue)"
    }

    static func role(for agentID: String) -> WorkloadRole {
        switch agentID {
        case "planner": .planning
        case "critic": .critique
        case "synth": .metaOrchestration
        default: .coding
        }
    }

    func acquire(worker: FleetWorker, agentID: String) async -> (reservation: UUID?, rejection: String?) {
        let r = await center.store.reserve(profileID: Self.profileID(for: worker), modelID: worker.model,
                                           taskID: agentID, role: Self.role(for: agentID), projectID: projectID)
        await center.publish()
        return r
    }

    func finish(_ reservation: UUID?, worker: FleetWorker, agentID: String, success: Bool, error: String?,
                durationMS: Double, outputTokens: Int) {
        let pid = Self.profileID(for: worker)
        let rec = ResourceUsageRecord(profileID: pid, providerID: worker.cloudProviderID ?? Self.providerID(worker.kind),
                                      modelID: worker.model, machineID: worker.isCloud ? nil : worker.host,
                                      role: Self.role(for: agentID), projectID: projectID, durationMS: durationMS,
                                      outputTokens: outputTokens > 0 ? outputTokens : nil,
                                      success: success, errorKind: error.map(Self.classify))
        learning?(rec)
        let center = self.center
        Task {
            if let reservation {
                await center.store.release(reservationID: reservation, outcome: rec)
            } else {
                await center.store.recordUsage(rec)
            }
            await center.publish()
        }
    }

    static func providerID(_ k: RuntimeKind) -> String {
        switch k {
        case .ollama: "ollama"
        case .lmstudio: "lmstudio"
        case .mlx: "mlx"
        case .llamacpp: "llamacpp"
        case .vllm: "vllm"
        case .openaiCompatible: "openai-compatible"
        }
    }

    nonisolated static func classify(_ message: String) -> ResourceErrorKind {
        let m = message.lowercased()
        if m.contains("cancel") { return .cancelled }
        // A stall on one request does not show that the host is unreachable.
        if m.hasPrefix("watchdog:") { return .badResponse }
        if m.contains("429") || m.contains("rate limit") { return .rateLimited }
        if m.contains("quota") || m.contains("credit") || m.contains("402") { return .quotaExhausted }
        if m.contains("401") || m.contains("403") || m.contains("auth") || m.contains("sign in") || m.contains("login") { return .authFailed }
        if m.contains("timed out") || m.contains("timeout") || m.contains("stall") { return .timeout }
        if m.contains("connect") || m.contains("unreachable") || m.contains("offline") { return .unreachable }
        if m.contains("not found") || m.contains("404") { return .notFound }
        return .unknown
    }
}
