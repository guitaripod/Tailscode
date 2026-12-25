import CodingAgentKit
import Foundation

extension ModelChooser {
    /// The heading a family is drawn under: the agent and the house on a list of the whole
    /// machine, and the house alone once the list is narrowed to that agent, where the agent's
    /// name in front of every heading is the chip above them said again.
    func heading(of family: ModelFamily) -> String {
        guard let agent = family.agentID, agent == door, let short = family.short else {
            return family.title
        }
        return short
    }

    /// The section a model is listed in below Yours, by id.
    func home(of candidate: ModelCandidate) -> String {
        if !reach.reaches(candidate) {
            return Self.awayPrefix + ModelReach.service(of: candidate.primary)
        }
        if candidate.isLocal { return Self.localID }
        if retired.contains(candidate.id) { return Self.earlierID }
        return candidate.family.key
    }

    /// The hosted models a newer one on the same line has replaced, by candidate id. A gateway
    /// lists every release it ever served, and eight versions of one model under a heading are
    /// seven rows between a person and the one they came for. The newest of each line stays
    /// under its house; the rest are kept under one heading at the foot of the list, found by
    /// name like everything else.
    ///
    /// Only a catalog too long to see whole puts anything away, and it never puts away what the
    /// person uses: the model the chat runs, a star and a pinned pair stay where they are. A line
    /// is one agent's — the newest Opus opencode reaches does not retire the newest Oh My Pi does.
    func superseded(in mine: [ModelCandidate]) -> Set<String> {
        let hosted = mine.filter { !$0.isLocal }
        guard hosted.count > Self.foldFrom else { return [] }
        let lines: [(ModelCandidate, String, ModelLineage)] = hosted.compactMap { candidate in
            guard let lineage = Self.lineage(of: candidate) else { return nil }
            let agent = candidate.primary.model.agentName == nil ? "" : candidate.primary.providerID
            return (candidate, agent + "·" + lineage.family, lineage)
        }
        let releases = Dictionary(grouping: lines, by: \.1).mapValues { $0.map(\.2) }
        let kept = pinnedKeys.union(selected.map { [$0.rawValue] } ?? [])
        return Set(
            lines.compactMap { candidate, line, lineage -> String? in
                guard releases[line]?.contains(where: { Self.surelyNewer($0, than: lineage) }) == true,
                    !candidate.offers.contains(where: { kept.contains($0.selection.rawValue) })
                else { return nil }
                return candidate.id
            })
    }

    /// The line a folded model stands on, read from the first of its ids that says a version.
    private static func lineage(of candidate: ModelCandidate) -> ModelLineage? {
        candidate.offers.lazy.compactMap { ModelLineage.of(ModelGate.bareID($0.model)) }.first
    }

    /// Whether `top` is past `other` beyond doubt. Versions are compared as numbers, which reads
    /// `4.20` as past `4.7`; some makers mean exactly that and some mean four-point-two, so a
    /// place after the first where the two differ in length settles nothing and retires nobody.
    static func surelyNewer(_ top: ModelLineage, than other: ModelLineage) -> Bool {
        guard top.isNewer(than: other) else { return false }
        let width = max(top.version.count, other.version.count)
        for index in 0..<width {
            let mine = index < top.version.count ? top.version[index] : 0
            let theirs = index < other.version.count ? other.version[index] : 0
            guard mine != theirs else { continue }
            return index == 0 || String(mine).count == String(theirs).count
        }
        return false
    }

    /// The replaced models, under one heading that arrives shut and stays shut when the rest of
    /// the list is opened.
    func earlierSection(from entries: [(ModelCandidate, [Int])]) -> [ModelChooserSection] {
        guard !entries.isEmpty else { return [] }
        let shut = collapsed.contains(Self.earlierID)
        return [
            ModelChooserSection(
                id: Self.earlierID, title: Localized.text("Earlier versions"),
                detail: Self.modelCount(entries.count),
                rows: shut
                    ? []
                    : entries.flatMap { rows(for: $0.0, section: Self.earlierID, highlight: $0.1) },
                canCollapse: true, isCollapsed: shut, count: entries.count)
        ]
    }
}
