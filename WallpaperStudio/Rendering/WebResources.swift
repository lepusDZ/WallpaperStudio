import WebKit

/// This initializer only opens resources shipped inside the app bundle. The renderer has no library URL input.
struct WebResources: Sendable {
    static let origin = "ws-local://demo"
    static let entry = URL(string: origin + "/index.html")!
    private let files: [String: Data]

    init() throws {
        guard let url = WebContent.demoURL else { throw PackageValidationError.invalidRoot }
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        else { throw PackageTransferError.unavailableVersion }
        let manifest = try WallpaperPackage.load(at: url, appVersion: version)
        guard let definition = manifest.web else { throw PackageValidationError.invalidManifest }
        let root = try LocalDirectory.open(url)
        var result = ["index.html": try root.read("index.html", limit: 512 * 1024)]
        for (name, path) in definition.assets {
            var parts = path.components(separatedBy: "/")
            let leaf = parts.removeLast()
            var folder = root
            for part in parts { folder = try folder.child(part) }
            result[name] = try folder.read(leaf, limit: WebContent.assetBytes)
        }
        files = result
    }

    static func resourceName(_ url: URL) -> String? {
        let prefix = origin + "/"
        let string = url.absoluteString
        guard string.hasPrefix(prefix) else { return nil }
        let name = String(string.dropFirst(prefix.count))
        return WebContent.validName(name) ? name : nil
    }

    func response(for request: URLRequest) throws -> (HTTPURLResponse, Data) {
        guard let url = request.url, let name = Self.resourceName(url), let bytes = files[name],
              let mime = WebContent.mime[(name as NSString).pathExtension],
              request.httpMethod == "GET" || request.httpMethod == "HEAD" else { throw URLError(.unsupportedURL) }
        var status = 200
        var range = 0..<bytes.count
        var headers = ["Content-Type": mime, "Accept-Ranges": "bytes", "Cache-Control": "no-store",
                       "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer",
                       "Content-Security-Policy": Self.policy]
        if let raw = request.value(forHTTPHeaderField: "Range") {
            if let selected = Self.byteRange(raw, size: bytes.count) {
                range = selected
                headers["Content-Range"] = "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(bytes.count)"
                status = 206
            } else {
                range = 0..<0
                headers["Content-Range"] = "bytes */\(bytes.count)"
                status = 416
            }
        }
        headers["Content-Length"] = String(range.count)
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                             headerFields: headers) else { throw URLError(.badServerResponse) }
        return (response, request.httpMethod == "HEAD" ? Data() : bytes.subdata(in: range))
    }

    static let policy = "default-src 'none'; script-src ws-local:; style-src ws-local:; img-src ws-local:; media-src ws-local:; connect-src 'none'; frame-src 'none'; worker-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'"

    static func byteRange(_ raw: String, size: Int) -> Range<Int>? {
        guard size > 0, raw.hasPrefix("bytes="), raw.utf8.count <= 64 else { return nil }
        let parts = raw.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        func number(_ part: Substring) -> Int? {
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return Int(part)
        }
        if parts[0].isEmpty {
            guard let last = number(parts[1]), last > 0 else { return nil }
            return (size - min(size, last))..<size
        }
        guard let start = number(parts[0]), start < size else { return nil }
        if parts[1].isEmpty { return start..<size }
        guard let end = number(parts[1]), end >= start else { return nil }
        return start..<(min(size - 1, end) + 1)
    }
}

@MainActor
final class WebSchemeHandler: NSObject, WKURLSchemeHandler {
    private let resources: WebResources
    private var active = Set<ObjectIdentifier>()
    init(_ resources: WebResources) { self.resources = resources }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        active.insert(id)
        defer { active.remove(id) }
        do {
            let (response, bytes) = try resources.response(for: task.request)
            task.didReceive(response)
            if active.contains(id), !bytes.isEmpty { task.didReceive(bytes) }
            if active.contains(id) { task.didFinish() }
        } catch {
            if active.contains(id) { task.didFailWithError(error) }
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
        active.remove(ObjectIdentifier(task))
    }
}
