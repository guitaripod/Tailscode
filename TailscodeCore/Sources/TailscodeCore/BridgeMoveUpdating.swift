import CodingAgentKit
import Foundation

extension BridgeMoveEnvironment {
    /// A saved bridge updated the way the client's Updates page updates it: the same job, the
    /// same steps and the same refusals, so a move that needs a newer server and a press on
    /// that page are one thing and never two jobs on one machine. A bridge the fresh look finds
    /// current already (it updated itself since the move last looked) is not pressed at all.
    public static func updating(through driver: UpdateDriver) -> Update {
        { bridgeID, step in
            let component = UpdateComponent.server(profileID: bridgeID)
            await driver.check(component)
            if let found = driver.remembered(component), BridgeMoveUpdating.refusal(of: found) == nil {
                return nil
            }
            let saying = Task {
                while !Task.isCancelled {
                    if let line = BridgeMoveUpdating.activity(of: driver.remembered(component)) {
                        step(line)
                    }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            await driver.update(component)
            saying.cancel()
            return BridgeMoveUpdating.refusal(of: driver.remembered(component))
        }
    }
}

/// What the move says of a bridge's update, read from what the update desk wrote down.
public enum BridgeMoveUpdating {
    /// The step under way, for the one line the move's card has.
    static func activity(of reading: UpdateReading?) -> String? {
        reading.flatMap { UpdateCard($0).activity }
    }

    /// Nil for a server that ended on a build the project calls current or newer, and the
    /// update's own sentence for anything else: a job that failed, one the machine refused, one
    /// still waiting for the machine to go quiet.
    static func refusal(of reading: UpdateReading?) -> String? {
        guard let reading else { return Localized.text("The server did not say how its update went.") }
        switch reading.verdict {
        case .current, .ahead:
            return nil
        default:
            let card = UpdateCard(reading)
            return card.message ?? card.activity ?? card.headline
        }
    }
}
