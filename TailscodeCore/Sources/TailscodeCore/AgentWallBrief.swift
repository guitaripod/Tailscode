import CodingAgentKit
import Foundation

/// What there is to say of an agent beyond its line, where there is room: the counts of the work, its
/// own plan, what it last said, its earlier steps and the files it changed. Its line, its command and
/// its latest step come first at any size; `ColosseumComposer` fits as much of the rest as the plate
/// holds.
public struct WallBrief: Sendable, Equatable {
    /// One dim line of counts: "38 tools · 4 files +120 −35".
    public var facts: String?
    public var plan: WallPlan?
    /// What the agent last said, in plain words, a few lines at most.
    public var said: String?
    /// The files the work changed, with the lines each gained and lost, newest last.
    public var files: [WallFile]

    public init(facts: String? = nil, plan: WallPlan? = nil, said: String? = nil, files: [WallFile] = []) {
        self.facts = facts
        self.plan = plan
        self.said = said
        self.files = files
    }

    public static let empty = WallBrief()

    public var isEmpty: Bool { facts == nil && plan == nil && said == nil && files.isEmpty }

    /// "38 tools · 4 files +120 −35", or nil when the work has nothing to count yet.
    static func line(tools: Int, files: [WallFile]) -> String? {
        var parts: [String] = []
        if tools > 0 { parts.append(tools == 1 ? Localized.text("1 tool") : Localized.text("%lld tools", tools)) }
        if !files.isEmpty {
            let added = files.reduce(0) { $0 + $1.added }
            let removed = files.reduce(0) { $0 + $1.removed }
            var changed =
                files.count == 1
                ? Localized.text("edited 1 file") : Localized.text("edited %lld files", files.count)
            if added + removed > 0 { changed += " " + WallFile.counts(added: added, removed: removed) }
            parts.append(changed)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// The agent's own to-do list as a tile says it: how far through, the item it is on, and what is next.
public struct WallPlan: Sendable, Equatable {
    public let done: Int
    public let total: Int
    public let current: String?
    public let next: [String]

    public init(done: Int, total: Int, current: String?, next: [String]) {
        self.done = done
        self.total = total
        self.current = current
        self.next = next
    }

    /// "Plan · 4 of 7".
    public var headline: String {
        Localized.text("Plan · %d of %d", done, total)
    }

    /// The lines under the headline, the one in hand first: "▸ Fixing the retry timer", "○ Run the suite".
    public var lines: [String] {
        (current.map { ["▸ " + $0] } ?? []) + next.map { "○ " + $0 }
    }

    /// How full the plan is, `0...1`, for a client that draws it as a bar.
    public var fraction: Double { total > 0 ? Double(done) / Double(total) : 0 }
}

/// One file the work changed.
public struct WallFile: Sendable, Equatable {
    public let name: String
    public let added: Int
    public let removed: Int

    public init(name: String, added: Int, removed: Int) {
        self.name = name
        self.added = added
        self.removed = removed
    }

    public var words: String {
        added + removed > 0 ? name + " " + Self.counts(added: added, removed: removed) : name
    }

    /// "+12 −3", with a real minus sign, and only the side that moved.
    static func counts(added: Int, removed: Int) -> String {
        [added > 0 ? "+\(added)" : nil, removed > 0 ? "\u{2212}\(removed)" : nil]
            .compactMap { $0 }.joined(separator: " ")
    }
}
