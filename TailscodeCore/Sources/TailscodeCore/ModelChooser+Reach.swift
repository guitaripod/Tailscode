import CodingAgentKit
import Foundation

extension ModelChooser {
    static let awayPrefix = "·away·"

    /// The shown machine's models as the list offers them: see ``ModelReachReading/offered``.
    func offered(_ candidates: [ModelCandidate]) -> [ModelCandidate] {
        reach.offered(candidates, walls: walls)
    }

    /// The routes worth offering for a model: those through a provider in use and the one the row
    /// stands on, or every one where all of those are at a wall.
    func offered(_ routes: [ModelRoute], keeping selection: ModelSelection) -> [ModelRoute] {
        let used = routes.filter { $0.selection == selection || reaches($0) }
        guard !used.allSatisfy({ walls[$0.selection.rawValue] != nil }) else { return routes }
        return used
    }

    private func reaches(_ route: ModelRoute) -> Bool {
        candidates.lazy.filter { $0.profileID == route.profileID }.flatMap(\.offers)
            .first { $0.selection == route.selection }
            .map { reach.reaches($0, on: route.profileID) } ?? true
    }

    /// The providers nobody here has reached for, biggest first, each with what it alone brings:
    /// a model a used provider also runs is listed there and not again.
    func putAway(
        in candidates: [ModelCandidate]
    ) -> [(id: String, title: String, models: [ModelCandidate])] {
        var models: [String: [ModelCandidate]] = [:]
        var titles: [String: String] = [:]
        for candidate in candidates where !reach.reaches(candidate) {
            for (service, offers) in Dictionary(grouping: candidate.offers, by: ModelReach.service(of:)) {
                models[service, default: []].append(candidate.offering(offers))
                titles[service] = ModelReach.serviceTitle(of: offers[0])
            }
        }
        return models
            .sorted { $0.value.count == $1.value.count ? $0.key < $1.key : $0.value.count > $1.value.count }
            .map { (Self.awayPrefix + $0.key, titles[$0.key] ?? $0.key, $0.value) }
    }

    /// One shut heading per unused provider at the foot of the list, so nothing is lost and
    /// nothing of it has to be scrolled past.
    func awaySections(in candidates: [ModelCandidate]) -> [ModelChooserSection] {
        putAway(in: candidates).map { away in
            let shut = collapsed.contains(away.id)
            return ModelChooserSection(
                id: away.id, title: away.title,
                detail: Localized.text("Not used lately") + " · " + Self.modelCount(away.models.count),
                rows: shut
                    ? []
                    : matches(in: away.models).flatMap {
                        rows(for: $0.0, section: away.id, highlight: [], namesGate: false)
                    },
                canCollapse: true, isCollapsed: shut, count: away.models.count)
        }
    }

    /// What arrives shut on the machine and door showing.
    func shutOnArrival() -> Set<String> {
        Self.shutOnArrival(candidates: offered(onShownMachine), selected: selected)
            .union(putAway(in: onShownMachine).map(\.id)).union([Self.freeID])
    }
}
