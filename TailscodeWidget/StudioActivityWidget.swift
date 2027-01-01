import ActivityKit
import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif
import WidgetKit

/// The Studio's Live Activity: the picture or the clip in hand, with how long it has been at it.
struct StudioActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StudioActivityAttributes.self) { context in
            StudioCardView(model: StudioCardModel(context.state, isStale: context.isStale))
        } dynamicIsland: { context in
            let model = StudioCardModel(context.state, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    StudioCardArt(model: model, side: 48)
                        .padding(.leading, 4)
                        .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    StudioIslandTitle(model: model)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StudioIslandEnd(model: model)
                        .padding(.trailing, 4)
                        .padding(.top, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    StudioCardFoot(model: model)
                        .padding(.horizontal, 4)
                        .padding(.top, 6)
                        .padding(.bottom, 4)
                }
            } compactLeading: {
                StudioCardArt(model: model, side: 22)
            } compactTrailing: {
                StudioIslandTrailing(model: model)
            } minimal: {
                StudioIslandRing(model: model)
            }
            .widgetURL(model.url)
            .keylineTint(model.ink)
            .contentMargins(.horizontal, 14, for: .expanded)
        }
        .supplementalActivityFamilies([.small])
    }
}
