import CodingAgentKit
import Foundation
import TailscodeCore

/// Reads a project's folders for the `@` list with the listing route the server already has, as
/// the phone's finder does: the folder the person has typed their way into first, then outward
/// from the root a few folders at a time while the list is on screen, and no further once it is
/// not. Every change lands on the GTK thread.
final class FileMentionFinder: @unchecked Sendable {
    private(set) var shelf: MentionShelf
    private let backend: any FileBrowsingBackend
    private var asked: Set<String> = []
    private var waiting: [String] = []
    private var flying = 0
    private var walkedAt: Date = .distantPast
    private var announcing = false
    var onChange: (() -> Void)?

    /// How long a walk stands before the next look at the list reads the folders again: an agent
    /// that has been working has been making files.
    private static let fresh: TimeInterval = 45

    /// Whether the list is being looked at. The walk only goes on while it is.
    var watching = false {
        didSet {
            guard watching, !oldValue else { return }
            if Date().timeIntervalSince(walkedAt) > Self.fresh || shelf.listedFolders == 0 { rewalk() }
            pump()
        }
    }

    init(root: String, backend: any FileBrowsingBackend) {
        shelf = MentionShelf(root: root)
        self.backend = backend
    }

    var root: String { shelf.root }

    /// Whether a folder is being read right now.
    var isLooking: Bool { flying > 0 }

    /// Reads one folder ahead of the walk: the one the person has typed their way into.
    func want(_ folder: String) {
        guard !shelf.isListed(folder), asked.insert(folder).inserted else { return }
        waiting.insert(folder, at: 0)
        pump()
    }

    /// Tells the list once for everything that has landed by the time the GTK thread is next free,
    /// rather than once for each folder: a walk can bring several back together.
    private func announce() {
        guard !announcing else { return }
        announcing = true
        Gtk.onMain { [weak self] in
            guard let self else { return }
            self.announcing = false
            self.onChange?()
        }
    }

    private func rewalk() {
        walkedAt = Date()
        shelf.forgive()
        let known = shelf.folderPaths
        asked = Set(known)
        waiting = known
    }

    private func pump() {
        while flying < MentionCrawl.abreast {
            if waiting.isEmpty, watching {
                waiting = shelf.frontier(excluding: asked, limit: MentionCrawl.abreast - flying)
                asked.formUnion(waiting)
            }
            guard !waiting.isEmpty else { return }
            read(waiting.removeFirst())
        }
    }

    private func read(_ folder: String) {
        flying += 1
        let path = shelf.absolute(folder)
        let backend = backend
        Task { [weak self] in
            let nodes = try? await backend.listFiles(path: path)
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.flying -= 1
                if let nodes {
                    self.shelf.shelve(nodes.map { (name: $0.name, isDirectory: $0.isDirectory) }, in: folder)
                } else {
                    self.shelf.fail(folder)
                }
                self.announce()
                self.pump()
            }
        }
    }
}
