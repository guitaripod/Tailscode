import ActivityKit
import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif
import WidgetKit

/// The downloads' Live Activity.
struct DownloadActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DownloadActivityAttributes.self) { context in
            DownloadCardView(model: DownloadCardModel(context.state, isStale: context.isStale))
        } dynamicIsland: { context in
            let model = DownloadCardModel(context.state, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    DownloadBadge(model: model, item: model.lead, side: 32)
                        .padding(.leading, 8)
                        .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    DownloadEnd(model: model, item: model.lead, size: 18)
                        .frame(height: 32)
                        .padding(.trailing, 8)
                        .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    DownloadIslandFoot(model: model)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)
                }
            } compactLeading: {
                DownloadRing(model: model, side: 22)
            } compactTrailing: {
                DownloadIslandTrailing(model: model)
            } minimal: {
                DownloadRing(model: model, side: 22)
            }
            .widgetURL(DownloadCardLink.url())
            .keylineTint(model.lead.map(model.ink))
            .contentMargins(.horizontal, 14, for: .expanded)
        }
        .supplementalActivityFamilies([.small])
    }
}
