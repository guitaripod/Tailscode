import AppIntents
import SwiftUI
import WidgetKit

/// The Colosseum from Control Center, the Lock Screen or the Action Button: what every agent on
/// every machine is doing, one press from wherever the phone already is. Like the quick ask's, the
/// tile carries no state of its own to read; the world behind it is the reading.
struct AgentsControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.guitaripod.tailscode.AgentsControl") {
            ControlWidgetButton(action: OpenAgentsIntent()) {
                Label {
                    Text(verbatim: "Colosseum")
                } icon: {
                    Image(systemName: "building.columns")
                }
            }
        }
        .displayName("Colosseum")
        .description(LocalizedStringResource("See what every agent is doing."))
    }
}
