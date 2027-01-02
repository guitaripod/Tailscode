#if DEBUG
    import CodingAgentKit
    import TailscodeCore
    import UIKit

    /// Pictures an agent made, put into a demo transcript so a strip can be photographed with no
    /// server holding any. `TAILSCODE_STAGE_PICTURES=<count>` appends one strip of that many
    /// generated pictures — landscape, portrait, square and wide in turn — and stores their pixels
    /// where the transcript looks for them, so nothing asks a backend for bytes.
    @MainActor
    enum ChatPictureStaging {
        static var count: Int {
            Int(ProcessInfo.processInfo.environment["TAILSCODE_STAGE_PICTURES"] ?? "") ?? 0
        }

        /// `TAILSCODE_STAGE_LINKS=<count>` appends a rail of that many addresses, so the rail that
        /// folds and unfolds can be photographed in a demo whose prose mentions only one.
        static func linkRail() -> ChatRow? {
            let count = Int(ProcessInfo.processInfo.environment["TAILSCODE_STAGE_LINKS"] ?? "") ?? 0
            guard count > 0 else { return nil }
            let hosts = ["github.com/swiftlang/swift", "docs.github.com/en/actions", "datatracker.ietf.org/doc/rfc6298", "www.rfc-editor.org/rfc/rfc8085"]
            let addresses = (0..<count).map { "https://" + hosts[$0 % hosts.count] + ($0 >= hosts.count ? "/\($0)" : "") }
            return ChatRow(
                id: "staged:rail", messageID: "staged", role: .assistant,
                content: .linkRail(LinkRailRun(addresses: addresses)))
        }

        /// `TAILSCODE_STAGE_VIDEOS=<folder>` appends one strip of the folder's clips, which the demo
        /// world plays from this device's own disk. A folder with one clip or song stands it as its own tile.
        static func videos() -> ChatRow? {
            guard let folder = ProcessInfo.processInfo.environment["TAILSCODE_STAGE_VIDEOS"] else { return nil }
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
                .filter { $0.hasSuffix(".mp4") || $0.hasSuffix(".m4a") }.sorted()
            if names.count == 1, let name = names.first {
                let file = ServerFile.reference(path: folder + "/" + name, mime: nil, revision: nil)
                return ChatRow(id: "staged:video", messageID: "staged", role: .assistant, content: .file(file))
            }
            guard names.count >= VideoStrip.fewest else { return nil }
            return ChatRow(
                id: "staged:videos", messageID: "staged", role: .assistant,
                content: .videos(names.map { ServerFile.reference(path: folder + "/" + $0, mime: "video/mp4", revision: nil) }))
        }

        private static var plan: (folder: String, isOpen: Bool)? {
            guard let plan = ProcessInfo.processInfo.environment["TAILSCODE_STAGE_WORK"] else { return nil }
            let isOpen = plan.hasPrefix("open:")
            return (isOpen ? String(plan.dropFirst(5)) : plan, isOpen)
        }

        /// What Apple Intelligence made of the staged turn, where its folder holds that: the story's page then has it
        /// written by a stand-in (`PictureStoryStage`), since a simulator has a model only where its Mac has one.
        static var told: PictureWorkScript.Told? {
            plan.flatMap { PictureWorkScript.read(in: $0.folder)?.told }
        }

        /// `TAILSCODE_STAGE_WORK=[open:]<folder>` appends a turn that drew the folder's pictures over and
        /// over (`PictureWorkDemo`), their pixels handed to the store, so the line under a strip, the feed
        /// and the versions are seen with no server behind them.
        private static let work: [ChatMessage] = {
            guard let (folder, isOpen) = plan else { return [] }
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".png") }
            let made = PictureWorkDemo.conversation(names: names, in: folder, isOpen: isOpen)
            for staged in made.staged {
                guard let data = FileManager.default.contents(atPath: staged.source), let image = UIImage(data: data)
                else { continue }
                AttachmentImageStore.shared.store(image, for: staged.file, data: data)
                Task { await AttachmentImageStore.shared.thumbnail(for: staged.file, data: data, box: .small) }
            }
            return made.messages
        }()

        static func staged(_ state: ConversationState) -> ConversationState {
            guard !work.isEmpty else { return state }
            var staged = state
            staged.messages += work
            staged.pendingPermissions = []
            staged.pendingQuestions = []
            staged.status =
                plan?.isOpen == true ? .running : .idle
            return staged
        }

        static func row() -> ChatRow? {
            let wanted = count
            guard wanted > 0 else { return nil }
            let files = (0..<wanted).map { index in
                FileReference(
                    path: "/staged/shot-\(index + 1).png", mime: "image/png",
                    url: "staged://picture/\(index)", filename: "shot-\(index + 1).png")
            }
            for (index, file) in files.enumerated() {
                let drawn = picture(index)
                AttachmentImageStore.shared.store(drawn, for: file, data: drawn.pngData())
            }
            return ChatRow(
                id: "staged:pictures", messageID: "staged", role: .assistant,
                content: .pictures(files))
        }

        /// `TAILSCODE_OPEN_PICTURE=<tile>[:<page>[:<seconds>]]` presses a tile of the staged strip
        /// four seconds after the chat opens, as a hand would, then turns to a page if one is
        /// named and closes after the seconds given, so the viewer's way out of a tile and its way
        /// home can be filmed with nothing touching the screen. `feed` presses the line under the last
        /// strip instead, `feed:<picture>` opens one out of it, and `versions[:<tile>]` opens a tile of
        /// the last strip and keeps to its versions.
        static func drive(_ chat: ChatViewController) {
            guard let plan = ProcessInfo.processInfo.environment["TAILSCODE_OPEN_PICTURE"] else {
                return
            }
            let fields = plan.split(separator: ":").map(String.init)
            if let way = fields.first, way == "feed" || way == "versions" {
                return walk(chat, by: way, at: fields.count > 1 ? Int(fields[1]) : nil)
            }
            let tile = fields.first.flatMap(Int.init) ?? 0
            let page = fields.count > 1 ? Int(fields[1]) : nil
            let close = fields.count > 2 ? Double(fields[2]) : nil
            Task { [weak chat] in
                try? await Task.sleep(for: .seconds(4))
                guard let chat,
                    let strip = chat.collectionView.visibleCells
                        .compactMap({ $0 as? PictureGalleryCell }).first
                else { return }
                chat.pictureGalleryCell(strip, didTapPictureAt: tile)
                guard let close else { return }
                try? await Task.sleep(for: .seconds(1.5))
                let viewer = chat.presentedViewController as? ImageViewerViewController
                if let page { viewer?.stagedTurn(to: page) }
                try? await Task.sleep(for: .seconds(close))
                viewer?.stagedClose()
            }
        }

        /// Presses the way named, four seconds after the chat opens.
        private static func walk(_ chat: ChatViewController, by way: String, at picture: Int?) {
            Task { [weak chat] in
                try? await Task.sleep(for: .seconds(4))
                guard let chat else { return }
                if way == "feed" {
                    guard let line = chat.rowsByID.values.compactMap({ row -> PictureFeedLine? in
                        guard case .pictureFeed(let line) = row.content else { return nil }
                        return line
                    }).first else { return }
                    chat.openPictureFeed(line.turn)
                    guard let picture else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    chat.pictureFeed?.stagedOpen(picture)
                } else {
                    guard let strip = chat.collectionView.visibleCells
                        .compactMap({ $0 as? PictureGalleryCell }).last
                    else { return }
                    chat.pictureGalleryCell(strip, didTapPictureAt: picture ?? 0)
                    try? await Task.sleep(for: .seconds(1.5))
                    (chat.presentedViewController as? ImageViewerViewController)?.stagedVersions()
                }
            }
        }

        private static func picture(_ index: Int) -> UIImage {
            let sizes = [CGSize(width: 1600, height: 1000), CGSize(width: 900, height: 1400),
                CGSize(width: 1200, height: 1200), CGSize(width: 2000, height: 700)]
            let hues: [CGFloat] = [0.58, 0.08, 0.33, 0.78]
            let size = sizes[index % sizes.count]
            let hue = hues[index % hues.count]
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                let colors = [
                    UIColor(hue: hue, saturation: 0.55, brightness: 0.95, alpha: 1).cgColor,
                    UIColor(hue: hue, saturation: 0.8, brightness: 0.45, alpha: 1).cgColor,
                ]
                let gradient = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                    locations: [0, 1])!
                context.cgContext.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
                let label = "\(index + 1)" as NSString
                label.draw(
                    at: CGPoint(x: size.width * 0.08, y: size.height * 0.06),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: size.height * 0.4, weight: .heavy),
                        .foregroundColor: UIColor.white.withAlphaComponent(0.85),
                    ])
            }
        }
    }
#endif
