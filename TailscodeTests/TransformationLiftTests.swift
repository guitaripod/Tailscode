import Testing
import TailscodeCore
import UIKit

@testable import Tailscode

/// A message sent at a higher level lifts the agent out of its header, over the window in a chat and
/// over the stage's own card in Settings, and a face that is not on that screen is left alone.
@MainActor
@Suite(.serialized, .powerAsShipped)
struct TransformationLiftTests {
    private static func crest(_ tier: PowerTier) -> AgentCrest {
        AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, tier: tier)
    }

    private static func lift(_ face: AgentFaceView) -> TransformationLift.Face {
        TransformationLift.Face(view: face, before: crest(.rest), after: crest(.top), icon: nil, seed: "lift")
    }

    private static func face(in view: UIView) -> AgentFaceView {
        let face = AgentFaceView(size: .header)
        face.translatesAutoresizingMaskIntoConstraints = true
        face.frame = CGRect(x: 150, y: 60, width: 44, height: 44)
        face.show(crest(.rest), icon: nil, seed: "lift")
        view.addSubview(face)
        return face
    }

    @Test func aChatLiftsItsAgentOverTheWindow() throws {
        let move = try #require(Power(.standard).moment(from: .rest, to: .top))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let chat = UIView(frame: window.bounds)
        window.addSubview(chat)
        let face = Self.face(in: chat)
        let surface = TransformationStage.Surface(window: window)
        let frame = try #require(surface.frame)
        TransformationLift.play(Self.lift(face), move: move, over: chat, in: frame)
        #expect(TransformationLift.isLifted && face.alpha == 0)
        #expect(window.subviews.count == 2)
    }

    @Test func theStageLiftsItsAgentOverItsOwnCard() throws {
        let move = try #require(Power(.standard).moment(from: .rest, to: .top))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let card = UIView(frame: CGRect(x: 16, y: 120, width: 358, height: 226))
        window.addSubview(card)
        let face = Self.face(in: card)
        TransformationLift.play(Self.lift(face), move: move, over: card, in: card)
        #expect(TransformationLift.isLifted && face.alpha == 0)
        #expect(card.subviews.count == 2 && window.subviews.count == 1)
    }

    @Test func theHeaderIsAlreadyInItsNewFireWhenItsAgentLands() async throws {
        let move = try #require(Power(.standard).moment(from: .three, to: .four))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.isHidden = false
        let chat = UIView(frame: window.bounds)
        window.addSubview(chat)
        let face = Self.face(in: chat)
        face.show(Self.crest(.three), icon: nil, seed: "lift")
        let (gold, next) = (Self.unseen(.three, in: chat), Self.unseen(.four, in: chat))
        try await Task.sleep(for: .seconds(1))
        let left = try #require(Self.glow(of: gold)), settled = try #require(Self.glow(of: next))
        TransformationLift.play(
            TransformationLift.Face(
                view: face, before: Self.crest(.three), after: Self.crest(.four), icon: nil, seed: "lift"),
            move: move, over: chat, in: window)
        face.show(Self.crest(.four), icon: nil, seed: "lift")
        try await Task.sleep(for: .seconds(0.5))
        #expect(face.alpha == 0)
        let hidden = try #require(Self.glow(of: face))
        TransformationLift.land(face)
        let landed = try #require(Self.glow(of: face))
        try await Task.sleep(for: .seconds(1))
        #expect(left != settled, "the two levels are told apart by their light")
        #expect(hidden == settled, "the face was hidden in the fire it left")
        #expect(landed == settled, "the face came back in the fire it left")
        #expect(face.isPrinted || Self.glow(of: face) == settled)
        window.isHidden = true
    }

    /// A face of `tier` that nobody sees, which is painted and never printed, for the light of that tier.
    private static func unseen(_ tier: PowerTier, in view: UIView) -> AgentFaceView {
        let face = face(in: view)
        face.isHidden = true
        face.show(crest(tier), icon: nil, seed: "lift")
        return face
    }

    /// The colour of the light a painted `face` stands in, its strength aside. A printed one has its light in its picture.
    private static func glow(of face: AgentFaceView) -> [Int]? {
        let lit = (face.layer.sublayers ?? []).flatMap { $0.sublayers ?? [] }.compactMap { $0 as? CAGradientLayer }
        guard let light = lit.first(where: { !$0.isHidden })?.colors?.first else { return nil }
        return (light as! CGColor).components?.prefix(3).map { Int(($0 * 255).rounded()) }
    }

    @Test func aFaceOnNoScreenStays() throws {
        let move = try #require(Power(.standard).moment(from: .rest, to: .top))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let face = Self.face(in: UIView())
        TransformationLift.play(Self.lift(face), move: move, over: window, in: window)
        #expect(!TransformationLift.isLifted && face.alpha == 1)
    }

    @Test func aNewChatCallsItsAgentUpAndLandsItWhereTheHeaderIs() async throws {
        let move = try #require(Power(.standard).arrival(at: .rest))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let chat = UIView(frame: window.bounds)
        window.addSubview(chat)
        let box = UIView(frame: CGRect(x: 12, y: 700, width: 366, height: 90))
        chat.addSubview(box)
        let face = Self.face(in: chat)
        TransformationLift.play(
            TransformationLift.Face(
                view: face, before: Self.crest(.rest), after: Self.crest(.rest), icon: nil, seed: "arrival", box: box,
                begins: true, calledUp: true),
            move: move, over: chat, in: window)
        let journey = try #require(TransformationLift.journey)
        #expect(journey.from.y == 745 && journey.stand.y < 700 - journey.stand.side / 2 && journey.flight.route != .straight)
        face.center.x -= 60
        try await Task.sleep(for: .seconds(journey.leavesAt + 0.15))
        let home = try #require(TransformationLift.journey).home
        #expect(abs(home.x - Double(face.center.x)) < 1 && face.alpha == 0)
        try await Task.sleep(for: .seconds(journey.endsAt - journey.leavesAt + 0.3))
        #expect(!TransformationLift.isLifted && face.alpha == 1 && window.subviews.count == 1)
    }

    @Test func aFaceOrderedBeforeItIsLaidOutIsSeenWithItsBody() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.isHidden = false
        let face = AgentFaceView(size: .stage(100))
        face.show(Self.crest(.rest), icon: nil, seed: "arrival")
        window.addSubview(face)
        #expect(face.order(at: CACurrentMediaTime() + 1) != nil)
        face.layoutIfNeeded()
        #expect(face.layer.sublayers?.contains { $0.contents != nil } == true)
        window.isHidden = true
    }

    @Test func aChatThatIsLeftTakesItsAgentWithIt() throws {
        let move = try #require(Power(.standard).moment(from: .rest, to: .top))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let chat = UIView(frame: window.bounds)
        window.addSubview(chat)
        let face = Self.face(in: chat), other = Self.face(in: chat)
        TransformationLift.play(Self.lift(face), move: move, over: chat, in: window)
        TransformationLift.land(other)
        #expect(TransformationLift.isLifted)
        TransformationLift.land(face)
        #expect(!TransformationLift.isLifted && face.alpha == 1 && window.subviews.count == 1)
    }
}
