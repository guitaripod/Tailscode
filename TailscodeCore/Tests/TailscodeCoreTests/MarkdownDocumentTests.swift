import Foundation
import Testing

@testable import TailscodeCore

@Suite struct MarkdownDocumentTests {
    private func kinds(_ text: String) -> [DocumentBlock.Kind] { MarkdownDocument(text).blocks.map(\.kind) }

    @Test func wrappedLinesAreOneParagraphAndABreakStays() {
        #expect(kinds("one\ntwo\n\nthree  \nfour\\\nfive") == [.paragraph("one two"), .paragraph("three\nfour\nfive")])
        #expect(kinds("one<br>two") == [.paragraph("one\ntwo")])
        #expect(kinds("日本\n語") == [.paragraph("日本語")])
    }

    @Test func headingsGetAddressesAsGitHubMakesThem() {
        let read = MarkdownDocument("# A *Plan*, v2.0!\n## Same\n## Same\nTitle\n===\nSub\n---\n#no")
        #expect(read.outline.map(\.anchor) == ["a-plan-v20", "same", "same-1", "title", "sub"])
        #expect(read.outline.map(\.level) == [1, 2, 2, 1, 2])
        #expect(read.title == "A Plan, v2.0!")
        #expect(read.blocks.last?.kind == .paragraph("#no"))
    }

    @Test func listsNestAndKeepTheirMarks() {
        let read = MarkdownDocument(
            "- a\n  wrapped\n  - b\n    1. c\n- [x] d\n- [ ] e\n\n  more of e\n\nout\n\n3) f")
        #expect(
            read.blocks == [
                DocumentBlock(.item(.bullet, "a wrapped"), depth: 1), DocumentBlock(.item(.bullet, "b"), depth: 2),
                DocumentBlock(.item(.number(1), "c"), depth: 3), DocumentBlock(.item(.task(done: true), "d"), depth: 1),
                DocumentBlock(.item(.task(done: false), "e"), depth: 1), DocumentBlock(.paragraph("more of e"), depth: 1),
                DocumentBlock(.paragraph("out")), DocumentBlock(.item(.number(3), "f"), depth: 1),
            ])
    }

    @Test func codeKeepsItsBytes() {
        #expect(
            kinds("```swift\nlet a = \"<b>\" # no\n\n  [x]: y\n```\nafter")
                == [.code(language: "swift", source: "let a = \"<b>\" # no\n\n  [x]: y"), .paragraph("after")])
        #expect(kinds("````md\n```\ninner\n```\n````") == [.code(language: "md", source: "```\ninner\n```")])
        #expect(kinds("text\n\n    indented\n      more\n\nend")
            == [.paragraph("text"), .code(language: nil, source: "indented\n  more"), .paragraph("end")])
        #expect(kinds("```\nnever closed") == [.code(language: nil, source: "never closed")])
        let nested = MarkdownDocument("1. do\n\n   ```sh\n   ls\n   ```\n2. done").blocks
        #expect(nested[1] == DocumentBlock(.code(language: "sh", source: "ls"), depth: 1))
        #expect(nested[2] == DocumentBlock(.item(.number(2), "done"), depth: 1))
    }

    @Test func quotesCalloutsAndFolds() {
        #expect(kinds("> a\n> b\nlazy\n\n> [!WARNING]\n> careful")
            == [.quote(nil, [DocumentBlock(.paragraph("a b lazy"))]), .quote(.warning, [DocumentBlock(.paragraph("careful"))])])
        #expect(kinds("<details><summary>More <b>here</b></summary>\n\ninside\n\n</details>\nafter")
            == [.fold(summary: "More **here**", [DocumentBlock(.paragraph("inside"))]), .paragraph("after")])
    }

    @Test func tablesRulesAndFootnotes() {
        let read = kinds("| a | b |\n|---|---|\n| 1 | 2 |\n\n***\n\nsaid[^1]\n\n[^1]: proof")
        guard case .table(let table) = read[0] else { return #expect(Bool(false)) }
        #expect(table.rows == [["1", "2"]])
        #expect(read[1] == .rule)
        #expect(read[2] == .paragraph("said[\\[1\\]](#fn-1)"))
        #expect(read[3] == .footnote(label: "1", text: "proof"))
    }

    @Test func linksAreLedWhereTheDocumentSays() {
        #expect(kinds("[a][x] and [x] and [no]\n\n[x]: https://a.b \"t\"")
            == [.paragraph("[a](https://a.b) and [x](https://a.b) and [no]")])
        #expect(kinds("see https://a.b/c_(d). `https://x.y`")
            == [.paragraph("see [https://a.b/c_(d)](https://a.b/c_(d)). `https://x.y`")])
    }

    @Test func picturesStandAloneAndBadgesStayWords() {
        #expect(kinds("<p align=\"center\">\n  <img src=\"a b.png\" alt=\"Shot\" width=\"80%\">\n</p>")
            == [.image(DocumentImage(source: "a b.png", alt: "Shot"))])
        #expect(kinds("[![CI](https://img.shields.io/x)](https://ci) ![v](https://img.shields.io/y)")
            == [.paragraph("[CI](https://ci) · v")])
        #expect(kinds("[![Shot](a.png)](https://x.y)")
            == [.image(DocumentImage(source: "a.png", alt: "Shot", link: "https://x.y"))])
    }

    @Test func frontMatterIsFactsAndARuleIsNot() {
        let read = MarkdownDocument("---\ntitle: \"The Plan\"\ntags:\n  - a\n  - b\n---\n# Head")
        #expect(read.facts == [DocumentFact(name: "title", value: "The Plan"), DocumentFact(name: "tags", value: "a, b")])
        #expect(read.title == "The Plan")
        #expect(read.passages().count == 2)
        #expect(MarkdownDocument("---\ntitle: A\ntags: [x, \"y\"]\n---\n# A").passages().first?.plain == "tags x, y")
        #expect(MarkdownDocument("---\nsome words here\n---\nx").facts.isEmpty)
    }

    @Test func unknownTagsAndCommentsAreHandled() {
        #expect(kinds("an Array<Int> of `<b>`<!-- gone\nstill gone --> here") == [.paragraph("an Array<Int> of `<b>` here")])
        #expect(DocumentText.plain("**bold** _it_ snake_case `a*b` [l](x) ![i](y) \\*") == "bold it snake_case a*b l i *")
    }

    @Test func rowsKeepTheirNamesWhenOtherRowsChange() {
        let before = MarkdownDocument("# A\none\n\n# B\ntwo\n\n---\n\n---").passages()
        let after = MarkdownDocument("# A\none, changed\n\n# B\ntwo\n\n---\n\n---").passages()
        #expect(before.count == 4)
        #expect(Set(before.map(\.id)).count == 4)
        #expect(before[0].id != after[0].id)
        #expect(before.dropFirst().map(\.id) == after.dropFirst().map(\.id))
        #expect(before.compactMap(\.anchor) == ["a", "b"])
    }

    @Test func aFoldShowsItsInsideOnlyOnceOpen() {
        let read = MarkdownDocument("<details>\n<summary>More</summary>\n\n## Deep\nwords\n\n</details>")
        #expect(read.passages().count == 1)
        let opened = read.folds(around: "deep")
        #expect(opened.count == 1)
        #expect(read.passages(opened: opened).map(\.inset) == [0, 1])
    }

    @Test func nothingInAFileMakesItFail() {
        let pieces = ["- ", "> ", "```", "|", "---", "[", "](", "<details>", "</details>", "<", "\n", "    ", "x", "#", "!", "`", "1. ", "[^", "]:", "<!--", "\\", "é", "\t"]
        var seed: UInt64 = 7
        for _ in 0..<1500 {
            var text = ""
            for _ in 0..<40 {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                text += pieces[Int((seed >> 33) % UInt64(pieces.count))]
            }
            let read = MarkdownDocument(text)
            #expect(Set(read.passages().map(\.id)).count == read.passages().count)
        }
        _ = MarkdownDocument(String(repeating: ">", count: 400) + " deep")
    }

    @Test func aLongFileIsReadQuickly() {
        let section = "## Part\n\nSome **words** with a [link](a.md) and `code`.\n\n- one\n- two\n\n```swift\nlet a = 1\n```\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n"
        let text = String(repeating: section, count: 1000)
        let clock = ContinuousClock()
        let took = clock.measure { _ = MarkdownDocument(text).passages() }
        #expect(took < .seconds(3))
    }

    @Test func aGlanceSaysWhatItIs() {
        let glance = DocumentGlance.of("# Plan\n\nWe **do** it.\n", path: "/a/plan.md")
        #expect(glance.title == "Plan")
        #expect(glance.excerpt == "We do it.")
        #expect(glance.minutes == 1)
        let page = DocumentGlance.of(
            "<html><head><title>Q&amp;A\n board</title><meta name=\"description\" content=\"All of it\"></head><p>x</p>",
            path: "/a/b.html")
        #expect(page.title == "Q&A board")
        #expect(page.excerpt == "All of it")
        #expect(PageHead("<meta name=viewport content=x>").hasViewport)
    }
}

@Suite struct DocumentLinkTests {
    @Test func linksAreToldFromTheDocumentsOwnPlace() {
        let here = "/a/docs/plan.md"
        #expect(DocumentLink.of("#top%20part", in: here) == .anchor("top part"))
        #expect(DocumentLink.of("../README.md#x", in: here) == .document(path: "/a/README.md", anchor: "x"))
        #expect(DocumentLink.of("./img/a%20b.png", in: here) == .file(path: "/a/docs/img/a b.png"))
        #expect(DocumentLink.of("https://a.b", in: here) == .web(URL(string: "https://a.b")!))
        #expect(DocumentLink.of("x.html", in: "~/w/y.md") == .document(path: "~/w/x.html", anchor: nil))
        #expect(DocumentLink.of("../../../../etc/x", in: here) == .file(path: "/etc/x"))
    }

    @Test func aPageGetsWhatItIsMadeOfAndNothingElse() {
        let reach = PageReach(page: "/Users/m/app/site/index.html", project: "/Users/m/app")
        func paths(_ path: String) -> [String] { PageReach.address(path).map(reach.paths) ?? [] }
        #expect(paths("/Users/m/app/site/index.html") == ["/Users/m/app/site/index.html"])
        #expect(paths("/Users/m/app/site/css/a.css") == ["/Users/m/app/site/css/a.css"])
        #expect(paths("/assets/a.js") == ["/Users/m/app/site/assets/a.js"])
        #expect(paths("/Users/m/app/art/a.png") == ["/Users/m/app/art/a.png"])
        #expect(paths("/Users/m/app/site/data.json") == ["/Users/m/app/site/data.json"])
        for asked in ["/Users/m/app/secrets.json", "/Users/m/app/site/../../other/a.json", "/../../../etc/hosts.txt"] {
            #expect(paths(asked).allSatisfy { $0.hasPrefix("/Users/m/app/site/") }, "\(asked)")
        }
        #expect(paths("/Users/m/app/site/.env").isEmpty)
        #expect(paths("/Users/m/app/site/.git/a.js").isEmpty)
        #expect(paths("/Users/m/.ssh/id_rsa").isEmpty)
        let climbing = URL(string: "tailscode-page://page/Users/m/app/site/%2e%2e/%2e%2e/x.json")!
        #expect(reach.paths(for: climbing).allSatisfy { $0.hasPrefix("/Users/m/app/site/") })
    }

    @Test func aPageInAHomeOrAScratchFolderReachesOnlyItsNeighbours() {
        for folder in ["/Users/m", "/home/m", "/tmp", "/private/tmp", "~", "/Users/m/Desktop", "~/Downloads"] {
            let reach = PageReach(page: folder + "/a.html", project: folder)
            func paths(_ path: String) -> [String] { PageReach.address(path).map(reach.paths) ?? [] }
            #expect(paths(folder + "/a.css") == [folder + "/a.css"], "\(folder)")
            #expect(paths(folder + "/Work/plan.json").isEmpty, "\(folder)")
            #expect(paths(folder + "/Work/face.png").isEmpty, "\(folder)")
            #expect(paths("/Work/face.png").isEmpty, "\(folder)")
        }
    }
}
