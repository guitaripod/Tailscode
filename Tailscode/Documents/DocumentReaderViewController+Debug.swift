#if DEBUG
    import AgentTestSupport
    import CodingAgentKit
    import MidgarCore
    import TailscodeCore
    import UIKit

    extension DocumentReaderViewController {
        /// `TAILSCODE_DOCUMENT=<path>` opens a file of the Mac a simulator runs on, with the files beside it, and
        /// `TAILSCODE_DOCUMENT_STEPS` drives it, steps parted by commas: `go:ANCHOR`, `down:POINTS`, `find:WORDS`, `next`,
        /// `fold`, `source`, `wide`, `write:TEXT` (the file grows by it while it is read).
        /// `TAILSCODE_DOCUMENT_ON=<host>` reads the file from that saved server instead.
        static func openForDebug(in window: UIWindow) {
            let environment = ProcessInfo.processInfo.environment
            guard let path = environment["TAILSCODE_DOCUMENT"] else { return }
            let steps = environment["TAILSCODE_DOCUMENT_STEPS"]?.split(separator: ",").map(String.init) ?? []
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(environment["TAILSCODE_DOCUMENT_ON"] == nil ? 1 : 4))
                guard let root = window.rootViewController else { return }
                let server = environment["TAILSCODE_DOCUMENT_ON"].flatMap(debugServer)
                let reader = DocumentReaderViewController(
                    DocumentPlace(
                        path: path, profileID: server?.id ?? "debug", backend: server?.backend ?? DebugFiles(beside: path).backend,
                        project: environment["TAILSCODE_DOCUMENT_PROJECT"]))
                reader.onQuote = { MidgarLog.info("Quoted: \($0)", category: .ui) }
                present(reader, from: root)
                try? await Task.sleep(for: .seconds(2))
                for step in steps {
                    reader.drive(step)
                    try? await Task.sleep(for: .milliseconds(900))
                }
            }
        }

        private static func debugServer(_ host: String) -> (id: String, backend: any CodingAgentBackend)? {
            ConnectionController.shared.profiles.lazy.filter { "\($0.baseURL)".contains(host) }
                .compactMap { profile in MachineDesk.shared.backend(for: profile).map { (profile.id, $0) } }.first
        }

        private func drive(_ step: String) {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            markdownForDebug?.drive(parts[0], parts.count > 1 ? parts[1] : "")
            switch parts[0] {
            case "source": sourceForDebug()
            case "wide": wideForDebug()
            case "write": writeForDebug(parts.last ?? "")
            case "down": pageForDebug?.web.scrollView.contentOffset.y += Double(parts.last ?? "").map { CGFloat($0) } ?? 0
            default: break
            }
        }
    }

    extension MarkdownReaderView {
        fileprivate func drive(_ verb: String, _ word: String) {
            switch verb {
            case "go": go(to: word)
            case "down":
                let lowest = scrollView.contentSize.height + scrollView.adjustedContentInset.bottom - scrollView.bounds.height
                scrollView.contentOffset.y = min(scrollView.contentOffset.y + (Double(word).map { CGFloat($0) } ?? 0), lowest)
            case "find": MidgarLog.info("Found \(search(word, options: .caseInsensitive, wholeWords: false))", category: .ui)
            case "next": step(1)
            case "fold": openFoldsForDebug()
            default: break
            }
        }
    }

    /// The files of a folder, as a machine would hand them out.
    private struct DebugFiles {
        let backend: MockBackend

        init(beside path: String) {
            let folder = URL(fileURLWithPath: path).deletingLastPathComponent()
            var files: [String: Data] = [:]
            var total = 0
            let found = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
            while let file = found?.nextObject() as? URL, files.count < 300, total < 40 << 20 {
                guard let data = try? Data(contentsOf: file) else { continue }
                files[folder.path + file.path.dropFirst(folder.resolvingSymlinksInPath().path.count)] = data
                files[file.path] = data
                total += data.count
            }
            files[path] = FileManager.default.contents(atPath: path)
            backend = MockBackend(serverFiles: files)
        }
    }
#endif
