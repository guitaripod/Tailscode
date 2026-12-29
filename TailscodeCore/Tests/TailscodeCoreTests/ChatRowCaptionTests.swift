import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A chat's caption is one line")
struct ChatRowCaptionTests {
    private func caption(_ task: String, working: Bool = false) -> String? {
        var session = AgentSession(
            id: "s", agentType: .claudeCode, title: "a\nchat", directory: "/d/app", createdAt: Date(), updatedAt: Date())
        if working {
            session.isActive = true
            session.agentTask = task
        } else {
            session.backgroundWork = BackgroundWork(tasks: 1, task: task)
        }
        let row = SessionRowModel(
            entry: SessionEntry(
                profileID: "p", profileName: "arch", host: "arch", backendType: .claudeCode, session: session),
            unreachable: false, unread: false, saved: false)
        #expect(!row.title.contains("\n"))
        return ChatRowNews.reading(for: row)?.lead
    }

    @Test("Words that are a caption already stay as they are")
    func plain() {
        #expect(caption("Watch the release build") == "Watch the release build")
        #expect(caption("cargo test --release") == "cargo test --release")
    }

    @Test("A script is said in plain words, or by the first line that does something")
    func scripts() {
        #expect(caption("cd ~/Dev/app\nswift test --parallel\n") == AgentPlain.command("swift test", tense: .running).text)
        #expect(caption("set -e\n# wait for it\ncd ~/x && ./deploy-edge --region eu\nls") == "./deploy-edge --region eu …")
        #expect(caption("cd ~/x\n./thing - <<'E'\nimport json\nE") == "./thing …")
        #expect(
            caption("until gh run view 5; do sleep 3; done\necho ok") == "until gh run view 5; do sleep 3; done …",
            "words that know only half of a script give way to the script")
    }

    @Test("No text puts a line break or an endless line in a row", arguments: [
        "a\nb", "one\r\ntwo\tthree", "\n\n", "cd /x", "cd /x\ncd /y", String(repeating: "x", count: 5_000),
        "cd /x && ./go " + String(repeating: "long/", count: 900), "é\u{2028}\nñ",
    ])
    func bounded(_ text: String) {
        for words in [caption(text), caption(text, working: true), ChatRowNews(lead: text, object: text, voice: .asking).spoken] {
            let words = words ?? ""
            #expect(!words.contains { $0.isNewline } && words.count <= 500)
        }
    }
}
