import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let epoch = Date(timeIntervalSince1970: 1_800_000_000)

private func askCard(
    _ id: String, action: AgentAsk.Action, object: String?, title: String = "Fix the login crash",
    machine: String = "mac", options: [String] = [], lead: String = "Wants to run"
) -> AgentAskCard {
    let kind: AgentAsk.Kind =
        action == .question
        ? .question(
            QuestionRequest(
                id: id, sessionID: "s-" + id,
                questions: [
                    QuestionRequest.Item(
                        question: lead, header: "", options: options.map { QuestionRequest.Option(label: $0, description: "") })
                ]))
        : .approval(PermissionRequest(id: id, sessionID: "s-" + id))
    return AgentAskCard(
        id: "p/" + id, profileID: "p", sessionID: "s-" + id, title: title, machine: machine,
        ask: AgentAsk(kind: kind, lead: lead, object: object, options: options, since: epoch, action: action),
        chip: nil, isAway: false)
}

private func finish(
    _ id: String, outcome: AgentFinish.Outcome = .done, said: String? = nil, at offset: TimeInterval = 0,
    title: String = "Empty cart"
) -> AgentFinish {
    var finish = AgentFinish(
        id: "p/" + id, profileID: "p", sessionID: id, title: title, machine: "arch", outcome: outcome,
        line: "Done", endedAt: epoch.addingTimeInterval(offset), unread: true,
        reason: outcome == .failed ? "Rate limited until 14:00" : nil)
    finish.brief = WallBrief(said: said)
    return finish
}

private func board(asks: [AgentAskCard] = [], finished: [AgentFinish] = [], machines: Int = 1) -> AgentBoard {
    AgentBoard(
        headline: AgentBoard.Headline(working: 0, needsYou: asks.count, background: 0, unread: 0), needsYou: asks,
        working: [], background: [], finished: finished,
        machines: (0..<machines).map { AgentMachine(id: "m\($0)", name: "m\($0)", reachable: true, running: 0) },
        watched: 0, running: 0)
}

@Suite struct CommandRiskTests {
    static let table: [(String, CommandRisk)] = [
        ("swift test", .reversible), ("swift build -c release", .reversible), ("xcodebuild -scheme App build", .reversible),
        ("npm test", .reversible), ("npm run build", .reversible), ("npm install", .reversible), ("pnpm i", .reversible),
        ("yarn lint", .reversible), ("cargo test", .reversible), ("cargo build --release", .reversible),
        ("cargo clippy -- -D warnings", .reversible), ("make", .reversible), ("make -j8 all", .reversible),
        ("pytest -q", .reversible), ("python3 -m pytest tests/", .reversible), ("go test ./...", .reversible),
        ("go build ./cmd/server", .reversible), ("bun test", .reversible), ("deno test", .reversible),
        ("ls -la", .reversible), ("cat README.md", .reversible), ("grep -rn foo Sources", .reversible),
        ("rg -n TODO", .reversible), ("head -20 Package.swift", .reversible), ("pwd", .reversible),
        ("wc -l *.swift", .reversible), ("find . -name '*.swift'", .reversible), ("which swift", .reversible),
        ("echo hello", .reversible), ("date", .reversible), ("jq .version package.json", .reversible),
        ("git status", .reversible), ("git log --oneline -5", .reversible), ("git diff", .reversible),
        ("git diff --stat HEAD~1", .reversible), ("git show HEAD", .reversible), ("git branch", .reversible),
        ("git fetch", .reversible), ("git blame Sources/App.swift", .reversible), ("git add -A", .reversible),
        ("git add Sources/App.swift", .reversible), ("git commit -m 'Fix the crash'", .reversible),
        ("git commit --amend --no-edit", .reversible), ("git stash", .reversible), ("git stash pop", .reversible),
        ("git switch -c feature", .reversible), ("git checkout -b feature", .reversible), ("git merge feature", .reversible),
        ("git rebase master", .reversible), ("git cherry-pick abc123", .reversible), ("git tag v1.2", .reversible),
        ("git reset HEAD~1", .reversible), ("git reset --soft HEAD~1", .reversible), ("git mv a.swift b.swift", .reversible),
        ("git config user.name", .reversible), ("git config core.hooksPath .hooks", .reversible),
        ("git remote -v", .reversible), ("git branch new-branch", .reversible),
        ("swift test 2>&1 | tail -20", .reversible), ("npm test && npm run lint", .reversible),
        ("cd Sources && ls", .reversible), ("mkdir -p build/out", .reversible), ("touch notes.md", .reversible),
        ("cp a.txt b.txt", .reversible), ("mv old.swift new.swift", .reversible), ("ln -s ../shared shared", .reversible),
        ("sed -i '' 's/foo/bar/' a.swift", .reversible), ("echo done > out.txt", .reversible),
        ("chmod +x scripts/run.sh", .reversible), ("scripts/run.sh", .reversible), ("./gradlew test", .reversible),
        ("docker build -t app .", .reversible), ("docker run --rm app", .reversible), ("docker ps", .reversible),
        ("brew install ripgrep", .reversible), ("pip install requests", .reversible), ("xcodegen", .reversible),
        ("swiftformat .", .reversible), ("swift package resolve", .reversible), ("tar -czf out.tgz build", .reversible),
        ("curl -s https://example.com/status", .reversible), ("curl -o file.zip https://example.com/f.zip", .reversible),
        ("wget https://example.com/file", .reversible), ("gh pr view 12", .reversible), ("gh pr list", .reversible),
        ("gh run watch", .reversible), ("gh issue view 4", .reversible), ("gh api repos/o/r/pulls", .reversible),
        ("gh pr checks", .reversible), ("rsync -a build/ dist/", .reversible), ("python3 script.py", .reversible),
        ("node index.js", .reversible), ("bash scripts/test.sh", .reversible), ("tsc --noEmit", .reversible),
        ("npx eslint .", .reversible), ("swift run", .reversible), ("git pull --rebase", .reversible),
        ("git push -u origin feature", .irreversible), ("rm -i stale.txt", .irreversible), ("swiftlint", .reversible), ("tail -f /tmp/log.txt", .reversible),

        ("git push", .irreversible), ("git push origin master", .irreversible), ("git push --force", .irreversible),
        ("git push -f origin main", .irreversible), ("git push --tags", .irreversible),
        ("git reset --hard origin/master", .irreversible), ("git reset --hard", .irreversible), ("git clean -fdx", .irreversible),
        ("git checkout -- .", .irreversible), ("git checkout .", .irreversible), ("git restore --worktree .", .irreversible),
        ("git branch -D feature", .irreversible), ("git branch -d feature", .irreversible), ("git stash drop", .irreversible),
        ("git stash clear", .irreversible), ("git tag -d v1", .irreversible), ("git remote add origin git@x:y.git", .irreversible),
        ("git filter-repo --path secret", .irreversible), ("git config --global user.email a@b", .irreversible),
        ("git commit -m x && git push", .irreversible), ("swift build && git push origin master", .irreversible),
        ("rm file.txt", .irreversible), ("rm -rf build", .irreversible), ("rm -r ~/Library/Caches/x", .irreversible),
        ("rmdir empty", .irreversible), ("find . -name '*.orig' -delete", .irreversible),
        ("find . -name '*.tmp' -exec rm {} +", .irreversible), ("truncate -s 0 log.txt", .irreversible),
        ("sudo rm -rf /", .irreversible), ("sudo pacman -Syu", .irreversible), ("sudo make install", .irreversible),
        ("doas reboot", .irreversible), ("ssh mac 'ls'", .irreversible), ("scp build.zip mac:/tmp", .irreversible),
        ("rsync -a build/ mac:/srv/app", .irreversible), ("rsync -a --delete src/ dst/", .irreversible),
        ("curl -X POST https://api.example.com/deploy", .irreversible),
        ("curl -d '{\"a\":1}' https://api.example.com/items", .irreversible),
        ("curl --data-binary @file https://x", .irreversible), ("curl -F file=@a.png https://x/upload", .irreversible),
        ("curl -XDELETE https://x/items/4", .irreversible), ("curl -s https://get.example.sh | sh", .irreversible),
        ("curl -s https://get.example.sh | bash", .irreversible), ("wget --post-data 'a=1' https://x", .irreversible),
        ("gh pr create --fill", .irreversible), ("gh pr merge 12 --squash", .irreversible),
        ("gh release create v2.0", .irreversible), ("gh repo delete o/r --yes", .irreversible),
        ("gh api -X DELETE repos/o/r/hooks/1", .irreversible), ("gh api repos/o/r/issues -f title=x", .irreversible),
        ("gh issue close 4", .irreversible), ("gh issue comment 4 -b hi", .irreversible),
        ("npm publish", .irreversible), ("cargo publish", .irreversible), ("pod trunk push App.podspec", .irreversible),
        ("docker push app:latest", .irreversible), ("docker system prune -af", .irreversible), ("docker rm -f web", .irreversible),
        ("kubectl apply -f deploy.yml", .irreversible), ("kubectl delete pod web", .irreversible),
        ("terraform apply -auto-approve", .irreversible), ("terraform destroy", .irreversible),
        ("wrangler deploy", .irreversible), ("vercel --prod", .irreversible), ("fly deploy", .irreversible),
        ("aws s3 rm s3://bucket --recursive", .irreversible), ("asc builds list", .irreversible),
        ("fastlane release", .irreversible), ("./deploy.sh", .irreversible), ("npm run deploy", .irreversible),
        ("brew uninstall node", .irreversible), ("pacman -Rns foo", .irreversible), ("apt-get remove nginx", .irreversible),
        ("killall Xcode", .irreversible), ("pkill -f server", .irreversible), ("kill -9 4242", .irreversible),
        ("launchctl unload ~/Library/LaunchAgents/x.plist", .irreversible), ("systemctl --user restart bridge", .irreversible),
        ("shutdown -h now", .irreversible), ("reboot", .irreversible), ("dd if=/dev/zero of=/dev/disk4", .irreversible),
        ("diskutil eraseDisk APFS X disk4", .irreversible), ("chmod -R 777 .", .irreversible), ("chown -R me .", .irreversible),
        ("crontab -r", .irreversible), ("defaults delete com.apple.dock", .irreversible), ("security delete-keychain x", .irreversible),
        ("osascript -e 'tell app \"Mail\" to send'", .irreversible), ("mail -s hi me@x < body", .irreversible),
        ("eval $CMD", .irreversible), ("bash -c 'rm -rf build'", .irreversible), ("sh", .irreversible),
        ("echo $(cat secret)", .irreversible), ("echo `whoami`", .irreversible), ("cat <<EOF > a\nx\nEOF", .irreversible),
        ("env FOO=1 make", .irreversible), ("xargs rm < list", .irreversible), ("nohup ./server &", .irreversible),
        ("cp key.pem ~/.ssh/id_rsa", .irreversible), ("mv config /etc/nginx/nginx.conf", .irreversible),
        ("open https://example.com", .irreversible), ("", .irreversible),
        (Array(repeating: "swift build", count: 12).joined(separator: " && "), .irreversible),
    ]

    @Test func everyCommandIsSortedAsAReaderWouldSortIt() {
        var wrong: [String] = []
        for (command, expected) in Self.table where CommandRisk.command(command) != expected {
            wrong.append("\(command) → \(CommandRisk.command(command)), expected \(expected)")
        }
        #expect(wrong.isEmpty, "\(wrong.joined(separator: "\n"))")
        #expect(Self.table.count >= 200)
    }

    @Test func allowanceFollowsTheRiskWhileMovingAndAPressOnceParked() {
        #expect(CommandRisk.light.allowance(moving: true) == .voice)
        #expect(CommandRisk.reversible.allowance(moving: true) == .press)
        #expect(CommandRisk.irreversible.allowance(moving: true) == .parked)
        for risk in [CommandRisk.light, .reversible, .irreversible] {
            #expect(risk.allowance(moving: false) == .press)
        }
    }

    @Test func editsAreLightUnlessTheyReachKeysOrTheSystem() {
        #expect(CommandRisk.path("/Users/me/Dev/app/Sources/Cart.swift") == .light)
        #expect(CommandRisk.path("Sources/Cart.swift") == .light)
        #expect(CommandRisk.path("/Users/me/.ssh/config") == .irreversible)
        #expect(CommandRisk.path("/etc/hosts") == .irreversible)
        #expect(CommandRisk.path("/Users/me/Dev/app/.env") == .irreversible)
        #expect(CommandRisk.path("/Users/me/Dev/app/.env.production") == .irreversible)
        #expect(CommandRisk.path("/Users/me/Dev/app/certs/server.pem") == .irreversible)
        #expect(CommandRisk.path(nil) == .irreversible)
    }

    @Test func outsideToolsAreNeverAllowedWhileMoving() {
        #expect(CommandRisk.tool("mcp__gmail__send_email") == .irreversible)
        #expect(CommandRisk.tool("Task") == .reversible)
        let ask = askCard("1", action: .use, object: "mcp__slack__post_message").ask
        #expect(CommandRisk.read(ask) == .irreversible)
        #expect(CommandRisk.read(askCard("2", action: .read, object: "/a/b.swift").ask) == .light)
        #expect(CommandRisk.read(askCard("3", action: .question, object: nil).ask) == .light)
    }
}

@Suite struct CarCommandTests {
    @Test func theClosedSetIsReadFromWhatWasHeard() {
        #expect(CarCommand.read("Status") == .status)
        #expect(CarCommand.read("What's happening?") == .status)
        #expect(CarCommand.read("read it") == .readIt)
        #expect(CarCommand.read("Allow.") == .allow)
        #expect(CarCommand.read("approve it please") == .allow)
        #expect(CarCommand.read("Deny") == .deny)
        #expect(CarCommand.read("no") == .deny)
        #expect(CarCommand.read("Wait till I park") == .wait)
        #expect(CarCommand.read("stop it") == .stop)
        #expect(CarCommand.read("stop") == .quiet)
        #expect(CarCommand.read("never mind") == .cancel)
        #expect(CarCommand.read("next") == .next)
        #expect(CarCommand.read("say that again") == .again)
    }

    @Test func optionsAreCountedFromOne() {
        #expect(CarCommand.read("two") == .option(2))
        #expect(CarCommand.read("Option three") == .option(3))
        #expect(CarCommand.read("the second one") == .option(2))
        #expect(CarCommand.read("1") == .option(1))
        #expect(CarCommand.read("first") == .option(1))
    }

    @Test func anythingElseIsWordsForTheChat() {
        #expect(CarCommand.read("Add a test for the empty cart") == .reply("Add a test for the empty cart"))
        #expect(CarCommand.read("reply, use SQLite instead") == .reply("use SQLite instead"))
        #expect(CarCommand.read("tell it to push when the tests pass") == .reply("to push when the tests pass"))
        #expect(CarCommand.read("allow the push") == .reply("allow the push"))
        #expect(CarCommand.read("   ") == nil)
        #expect(CarCommand.read("reply") == .reply("reply"))
    }
}

@Suite struct CarSpeechTests {
    @Test func codeLinksAndFoldersAreNeverSaid() {
        let text = """
            **Fixed the crash** in `/Users/me/Dev/app/Sources/CartTotals.swift`. See https://github.com/o/r/pull/4.

            ```swift
            guard count > 0 else { return 0 }
            ```

            Tests pass and nothing is pushed.
            """
        let said = CarSpeech.plain(text, limit: 40)
        #expect(!said.contains("http"))
        #expect(!said.contains("/"))
        #expect(!said.contains("`"))
        #expect(!said.contains("guard"))
        #expect(!said.contains("**"))
        #expect(said.contains("CartTotals.swift"))
        #expect(said.contains("Tests pass"))
    }

    @Test func aLongAccountIsCutAtASentence() {
        let text = "One two three four five six. Seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen."
        #expect(CarSpeech.plain(text, limit: 8) == "One two three four five six.")
        #expect(CarSpeech.plain("a b c d e f g h i j", limit: 4) == "a b c d…")
    }

    @Test func aCommandIsReadWholeWithItsJoinsSaid() {
        #expect(CarSpeech.command("swift test && git push") == "swift test and then git push")
        #expect(CarSpeech.command("swift test 2>&1 | tail -5") == "swift test piped to tail -5")
        #expect(CarSpeech.command("make \\\n  install") == "make install")
    }
}

@Suite struct CarLinesTests {
    @Test func everyLineLeadsWithWhoseItIsAndHoldsNoPath() {
        let lines = [
            CarLines.ask(askCard("1", action: .run, object: "git push origin master"), moving: true, showsMachines: true),
            CarLines.ask(askCard("2", action: .edit, object: "/Users/me/app/Sources/Cart.swift"), moving: true, showsMachines: false),
            CarLines.ask(askCard("3", action: .run, object: "swift test"), moving: true, showsMachines: false),
            CarLines.ask(
                askCard("4", action: .question, object: nil, options: ["Postgres", "SQLite"], lead: "Which database?"),
                moving: true, showsMachines: false),
            CarLines.finished(finish("a", said: "Fixed the crash in `/a/b/Cart.swift`. All tests pass."), showsMachines: false),
            CarLines.finished(finish("b", outcome: .failed), showsMachines: false),
            CarLines.finished([finish("c"), finish("d", title: "Ship notes")], showsMachines: false),
            CarLines.status(board(asks: [askCard("5", action: .run, object: "ls")]), doneSince: 2),
        ]
        for line in lines {
            #expect(CarSpeech.words(in: line) <= 40, "\(line)")
            #expect(!line.contains("/Users"), "\(line)")
            #expect(!line.contains("`"), "\(line)")
        }
        #expect(lines[0].hasPrefix("Fix the login crash on mac wants to run git push origin master."))
        #expect(lines[0].hasSuffix("That one waits until you park. Deny or wait?"))
        #expect(lines[1] == "Fix the login crash wants to edit Cart.swift. Allow, deny, or wait?")
        #expect(lines[2].hasSuffix("Press allow, or say deny or wait."))
        #expect(lines[3] == "Fix the login crash asks: Which database? One, Postgres. Two, SQLite.")
        #expect(lines[4] == "Empty cart is done. Fixed the crash in Cart.swift. All tests pass.")
        #expect(lines[5] == "Empty cart failed: Rate limited until 14:00.")
        #expect(lines[6] == "Two done: Empty cart and Ship notes. Say read it to hear them.")
        #expect(lines[7] == "One needs you: Fix the login crash. Two done since you set off.")
    }

    @Test func parkedEveryAllowIsOneOrTheOther() {
        let line = CarLines.ask(askCard("1", action: .run, object: "git push"), moving: false, showsMachines: false)
        #expect(line.hasSuffix("Allow or deny?"))
    }
}

@Suite struct CarDeskTests {
    @Test func eachAskAndEachEndingIsSaidOnce() {
        var desk = CarDesk()
        let push = askCard("1", action: .run, object: "git push")
        let first = desk.hear(board(asks: [push], finished: [finish("old", at: -60)]))
        #expect(first == [.ask(push)])
        #expect(desk.hear(board(asks: [push], finished: [finish("old", at: -60)])).isEmpty)
        let ended = finish("new", said: "Done.", at: 10)
        let second = desk.hear(board(asks: [push], finished: [finish("old", at: -60), ended]))
        #expect(second == [.finished([ended])])
        #expect(desk.doneSince == 1)
    }

    @Test func aWaitedAskComesBackOnceParked() {
        var desk = CarDesk()
        let push = askCard("1", action: .run, object: "git push")
        let test = askCard("2", action: .run, object: "swift test")
        _ = desk.hear(board(asks: [push, test]))
        desk.wait(push)
        #expect(desk.current(in: board(asks: [push, test])) == test)
        #expect(desk.hear(board(asks: [push, test])).isEmpty)
        #expect(desk.parked() == [push.ask.id])
        #expect(desk.hear(board(asks: [push, test])) == [.ask(push)])
    }

    @Test func theLastLineNamesTheChatARepliesGoesTo() {
        var desk = CarDesk()
        let push = askCard("1", action: .run, object: "git push")
        desk.spoke(of: .ask(push))
        #expect(desk.subject?.sessionID == push.sessionID)
        let ended = finish("x")
        desk.spoke(of: .finished([ended]))
        #expect(desk.subject?.sessionID == "x")
        #expect(desk.subject?.finish == ended)
    }

    @Test func theFaceIsThreeCountsInTheirPlaces() {
        let face = CarFace.read(board(asks: [askCard("1", action: .run, object: "ls")]), doneSince: 3)
        #expect(face.tiles.map(\.tone) == [.needsYou, .working, .done])
        #expect(face.tiles.map(\.text) == ["1 needs you", "None working", "3 done"])
    }
}

@Suite struct CarMotionTests {
    @Test func stillnessMustHoldBeforeTheCarCountsAsParked() {
        var reading = CarMotionReading()
        #expect(reading.hear(.init(stationary: true, automotive: true, at: epoch)) == .moving)
        #expect(reading.tick(now: epoch.addingTimeInterval(4.9)) == .moving)
        #expect(reading.tick(now: epoch.addingTimeInterval(5)) == .parked)
        #expect(reading.hear(.init(stationary: false, automotive: true, at: epoch.addingTimeInterval(6))) == .moving)
        #expect(reading.tick(now: epoch.addingTimeInterval(20)) == .moving)
    }

    @Test func aPhoneThatMayNotReadMotionIsAlwaysMoving() {
        var reading = CarMotionReading(permitted: false)
        reading.hear(.init(stationary: true, automotive: false, at: epoch))
        #expect(reading.tick(now: epoch.addingTimeInterval(60)) == .moving)
    }
}

@Suite struct ProSteeringDrivingTests {
    @Test func drivingSteersFreeOnAGatedCopy() {
        #expect(!ProSteering.allows(hasProAccess: false, sellsPro: true, demo: false))
        #expect(ProSteering.allows(hasProAccess: false, sellsPro: true, demo: false, driving: true))
    }
}
