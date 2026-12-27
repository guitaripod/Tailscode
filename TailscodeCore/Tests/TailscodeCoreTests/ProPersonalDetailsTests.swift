import Foundation
import Testing

@testable import TailscodeCore

@Suite("Pro personal details")
struct ProPersonalDetailsTests {
    private typealias Facts = ProPersonalDetails.Facts

    @Test("Turns are counted from the threshold and not one before")
    func turnsThreshold() {
        let below = Facts(turns: ProPersonalDetails.turnsWorthCounting - 1)
        let at = Facts(turns: ProPersonalDetails.turnsWorthCounting)
        #expect(ProPersonalDetails.turnsLine(below) == nil)
        #expect(ProPersonalDetails.turnsLine(at) == "10 turns finished with your agents")
        #expect(ProPersonalDetails.turnsLine(Facts(turns: 1_482)) == "1482 turns finished with your agents")
    }

    @Test("The threshold is the invitation's own")
    func sharedThreshold() {
        #expect(ProPersonalDetails.turnsWorthCounting == ProInvitation.minimumTurns)
    }

    @Test("The sheet leads with the person's turns, or with what Pro is without enough of them")
    func headline() {
        #expect(ProPersonalDetails.headline(Facts()) == ProOffer.headline)
        #expect(ProPersonalDetails.headline(Facts(turns: 9, connected: ["studio"])) == ProOffer.headline)
        #expect(ProPersonalDetails.headline(Facts(turns: 64)) == "64 turns finished with your agents")
    }

    @Test("A copy that holds Pro is told what it has, with its own turns under it once there are enough")
    func owner() {
        #expect(ProPersonalDetails.headline(Facts(turns: 64), isPro: true) == ProOffer.owned)
        #expect(ProPersonalDetails.subline(Facts(turns: 64), isPro: true) == "64 turns finished with your agents")
        #expect(ProPersonalDetails.subline(Facts(turns: 2), isPro: true) == nil)
        #expect(ProPersonalDetails.headline(Facts(turns: 64), isPro: false) == "64 turns finished with your agents")
        #expect(ProPersonalDetails.subline(Facts(turns: 64), isPro: false) == ProOffer.pitch)
    }

    @Test("The servers perk names the one server a free copy connects")
    func oneServer() {
        #expect(
            ProPersonalDetails.serversLine(Facts(connected: ["studio"]))
                == "You connect to studio. Pro adds every other machine on your tailnet to the same session list.")
    }

    @Test("Nothing is said about servers with none saved, or with several and none resting")
    func noServerLine() {
        #expect(ProPersonalDetails.serversLine(Facts()) == nil)
        #expect(ProPersonalDetails.serversLine(Facts(turns: 500)) == nil)
        #expect(ProPersonalDetails.serversLine(Facts(connected: ["studio", "mini"])) == nil)
    }

    @Test("Resting servers are named first, however many stay connected")
    func restingServers() {
        let one = Facts(connected: ["studio"], resting: ["mini"])
        let two = Facts(connected: ["studio"], resting: ["mini", "atlas"])
        #expect(
            ProPersonalDetails.serversLine(one)
                == "Resting now: mini. Pro keeps every server connected, in one session list across your tailnet.")
        let named = ["mini", "atlas"].formatted(.list(type: .and))
        #expect(ProPersonalDetails.serversLine(two)?.contains(named) == true)
        #expect(ProPersonalDetails.serversLine(two)?.contains("studio") == false)
    }

    @Test("Only the servers perk changes, and only when there is something to tell")
    func perks() {
        #expect(ProPersonalDetails.perks(Facts()) == ProOffer.perks())
        #expect(ProPersonalDetails.perks(Facts(turns: 99), liveActivities: true) == ProOffer.perks(liveActivities: true))

        let facts = Facts(connected: ["studio"])
        let general = ProOffer.perks()
        let told = ProPersonalDetails.perks(facts)
        #expect(told.count == general.count)
        #expect(told.first == ProSteering.perk)
        #expect(told[1].symbol == "server.rack")
        #expect(told[1].text == ProPersonalDetails.serversLine(facts))
        #expect(Array(told.dropFirst(2)) == Array(general.dropFirst(2)))
    }

    @Test("With one server and Live Activities, the card perk follows steering and leads the servers perk")
    func liveActivityLeadsOneServer() throws {
        let facts = Facts(connected: ["studio"])
        let perks = ProPersonalDetails.perks(facts, liveActivities: true)
        let card = try #require(perks.firstIndex { $0.symbol == "bolt.badge.clock" })
        let servers = try #require(perks.firstIndex { $0.symbol == "server.rack" })
        #expect(perks.first == ProSteering.perk)
        #expect(card == 1)
        #expect(card < servers)
        #expect(perks[card].text == ProOffer.perks(liveActivities: true).first { $0.symbol == "bolt.badge.clock" }?.text)
        #expect(perks[servers].text == ProPersonalDetails.serversLine(facts))
        #expect(perks.count == ProOffer.perks(liveActivities: true).count)
        #expect(perks.last == DelegateProGate.perk)
    }

    @Test("With two servers the general order stands, with or without Live Activities")
    func serversLeadTwoServers() {
        let facts = Facts(connected: ["studio", "mini"])
        for liveActivities in [false, true] {
            let perks = ProPersonalDetails.perks(facts, liveActivities: liveActivities)
            #expect(perks == ProOffer.perks(liveActivities: liveActivities))
            #expect(perks.first == ProSteering.perk)
            #expect(perks[1].symbol == "server.rack")
        }
    }

    @Test("A refusal of the second card puts it right behind steering, however many servers are saved")
    func cardLeadsTheRefusal() throws {
        let facts = Facts(connected: ["studio", "mini"])
        let perks = ProPersonalDetails.perks(
            facts, liveActivities: true, activityFirst: true)
        let card = try #require(perks.firstIndex { $0.symbol == ProOffer.activitySymbol })
        let servers = try #require(perks.firstIndex { $0.symbol == "server.rack" })
        #expect(card == 1)
        #expect(card < servers)
        #expect(perks.last == DelegateProGate.perk)
    }

    @Test("Steering leads, Live Activities are offered only where the client has them, and Delegate stays last")
    func livePerk() {
        #expect(ProOffer.perks().count == 5)
        #expect(ProOffer.perks().first == ProSteering.perk)
        #expect(ProOffer.perks(liveActivities: true).count == 6)
        #expect(ProOffer.perks(liveActivities: true).last == DelegateProGate.perk)
    }

    @Test("The receipt counts agent work from an hour and decisions from five, and the turns when the headline does not")
    func receipt() {
        #expect(ProPersonalDetails.receipt(Facts(turns: 99, agentSeconds: 3_599, decisions: 4)).isEmpty)
        let facts = Facts(turns: 99, agentSeconds: 37 * 3_600 + 120, decisions: 58)
        let lines = ProPersonalDetails.receipt(facts)
        #expect(lines.count == 2)
        #expect(lines[0].contains("37"))
        #expect(lines[1] == "58 approvals and answers given from here")
        let whole = ProPersonalDetails.receipt(facts, headlineCountsTurns: false)
        #expect(whole.first == ProPersonalDetails.turnsLine(facts))
        #expect(whole.count == 3)
    }

    @Test("Nothing the offer says asks for support, thanks or funding")
    func givesAndNeverAsks() {
        let words =
            [ProOffer.headline, ProOffer.pitch, ProOffer.owned, ProOffer.ownedDetail, ProOffer.requirement]
            + ProOffer.perks(liveActivities: true).map(\.text)
            + [ProInvitation.body(.week), ProInvitation.body(.pro), ProInvitation.primaryAction(.week), ProPlans.yearlyCaption, ProPlans.monthlyCaption]
            + ProPersonalDetails.receipt(Facts(turns: 99, agentSeconds: 9_000, decisions: 9), headlineCountsTurns: false)
        for line in words {
            let lowered = line.lowercased()
            for asking in ["support", "fund", "thank", "tip", "donat"] {
                #expect(!lowered.contains(asking), "\(line)")
            }
        }
    }
}
