import FleetCore
import Foundation

/// Native notifications for mission events. Owner: codex-notify (to be expanded).
@MainActor
final class MissionNotifier {
    static let shared = MissionNotifier()
    func notify(missionTitle: String, status: Mission.Status) {}
}
