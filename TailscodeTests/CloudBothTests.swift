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
        #expect(studio.otherPainterTitle(for: mine) == CloudWords.sameWords(uses: 1))
        #expect(studio.offersBoth)
    }

    @Test("A computer that is away takes nothing, and the cloud is the second thing to do")
    func away() throws {
        let studio = studio("away")
        defer { CloudDesk.shared.followDemo() }
        #expect(studio.isMachineAway && !studio.offersBoth)
        let job = try #require(studio.desk.watched)
        #expect(studio.trouble(with: job).remedies == [.retry, .inCloud(uses: 1, left: 34)])
        #expect(studio.moveTitle(for: job)?.title == CloudWords.thisOne)
    }

    @Test("One that failed on a computer that is there can go to the cloud as well, unless it is room that lacks here")
    func failed() throws {
        let studio = studio("failed")
        defer { CloudDesk.shared.followDemo() }
        var job = try #require(studio.desk.watched)
        #expect(studio.trouble(with: job).remedies == StudioRemedy.failed && studio.moveTitle(for: job) == nil)
        job.phase = .failed("The card ran out of memory")
        #expect(studio.trouble(with: job).remedies == [.retry, .inCloud(uses: 1, left: 34), .putAway])
        #expect(studio.moveTitle(for: job)?.title == CloudWords.thisOne)
    }

    @Test("What was against the rules is never handed to the computer from here")
    func refused() throws {
        let studio = studio("cloud-refused")
        defer { CloudDesk.shared.followDemo() }
        #expect(studio.moveTitle(for: try #require(studio.desk.watched)) == nil)
    }
}
