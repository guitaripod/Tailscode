import Foundation

extension WallPalette {
    public func ink(for worker: WorkerState) -> WallInk {
        switch worker {
        case .working: return working
        case .quiet: return quiet
        case .background(let stuck): return stuck ? needs : working
        case .finished: return dim
        }
    }
}
