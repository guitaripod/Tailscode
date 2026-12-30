import Foundation
import TailscodeCore
import Testing

@testable import Tailscode

/// The one free picture in Max, from the press to the shelf, with the cloud of the demo world painting.
@Suite("The free picture in Max", .serialized)
@MainActor
struct CloudMaxTests {
    private func studio(_ standing: CloudStanding = CloudDemo.newcomer.agreed(to: CloudConsent.version)) -> ImageStudio {
        CloudDesk.shared.pose(standing, painter: CloudDemoPainter(takes: 0.4))
        let studio = ImageStudio(endpoint: nil)
        studio.choose(cloud: nil)
        return studio
    }

    private var subscriber: CloudStanding { CloudDemo.standing(named: "taste") ?? CloudDemo.standing }

    private func picture(_ studio: ImageStudio, _ ask: () -> Void) async throws -> ImageGenExhibit {
        let before = studio.desk.exhibit?.id
        ask()
        for _ in 0..<200 where studio.isPainting || studio.isAsking || studio.desk.exhibit?.id == before {
            try await Task.sleep(for: .milliseconds(50))
        }
        let exhibit = try #require(studio.desk.exhibit)
        #expect(exhibit.id != before)
        return exhibit
    }

    @Test("Somebody new starts in Max, for nothing, and the next picture is an ordinary one they have to have")
    func first() async throws {
        let studio = studio()
        defer { CloudDesk.shared.followDemo() }
        #expect(studio.slot.cloud == .max && studio.cost()?.uses == 0 && studio.cost(count: 2)?.uses == 5)
        let best = try await picture(studio) { studio.submit(prompt: "a harbour") }
        #expect(best.cloud?.size == .max && best.cloud?.counted == 0 && CloudDesk.shared.left == 0)
        #expect(studio.slot.cloud == .oneK && studio.cost()?.uses == 1)
        #expect(studio.maxTitle(of: best) == nil, "there is nothing better to ask for")
        var asked: (needs: Int, isFree: Bool)?
        studio.stepHandler = { step in
            guard case .more(let needs, let free, _, _) = step else { return false }
            asked = (needs, free != nil)
            return true
        }
        studio.submit(prompt: "another harbour")
        for _ in 0..<60 where asked == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(asked?.needs == 1 && asked?.isFree == false)
        studio.delete(best)
    }

    @Test("At another size there is nothing to paint with, and the free one is a press away")
    func anotherSize() async throws {
        let studio = studio()
        defer { CloudDesk.shared.followDemo() }
        studio.choose(cloud: .twoK)
        studio.stepHandler = { step in
            guard case .more(let needs, let free?, _, _) = step else { return false }
            #expect(needs == 2)
            Task { free() }
            return true
        }
        let best = try await picture(studio) { studio.submit(prompt: "a harbour") }
        #expect(best.cloud?.size == .max && best.cloud?.counted == 0)
        studio.delete(best)
    }

    @Test("With Pro the first one is in Max too, and takes none of the month's")
    func subscribed() async throws {
        let studio = studio(subscriber)
        defer { CloudDesk.shared.followDemo() }
        #expect(studio.slot.cloud == .max && studio.cost()?.uses == 0)
        studio.choose(cloud: .oneK)
        let ordinary = try await picture(studio) { studio.submit(prompt: "a harbour") }
        #expect(ordinary.cloud?.size == .oneK && CloudDesk.shared.left == 33)
        #expect(studio.offersFreeMax(of: ordinary) && studio.maxTitle(of: ordinary) == CloudWords.tryMax)
        let best = try await picture(studio) { studio.paintInMax(ordinary) }
        #expect(best.cloud?.size == .max && best.cloud?.counted == 0 && CloudDesk.shared.left == 33)
        #expect(studio.caption(of: best).words == "a harbour" && studio.slot.cloud == .oneK)
        #expect(!studio.offersFreeMax(of: ordinary) && studio.maxTitle(of: ordinary) == CloudWords.again(inMax: 5))
        studio.choose(cloud: .max)
        #expect(studio.cost()?.uses == 5, "and from there on Max is chosen knowing what it takes")
        for made in [ordinary, best] { studio.delete(made) }
    }

    @Test("While the free one is on its way the next one says that it takes five")
    func onItsWay() async throws {
        let studio = studio()
        defer { CloudDesk.shared.followDemo() }
        let best = try await picture(studio) {
            studio.submit(prompt: "a harbour")
            Task {
                while !studio.isPainting { try? await Task.sleep(for: .milliseconds(20)) }
                #expect(CloudDesk.shared.standing?.maxFree == true && CloudDesk.shared.takes(.max) == 5)
                #expect(CloudDesk.shared.told?.hasOnlyFreeMax == false && CloudDesk.shared.firstSize == .oneK)
            }
        }
        studio.delete(best)
    }
}
