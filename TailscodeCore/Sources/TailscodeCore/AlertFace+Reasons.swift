import Foundation

extension ActivityAlert.Reason {
    public var face: AlertFace {
        switch self {
        case .turnEnded: return .turnEnded
        case .turnFailed: return .turnFailed
        case .needsApproval: return .needsApproval
        case .needsAnswer: return .needsAnswer
        }
    }
}

extension MissedActivity.Reason {
    public var face: AlertFace {
        switch self {
        case .turnEnded: return .turnEnded
        case .turnFailed: return .turnFailed
        case .needsApproval: return .needsApproval
        case .needsAnswer: return .needsAnswer
        }
    }
}
