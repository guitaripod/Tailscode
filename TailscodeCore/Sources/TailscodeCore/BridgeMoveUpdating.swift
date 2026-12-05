import CodingAgentKit
import Foundation

extension BridgeMoveEnvironment {
    /// A saved bridge updated the way the client's Updates page updates it: the same job, the
    /// same steps and the same refusals, so a move that needs a newer server and a press on
    /// that page are one thing and never two jobs on one machine. A bridge that installs new
    /// versions by itself says so, and the move then presses for it. A bridge the fresh look finds
    /// current already (it updated itself since the move last looked) is not pressed at all,
    /// and neither is one that already holds its update until its machine is free. A job is
    /// followed until it ends or the machine holds it: the wait can last hours, the machine
    /// finishes it alone, and the move says so instead of standing on a spinner.
    public static func updating(through driver: UpdateDriver) -> Update {
        Update(
            run: { bridgeID, step in
                let component = UpdateComponent.server(profileID: bridgeID)
                await driver.check(component)
                let found = driver.remembered(component)
                if BridgeMoveUpdating.refusal(of: found) == nil || found?.verdict.isHolding == true {
                    return nil
                }
                let job = FollowedJob()
                Task {
                    await driver.update(component)
                    job.end()
                }
                while !job.hasEnded {
                    let reading = driver.remembered(component)
                    if reading?.verdict.isHolding == true { return nil }
                    if let line = BridgeMoveUpdating.activity(of: reading) { step(line) }
                    try? await Task.sleep(for: .milliseconds(250))
                }
                let ended = driver.remembered(component)
                return ended?.verdict.isHolding == true ? nil : BridgeMoveUpdating.refusal(of: ended)
            },
            isHeld: { bridgeID in
                await driver.isHolding(.server(profileID: bridgeID))
            },
            keepsItselfCurrent: { bridgeID in
                await driver.keepsItselfCurrent(.server(profileID: bridgeID))
            })
    }
}

/// Whether the update job the move started has ended, read from the loop that says its steps.
private final class FollowedJob: @unchecked Sendable {
    private let lock = NSLock()
    private var ended = false

    var hasEnded: Bool { lock.withLock { ended } }

    func end() { lock.withLock { ended = true } }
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
