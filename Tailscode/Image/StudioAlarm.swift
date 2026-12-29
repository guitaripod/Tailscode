import MidgarCore
import TailscodeCore
import UIKit

/// Leaves with iOS what to say about everything still out, for when nobody is awake here to hear it land:
/// no push, no relay, no server that knows of it. What to say and when is `StudioForecast`'s to work out.
///
/// It is given as the app leaves the screen and again whenever something changes while the app still runs,
/// so nothing is left for its last second. An app that still hears from the machine when the time comes
/// knows better and puts it off. Nothing is left about what a standing Live Activity says by itself. Once the app is back in front it speaks for itself, and all of it is taken
/// down.
@MainActor
final class StudioAlarm: NSObject {
    static let shared = StudioAlarm()

    private static let key = "tailscode.studio.alarm"

    /// Since when the app has not been in front. Nil while it is.
    private var left: Date?
    private var putOff: Timer?
    private var started = false

    /// What iOS has been given to say, or has said by now. Kept across a launch, because it outlives the
    /// process that gave it.
    private var given: [StudioForecast] = StudioAlarm.kept() {
        didSet {
            guard given != oldValue else { return }
            UserDefaults.standard.set(given.isEmpty ? nil : try? JSONEncoder().encode(given), forKey: Self.key)
        }
    }

    private static func kept() -> [StudioForecast] {
        UserDefaults.standard.data(forKey: key).flatMap {
            try? JSONDecoder().decode([StudioForecast].self, from: $0)
        } ?? []
    }

    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(leave), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(
            self, selector: #selector(comeBack), name: UIApplication.didBecomeActiveNotification,
            object: nil)
        if UIApplication.shared.applicationState == .background { leave() }
    }

    @objc private func leave() {
        left = Date()
        follow()
    }

    @objc private func comeBack() {
        left = nil
        putOff?.invalidate()
        takeDown(given)
        given = []
    }

    /// Brings what iOS was given in line with what is out now. Called after whatever happened has been said,
    /// because that takes back what was to come under the same name.
    func follow() {
        guard let left else { return }
        let isWanted = AppPreferences.noticeRules.studio
        let before = given
        let settled = isWanted ? before.filter(isSettled) : []
        let runner = ForgeRunner.shared
        let plan = isWanted
            ? StudioForecast.plan(
                Self.pictures, clip: runner.isStaged ? nil : runner.board.job,
                on: runner.renderedOn, clock: ImageGenQueue.shared.clock, left: left
            ).filter { !StudioActivity.shared.covers($0) } : []
        given = settled + plan.filter { one in !settled.contains { $0.id == one.id } }
            .map { one in before.first { one.isCovered(by: $0) } ?? one }
        takeDown(before.filter { old in !given.contains { $0.id == old.id } })
        let fresh = given.filter { !before.contains($0) }
        for one in fresh { StudioNoticeDesk.leave(one) }
        if !fresh.isEmpty { MidgarLog.info("studio alarm: \(Self.gist(fresh))", category: .lifecycle) }
        wait()
    }

    /// What was left with iOS, for the log, which has none of the person's words.
    private static func gist(_ forecasts: [StudioForecast]) -> String {
        forecasts.map {
            "\($0.isClip ? "clip" : "press") \($0.news.rawValue) in \(Int($0.at.timeIntervalSinceNow.rounded())) s"
        }.joined(separator: ", ")
    }

    /// Whether nobody here is hearing about it any more, so what was last said of it holds. An app whose
    /// time is up may go on running for another reason and still not know better: it has hung up. So has
    /// one that was only just started, which has yet to find the clip that was out.
    private func isSettled(_ forecast: StudioForecast) -> Bool {
        guard !forecast.isClip else {
            return !ForgeRunner.shared.isRendering && ForgeStore.pending() != nil
        }
        return StudioAway.shared.isResting
            && Self.pictures.contains { ImageGenArrival.id(of: $0) == forecast.id }
    }

    /// Everything there is something to say about later: what is out, and what waits for the cloud to open.
    private static var pictures: [ImageGenJob] { ImageGenQueue.shared.out + ImageGenQueue.shared.postponed }

    /// Whether this is still what iOS should be left with.
    func stands(_ forecast: StudioForecast) -> Bool { given.contains(forecast) }

    /// A notice about something that did come takes the place of what was left for it. iOS does not see to
    /// that: one that was still to come under the same name comes all the same, over the better one.
    /// Answers whether it has been said already, which makes this one no news.
    @discardableResult
    func giveWay(to id: String) -> Bool {
        let wasSaid = given.contains { $0.id == id && $0.at <= Date() }
        given.removeAll { $0.id == id }
        StudioNoticeDesk.withhold([id])
        return wasSaid
    }

    private func wait() {
        putOff?.invalidate()
        guard let next = given.filter({ $0.at > Date() && !isSettled($0) }).map(\.at).min() else { return }
        putOff = Timer.scheduledTimer(
            withTimeInterval: max(0.1, next.timeIntervalSinceNow - 1), repeats: false
        ) { [weak self] _ in
            MainThread.call { self?.follow() }
        }
    }

    /// One that has been said is on the screen under the name of its press. One that has not may share that
    /// name with a notice about part of the press, which stays.
    private func takeDown(_ forecasts: [StudioForecast], now: Date = Date()) {
        StudioNoticeDesk.lower(forecasts.filter { $0.at <= now }.map(\.id))
        StudioNoticeDesk.withhold(forecasts.filter { $0.at > now }.map(\.id))
    }
}
