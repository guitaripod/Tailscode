import CodingAgentKit
import Foundation

extension PresenceSignal {
    /// What one conversation adds to the aggregate: what this device watches first-hand, then what the listing said.
    public static func kind(presence: SessionPresence, session: AgentSession) -> ActivityKind? {
        switch presence {
        case .awaitingApproval: return .needsApproval
        case .running: return .working
        case .background(let tasks): return .inBackground(tasks: tasks)
        case .stalled(let tasks): return .stalled(tasks: tasks)
        case .unobserved, .unsettled, .failed:
            if session.isWorking { return .working }
            return session.backgroundWork.map { $0.stalled ? .stalled(tasks: $0.tasks) : .inBackground(tasks: $0.tasks) }
        }
    }
}
