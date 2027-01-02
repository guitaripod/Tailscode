import Foundation
@testable import TailscodeCore
import Testing

@testable import Tailscode

/// A Studio that has a computer and the cloud, with the cloud of the demo world painting.
@Suite("A computer and the cloud in the Studio", .serialized)
@MainActor
struct CloudBothTests {
    private func studio(_ state: String, _ standing: CloudStanding = CloudDemo.standing) -> ImageStudio {
        let studio = ImageStudio(endpoint: ImageGenDemo.endpoint)
        StudioDemo.apply(state, to: studio)
        CloudDesk.shared.pose(standing, painter: CloudDemoPainter(takes: 0.4))
        return studio
    }

    private let inCloud = StudioOtherPainter(
        source: .cloud, title: CloudWords.thisOne, detail: CloudWords.thisOneDetail(1, left: 34))

    @Test("Both halves of a pair lead to each other")
    func pair() throws {
        let studio = studio("both")
        defer { CloudDesk.shared.followDemo() }
        let mine = try #require(studio.desk.exhibit)
        #expect(mine.cloud == nil)
        let other = try #require(studio.pair(of: mine))
        #expect(other.cloud != nil)
        #expect(studio.pair(of: other)?.id == mine.id)
    }

    @Test("A computer's picture can be finished or painted again in the cloud, with what each takes")
    func finish() throws {
        let studio = studio("done")
        defer { CloudDesk.shared.followDemo() }
        let mine = try #require(studio.desk.exhibit)
        #expect(studio.finishes(of: mine).map(\.size) == [.twoK, .fourK, .max])
        #expect(studio.otherPainters(for: mine).map(\.title) == [CloudWords.sameWords(uses: 1)])
        #expect(studio.offersEach)
    }

    @Test("A computer that is away takes nothing, and the cloud is the second thing to do")
    func away() throws {
        let studio = studio("away")
        defer { CloudDesk.shared.followDemo() }
        #expect(studio.isMachineAway && !studio.offersEach)
        let job = try #require(studio.desk.watched)
        #expect(studio.trouble(with: job).remedies == [.retry, .instead(inCloud)])
        #expect(studio.others(for: job) == [inCloud])
    }

    @Test("One that failed on a computer that is there can go to the cloud as well, unless it is room that lacks here")
    func failed() throws {
        let studio = studio("failed")
        defer { CloudDesk.shared.followDemo() }
        var job = try #require(studio.desk.watched)
        #expect(studio.trouble(with: job).remedies == StudioRemedy.failed() && studio.others(for: job).isEmpty)
        job.phase = .failed("The card ran out of memory")
        #expect(studio.trouble(with: job).remedies == [.retry, .instead(inCloud), .putAway])
        #expect(studio.others(for: job) == [inCloud])
    }

    @Test("What was against the rules is never handed to the computer from here")
    func refused() throws {
        let studio = studio("cloud-refused")
        defer { CloudDesk.shared.followDemo() }
        #expect(studio.others(for: try #require(studio.desk.watched)).isEmpty)
    }

    @Test("With a device that paints there are three, and Compare goes round them")
    func three() throws {
        let studio = studio("each")
        defer { CloudDesk.shared.followDemo() }
        #expect(studio.hand.ready == [.machine, .device, .cloud] && studio.offersEach)
        let own = try #require(studio.desk.exhibit)
        #expect(own.source == .device)
        #expect(studio.otherPainters(for: own).map(\.source) == [.machine, .cloud])
        let second = try #require(studio.pair(of: own))
        let third = try #require(studio.pair(of: second))
        #expect(Set([own, second, third].map(\.source)) == [.machine, .device, .cloud])
        #expect(studio.pair(of: third)?.id == own.id)
    }

    @Test("A computer that is away leaves the device and the cloud, the one at home first")
    func awayBesideDevice() throws {
        let studio = ImageStudio(endpoint: ImageGenDemo.endpoint)
        let scene = ImageGenDemo.scene(.away) { _ in nil }
        studio.stage(desk: scene.desk, sighting: scene.sighting, device: .ready)
        CloudDesk.shared.pose(CloudDemo.standing, painter: CloudDemoPainter(takes: 0.4))
        defer { CloudDesk.shared.followDemo() }
        let job = try #require(studio.desk.watched)
        #expect(studio.others(for: job).map(\.source) == [.device, .cloud])
    }
}
