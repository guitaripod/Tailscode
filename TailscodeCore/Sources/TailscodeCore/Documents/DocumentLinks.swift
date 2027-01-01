import Foundation

/// Where a link inside a document leads, told from the document's own place on its machine.
public enum DocumentLink: Sendable, Equatable {
    case anchor(String)
    case document(path: String, anchor: String?)
    case file(path: String)
    case web(URL)

    public static func of(_ target: String, in path: String) -> DocumentLink? {
        let target = target.trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty else { return nil }
        if target.hasPrefix("#") { return .anchor(read(target.dropFirst())) }
        if let colon = target.firstIndex(of: ":"), target[..<colon].allSatisfy({ $0.isLetter || "+-.".contains($0) }),
            !target.hasPrefix("file://")
        {
            return URL(string: target).map(DocumentLink.web)
        }
        if target.hasPrefix("//") { return URL(string: "https:" + target).map(DocumentLink.web) }
        var bare = target.hasPrefix("file://") ? target.dropFirst("file://".count) : target[...]
        var anchor: String?
        if let hash = bare.firstIndex(of: "#") {
            anchor = read(bare[bare.index(after: hash)...])
            bare = bare[..<hash]
        }
        if let query = bare.firstIndex(of: "?") { bare = bare[..<query] }
        let named = read(bare)
        guard !named.isEmpty else { return anchor.map(DocumentLink.anchor) }
        let file = resolved(named, from: path)
        return DocumentKind.of(path: file) == nil ? .file(path: file) : .document(path: file, anchor: anchor)
    }

    private static func read(_ text: Substring) -> String { text.removingPercentEncoding ?? String(text) }

    /// A name beside the document as a path on its machine.
    static func resolved(_ name: String, from path: String) -> String {
        if name.hasPrefix("~/") { return tidied(name) }
        return tidied(name.hasPrefix("/") ? name : folder(of: path) + "/" + name)
    }

    static func folder(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "." }
        return slash == path.startIndex ? "" : String(path[..<slash])
    }

    static func tidied(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) where part != "." {
            if part == "..", let last = parts.last, last != "..", last != "~" {
                parts.removeLast()
            } else if part != ".." || !path.hasPrefix("/") {
                parts.append(part)
            }
        }
        return (path.hasPrefix("/") ? "/" : "") + parts.joined(separator: "/")
    }
}

/// Which files a web page opened in the app may have. A page is a program somebody else may have
/// written, on a server that will hand out any file its person can read, so it gets what a page is
/// made of and nothing else: styles, scripts, fonts, pictures and media from its own folder or the
/// chat's project, data and other pages from its own folder alone, and never a name that hides itself.
public struct PageReach: Sendable, Equatable {
    public let page: String
    public let project: String?

    public static let scheme = "tailscode-page"
    public static let host = "page"

    public init(page: String, project: String?) {
        self.page = page
        self.project = project.flatMap { Self.isWide($0) ? nil : DocumentLink.tidied($0) }
    }

    /// The address a file on the machine has inside the page.
    public static func address(_ path: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = host
        parts.path = path.hasPrefix("/") ? path : "/" + path
        return parts.url
    }

    public var address: URL? { Self.address(page) }

    /// The paths to ask the machine for when the page wants an address, the likeliest first, or none
    /// when it may not have it. One that starts at the site's root is looked for in the page's folder,
    /// which is where a built site keeps it.
    public func paths(for url: URL) -> [String] {
        guard url.scheme == Self.scheme, url.host == Self.host,
            let asked = URLComponents(url: url, resolvingAgainstBaseURL: false)?.path, asked.count > 1
        else { return [] }
        let path = DocumentLink.tidied(asked.hasPrefix("/~/") ? String(asked.dropFirst()) : asked)
        if path == page { return [path] }
        let folder = DocumentLink.folder(of: page)
        if allows(path) { return [path] }
        let inside = DocumentLink.tidied(folder + "/" + asked)
        return allows(inside) ? [inside] : []
    }

    private func allows(_ path: String) -> Bool {
        let folder = DocumentLink.folder(of: page)
        let kind = Self.kind(of: path)
        guard kind != .refused else { return false }
        if let rest = Self.rest(of: path, under: folder), !Self.hides(rest) {
            return !Self.isWide(folder) || !rest.contains("/")
        }
        guard kind == .part, let project, let rest = Self.rest(of: path, under: project) else { return false }
        return !Self.hides(rest)
    }

    private enum Kind { case part, content, refused }

    private static func kind(of path: String) -> Kind {
        guard let dot = path.lastIndex(of: ".") else { return .refused }
        let ext = path[path.index(after: dot)...].lowercased()
        if parts.contains(ext) { return .part }
        return contents.contains(ext) ? .content : .refused
    }

    private static let parts: Set<String> = [
        "css", "js", "mjs", "map", "wasm", "woff", "woff2", "ttf", "otf", "eot", "svg", "png", "jpg", "jpeg", "gif",
        "webp", "avif", "heic", "ico", "bmp", "mp4", "m4v", "mov", "webm", "mp3", "m4a", "wav", "ogg", "aac", "flac",
        "vtt", "glb", "gltf", "webmanifest",
    ]
    private static let contents: Set<String> = ["html", "htm", "xhtml", "json", "csv", "tsv", "txt", "xml", "md", "geojson"]

    private static func rest(of path: String, under folder: String) -> String? {
        path.hasPrefix(folder + "/") ? String(path.dropFirst(folder.count + 1)) : nil
    }

    private static func hides(_ rest: String) -> Bool { rest.split(separator: "/").contains { $0.hasPrefix(".") } }

    /// A folder that holds far more than one page: a home, a disk's root, the shared scratch folder.
    private static func isWide(_ folder: String) -> Bool {
        let parts = folder.split(separator: "/")
        guard let first = parts.first, parts.count > 1 else { return true }
        if parts.count == 2 { return ["Users", "home", "private", "var"].contains(first) || first == "~" && isHomeShelf(parts[1]) }
        return parts.count == 3 && (["Users", "home"].contains(first) && isHomeShelf(parts[2]) || parts == ["private", "var", "tmp"])
    }

    private static func isHomeShelf(_ name: Substring) -> Bool { ["Desktop", "Documents", "Downloads"].contains(name) }

    public static func mime(of path: String) -> String {
        let ext = path.lastIndex(of: ".").map { path[path.index(after: $0)...].lowercased() } ?? ""
        if let known = types[ext] { return known }
        return MediaKind.of(path: path)?.mime ?? "application/octet-stream"
    }

    private static let types = [
        "html": "text/html", "htm": "text/html", "xhtml": "application/xhtml+xml", "css": "text/css",
        "js": "text/javascript", "mjs": "text/javascript", "json": "application/json", "map": "application/json",
        "geojson": "application/json", "wasm": "application/wasm", "woff": "font/woff", "woff2": "font/woff2",
        "ttf": "font/ttf", "otf": "font/otf", "svg": "image/svg+xml", "ico": "image/x-icon", "csv": "text/csv",
        "tsv": "text/tab-separated-values", "txt": "text/plain", "md": "text/markdown", "xml": "application/xml",
        "vtt": "text/vtt", "webmanifest": "application/manifest+json",
    ]
}
