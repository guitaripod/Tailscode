import AgentTestSupport
import CodingAgentKit
import CodingAgentKitApple
import Foundation

extension DemoWorld {
    /// `TAILSCODE_DEMO_EVERYDAY=1` adds the chats that are not about code, the way Tailscode is
    /// used between builds: a recording framed and sent to the phone, screenshots asked about, a
    /// game tuned on the Linux machine. `TAILSCODE_EVERYDAY_ART` names the folder that holds the
    /// screenshots those chats attach (`sms.png`, `prompt.png`). Unset, the demo world holds
    /// exactly what it always did.
    public static let everydayDemoEnabled =
        ProcessInfo.processInfo.environment["TAILSCODE_DEMO_EVERYDAY"] != nil

    public static let everydayChoresSessionID = "demo-e1"
    public static let everydayQuestionsSessionID = "demo-e2"
    public static let everydayGameSessionID = "demo-e3"

    private static let smsPath = "/Users/demo/Downloads/IMG_4471.PNG"
    private static let promptPath = "/Users/demo/Downloads/IMG_4473.PNG"
    private static let recording = "~/Downloads/Screen Recording 2026-12-12 at 18.04.11.mov"
    private static let framedRecording = "~/Downloads/framed/Screen Recording 2026-12-12 at 18.04.11.mp4"

    static var everydayClaudeSessions: [AgentSession] {
        guard everydayDemoEnabled else { return [] }
        return [
            AgentSession(
                id: everydayChoresSessionID, agentType: .claudeCode,
                title: "Frame the latest recording and send it to my phone",
                directory: "/Users/demo", createdAt: ago(1_300), updatedAt: ago(960),
                model: "claude-sonnet-5", reasoningEffort: "medium",
                lastWords: "Done: 6 seconds at 15 fps, 4.2 MB, sent the same way."),
            AgentSession(
                id: everydayQuestionsSessionID, agentType: .claudeCode,
                title: "Is this spam?",
                directory: "/Users/demo", createdAt: ago(5_400), updatedAt: ago(4_700),
                model: "claude-haiku-4-5", reasoningEffort: "low",
                lastWords: "Removed it. The prompt won't come back."),
        ]
    }

    static var everydayClaudeScripts: [String: [MockScriptStep]] {
        guard everydayDemoEnabled else { return [:] }
        return [
            everydayChoresSessionID: everydayChoresScript,
            everydayQuestionsSessionID: everydayQuestionsScript,
        ]
    }

    static var everydayOpenCodeSessions: [AgentSession] {
        guard everydayDemoEnabled else { return [] }
        return [
            AgentSession(
                id: everydayGameSessionID, agentType: .claudeCode,
                title: "Lock StarCraft II at 144 fps",
                directory: "/home/demo", createdAt: ago(2_900), updatedAt: ago(2_540),
                model: "claude-opus-4-8", reasoningEffort: "high",
                agentID: "opencode", agentName: "opencode",
                lastWords: "Mass Recall runs inside StarCraft II and reads the same settings, so it's at 144 already.")
        ]
    }

    static var everydayOpenCodeScripts: [String: [MockScriptStep]] {
        guard everydayDemoEnabled else { return [:] }
        return [everydayGameSessionID: everydayGameScript]
    }

    /// The screenshots the questions chat attaches, read from `TAILSCODE_EVERYDAY_ART`.
    static var everydayFiles: [String: Data] {
        guard everydayDemoEnabled,
            let folder = ProcessInfo.processInfo.environment["TAILSCODE_EVERYDAY_ART"]
        else { return [:] }
        let base = URL(fileURLWithPath: folder)
        var files: [String: Data] = [:]
        for (path, name) in [(smsPath, "sms.png"), (promptPath, "prompt.png")] {
            if let data = try? Data(contentsOf: base.appendingPathComponent(name)) {
                files[path] = data
            }
        }
        return files
    }

    private static func bash(
        _ id: String, _ command: String, _ description: String, output: String
    ) -> MessagePart {
        MessagePart(id: id, kind: .tool(ToolCall(
            id: id, name: "Bash", status: .completed,
            input: .object(["command": .string(command), "description": .string(description)]),
            output: output, title: description)))
    }

    private static func screenshot(_ path: String) -> MessagePart {
        MessagePart(id: "f", kind: .file(ServerFile.reference(path: path, mime: "image/png", revision: nil)))
    }

    static var everydayChoresScript: [MockScriptStep] {
        [
            step(user("e1u1", .claudeCode, "Frame the latest screen recording in Downloads and send it to my phone.", at: ago(1_300))),
            step(assistant("e1a1", .claudeCode, at: ago(1_260), model: "claude-sonnet-5", parts: [
                bash("e1t1", "ls -t ~/Downloads/*.mov | head -1", "Find the newest recording",
                     output: recording),
                bash("e1t2", "frames -o ~/Downloads/framed \"\(recording)\"", "Frame it in its device",
                     output: "iPhone 17 Pro · Cosmic Orange → \(framedRecording) (1080×2340, 0:24)"),
                bash("e1t3", "tailscale file cp \"\(framedRecording)\" iphone:", "Send it to the iPhone over Taildrop",
                     output: ""),
                MessagePart(id: "t", kind: .text(
                    "Framed in an iPhone 17 Pro, Cosmic Orange like the phone it was recorded on, and sent over Taildrop. It's in Files on your iPhone: 24 seconds, 31 MB.")),
            ], cost: 0.21, tokens: 18_400, duration: 41)),
            step(user("e1u2", .claudeCode, "Make the first 6 seconds a gif too.", at: ago(1_020))),
            step(assistant("e1a2", .claudeCode, at: ago(990), model: "claude-sonnet-5", parts: [
                bash("e1t4", "ffmpeg -t 6 -i \"\(framedRecording)\" -vf \"fps=15,scale=540:-1\" ~/Downloads/framed/recording.gif && tailscale file cp ~/Downloads/framed/recording.gif iphone:",
                     "Cut a 6 second gif and send it", output: ""),
                MessagePart(id: "t", kind: .text("Done: 6 seconds at 15 fps, 4.2 MB, sent the same way.")),
            ], cost: 0.06, tokens: 6_100, duration: 19)),
            step(.status(.idle)),
        ]
    }

    static var everydayQuestionsScript: [MockScriptStep] {
        [
            step(ChatMessage(
                id: "e2u1", role: .user, agentType: .claudeCode,
                parts: [MessagePart(id: "t", kind: .text("Is this spam?")), screenshot(smsPath)],
                createdAt: ago(5_400))),
            step(assistant("e2a1", .claudeCode, at: ago(5_380), model: "claude-haiku-4-5", parts: [
                MessagePart(id: "t", kind: .text(
                    "Yes. The link goes to a lookalike .top domain, not the carrier's own, and no carrier asks for a redelivery fee by text. Don't tap it; delete it and report it as junk.")),
            ], cost: 0.01, tokens: 2_300, duration: 6)),
            step(ChatMessage(
                id: "e2u2", role: .user, agentType: .claudeCode,
                parts: [MessagePart(id: "t", kind: .text("Why do I see this every day?")), screenshot(promptPath)],
                createdAt: ago(4_800))),
            step(assistant("e2a2", .claudeCode, at: ago(4_760), model: "claude-haiku-4-5", parts: [
                bash("e2t1", "launchctl list | grep -i helper; ls ~/Library/LaunchAgents",
                     "Look for what asks at login",
                     output: "-\t0\tcom.clipnest.helper\ncom.clipnest.helper.plist"),
                MessagePart(id: "t1", kind: .text(
                    "A login helper left behind by a screen recorder you deleted in October. It starts at every login and asks for access it no longer has a use for.")),
                bash("e2t2", "launchctl bootout gui/$(id -u)/com.clipnest.helper && rm ~/Library/LaunchAgents/com.clipnest.helper.plist",
                     "Remove the leftover helper", output: ""),
                MessagePart(id: "t2", kind: .text("Removed it. The prompt won't come back.")),
            ], cost: 0.02, tokens: 4_900, duration: 14)),
            step(.status(.idle)),
        ]
    }

    static var everydayGameScript: [MockScriptStep] {
        let variables = "~/Games/battlenet/drive_c/users/demo/Documents/StarCraft II/Variables.txt"
        return [
            step(user("e3u1", .openCode, "Lock StarCraft II at 144 fps on the big screen.", at: ago(2_900))),
            step(assistant("e3a1", .openCode, at: ago(2_860), model: "claude-opus-4-8", parts: [
                bash("e3t1", "grep -n -i 'frameratecap\\|vsync' \"\(variables)\"", "Read the game's frame settings",
                     output: "frameratecap=60\nframeratecapglue=30\nvsync=1"),
                MessagePart(id: "e3t2", kind: .tool(ToolCall(
                    id: "e3t2", name: "Edit", status: .completed,
                    input: .object(["file_path": .string(variables)]),
                    output: "Applied 3 edits", title: "Edit Variables.txt"))),
                MessagePart(id: "t", kind: .text(
                    "Capped at 144 in matches and menus, with VSync off so the cap does the pacing. Start it from Steam and the counter should sit at 144.")),
            ], cost: 0.34, tokens: 21_800, duration: 52)),
            step(user("e3u2", .openCode, "Mass Recall too.", at: ago(2_560))),
            step(assistant("e3a2", .openCode, at: ago(2_540), model: "claude-opus-4-8", parts: [
                MessagePart(id: "t", kind: .text(
                    "Mass Recall runs inside StarCraft II and reads the same settings, so it's at 144 already.")),
            ], cost: 0.03, tokens: 2_900, duration: 8)),
            step(.status(.idle)),
        ]
    }
}
