import FleetCore
import SwiftUI

/// Aggregate of a collapsed fan-out group. Purely derived from member nodes; nothing is hidden: failed members
/// are counted and surfaced first.
struct FlowGroupSummary: Equatable {
    var id: String
    var stage: Int
    var members: [FlowNode]

    var total: Int { members.count }
    var running: Int { members.filter(\.status.isActive).count }
    var done: Int { members.filter(\.status.isTerminalSuccess).count }
    var failed: Int { members.filter { $0.status == .failed }.count }
    var waiting: Int { total - running - done - failed }

    init(group: LayoutGroup, nodesByID: [String: FlowNode]) {
        id = group.id
        stage = group.stage
        members = group.memberIDs.compactMap { nodesByID[$0] }
    }

    var title: String { "Wave \(stage + 1)" }
    var workersText: String { "\(total) worker\(total == 1 ? "" : "s")" }

    /// Representative status: a failure wins, then activity, then completion.
    var aggregateStatus: FlowStatus {
        if failed > 0 { return .failed }
        if let active = members.first(where: \.status.isActive) { return active.status }
        if total > 0, done == total { return .done }
        if members.contains(where: { $0.status == .chosen }) { return .chosen }
        if members.contains(where: { $0.status == .queued }) { return .queued }
        return members.first?.status ?? .potential
    }

    /// Short aggregate label shown next to the status icon.
    var aggregateLabel: String {
        if failed > 0 { return "\(failed) failed" }
        if running > 0 { return "\(running) running" }
        if total > 0, done == total { return "All \(total) completed" }
        return aggregateStatus.label
    }

    /// "5 running · 2 done · 1 failed" (zero counts omitted).
    var countParts: [(count: Int, label: String, status: FlowStatus)] {
        [(running, "running", .running), (done, "done", .done), (failed, "failed", .failed), (waiting, "waiting", .queued)]
            .filter { $0.count > 0 }
    }

    var countsText: String {
        ([workersText] + countParts.map { "\($0.count) \($0.label)" }).joined(separator: " · ")
    }

    var hosts: [String] {
        var seen = Set<String>()
        return members.map(\.hostKey).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// When the group's outgoing edges become active: the last member to finish, once any has finished.
    var finishedAt: Double? { members.compactMap(\.finishedAt).max() }
    var startedAt: Double? { members.compactMap(\.startedAt).min() }
    var appearedAt: Double? { members.compactMap(\.appearedAt).min() }
}
