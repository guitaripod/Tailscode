import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func entry(
    backend: AgentType = .claudeCode, hosted: (id: String, name: String?)? = nil, model: String? = nil
) -> SessionEntry {
    var session = AgentSession(
        id: "s", agentType: backend, title: "Fix the backoff", createdAt: now, updatedAt: now, isActive: true,
        model: model)
    session.agentID = hosted?.id
    session.agentName = hosted?.name
    return SessionEntry(profileID: "p", profileName: "studio", host: "studio", backendType: backend, session: session)
}

@Suite struct AgentCrestTests {
    @Test func aChatMovedToAHostedAgentByItsModelWearsThatAgent() {
        let session = entry(model: "claude-opus-5").session
        let moved = AgentCrest.read(
            session, agent: .claudeCode, model: "llama-swap/optimus-crime", providerID: "omp")
        #expect(moved.agent == .ohMyPi && moved.name == "Oh My Pi" && moved.hero == .ohMyPi)
        let own = AgentCrest.read(session, agent: .claudeCode, model: "claude-opus-5", providerID: "anthropic")
        #expect(own.agent == .claudeCode)
        let piOnPi = AgentCrest.read(session, agent: .omp, model: "gpt-5.1-codex", providerID: "omp")
        #expect(piOnPi.agent == .ohMyPi)
    }

    @Test func theServersOwnAgentWearsItsOwnMarkAndItsModelsHouseOnlyWhenItIsAnothers() {
        let claude = AgentCrest.read(entry(model: "claude-opus-5"))
        #expect(claude.agent == .claudeCode)
        #expect(claude.maker == .claude)
        #expect(claude.hero == .claudeCode)
        #expect(claude.corner == nil)
        #expect(claude.spoken == "Claude Code")

        let open = AgentCrest.read(entry(backend: .openCode, model: "deepseek-v4-pro"))
        #expect(open.agent == .openCode)
        #expect(open.hero == .deepSeek)
        #expect(open.corner == .openCode)
        #expect(open.spoken == "opencode, DeepSeek")

        let pi = AgentCrest.read(entry(backend: .omp, model: "gpt-5.1-codex"))
        #expect(pi.agent == .ohMyPi)
        #expect(pi.hero == .openAI)
        #expect(pi.corner == .ohMyPi)
    }

    @Test func aHostedAgentIsItselfAndNotTheServer() {
        let codex = AgentCrest.read(entry(hosted: ("codex-acp", "Codex"), model: "gpt-5.1-codex"))
        #expect(codex.agent == .codex)
        #expect(codex.name == "Codex")
        #expect(codex.hero == .codex)
        #expect(codex.corner == nil)

        let hermes = AgentCrest.read(entry(hosted: ("hermes", "Hermes"), model: "kimi-k2"))
        #expect(hermes.agent == .hermes)
        #expect(hermes.hero == .kimi)
        #expect(hermes.corner == .hermes)

        let gemini = AgentCrest.read(entry(hosted: ("gemini", nil), model: "gemini-3-pro"))
        #expect(gemini.agent == .gemini)
        #expect(gemini.name == "gemini")
        #expect(gemini.hero == .gemini)
        #expect(gemini.corner == nil)

        let unknown = AgentCrest.read(entry(hosted: ("zorblax", "Zorblax"), model: "claude-sonnet-5"))
        #expect(unknown.agent == nil)
        #expect(unknown.initial == "Z")
        #expect(unknown.hero == .claude)
        #expect(unknown.corner == nil)
        #expect(unknown.cornerInitial == "Z")
        #expect(unknown.spoken == "Zorblax, Claude")

        let own = AgentCrest.read(entry(hosted: ("claude-code", "Claude Code")))
        #expect(own.agent == .claudeCode)
        #expect(own.maker == nil)
        #expect(own.hero == .claudeCode)
        #expect(own.corner == nil)
        #expect(own.cornerInitial == nil)
    }

    @Test func theFaceWearsItsMainCharactersColourAndAOneInkOneTheCornersOrNone() {
        let palette = AppTheme.rosePine.palette(dark: true).corrected()
        let deep = AgentCrest(agent: .openCode, name: "opencode", maker: .deepSeek)
        let gpt = AgentCrest(agent: .openCode, name: "opencode", maker: .openAI)
        #expect(deep.inksHero)
        #expect(deep.hex(in: palette) == BrandMark.deepSeek.hex(in: palette))
        #expect(deep.hex(in: palette) != gpt.hex(in: palette))

        let pi = AgentCrest(agent: .ohMyPi, name: "Oh My Pi", maker: .deepSeek)
        #expect(pi.inksHero)
        #expect(pi.hex(in: palette) == BrandMark.deepSeek.hex(in: palette))

        let llama = AgentCrest(agent: .ohMyPi, name: "Oh My Pi", maker: .ollama)
        #expect(llama.hero == .ollama)
        #expect(!llama.inksHero)
        #expect(llama.hex(in: palette) == BrandMark.ohMyPi.hex(in: palette))

        let lone = AgentCrest(agent: .openCode, name: "opencode", maker: nil)
        #expect(lone.hero == .openCode)
        #expect(!lone.inksHero)
        #expect(lone.hex(in: palette) == nil)
    }

    @Test func theHouseIsTheMainCharacterAndAnotherHousesProgramStandsInItsCorner() {
        let agents: [BrandMark] = [.claudeCode, .codex, .openCode, .ohMyPi, .hermes, .goose, .copilot, .cursor, .kiro]
        for agent in agents {
            for maker in BrandMark.allCases {
                let crest = AgentCrest(agent: agent, name: agent.company, maker: maker)
                if agent.isKin(of: maker) {
                    #expect(crest.hero == agent, "\(agent) with \(maker)")
                    #expect(crest.corner == nil, "\(agent) with \(maker)")
                } else {
                    #expect(crest.hero == maker, "\(agent) with \(maker)")
                    #expect(crest.corner == agent, "\(agent) with \(maker)")
                }
                #expect(crest.cornerInitial == nil)
            }
            let alone = AgentCrest(agent: agent, name: agent.company, maker: nil)
            #expect(alone.hero == agent)
            #expect(alone.corner == nil)
        }
        let nobody = AgentCrest(agent: nil, name: "zorblax", maker: nil)
        #expect(nobody.hero == nil)
        #expect(nobody.corner == nil)
        #expect(nobody.cornerInitial == nil)
    }

    @Test func kinIsOneHouse() {
        #expect(BrandMark.claudeCode.isKin(of: .claude))
        #expect(BrandMark.codex.isKin(of: .openAI))
        #expect(BrandMark.moonshot.isKin(of: .kimi))
        #expect(BrandMark.antigravity.isKin(of: .gemma))
        #expect(!BrandMark.codex.isKin(of: .claude))
        #expect(BrandMark.openCode.isKin(of: .openCode))
        #expect(!BrandMark.openCode.isKin(of: .deepSeek))
        for family in ModelTint.Family.allCases {
            #expect(BrandMark(family: family).family != nil, "\(family)")
        }
    }

    @Test func everyMarkSaysItsCompany() {
        for mark in BrandMark.allCases {
            #expect(!mark.company.isEmpty, "\(mark)")
        }
    }

    @Test func theDemoBoardShowsDifferentAgentsAndMinds() {
        let board = AgentDemo.board(now: now)
        let crests = (board.needsYou.compactMap(\.crest) + board.working.compactMap(\.crest)
            + board.background.compactMap(\.crest) + board.finished.compactMap(\.crest))
        #expect(Set(crests.compactMap(\.agent)).count >= 4)
        #expect(Set(crests.compactMap(\.corner)).count >= 2)
        #expect(crests.contains { $0.agent != nil && $0.maker != nil && $0.corner == nil })
        #expect(board.needsYou.allSatisfy { $0.crest != nil })
        #expect(board.working.allSatisfy { $0.crest != nil })
    }

    @Test func aRowSaysWhatItIsDoingOnlyWhileItWorksAndIsWatched() {
        let board = AgentDemo.board(now: now)
        let working = board.working.filter { $0.isWatched && $0.tone == .live && $0.motion.isAnimated }
        #expect(working.contains { $0.doingIcon != nil })
        for row in board.working + board.background where row.tone != .live || !row.isWatched {
            #expect(row.doingIcon == nil)
        }
        for card in board.needsYou {
            #expect(card.ask.icon.tone == .attention)
        }
    }
}
