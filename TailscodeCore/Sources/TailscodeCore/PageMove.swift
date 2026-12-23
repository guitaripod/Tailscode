import Foundation

/// How far a key moves a page. The chat's own scrolling keys read a page as well, once they are the app's
/// again, and both desktops run the same words in it, so both move the same thing by as much.
public enum PageMove: Sendable, Equatable {
    /// So many points down, or up when there are fewer than none.
    case points(Double)
    /// So much of what shows at once.
    case pages(Double)
    case top
    case bottom

    /// What one of the app's scrolling keys asks of a page, or nil for a key that asks for something else.
    public init?(_ action: KeyAction) {
        switch action {
        case .scrollDown: self = .points(60)
        case .scrollUp: self = .points(-60)
        case .halfPageDown: self = .pages(0.5)
        case .halfPageUp: self = .pages(-0.5)
        case .scrollTop: self = .top
        case .scrollBottom: self = .bottom
        default: return nil
        }
    }

    /// What the page is told. It moves what a reader would mean: whatever scrolls under the middle of the
    /// page, since many a page is a frame around the part that does, and once that has no further to go,
    /// what holds it.
    public var script: String {
        """
        (() => {
          const root = document.scrollingElement || document.documentElement;
          const goes = (part) => {
            const held = getComputedStyle(part).overflowY;
            if (held !== 'auto' && held !== 'scroll' && held !== 'overlay') return false;
            const room = part.scrollHeight - part.clientHeight;
            return room >= 1 && (\(isDown) ? part.scrollTop < room - 1 : part.scrollTop > 0);
          };
          let part = document.elementFromPoint(innerWidth / 2, innerHeight / 2);
          while (part && part !== root && !goes(part)) part = part.parentElement;
          part = part || root;
          part.scrollTo({ top: \(target), behavior: 'instant' });
        })()
        """
    }

    private var isDown: Bool {
        switch self {
        case .points(let distance), .pages(let distance): return distance > 0
        case .top: return false
        case .bottom: return true
        }
    }

    private var target: String {
        switch self {
        case .points(let distance): return "part.scrollTop + \(distance)"
        case .pages(let share): return "part.scrollTop + part.clientHeight * \(share)"
        case .top: return "0"
        case .bottom: return "part.scrollHeight"
        }
    }
}
