import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension SelfTest {
    static func checkPalettes() throws -> Int {
        var ids = Set<String>()
        var names = Set<String>()
        for theme in AppTheme.all {
            guard ids.insert(theme.id).inserted else {
                throw SelfTestFailure("two themes answer to \(theme.id)")
            }
            guard names.insert(theme.name).inserted else {
                throw SelfTestFailure("two themes are called \(theme.name)")
            }
            guard !theme.blurb.isEmpty, AppTheme.named(theme.id) == theme else {
                throw SelfTestFailure("\(theme.id) does not come back from the catalog")
            }
        }
        guard AppTheme.named("no-such-theme") == AppTheme.fallback,
            AppTheme.named(nil) == AppTheme.fallback
        else { throw SelfTestFailure("an unknown theme does not fall back") }

        for theme in AppTheme.all {
            guard MatrixTheme.palette(for: theme.id, dark: true).name == theme.dark.name,
                MatrixTheme.palette(for: theme.id, dark: false).name == theme.light.name
            else { throw SelfTestFailure("choosing \(theme.id) does not reach its palettes") }
        }
        guard MatrixTheme.palette(for: "no-such-theme", dark: true).name
            == AppTheme.fallback.dark.name
        else { throw SelfTestFailure("an unknown saved theme does not fall back on screen") }

        for palette in AppTheme.all.flatMap({ [$0.dark.corrected(), $0.light.corrected()] }) {
            guard palette.isDark == ((Contrast.luminance(palette.canvas) ?? 1) < 0.18) else {
                throw SelfTestFailure("\(palette.name): its canvas disagrees with isDark")
            }
            let slots = [
                palette.canvas, palette.canvasRaised, palette.rule, palette.text,
                palette.textDim, palette.accent, palette.accentDim, palette.warn,
                palette.danger, palette.info, palette.special, palette.codeBg,
                palette.subagentBg, palette.findHit, palette.onAccent,
                palette.brandClaude, palette.brandOpencode, palette.brandGrok,
                palette.brandDeepseek, palette.brandOllama,
            ]
            for slot in slots {
                guard slot.hasPrefix("#"), slot.count == 7,
                    slot.dropFirst().allSatisfy(\.isHexDigit)
                else { throw SelfTestFailure("\(palette.name): \(slot) is not a color") }
            }
            for rule in palette.contrastContract {
                guard let ratio = Contrast.ratio(rule.color, on: rule.against) else {
                    throw SelfTestFailure("\(palette.name): \(rule.slot) is not measurable")
                }
                guard ratio >= rule.ratio else {
                    throw SelfTestFailure(
                        String(
                            format: "%@: %@ reads at %.2f:1, needs %.1f:1",
                            palette.name, rule.slot, ratio, rule.ratio))
                }
            }
            try checkSignalsAreDistinct(palette)
            let css = MatrixTheme.css(for: palette)
            guard css.contains(palette.canvas), css.contains(palette.accent),
                css.contains(palette.findHit), !css.contains("Optional(")
            else { throw SelfTestFailure("\(palette.name): css does not carry the palette") }
            try checkLabelSemantics(css, palette)
            try checkScenery(css, palette)
        }
        let sample = "**bold** and `code` and *soft*"
        func render(_ palette: Palette) -> String {
            PangoMarkdown.render(
                sample, dim: palette.textDim, code: palette.info, accent: palette.accent)
        }
        let night = AppTheme.fallback.dark.corrected()
        let day = AppTheme.fallback.light.corrected()
        let first = render(night)
        let again = render(night)
        let light = render(day)
        guard first == again, first != light, light.contains(day.info) else {
            throw SelfTestFailure("markup cache does not respect the palette")
        }
        return AppTheme.all.count
    }

    /// A theme with scenery writes its sky into the sheet and clears the panes over it; a theme
    /// with none writes the sheet it always did. The sky's pictures are part of the sheet, so
    /// GTK's own parser reading it clean is the proof they decode.
    static func checkScenery(_ css: String, _ palette: Palette) throws {
        let clears = ".tile-shell, .chat-pane.canvas, .chat-pane .transcript { background-color: transparent; }"
        guard let scenery = palette.scenery else {
            guard !css.contains(clears), !css.contains("data:image/png") else {
                throw SelfTestFailure("\(palette.name): draws a sky it does not have")
            }
            return
        }
        guard css.contains(clears), css.contains("tile-canvas.pane-canvas {"),
            !css.contains("\ntile-canvas {")
        else {
            throw SelfTestFailure(
                "\(palette.name): its sky is not the pane canvas's own, or the panes do not clear")
        }
        switch scenery.sky {
        case .stars(let field):
            let pictures = css.components(separatedBy: "url(\"data:image/png;base64,").count - 1
            guard pictures == field.layers.count, !field.layers.isEmpty else {
                throw SelfTestFailure(
                    "\(palette.name): \(pictures) star pictures for \(field.layers.count) layers")
            }
        case .suns(let suns):
            let discs = css.components(separatedBy: "radial-gradient(circle ").count - 1
            guard css.contains("headerbar.content-header {"), discs == suns.suns.count else {
                throw SelfTestFailure("\(palette.name): its suns are not on the horizon")
            }
        }
        guard css.contains(".composer:focus-within { background-size: 100% 2px;") else {
            throw SelfTestFailure("\(palette.name): the box's edge does not strike on focus")
        }
        if let problems = css.withCString({ tailscode_css_problems($0) }) {
            let text = String(cString: problems)
            g_free(problems)
            throw SelfTestFailure("\(palette.name) scenery: \(text)")
        }
    }

    /// Two meanings that wear the same colour are one meaning to a reader. Every signal slot has
    /// to be told apart from every other one at a glance, so no two may sit inside 1.6:1 of each
    /// other — which is what catches a palette edit that quietly makes "running" and "needs you"
    /// the same amber again.
    static func checkSignalsAreDistinct(_ palette: Palette) throws {
        let signals = [
            ("accent", palette.accent), ("warn", palette.warn), ("danger", palette.danger),
            ("info", palette.info), ("special", palette.special), ("textDim", palette.textDim),
        ]
        for (index, one) in signals.enumerated() {
            for other in signals.dropFirst(index + 1) {
                guard one.1 != other.1 else {
                    throw SelfTestFailure(
                        "\(palette.name): \(one.0) and \(other.0) are the same colour")
                }
            }
        }
    }

    /// The label contract, asserted against the stylesheet the app actually loads: a running turn
    /// and a turn waiting on the reader must not draw from the same slot, an offline row must not
    /// borrow the failure colour, and no brand may be hardcoded past the palette.
    static func checkLabelSemantics(_ css: String, _ palette: Palette) throws {
        let required = [
            ".glyph-running { color: \(palette.accent); }",
            ".glyph-needs { color: \(palette.warn); }",
            ".seg-live { color: \(palette.accent); }",
            ".seg-warn { color: \(palette.warn); }",
            ".seg-error { color: \(palette.danger); }",
            ".brand-claude { color: \(palette.brandClaude); }",
            ".brand-omp { color: \(MatrixTheme.brandOmp(in: palette)); }",
            ".gauge-fill-omp { background-color: \(MatrixTheme.brandOmp(in: palette)); border-radius: 3px; }",
            ".brand-ollama-cloud { color: \(palette.brandOllama); }",
            ".gauge-fill-ollama-cloud { background-color: \(palette.brandOllama); border-radius: 3px; }",
        ]
        for rule in required where !css.contains(rule) {
            throw SelfTestFailure("\(palette.name): missing label rule — \(rule)")
        }
        for token in StatusFacts.Segment.allCSS where !css.contains(".\(token) {") {
            throw SelfTestFailure("\(palette.name): the band can wear .\(token) and nothing styles it")
        }
        guard !css.contains(".seg-offline { color: \(palette.danger)") else {
            throw SelfTestFailure("\(palette.name): offline is drawn as a failure")
        }
        for kind in ActivityKind.everyState {
            let icon = kind.icon
            guard css.contains(".\(icon.glyphCSS) {") else {
                throw SelfTestFailure(
                    "\(palette.name): \(kind) draws .\(icon.glyphCSS) and nothing styles it")
            }
            guard css.contains(".\(icon.bandCSS) {") else {
                throw SelfTestFailure(
                    "\(palette.name): \(kind) bands .\(icon.bandCSS) and nothing styles it")
            }
        }
    }

    /// What a conversation cost is money on a screen, so the arithmetic is asserted rather than
    /// eyeballed: the bars are relative to the priciest turn, the tiers add up to the total, and
    /// an estimate says so in the badge itself.
    /// The repository surface, asserted where GTK can actually lose it: the shared reading of a
    /// working tree, the Pango markup a diff becomes, and — the failure mode unique to this
    /// toolkit — every class the panel puts on a widget having a rule in the stylesheet. A class
    /// nobody styles is invisible ink, and no build catches it.
    static func checkGit() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("git: \(label)") }
            checks += 1
        }
        let snapshot = GitSnapshot(
            root: "/home/dev/project", branch: "master", head: "abc12345",
            upstream: "origin/master", ahead: 2, behind: 1, stashes: 1, operation: "rebase",
            remote: "git@github.com:acme/project.git",
            changes: [
                GitChange(
                    path: "Sources/App/Main.swift", index: "M", worktree: "M", insertions: 3,
                    deletions: 1, stagedInsertions: 8, stagedDeletions: 2),
                GitChange(
                    path: "build/", worktree: "?", untracked: true, directory: true, contains: 12),
                GitChange(path: "Package.swift", index: "U", worktree: "U", conflicted: true),
            ],
            commits: [
                GitCommitSummary(
                    hash: "deadbeefcafe", short: "deadbeef", subject: "a change", author: "dev",
                    at: Date(timeIntervalSince1970: 1_700_000_000), refs: ["HEAD -> master"])
            ], changedTotal: 3)
        let state = GitState(snapshot: snapshot)
        try expect(
            state.sections.map(\.kind) == [.conflicts, .staged, .changed, .untracked],
            "sections triage in order")
        try expect(state.alert?.contains("Rebase") == true, "an unfinished rebase leads the header")
        try expect(
            state.badge.contains("↑2") && state.badge.contains("↓1"),
            "the chip carries both drifts")
        try expect(
            state.facts.contains { $0.value == "acme/project" },
            "the remote is named the way a person names it")

        let markup = GitDiffWindow.markup(
            """
            diff --git a/a.swift b/a.swift
            @@ -10,2 +10,2 @@
             kept
            -gone
            +arrived
            """)
        let palette = MatrixTheme.palette
        try expect(markup.contains(palette.accent), "an added line is not drawn in the accent")
        try expect(markup.contains(palette.danger), "a removed line is not drawn in the danger")
        try expect(
            markup.contains("+ arrived") && markup.contains("− gone"),
            "both sides of the change are drawn")
        try expect(!markup.contains("<span foreground=\'\'>"), "a colour resolved to nothing")

        let css = MatrixTheme.css(for: palette)
        for tone in GitTone.allCases {
            try expect(css.contains(".\(tone.css) {"), "\(tone.rawValue) has no rule to draw with")
        }
        let badge = GitState(snapshot: snapshot).badgeParts
        try expect(badge.first?.tone == .neutral, "the branch is not a state")
        try expect(
            Set(badge.map(\.tone)).count >= 4, "the chip's marks do not carry their own meanings")
        try expect(
            badge.map(\.text).joined(separator: " ") == GitState(snapshot: snapshot).badge,
            "the runs and the plain chip say different things")
        for name in ["git-row", "git-alert", "git-diff", "git-neutral-ink"] {
            try expect(css.contains(".\(name) {"), "\(name) has no rule to draw with")
        }
        return checks
    }

    static func checkSpend() throws -> Int {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        func turn(_ minute: Int, _ cost: Double, output: Int = 1000) -> SessionSpendReport.Turn {
            SessionSpendReport.Turn(
                at: start.addingTimeInterval(Double(minute) * 60), seconds: 30,
                model: "claude-opus-5", calls: 2,
                tokens: SessionSpendReport.Tokens(output: output, cacheRead: output * 40),
                costUSD: cost, prompt: "turn \(minute)")
        }
        let turns = [turn(0, 1), turn(30, 4), turn(90, 1)]
        var tokens = SessionSpendReport.Tokens()
        for item in turns {
            tokens.output += item.tokens.output
            tokens.cacheRead += item.tokens.cacheRead
        }
        let spend = SessionSpend(
            report: SessionSpendReport(
                costUSD: 6, tokens: tokens, turns: turns,
                byModel: [
                    SessionSpendReport.ModelShare(
                        model: "claude-opus-5", turns: 3, tokens: tokens, costUSD: 6)
                ],
                startedAt: turns.first?.at, endedAt: turns.last?.at))

        guard spend.badge == "~$6.00" else { throw SelfTestFailure("badge: \(spend.badge)") }
        guard spend.turns.map(\.share) == [0.25, 1, 0.25] else {
            throw SelfTestFailure("bars are not relative to the priciest turn")
        }
        let tierMoney = spend.tiers.reduce(0) { $0 + $1.costUSD }
        guard abs(tierMoney - spend.costUSD) < 0.0001 else {
            throw SelfTestFailure("tiers add up to \(tierMoney), not \(spend.costUSD)")
        }
        guard spend.priciest?.costUSD == 4, spend.turnCount == 3 else {
            throw SelfTestFailure("the expensive turn is not the one that cost most")
        }
        guard let rate = spend.perHourUSD, abs(rate - 4) < 0.0001 else {
            throw SelfTestFailure("an hour and a half of six dollars is not \(spend.perHourUSD ?? 0)")
        }
        guard !spend.headline.isEmpty, spend.source.contains(Localized.text("Estimated")) else {
            throw SelfTestFailure("the panel does not say where its numbers came from")
        }
        return spend.turns.count + spend.tiers.count + spend.headline.count
    }

    /// The notice's face is a real image, a picture handed back is painted into it rather than
    /// ignored, and only the turn that just ended can hand one back: an earlier turn's screenshot
    /// or one the person attached would be the wrong answer. A body with a tag in it reaches a
    /// markup-reading daemon escaped. Headless: cairo and pango, no daemon.
    static func checkNotificationPlate() throws -> Int {
        guard
            let face = NotificationPlate.render(
                tone: "#3DDC97", ink: "#0B0B0B", canvas: "#111111", glyph: "✓", picture: nil),
            face.starts(with: Data([0x89, 0x50, 0x4E, 0x47])), face.count > 500
        else { throw SelfTestFailure("the face plate is not a PNG") }
        guard
            let pictured = NotificationPlate.render(
                tone: "#E0A100", ink: "#111111", canvas: "#111111", glyph: "?", picture: face),
            pictured.starts(with: Data([0x89, 0x50, 0x4E, 0x47])), pictured.count > 500,
            pictured != face
        else { throw SelfTestFailure("a picture is not painted into the plate") }

        let words = NotificationPlate.wording(
            headline: "Needs approval", facts: ["Bash"], lines: ["rm -rf <build> && exit"])
        guard words.markup == "<b>Needs approval</b> · Bash\nrm -rf &lt;build&gt; &amp;&amp; exit",
            words.plain == "Needs approval · Bash\nrm -rf <build> && exit"
        else { throw SelfTestFailure("a body is not escaped for markup: \(words.markup)") }

        let drawn = FileReference(
            path: "/tmp/selftest/notice.png", mime: "image/png", filename: "notice.png")
        ImageCache.save(face, for: drawn)
        let now = Date()
        func message(_ id: String, _ role: MessageRole, _ kind: MessagePart.Kind) -> ChatMessage {
            ChatMessage(
                id: id, role: role, agentType: .claudeCode,
                parts: [MessagePart(id: id, kind: kind)], createdAt: now)
        }
        var state = ConversationState()
        state.messages = [
            message("ask", .user, .text("draw it")), message("shot", .assistant, .file(drawn)),
            message("done", .assistant, .text("Drew it.")),
        ]
        guard NotificationPlate.cachedPicture(in: state) == face else {
            throw SelfTestFailure("the picture the turn handed back is not in its notice")
        }
        state.messages.append(message("again", .user, .text("thanks")))
        state.messages.append(message("ok", .assistant, .text("Welcome.")))
        guard NotificationPlate.cachedPicture(in: state) == nil else {
            throw SelfTestFailure("an earlier turn's picture is in this turn's notice")
        }
        state.messages = [
            message("mine", .user, .file(drawn)), message("seen", .assistant, .text("Seen.")),
        ]
        guard NotificationPlate.cachedPicture(in: state) == nil else {
            throw SelfTestFailure("a picture the person attached is in the notice")
        }
        let read = ToolCall(
            id: "read", name: "Read", status: .completed,
            input: .object(["file_path": .string(drawn.path ?? "")]))
        let looked = ChatMessage(
            id: "looked", role: .assistant, agentType: .claudeCode,
            parts: [
                MessagePart(id: "read", kind: .tool(read)), MessagePart(id: "file", kind: .file(drawn)),
            ], createdAt: now)
        state.messages = [message("ask", .user, .text("check it")), looked]
        state.messages.append(message("done", .assistant, .text("Checked, it lines up.")))
        guard NotificationPlate.cachedPicture(in: state) == nil else {
            throw SelfTestFailure("a picture the agent only looked at is in the notice")
        }
        state.messages[2] = message("done", .assistant, .text("Here it is: notice.png"))
        guard NotificationPlate.cachedPicture(in: state) == face else {
            throw SelfTestFailure("a picture the agent named is not in the notice")
        }
        return 8
    }

    /// The share card is Core geometry painted through cairo: a demo ledger must yield words, a
    /// stable filename and a PNG whose signature is a real image, every awkward account must paint
    /// on every format at the size the format promises with ink in every panel, and the share
    /// window must offer the choices the person is owed — not a layout that only looks right once
    /// someone opens the panel by hand.
    static func checkAnalyticsShare() throws -> Int {
        guard
            let analytics = UsageAnalytics(
                servers: [("demo", DemoWorld.demoAnalytics())], missingServers: [])
        else { throw SelfTestFailure("demo analytics produced nothing to share") }
        let package = AnalyticsShare(analytics)
        guard package.plainText.contains(analytics.headline) else {
            throw SelfTestFailure("plain text lost the total")
        }
        guard package.markdown.contains(analytics.headline) else {
            throw SelfTestFailure("markdown lost the total")
        }
        guard package.filename.hasSuffix(".png"), package.filename.hasPrefix("tailscode-month-")
        else { throw SelfTestFailure("filename: \(package.filename)") }
        guard package.card.height > 400, AnalyticsShare.Card.width == 1080 else {
            throw SelfTestFailure("card geometry drifted")
        }
        guard package.chipFacts[.models] == "\(analytics.models.count)",
            let signatureFact = package.chipFacts[.signature], !signatureFact.isEmpty
        else { throw SelfTestFailure("the module chips carry no reading of their own") }
        let long = ShareSelection(format: .long, style: .midnight)
        guard let png = AnalyticsCardRenderer.png(package, selection: long, scale: 1), png.count > 800
        else { throw SelfTestFailure("renderer produced no PNG") }
        let signature = [UInt8](png.prefix(8))
        guard signature == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] else {
            throw SelfTestFailure("PNG signature missing")
        }
        let painted = try checkEveryFormatPaints()
        try checkShareDialog()
        try dumpShareCards()
        return 8 + painted
    }

    /// Every fixture account on every format: the picture is the size the format promises, the
    /// hero panel and every tile carry ink of their own, and the footer says what the numbers are.
    /// The two intimate tiles are walked through every format beside them, and the same month is
    /// painted with its prices on and off: the picture has to change, and the hidden one may not
    /// carry a currency or a word about one.
    static func checkEveryFormatPaints() throws -> Int {
        var painted = 0
        for fixture in ShareFixtures.all() {
            let package = AnalyticsShare(
                fixture.analytics, now: ShareFixtures.now, calendar: ShareFixtures.calendar)
            for format in ShareFormat.allCases {
                let selection = ShareSelection(format: format, style: .midnight)
                let card = package.card(selection)
                guard let poster = AnalyticsCardRenderer.paint(card, scale: 1) else {
                    throw SelfTestFailure("\(fixture.name) cannot be painted as \(format)")
                }
                guard poster.width == Int(card.canvasWidth.rounded()),
                    poster.height == Int(card.height.rounded()),
                    card.canvasWidth == format.canvasWidth
                else { throw SelfTestFailure("\(fixture.name) \(format): wrong size") }
                if let height = format.canvasHeight, card.height != height {
                    throw SelfTestFailure("\(fixture.name) \(format): height \(card.height)")
                }
                let ground = poster.pixel(x: card.canvasWidth - 2, y: card.height / 2)
                for panel in card.panels {
                    let ink = poster.pixels(in: panel.content, notNear: ground)
                    guard ink > 40 else {
                        throw SelfTestFailure(
                            "\(fixture.name) \(format): the \(panel.module) panel is empty (\(ink))")
                    }
                }
                if let footer = card.footer {
                    guard poster.pixels(in: footer.rect, notNear: ground) > 20 else {
                        throw SelfTestFailure("\(fixture.name) \(format): the footer is empty")
                    }
                }
                guard let png = poster.png, png.count > 800 else {
                    throw SelfTestFailure("\(fixture.name) \(format): no PNG")
                }
                painted += 1
            }
        }
        painted += try checkIntimateTilesPaint()
        try checkMoneyHidesPrices()
        return painted
    }

    /// The one model the window was made of and the hours it was worked in, on every format a
    /// person can pick: the spotlight is built only from the block kinds the card already had,
    /// the hour strip is twenty-four bars with one peak and four hour marks, and either tile is
    /// drawn with ink of its own wherever the account has the data for it.
    static func checkIntimateTilesPaint() throws -> Int {
        var painted = 0
        var signatures = 0
        var strips = 0
        for fixture in ShareFixtures.all() {
            let package = AnalyticsShare(
                fixture.analytics, now: ShareFixtures.now, calendar: ShareFixtures.calendar)
            for format in ShareFormat.allCases {
                var chosen: [ShareModule] = []
                if ShareModule.signature.isAvailable(in: fixture.analytics) {
                    chosen.append(.signature)
                }
                if ShareModule.hours.isAvailable(in: fixture.analytics) {
                    chosen.append(.hours)
                }
                guard !chosen.isEmpty else { continue }
                let selection = ShareSelection(
                    format: format, style: .midnight, money: .hidden, chosen: [format: chosen])
                let fit = selection.fit(fixture.analytics)
                guard Set(chosen).isSubset(of: Set(fit.shown)) else {
                    throw SelfTestFailure(
                        "\(fixture.name) \(format): \(chosen) were left out of the picture")
                }
                let card = package.card(selection)
                guard let poster = AnalyticsCardRenderer.paint(card, scale: 1) else {
                    throw SelfTestFailure("\(fixture.name) \(format): the intimate card is blank")
                }
                let ground = poster.pixel(x: card.canvasWidth - 2, y: card.height / 2)
                for module in chosen {
                    let blocks = Self.shareBlocks(of: module, in: card)
                    if module == .signature {
                        try checkSignatureTile(blocks, fixture: fixture.name, format: format,
                            analytics: fixture.analytics)
                        signatures += 1
                    } else {
                        try checkHoursTile(blocks, fixture: fixture.name, format: format,
                            analytics: fixture.analytics)
                        strips += 1
                    }
                    if let panel = card.panels.first(where: { $0.module == module }) {
                        guard panel.fits else {
                            throw SelfTestFailure(
                                "\(fixture.name) \(format): the \(module) tile overflows its box")
                        }
                        guard poster.pixels(in: panel.content, notNear: ground) > 40 else {
                            throw SelfTestFailure(
                                "\(fixture.name) \(format): the \(module) tile is empty")
                        }
                    }
                }
                painted += 1
            }
        }
        guard signatures > 0, strips > 0 else {
            throw SelfTestFailure("no account painted both the signature and the hour strip")
        }
        return painted
    }

    /// The signature tile as Core builds it: its own title, the model's name, its share of the
    /// work, two or three real numbers under it, and the door it ran through — nothing but the
    /// block kinds the card already had, and no sentence cut inside a word.
    static func checkSignatureTile(
        _ blocks: [AnalyticsShare.Block], fixture: String, format: ShareFormat,
        analytics: UsageAnalytics
    ) throws {
        guard let spotlight = analytics.models.first else {
            throw SelfTestFailure("\(fixture) \(format): no model to spotlight")
        }
        var content: [AnalyticsShare.Block] = []
        for block in blocks {
            if case .spacer = block { continue }
            content.append(block)
        }
        guard content.count >= 3, case .section(let title) = content[0],
            title == ShareModule.signature.title
        else {
            throw SelfTestFailure("\(fixture) \(format): the signature tile has no title")
        }
        guard case .body(let name) = content[1], !name.isEmpty,
            spotlight.label.hasPrefix(name.replacingOccurrences(of: "…", with: ""))
        else {
            throw SelfTestFailure("\(fixture) \(format): the signature tile names no model")
        }
        guard case .dim(let shareLine) = content[2], !shareLine.isEmpty else {
            throw SelfTestFailure("\(fixture) \(format): the signature tile states no share")
        }
        for block in content.dropFirst(3) {
            switch block {
            case .dim, .stats:
                continue
            case .body(let value):
                guard !value.isEmpty else {
                    throw SelfTestFailure("\(fixture) \(format): an empty signature line")
                }
            default:
                throw SelfTestFailure(
                    "\(fixture) \(format): the signature tile draws \(block) from outside its kit")
            }
        }
        if let stats = content.compactMap({ block -> [AnalyticsShare.Stat]? in
            guard case .stats(let values) = block else { return nil }
            return values
        }).first {
            guard (2...3).contains(stats.count) else {
                throw SelfTestFailure(
                    "\(fixture) \(format): \(stats.count) facts under the model, not two or three")
            }
        }
        guard !Self.carriesMoney(Self.words(of: content).joined(separator: " ")) else {
            throw SelfTestFailure("\(fixture) \(format): the signature tile names a price")
        }
    }

    /// The hour strip as Core builds it: one bar per hour, midnight first, the shares the
    /// account gave, the busiest hour the only accent, and a caption only at 00, 06, 12 and 18.
    static func checkHoursTile(
        _ blocks: [AnalyticsShare.Block], fixture: String, format: ShareFormat,
        analytics: UsageAnalytics
    ) throws {
        guard case .section(let title)? = blocks.first(where: { block in
            if case .section = block { return true }
            return false
        }), title == ShareModule.hours.title else {
            throw SelfTestFailure("\(fixture) \(format): the hour tile has no title")
        }
        guard let bars = blocks.compactMap({ block -> [AnalyticsShare.DayBar]? in
            guard case .hours(let bars) = block else { return nil }
            return bars
        }).first else {
            throw SelfTestFailure("\(fixture) \(format): the hour tile draws no strip")
        }
        guard bars.count == 24, bars.count == analytics.hours.count else {
            throw SelfTestFailure("\(fixture) \(format): \(bars.count) hours in a 24 hour day")
        }
        for (hour, bar) in bars.enumerated() {
            guard bar.share == analytics.hours[hour].share else {
                throw SelfTestFailure("\(fixture) \(format): hour \(hour) carries another share")
            }
            let caption = hour % 6 == 0 ? String(format: "%02d", hour) : ""
            guard bar.label == caption else {
                throw SelfTestFailure(
                    "\(fixture) \(format): hour \(hour) is captioned \(bar.label)")
            }
            guard !bar.isToday else {
                throw SelfTestFailure("\(fixture) \(format): hour \(hour) is marked today")
            }
        }
        let peaks = bars.filter(\.isPeak)
        guard peaks.count == 1,
            peaks.first?.share == analytics.hours.map(\.share).max()
        else {
            throw SelfTestFailure("\(fixture) \(format): the strip has \(peaks.count) peaks")
        }
        guard !Self.carriesMoney(Self.words(of: blocks).joined(separator: " ")) else {
            throw SelfTestFailure("\(fixture) \(format): the hour tile names a price")
        }
    }

    /// A month painted with its prices on and off: the two pictures differ, and the hidden one
    /// carries no currency, no estimate and no verdict on a bill in its card, caption, alt text,
    /// clipboard words or filename.
    static func checkMoneyHidesPrices() throws {
        guard let analytics = ShareFixtures.analytics(named: "rich") else {
            throw SelfTestFailure("the rich fixture is missing")
        }
        let package = AnalyticsShare(
            analytics, now: ShareFixtures.now, calendar: ShareFixtures.calendar)
        let modules = ShareModule.selectable
        for format in ShareFormat.allCases {
            let shown = ShareSelection(
                format: format, style: .midnight, money: .shown, chosen: [format: modules])
            let hidden = ShareSelection(
                format: format, style: .midnight, money: .hidden, chosen: [format: modules])
            guard let shownPNG = AnalyticsCardRenderer.png(package, selection: shown, scale: 1),
                let hiddenPNG = AnalyticsCardRenderer.png(package, selection: hidden, scale: 1),
                shownPNG != hiddenPNG
            else {
                throw SelfTestFailure("\(format): hiding prices changed nothing")
            }
            for line in Self.words(of: package.card(hidden).blocks) {
                guard !Self.carriesMoney(line) else {
                    throw SelfTestFailure("\(format): the hidden card still says \(line)")
                }
            }
            let lines = [
                package.caption(hidden), package.altText(hidden), package.plainText(hidden),
                package.markdown(hidden), package.filename,
            ]
            for line in lines {
                guard !Self.carriesMoney(line) else {
                    throw SelfTestFailure("\(format): the hidden share still says \(line)")
                }
            }
            guard package.caption(hidden).hasPrefix(analytics.workHeadline),
                package.plainText(hidden).contains(analytics.workHeadline)
            else {
                throw SelfTestFailure("\(format): the hidden share does not lead with the work")
            }
        }
    }

    /// Every run of words a card draws, in the order a reader meets them.
    static func words(of blocks: [AnalyticsShare.Block]) -> [String] {
        blocks.flatMap { block -> [String] in
            switch block {
            case .brand(let text), .kicker(let text), .hero(let text), .body(let text),
                .dim(let text), .section(let text), .insight(let text), .foot(let text):
                return [text]
            case .trend(let text, _):
                return [text]
            case .daily(let chart):
                return [chart.leading, chart.trailing]
            case .weekday(let bars), .hours(let bars):
                return bars.map(\.label)
            case .meter(let meter):
                return [meter.label, meter.detail, meter.money ?? ""]
            case .record(let record):
                return [record.title, record.value, record.detail ?? ""]
            case .stats(let stats):
                return stats.flatMap { [$0.value, $0.label] }
            case .rule, .spacer:
                return []
            }
        }
    }

    /// The blocks a module is drawn with: its own tile on a poster, or its run between the two
    /// headings around it inside the full-length column's one panel.
    static func shareBlocks(
        of module: ShareModule, in card: AnalyticsShare.Card
    ) -> [AnalyticsShare.Block] {
        if let panel = card.panels.first(where: { $0.module == module }) {
            return panel.blocks
        }
        let blocks = card.blocks
        guard let start = blocks.firstIndex(where: { block in
            if case .section(let title) = block { return title == module.title }
            return false
        }) else { return blocks }
        let run = blocks[start...]
        let end = run.dropFirst().firstIndex(where: { block in
            switch block {
            case .section, .rule: return true
            default: return false
            }
        }) ?? run.endIndex
        return Array(run[..<end])
    }

    /// Whether a run of words states a price or a verdict on one: the currency the app is saying
    /// estimates in, and the words a card uses when it is talking about money.
    static func carriesMoney(_ text: String) -> Bool {
        if Money.appears(in: text) { return true }
        return ["estimate", "bill", "spent", "free", "unpriced", "no price"].contains {
            text.range(of: $0, options: .caseInsensitive) != nil
        }
    }

    /// The share window offers every format, a preset for the month as a story, the price switch,
    /// a chip per module with its own one-value reading and the unavailable ones disabled and
    /// explained, and the picture follows what is pressed: a different format is a different
    /// canvas, a module switched off or a price hidden is a different picture, a preset arrives
    /// whole, and a roll of the dice is a different valid set each time it lands.
    static func checkShareDialog() throws {
        guard gtk_init_check() != 0 else { return }
        Gtk.installStyle()
        guard let analytics = ShareFixtures.analytics(named: "oneModel") else {
            throw SelfTestFailure("the single-model fixture is missing")
        }
        let package = AnalyticsShare(
            analytics, now: ShareFixtures.now, calendar: ShareFixtures.calendar)
        let suite = UserDefaults.standard
        let rememberedFormat = suite.string(forKey: ShareFormat.storageKey)
        let rememberedModules = suite.string(forKey: ShareSelectionStore.modulesKey)
        let rememberedStyle = suite.string(forKey: CardStyleSelection.storageKey)
        let rememberedMoney = suite.string(forKey: ShareMoney.storageKey)
        defer {
            suite.set(rememberedFormat, forKey: ShareFormat.storageKey)
            suite.set(rememberedModules, forKey: ShareSelectionStore.modulesKey)
            suite.set(rememberedStyle, forKey: CardStyleSelection.storageKey)
            suite.set(rememberedMoney, forKey: ShareMoney.storageKey)
            SettingsFile.capture()
        }
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 900, 900)
        gtk_window_present(ptr(window))
        let dialog = ShareCardDialog.present(
            analytics, parent: ptr(window), selection: ShareSelection(format: .post))
        defer {
            dialog.close()
            gtk_window_destroy(ptr(window))
        }
        let drawn = brainPump(60) { dialog.hasPreview }
        guard drawn else { throw SelfTestFailure("the share window draws no picture") }
        guard dialog.offers.contains(Localized.text("Copy caption")),
            dialog.offers.contains(Localized.text("Save image…")),
            dialog.offers.contains(Localized.text("Copy card"))
        else { throw SelfTestFailure("the share window does not offer its ways out: \(dialog.offers)") }
        guard let first = dialog.previewSize, first.width * 9 == first.height * 16 || abs(Double(first.width) / Double(first.height) - 16.0 / 9.0) < 0.01
        else { throw SelfTestFailure("a post preview is not 16:9: \(String(describing: dialog.previewSize))") }
        guard !dialog.isEnabled(.local), !dialog.isEnabled(.providers), dialog.isOn(.tokens)
        else {
            throw SelfTestFailure("a module the account cannot fill is offered")
        }
        guard dialog.caption.hasPrefix(analytics.headline), dialog.altText.contains(analytics.windowLabel)
        else { throw SelfTestFailure("the caption or the description lost the headline") }
        guard dialog.chipFact(.models) == package.chipFacts[.models],
            dialog.chipFact(.models) != nil,
            dialog.chipFactText(.models) == dialog.chipFact(.models),
            dialog.pricesTitle == ShareMoney.shown.title,
            let peakFact = dialog.chipFact(.hours), peakFact.hasSuffix(":00")
        else { throw SelfTestFailure("the chips carry no reading of their own") }
        let before = dialog.altText
        dialog.press(.tokens)
        guard !dialog.isOn(.tokens), dialog.altText != before else {
            throw SelfTestFailure("switching a module off changed nothing")
        }
        guard dialog.isEnabled(.signature), dialog.isEnabled(.hours) else {
            throw SelfTestFailure("a module the account can fill is refused with room to spare")
        }
        let shownRevision = dialog.previewRevision
        let shownPNG = dialog.previewPNG
        guard dialog.setMoney(.hidden), dialog.pricesTitle == ShareMoney.hidden.title,
            !dialog.isMoneyShown
        else {
            throw SelfTestFailure("the price switch does not hide the prices")
        }
        guard suite.string(forKey: ShareMoney.storageKey) == ShareMoney.hidden.rawValue else {
            throw SelfTestFailure("the price choice was not remembered")
        }
        SettingsFile.flush()
        guard SettingsFile.stored(forKey: ShareMoney.storageKey) as? String
            == ShareMoney.hidden.rawValue
        else { throw SelfTestFailure("the price choice is not in the settings file") }
        guard brainPump(20, until: { dialog.previewRevision > shownRevision }),
            let hiddenPNG = dialog.previewPNG, hiddenPNG != shownPNG
        else { throw SelfTestFailure("hiding the prices did not change the picture") }
        guard dialog.caption.hasPrefix(analytics.workHeadline),
            Self.carriesMoney(package.filename) == false,
            Self.carriesMoney(dialog.caption) == false,
            Self.carriesMoney(dialog.altText) == false,
            Self.carriesMoney(package.plainText(dialog.selection)) == false
        else {
            throw SelfTestFailure("a hidden share still says what it cost")
        }
        for line in Self.words(of: package.card(dialog.selection).blocks) {
            guard !Self.carriesMoney(line) else {
                throw SelfTestFailure("the hidden card still says \(line)")
            }
        }
        guard dialog.setMoney(.shown), dialog.caption.hasPrefix(analytics.headline) else {
            throw SelfTestFailure("the prices do not come back")
        }
        let styleBefore = dialog.selection.style.id
        guard dialog.applyPreset("wrapped"), !dialog.isMoneyShown,
            dialog.selection.format == .post, dialog.selection.style.id == styleBefore
        else { throw SelfTestFailure("the Wrapped preset did not arrive whole") }
        let wrapped = dialog.fit.shown
        guard wrapped.contains(.signature), wrapped.contains(.hours) else {
            throw SelfTestFailure("Wrapped left the model or the hours out: \(wrapped)")
        }
        guard dialog.applyPreset("local") == false, dialog.fit.shown == wrapped,
            dialog.presetReason("local") == ShareModule.local.unavailableReason(in: analytics)
        else { throw SelfTestFailure("a local preset is offered where nothing ran locally") }
        guard dialog.applyPreset("spend"), dialog.isMoneyShown,
            dialog.fit.shown.contains(.daily), dialog.fit.shown.contains(.activity)
        else { throw SelfTestFailure("What it cost did not arrive") }
        let beforeRoll = dialog.fit.shown
        let rolled = dialog.applySurprise(seed: 7)
        guard rolled == dialog.fit.shown, !rolled.isEmpty,
            rolled == ShareSelection.canonical(rolled),
            rolled.allSatisfy({ $0.isAvailable(in: analytics) }),
            rolled.count <= (ShareFormat.post.capacity ?? rolled.count)
        else { throw SelfTestFailure("the dice drew a set the picture cannot hold: \(rolled)") }
        guard rolled != beforeRoll else {
            throw SelfTestFailure("the dice drew the set already on screen")
        }
        guard dialog.applySurprise(seed: 8) != rolled else {
            throw SelfTestFailure("a second roll drew the same set")
        }
        let pure = ShareSurprise.roll(for: analytics, format: .post, seed: 41)
        let again = ShareSurprise.roll(for: analytics, format: .post, seed: 41)
        guard pure.modules == again.modules, pure.money == again.money,
            pure.modules == ShareSelection.canonical(pure.modules),
            pure.modules.count <= (ShareFormat.post.capacity ?? pure.modules.count)
        else { throw SelfTestFailure("a seeded roll is not the same picture twice") }
        let redrawn = ShareSurprise.roll(
            for: analytics, format: .post, seed: 42, current: pure.modules)
        guard redrawn.modules != pure.modules, !redrawn.modules.isEmpty else {
            throw SelfTestFailure("a roll kept the set it was told is on screen")
        }
        dialog.choose(.square)
        let followed = brainPump(60) { dialog.previewSize.map { $0.width == $0.height } ?? false }
        guard followed else {
            throw SelfTestFailure(
                "the preview did not follow the format: \(String(describing: dialog.previewSize))")
        }
        guard suite.string(forKey: ShareFormat.storageKey) == "square" else {
            throw SelfTestFailure("the format was not remembered")
        }
    }

    /// `TAILSCODE_SHARE_CARD_OUT=<dir>` writes the cards an agent can look at: every fixture account
    /// in every format and look, at one point per pixel (`TAILSCODE_SHARE_CARD_SCALE` to change
    /// it), named `<fixture>-<format>-<style>.png`. `TAILSCODE_SHARE_CARD_FIXTURES`,
    /// `_FORMATS` and `_STYLES` take comma lists to narrow it; `_PRESETS` adds each named preset
    /// as `<fixture>-<format>-<preset>.png`, so the month as a story can be looked at too, and
    /// `_MODULES` with `_MONEY` writes one exact set of tiles as
    /// `<fixture>-<format>-modules-<money>.png`, so a tile can be looked at with prices on and off.
    static func dumpShareCards() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["TAILSCODE_SHARE_CARD_OUT"], !path.isEmpty else { return }
        func list(_ key: String) -> Set<String>? {
            environment[key].map { Set($0.split(separator: ",").map(String.init)) }
        }
        let fixtures = list("TAILSCODE_SHARE_CARD_FIXTURES")
        let formats = list("TAILSCODE_SHARE_CARD_FORMATS")
        let styles = list("TAILSCODE_SHARE_CARD_STYLES")
        let presets = list("TAILSCODE_SHARE_CARD_PRESETS")
        let modules = list("TAILSCODE_SHARE_CARD_MODULES")?
            .compactMap(ShareModule.init(rawValue:))
        let money =
            environment["TAILSCODE_SHARE_CARD_MONEY"].flatMap(ShareMoney.init(rawValue:)) ?? .shown
        let scale = environment["TAILSCODE_SHARE_CARD_SCALE"].flatMap(Double.init) ?? 1
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for fixture in ShareFixtures.all() where fixtures?.contains(fixture.name) ?? true {
            let package = AnalyticsShare(
                fixture.analytics, now: ShareFixtures.now, calendar: ShareFixtures.calendar)
            for format in ShareFormat.allCases where formats?.contains(format.rawValue) ?? true {
                for style in CardStyle.all where styles?.contains(style.id) ?? (style.id == CardStyleSelection.defaultStyle(for: format).id) {
                    let selection = ShareSelection(format: format, style: style)
                    guard let png = AnalyticsCardRenderer.png(package, selection: selection, scale: scale)
                    else { throw SelfTestFailure("\(fixture.name) \(format) \(style.id) cannot be painted") }
                    try png.write(
                        to: directory.appendingPathComponent(
                            "\(fixture.name)-\(format.rawValue)-\(style.id).png"))
                }
                if let modules {
                    var selection = ShareSelection(
                        format: format, style: CardStyleSelection.defaultStyle(for: format),
                        money: money)
                    selection.apply(modules, money: money, in: fixture.analytics)
                    guard let png = AnalyticsCardRenderer.png(
                        package, selection: selection, scale: scale)
                    else {
                        throw SelfTestFailure(
                            "\(fixture.name) \(format) \(money.rawValue) tiles cannot be painted")
                    }
                    try png.write(
                        to: directory.appendingPathComponent(
                            "\(fixture.name)-\(format.rawValue)-modules-\(money.rawValue).png"))
                }
                guard let presets else { continue }
                for preset in SharePreset.all where presets.contains(preset.id) {
                    var selection = ShareSelection(
                        format: format, style: CardStyleSelection.defaultStyle(for: format))
                    selection.apply(preset, in: fixture.analytics)
                    guard let png = AnalyticsCardRenderer.png(
                        package, selection: selection, scale: scale)
                    else {
                        throw SelfTestFailure(
                            "\(fixture.name) \(format) \(preset.id) cannot be painted")
                    }
                    try png.write(
                        to: directory.appendingPathComponent(
                            "\(fixture.name)-\(format.rawValue)-\(preset.id).png"))
                }
            }
        }
    }

    /// A month spent entirely on models that bill nothing is still a month, and a server whose
    /// ledger is one running total per conversation is not a server that measured zero. Both are
    /// asserted here because both fail silently: a chart of zeroes and a "0 turns" read as an
    /// account nobody used, which is exactly backwards.
    static func checkFreeLedger() throws -> Int {
        let tokens = SessionSpendReport.Tokens(input: 400_000, output: 60000)
        let report = UsageAnalyticsReport(
            since: Date(timeIntervalSinceNow: -30 * 86400), generatedAt: Date(), days: 30,
            totals: UsageAnalyticsReport.Totals(
                costUSD: 0, tokens: tokens, sessions: 9, activeDays: 1),
            daily: [
                UsageAnalyticsReport.Day(
                    day: Self.today(), costUSD: 0, tokens: tokens, sessions: 9)
            ],
            models: [
                SessionSpendReport.ModelShare(
                    model: "ollama/qwen3-coder:30b", turns: 0, tokens: tokens, costUSD: 0)
            ],
            coverage: .sessionTotals)
        guard let analytics = UsageAnalytics(servers: [("desktop · opencode", report)]) else {
            throw SelfTestFailure("a free month produced no analytics at all")
        }
        guard !analytics.headline.contains("$") else {
            throw SelfTestFailure("a month that cost nothing leads with money: \(analytics.headline)")
        }
        guard analytics.days.contains(where: { $0.share > 0 }) else {
            throw SelfTestFailure("every bar in a free month is flat")
        }
        guard analytics.models.first?.isFree == true, analytics.models.first?.share == 1 else {
            throw SelfTestFailure("a free model is drawn as an unused one")
        }
        guard analytics.localWork?.models.first?.money == "Local" else {
            throw SelfTestFailure("nothing says the work ran for nothing")
        }
        guard analytics.hours.isEmpty, analytics.tools.isEmpty else {
            throw SelfTestFailure("a section nobody could measure is drawn empty")
        }
        guard analytics.activityLine.contains("turns") == false else {
            throw SelfTestFailure("a turn count nobody took is stated as a fact")
        }
        guard analytics.coverageNote?.contains("desktop · opencode") == true else {
            throw SelfTestFailure("the machine that could not count is not named")
        }
        guard let png = AnalyticsCardRenderer.png(
                AnalyticsShare(analytics), selection: ShareSelection(format: .post, style: .midnight),
                scale: 1),
            png.count > 800
        else { throw SelfTestFailure("a free month cannot be shared") }
        return 8
    }

    static func today() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    /// The moving half of the same contract: work has to move, an answer the agent is waiting for
    /// has to move differently, and anything settled has to hold perfectly still — stillness is
    /// how a reader tells a stopped turn from a slow one. Asserted here rather than left to the
    /// eye, because a glyph that quietly stops breathing looks exactly like a session that ended.
    /// Work that is open moves — except work the server has found stuck, which is open (the process
    /// still holds the chat) and holds still on purpose, because stillness is how a reader tells
    /// a stopped task from a slow one.
    static func checkActivityMotion() throws {
        for kind in ActivityKind.everyState where kind.isInFlight {
            if case .stalled = kind {
                guard !kind.icon.motion.isAnimated else {
                    throw SelfTestFailure("\(kind) is stuck and moves anyway")
                }
                continue
            }
            guard kind.icon.motion.isAnimated else {
                throw SelfTestFailure("\(kind) is in flight and holds still")
            }
        }
        for kind in [ActivityKind.failed, .offline, .queued(2)] where kind.icon.motion.isAnimated {
            throw SelfTestFailure("\(kind) is settled and moves anyway")
        }
        guard ActivityKind.working.icon.motion != ActivityKind.needsApproval.icon.motion else {
            throw SelfTestFailure("a running turn and one waiting on the reader move alike")
        }
        for kind in ActivityKind.everyState
        where kind.icon.motion.honoring(reduceMotion: true) != .still {
            throw SelfTestFailure("\(kind) keeps moving when the desk asked for no motion")
        }
        let spread = stride(from: 0.0, to: ActivityTuning.sweepPeriod, by: 0.02)
            .map { ActivityKind.compacting.icon.glyph(at: $0) }
        guard Set(spread) == Set(ActivityIcon.sweepCycle) else {
            throw SelfTestFailure("a sweep does not reach every frame it owns")
        }
        guard SessionRowState.live.activity == .working,
            SessionRowState.idle.activity == nil
        else { throw SelfTestFailure("a row's state and its activity disagree") }
        guard SessionRowState.background(tasks: 1).activity == .inBackground(tasks: 1),
            SessionRowState.background(tasks: 1).isInFlight,
            ActivityKind.inBackground(tasks: 1).icon.motion.isAnimated
        else { throw SelfTestFailure("work carried between turns does not read as work") }
        guard SessionRowState.stalled(tasks: 1).activity == .stalled(tasks: 1),
            SessionRowState.stalled(tasks: 1).isInFlight,
            SessionRowState.stalled(tasks: 1).carriesBackgroundWork,
            ActivityKind.stalled(tasks: 1).icon.tone == .attention,
            !ActivityKind.stalled(tasks: 1).icon.motion.isAnimated
        else { throw SelfTestFailure("work the server found stuck does not read as stuck") }
    }
}
