import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit
import WebKit

/// An HTML file drawn as the page it is, with its styles, scripts and pictures fetched from the machine
/// it lies on (`PageReach` says which). It keeps nothing: no cookies, no storage, no history.
@MainActor
final class PageReaderView: UIView {
    /// A link out of the page: to the web, or to another document on the machine.
    var onWeb: ((URL) -> Void)?
    var onDocument: ((String) -> Void)?
    var onAlert: ((String, _ asks: Bool, _ answer: @escaping (Bool) -> Void) -> Void)?

    let web: WKWebView
    private let place: DocumentPlace
    private let reach: PageReach
    private let files: PageFiles
    private var isWide = false
    private var wantsScroll: CGPoint?

    /// The width a desk's window would give the page.
    private static let deskWidth = 1280

    init(_ place: DocumentPlace) {
        self.place = place
        reach = PageReach(page: place.path, project: place.project)
        files = PageFiles(place: place, reach: reach)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(files, forURLScheme: PageReach.scheme)
        configuration.allowsInlineMediaPlayback = true
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.viewport(width: nil), injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        web = WKWebView(frame: .zero, configuration: configuration)
        super.init(frame: .zero)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isFindInteractionEnabled = true
        web.allowsLinkPreview = false
        web.frame = bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        #if DEBUG
            web.isInspectable = true
        #endif
        addSubview(web)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Draws the page from its text. A newer text of the same page keeps how far down the eye is.
    func show(_ text: String) {
        if files.text != nil { wantsScroll = web.scrollView.contentOffset }
        files.text = text
        guard let address = reach.address else { return }
        web.load(URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    func setWide(_ wide: Bool) {
        isWide = wide
        web.evaluateJavaScript(Self.viewport(width: wide ? Self.deskWidth : nil))
    }

    func startFinding() { web.findInteraction?.presentFindNavigator(showingReplace: false) }

    func pdf() async -> Data? { try? await web.pdf() }

    /// Says how wide the page is drawn: as wide as a desk's window, as wide as the page itself asks
    /// for, or, for one that never thought of a phone, as wide as this one.
    private static func viewport(width: Int?) -> String {
        """
        (() => {
          let tag = document.querySelector('meta[name=viewport]');
          if (!tag) {
            tag = document.createElement('meta');
            tag.name = 'viewport';
            tag.dataset.own = 'width=device-width, initial-scale=1';
            (document.head || document.documentElement).appendChild(tag);
          }
          if (tag.dataset.own === undefined) tag.dataset.own = tag.content;
          tag.content = \(width.map { "'width=\($0)'" } ?? "tag.dataset.own");
        })();
        """
    }
}

extension PageReaderView: WKNavigationDelegate, WKUIDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        decisionHandler(policy(for: action))
    }

    /// The page stays the page: whatever would take its whole place goes to where that kind of thing
    /// is opened, and only for a press, never because a script says so.
    private func policy(for action: WKNavigationAction) -> WKNavigationActionPolicy {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return .cancel }
        let isMain = action.targetFrame?.isMainFrame ?? true
        guard isMain else { return ["http", "https", "about", "data", "blob", PageReach.scheme].contains(scheme) ? .allow : .cancel }
        let isPressed = action.navigationType == .linkActivated
        if scheme == PageReach.scheme {
            guard let path = reach.paths(for: url).first else { return .cancel }
            if path == place.path { return action.targetFrame == nil ? .cancel : .allow }
            if isPressed { onDocument?(path + (url.fragment.map { "#" + $0 } ?? "")) }
            return .cancel
        }
        if scheme == "about" { return .allow }
        if isPressed, !["javascript", "data", "blob", "file"].contains(scheme) { onWeb?(url) }
        return .cancel
    }

    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if action.navigationType != .linkActivated, let url = action.request.url, ["http", "https"].contains(url.scheme) {
            onWeb?(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if isWide { setWide(true) }
        guard let spot = wantsScroll else { return }
        wantsScroll = nil
        let lowest = max(0, webView.scrollView.contentSize.height - webView.bounds.height)
        webView.scrollView.setContentOffset(
            CGPoint(x: spot.x, y: min(spot.y, max(lowest, -webView.scrollView.adjustedContentInset.top))), animated: false)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        MidgarLog.error("page reader: the page's process ended", category: .chat)
        webView.reload()
    }

    func webView(
        _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor () -> Void
    ) {
        guard let onAlert else { return completionHandler() }
        onAlert(message, false) { _ in completionHandler() }
    }

    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (Bool) -> Void
    ) {
        guard let onAlert else { return completionHandler(false) }
        onAlert(message, true, completionHandler)
    }

    func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.deny)
    }
}

/// Answers a page's requests for its own files, from the machine they lie on.
@MainActor
private final class PageFiles: NSObject, WKURLSchemeHandler {
    var text: String?
    private let place: DocumentPlace
    private let reach: PageReach
    private var running: [ObjectIdentifier: Task<Void, Never>] = [:]
    /// A film asks for its file a piece at a time, so a file is held while the page is open.
    private let held = NSCache<NSString, NSData>()

    init(place: DocumentPlace, reach: PageReach) {
        self.place = place
        self.reach = reach
        held.totalCostLimit = 64 << 20
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        running[id] = Task { [weak self] in
            guard let self else { return }
            let answer = await self.answer(task.request)
            guard !Task.isCancelled, self.running.removeValue(forKey: id) != nil else { return }
            guard let url = task.request.url,
                let response = HTTPURLResponse(
                    url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers)
            else { return task.didFailWithError(URLError(.badURL)) }
            task.didReceive(response)
            task.didReceive(answer.body)
            task.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
        running.removeValue(forKey: ObjectIdentifier(task))?.cancel()
    }

    private struct Answer {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()
    }

    private func answer(_ request: URLRequest) async -> Answer {
        guard let url = request.url, let path = reach.paths(for: url).first, let body = await bytes(path) else {
            return Answer(status: 404, headers: ["Content-Type": "text/plain", "Content-Length": "0"])
        }
        let mime = PageReach.mime(of: path)
        let isText = mime.hasPrefix("text/") || mime == "application/json"
        var answer = Answer(
            headers: [
                "Content-Type": isText ? mime + "; charset=utf-8" : mime, "Cache-Control": "no-store", "Accept-Ranges": "bytes",
            ], body: body)
        if let range = Self.range(request.value(forHTTPHeaderField: "Range"), of: body.count) {
            answer.status = 206
            answer.headers["Content-Range"] = "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(body.count)"
            answer.body = body.subdata(in: range)
        }
        answer.headers["Content-Length"] = String(answer.body.count)
        return answer
    }

    private func bytes(_ path: String) async -> Data? {
        if path == place.path, let text { return Data(text.utf8) }
        if let data = held.object(forKey: path as NSString) { return data as Data }
        guard let data = try? await place.bytes(path) else { return nil }
        if MediaKind.of(path: path)?.kind.isPlayed == true { held.setObject(data as NSData, forKey: path as NSString, cost: data.count) }
        return data
    }

    private static func range(_ header: String?, of size: Int) -> Range<Int>? {
        guard let header, header.hasPrefix("bytes="), size > 0 else { return nil }
        let ends = header.dropFirst(6).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard ends.count == 2 else { return nil }
        if ends[0].isEmpty { return Int(ends[1]).map { max(0, size - $0)..<size } }
        guard let first = Int(ends[0]), first < size else { return nil }
        return first..<min(size, max(first, Int(ends[1]) ?? size - 1) + 1)
    }
}
