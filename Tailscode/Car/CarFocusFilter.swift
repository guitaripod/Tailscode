import AppIntents
import Foundation

/// A Focus filter the person attaches to the Driving Focus once: while that Focus is on, Tailscode opens in car mode.
/// A filter cannot launch an app, so it leaves the same route flag a control leaves, and the next time Tailscode comes
/// to the front during the drive it opens in car mode. A Focus that ends calls `perform` again with the parameter's
/// default, which is why the default is off: the end of a drive takes the flag back instead of leaving it.
struct CarFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Car Mode"
    static let description: IntentDescription? = IntentDescription(
        "Open Tailscode in car mode while this Focus is on.")

    @Parameter(title: "Open in car mode", default: false)
    var opensCarMode: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: opensCarMode ? "Opens in car mode" : "Opens as usual",
            subtitle: "Tailscode")
    }

    func perform() async throws -> some IntentResult {
        if opensCarMode {
            UsageWidgetStore.setPendingControlRoute("car")
        } else if UsageWidgetStore.peekPendingControlRoute() == "car" {
            _ = UsageWidgetStore.takePendingControlRoute()
        }
        return .result()
    }
}
