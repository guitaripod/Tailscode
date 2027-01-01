import Foundation
import Synchronization

/// The unit this process was handed: a widget by its app, whose own choices it cannot read, or a demo
/// staged for a picture.
enum QuotaUnitLoan {
    private static let held = Mutex<QuotaUnit?>(nil)

    static var unit: QuotaUnit? { held.withLock { $0 } }

    static func lend(_ unit: QuotaUnit?) { held.withLock { $0 = unit } }
}
