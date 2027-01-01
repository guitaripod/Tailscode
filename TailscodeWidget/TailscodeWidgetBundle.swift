import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif
import WidgetKit

@main
struct TailscodeWidgetBundle: WidgetBundle {
    init() {
        TailscodeLogging.configure()
        LiveActivitySettings.suiteName = UsageWidgetStore.suiteName
    }

    var body: some Widget {
        UsageWidget()
        TopUsageControl()
        QuickAskControl()
        AgentsControl()
        CarModeControl()
        LiveActivityWidget()
        BoardActivityWidget()
        StudioActivityWidget()
        DownloadActivityWidget()
    }
}
