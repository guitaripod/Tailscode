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
        studio.choose(cloud: .oneK)
        return studio
    }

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

    @Test("It is offered under an ordinary picture, takes none of the five and is there once")
    func offered() async throws {
        let studio = studio()
        defer { CloudDesk.shared.followDemo() }
        let ordinary = try await picture(studio) { studio.submit(prompt: "a harbour") }
        #expect(ordinary.cloud?.size == .oneK && CloudDesk.shared.left == 4)
        #expect(studio.offersFreeMax(of: ordinary) && studio.maxTitle(of: ordinary) == CloudWords.tryMax)
        let best = try await picture(studio) {
            studio.paintInMax(ordinary)
        }
        #expect(best.cloud?.size == .max && best.cloud?.counted == 0 && CloudDesk.shared.left == 4)
        #expect(studio.caption(of: best).words == "a harbour" && studio.slot.cloud == .oneK)
        #expect(studio.maxTitle(of: best) == nil, "there is nothing better to ask for")
        #expect(!studio.offersFreeMax(of: ordinary) && studio.maxTitle(of: ordinary) == CloudWords.again(inMax: 5))
        [ordinary, best].forEach(studio.delete)
    }

    @Test("Chosen among the sizes it is free, and the next picture is an ordinary one again")
    func chosen() async throws {
        let studio = studio()
        defer { CloudDesk.shared.followDemo() }
        studio.choose(cloud: .max)
        #expect(studio.cost()?.uses == 0 && studio.cost(count: 2)?.uses == 5)
        let best = try await picture(studio) {
            studio.submit(prompt: "a harbour")
        }
        #expect(best.cloud?.size == .max && CloudDesk.shared.left == 5)
        #expect(studio.slot.cloud == .oneK && studio.cost()?.uses == 1)
        studio.choose(cloud: .max)
        #expect(studio.cost()?.uses == 5, "and from there on Max is chosen knowing what it takes")
        studio.delete(best)
    }

    @Test("While the free one is on its way the next one says that it takes five")
    func onItsWay() async throws {
        let studio = studio()
        defer { CloudDesk.shared.followDemo() }
        studio.choose(cloud: .max)
        let best = try await picture(studio) {
            studio.submit(prompt: "a harbour")
            Task {
                while !studio.isPainting { try? await Task.sleep(for: .milliseconds(20)) }
                #expect(CloudDesk.shared.standing?.maxFree == true && CloudDesk.shared.takes(.max) == 5)
            }
        }
        studio.delete(best)
    }
}
