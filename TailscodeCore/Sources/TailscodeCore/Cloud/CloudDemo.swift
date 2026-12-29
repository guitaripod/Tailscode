import Foundation

/// The cloud as the demo world and a staged screen have it: a catalog like the real one and a person who has
/// Pro and bought a pack. No server hears of any of it.
public enum CloudDemo {
    /// The name of its model, by which the pictures it made are told from real ones.
    public static let modelID = "demo"

    public static let catalog = CloudCatalog(models: [
        CloudCatalog.Model(
            id: modelID,
            sizes: [
                .init(size: .oneK, counts: 1, seconds: 11, takesCutout: true),
                .init(size: .twoK, counts: 2, seconds: 15, takesCutout: true),
                .init(size: .fourK, counts: 4, seconds: 23),
            ], shapes: ["auto", "1:1", "4:5", "3:4", "2:3", "9:16", "5:4", "4:3", "3:2", "16:9"], references: 6)
    ])

    /// 34 left: 26 of Pro's and 8 that were bought.
    public static var standing: CloudStanding {
        CloudStanding(
            balance: 8, bought: 8,
            plan: CloudStanding.Plan(
                left: 26, cap: CloudPlans.cap, monthly: CloudPlans.monthly, nextAt: Date().addingTimeInterval(86_400 * 16)),
            consent: CloudConsent.version)
    }

    /// Somebody new: five to start with and nothing agreed to yet.
    public static let newcomer = CloudStanding(balance: 5, consent: 0)

    /// The standing that goes with a staged state of the Studio, or nil for a state the cloud has no part in.
    public static func standing(behind state: ImageGenDemo.State) -> CloudStanding? {
        switch state.rawValue {
        case "cloud", "cloud-done", "cloud-painting", "away": return standing
        case "cloud-refused", "cloud-unclear", "cloud-waiting": return newcomer.agreed(to: CloudConsent.version)
        case let name where name.hasPrefix("cloud-"): return standing(named: name == "cloud-short" ? "none" : String(name.dropFirst(6)))
        default: return nil
        }
    }

    /// A standing by its name, for a screen that is photographed: `new`, `free`, `pro`, `none`, `closed`,
    /// `shut` or `full`.
    public static func standing(named name: String, now: Date = Date()) -> CloudStanding? {
        switch name {
        case "new": return newcomer
        case "free": return newcomer.agreed(to: CloudConsent.version)
        case "pro": return standing
        case "none": return CloudStanding(balance: 0, consent: CloudConsent.version)
        case "closed":
            return CloudStanding(
                balance: 12, bought: 12, consent: CloudConsent.version,
                closed: .init(reason: "sexual", until: now.addingTimeInterval(9 * 3_600)))
        case "shut":
            return CloudStanding(
                balance: 12, bought: 12, consent: CloudConsent.version, closed: .init(reason: "sexual", until: nil))
        case "full":
            return CloudStanding(balance: 5, consent: CloudConsent.version, fullUntil: now.addingTimeInterval(5 * 3_600))
        default: return nil
        }
    }
}

extension CloudStanding {
    /// The same person with another answer to the page that names what leaves the network.
    public func agreed(to version: Int) -> CloudStanding {
        CloudStanding(
            open: open, balance: balance, bought: bought, plan: plan, free: free, welcome: welcome, consent: version,
            consentAsked: consentAsked, closed: closed, fullUntil: fullUntil, packs: packs)
    }

    /// The same person after pictures that counted as `count`: the plan's go first, then what was given, and
    /// what was bought last.
    public func spending(_ count: Int) -> CloudStanding {
        let fromPlan = min(plan?.left ?? 0, count)
        let rest = min(balance, count - fromPlan)
        let spent = plan.map { Plan(left: $0.left - fromPlan, cap: $0.cap, monthly: $0.monthly, nextAt: $0.nextAt) }
        return CloudStanding(
            open: open, balance: balance - rest, bought: min(bought, balance - rest), plan: spent, free: free,
            welcome: welcome, consent: consent, consentAsked: consentAsked, closed: closed, fullUntil: fullUntil,
            packs: packs)
    }
}
