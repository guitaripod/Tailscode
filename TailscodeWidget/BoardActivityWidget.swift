import ActivityKit
import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif
import WidgetKit

private func board(_ context: ActivityViewContext<BoardActivityAttributes>) -> BoardModel {
    BoardModel(
        state: context.state, server: context.attributes.serverName, isStale: context.isStale,
        telling: { LiveActivityTellings.telling(for: $0) })
}

/// Where a tap on the board goes: the chat of a board of one, the Colosseum otherwise.
private func boardURL(_ model: BoardModel) -> URL? {
    if model.rows.count == 1, let id = model.ids.first { return BoardModel.url(id) }
    return BoardModel.agentsURL
}

/// The board: one Live Activity for every chat of a server (`LiveActivitySize.board`).
struct BoardActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BoardActivityAttributes.self) { context in
            let model = board(context)
            BoardCardView(model: model)
                .widgetURL(boardURL(model))
        } dynamicIsland: { context in
            let model = board(context)
            let lead = model.lead
            let single = model.rows.count == 1
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if let lead {
                        CardOrb(model: lead, size: single ? 46 : 34)
                            .padding(.leading, 6)
                            .padding(.top, 4)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    if single, let lead {
                        IslandTitle(model: lead)
                    } else {
                        BoardIslandTitle(model: model)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if single, let lead {
                        VStack(alignment: .trailing, spacing: 2) {
                            CardClock(model: lead, size: 16, as: .callout)
                            Text(lead.server)
                                .font(.caption2)
                                .foregroundStyle(lead.inks.dim)
                                .lineLimit(1)
                        }
                        .padding(.trailing, 6)
                        .padding(.top, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if single, let lead {
                        IslandBottom(model: lead)
                    } else {
                        BoardIslandRows(model: model)
                    }
                }
            } compactLeading: {
                if let lead { IslandDot(model: lead, size: 22) }
            } compactTrailing: {
                BoardIslandTrailing(model: model)
            } minimal: {
                if let lead { IslandDot(model: lead, size: 22) }
            }
            .widgetURL(boardURL(model))
            .keylineTint(lead?.ink ?? model.inks.working)
            .contentMargins(.horizontal, 14, for: .expanded)
        }
        .supplementalActivityFamilies([.small])
    }
}
