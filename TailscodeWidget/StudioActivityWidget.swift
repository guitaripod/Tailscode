import ActivityKit
import SwiftUI
import TailscodeCore
import WidgetKit

/// The Studio's Live Activity: the picture or the clip in hand, counted down to when it should be here.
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
                    StudioCardClock(model: model, size: 19)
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
