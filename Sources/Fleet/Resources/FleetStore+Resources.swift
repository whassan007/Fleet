import FleetCore
import Foundation

extension FleetStore {
    /// Records a real resource execution outcome in the project-scoped Learning Center.
    /// Only identifiers and measurements are stored — never prompts, outputs, endpoints or credentials.
    func recordResourceOutcome(_ rec: ResourceUsageRecord) {
        let type: FleetLearningEventType = rec.success ? .agentCompleted
            : (rec.errorKind == .unreachable || rec.errorKind == .timeout ? .machineUnavailable : .modelFailed)
        var meta: [String: String] = ["source": "resource-gate", "provider": rec.providerID, "resource": rec.profileID]
        if let role = rec.role { meta["role"] = role.rawValue }
        if let kind = rec.errorKind { meta["errorKind"] = kind.rawValue }
        if let out = rec.outputTokens { meta["outputTokens"] = "\(out)" }
        let project = projectFolderPath
        let runtime = controlPlane
        Task {
            _ = await runtime.persistentLearningEngine.recordEvent(type: type, projectPathOrID: project, scope: .project, model: rec.modelID,
                                         machine: rec.machineID, durationMS: Int(rec.durationMS ?? 0),
                                         outcome: rec.success ? "success" : "failure", metadata: meta)
        }
    }
}
