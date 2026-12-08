import Foundation

/// Which edge of a desktop window the chat list stands on.
public enum SidebarEdge: String, CaseIterable, Sendable {
    case left, right
}

/// The arithmetic that keeps the chat list the same width whichever edge it stands on. A divider
/// stores the chat list's own width, so changing the edge must flip the paned's position around
/// the handle rather than interpret the same number as the other pane's size.
public enum SidebarPlacement {
    /// The width the chat list may never fall under, held by the window's divider.
    public static let minimumWidth: Int32 = 190
    /// The room the conversation keeps beside the chat list.
    public static let minimumContent: Int32 = 200

    public static func width(position: Int32, total: Int32, handle: Int32, edge: SidebarEdge) -> Int32 {
        switch edge {
        case .left:
            return max(position, 0)
        case .right:
            return max(total - position - max(handle, 0), 0)
        }
    }

    public static func position(width: Int32, total: Int32, handle: Int32, edge: SidebarEdge) -> Int32 {
        switch edge {
        case .left:
            return max(min(width, max(total, 0)), 0)
        case .right:
            return max(total - max(width, 0) - max(handle, 0), 0)
        }
    }

    public static func clampedWidth(_ width: Int32, total: Int32, handle: Int32, edge: SidebarEdge) -> Int32 {
        guard total > 0 else { return max(width, minimumWidth) }
        let content = minimumContent + (edge == .right ? max(handle, 0) : 0)
        let maximum = max(total - content, minimumWidth)
        return min(max(width, minimumWidth), maximum)
    }
}
