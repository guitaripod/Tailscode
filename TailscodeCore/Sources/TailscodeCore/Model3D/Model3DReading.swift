import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// Why a 3D model an agent named is not on the screen.
public enum Model3DFailure: Error, Sendable, Equatable {
    case missing
    case noBlender
    case empty
    case tooSlow
    case unreadable
    case oldServer
    case unreachable

    public var isRetryable: Bool { self == .unreachable || self == .noBlender || self == .tooSlow }

    public init(_ error: any Error) {
        switch error {
        case let failure as Model3DFailure: self = failure
        case ModelViewFailure.noBlender: self = .noBlender
        case ModelViewFailure.empty: self = .empty
        case ModelViewFailure.tooSlow: self = .tooSlow
        case ModelViewFailure.unreadable: self = .unreadable
        case AgentError.http(let status, _) where status == 404 || status == 410: self = .missing
        default: self = .unreachable
        }
    }
}

/// What a 3D model says in a transcript, in the same words on every client.
public enum Model3DReading {
    /// The line under a model: its name, what it is, and how many objects it is made of.
    public static func caption(name: String, facts: Model3DShelf.Facts?) -> String {
        var words = [name, Localized.text("3D model")]
        if let parts = facts?.parts, parts > 1 { words.append(Localized.text("%lld parts", parts)) }
        return words.joined(separator: " · ")
    }

    /// The line under the name of a model that is open: how big it is and what it is made of.
    public static func detail(_ facts: Model3DShelf.Facts) -> String {
        let parts = facts.parts.flatMap { $0 > 1 ? Localized.text("%lld parts", $0) : nil }
        return [measure(facts.size), parts].compactMap { $0 }.joined(separator: " · ")
    }

    /// What the frame says while the server works on the model.
    public static var preparing: String { Localized.text("Blender is getting it ready…") }

    public static func words(_ failure: Model3DFailure, name: String) -> String {
        switch failure {
        case .missing: return MediaTileReading.missing(name)
        case .noBlender: return Localized.text("%@ · install Blender on the server to see it in 3D", name)
        case .empty: return Localized.text("%@ · nothing in it to show", name)
        case .tooSlow: return Localized.text("%@ · too heavy to get ready, try again", name)
        case .unreadable: return Localized.text("%@ · Blender can't open it", name)
        case .oldServer: return Localized.text("%@ · update the server to see it in 3D", name)
        case .unreachable: return MediaTileReading.unreachable(name)
        }
    }

    /// What VoiceOver and a screen reader say of the picture of a model.
    public static func spoken(name: String, facts: Model3DShelf.Facts?) -> String { caption(name: name, facts: facts) }

    public static func added(_ part: String) -> String { Localized.text("%@ is in your message", part) }
    public static func removed(_ part: String) -> String { Localized.text("%@ is out of your message", part) }

    public static var turnHint: String { Localized.text("Turn it, or touch a part to name it") }
    public static var openTitle: String { Localized.text("Open full size") }
    public static var homeTitle: String { Localized.text("Back to the first view") }
    public static var roomTitle: String { Localized.text("See it in your room") }
    public static var blenderTitle: String { Localized.text("Open in Blender") }
    /// The same for a file on another computer, which is fetched first and stays as it is over there.
    public static var blenderCopyTitle: String { Localized.text("Open a copy in Blender") }
    public static var playTitle: String { Localized.text("Play its animation") }
    public static var pauseTitle: String { Localized.text("Pause its animation") }

    /// How big the model is in the world, for the way into a room: `1.2 × 0.8 × 0.4 m`.
    public static func measure(_ size: SIMD3<Double>?) -> String? {
        guard let size, size.max() > 0, size.max().isFinite else { return nil }
        let isSmall = size.max() < 1
        let scale = isSmall ? 100.0 : 1
        let numbers = [size.x, size.y, size.z].map { value -> String in
            let shown = value * scale
            return shown >= 10 ? String(Int(shown.rounded())) : String(format: "%.1f", shown)
        }
        return numbers.joined(separator: " × ") + (isSmall ? " cm" : " m")
    }
}
