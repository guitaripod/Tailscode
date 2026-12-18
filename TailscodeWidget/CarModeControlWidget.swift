import AppIntents
import SwiftUI
import WidgetKit

/// Car mode from Control Center, the Lock Screen or the Action Button: one press as the phone goes onto the dashboard.
struct CarModeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.guitaripod.tailscode.CarModeControl") {
            ControlWidgetButton(action: StartCarModeIntent()) {
                Label {
                    Text(LocalizedStringResource("Car Mode"))
                } icon: {
                    Image(systemName: "car.fill")
                }
            }
        }
        .displayName(LocalizedStringResource("Car Mode"))
        .description(LocalizedStringResource("Your agents read aloud and answered by voice."))
    }
}
