import Foundation
import AppKit

/// Fetches, normalizes, and caches repository icons (64x64 PNG on disk) from:
/// 1. `.github/<repo-lowercase>.png`
/// 2. First non-badge image referenced in README.md
/// 3. Any raster image file inside `.github/`
/// Falls back cleanly to `nil` (UI renders a GitHub placeholder) and caches misses to avoid repeated requests.
public final class RepoIconService: @unchecked Sendable {
    private let session: URLSession
    private let cacheDirectory: URL
    private let negativeTTL: TimeInterval = 7 * 24 * 3600
    private let lock = NSLock()
    private var inFlight: Set<String> = []

    public init(session: URLSession = .shared, cacheDirectory: URL? = nil) {
        self.session = session
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.cacheDirectory = appSupport
                .appendingPathComponent("Nook", isDirectory: true)
                .appendingPathComponent("repo-icons", isDirectory: true)
        }
    }

    public func cachedIconData(for repoFullName: String) -> Data? {
        let imgURL = imageCacheURL(for: repoFullName)
        guard FileManager.default.fileExists(atPath: imgURL.path),
              let data = try? Data(contentsOf: imgURL),
              !data.isEmpty else {
            return nil
        }
        return data
    }

    public func cachedIcon(for repoFullName: String) -> NSImage? {
        guard let data = cachedIconData(for: repoFullName) else { return nil }
        return NSImage(data: data)
    }

    public func hasFreshNegativeCache(for repoFullName: String, now: Date = Date()) -> Bool {
        let missURL = missCacheURL(for: repoFullName)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: missURL.path),
              let modified = attrs[.modificationDate] as? Date else {
            return false
        }
        return now.timeIntervalSince(modified) < negativeTTL
    }

    public func fetchIconDataIfNeeded(repoFullName: String, token: String) async -> Data? {
        if let existing = cachedIconData(for: repoFullName) {
            return existing
        }
        if hasFreshNegativeCache(for: repoFullName) {
            return nil
        }

        let key = repoFullName.lowercased()
        let acquired: Bool = lock.withLock {
            if inFlight.contains(key) { return false }
            inFlight.insert(key)
            return true
        }
        guard acquired else { return nil }
        defer {
            lock.withLock {
                _ = inFlight.remove(key)
            }
        }

        if let rawData = await resolveIconData(repoFullName: repoFullName, token: token),
           let normalized = Self.normalizeIconPNG(from: rawData, size: 64) {
            saveIconData(normalized, for: repoFullName)
            return normalized
        }

        saveNegativeMarker(for: repoFullName)
        return nil
    }

    // MARK: - Resolution Pipeline

    private func resolveIconData(repoFullName: String, token: String) async -> Data? {
        let parts = repoFullName.split(separator: "/")
        guard parts.count == 2 else { return nil }
        let repoLower = String(parts[1]).lowercased()

        // 1. Direct fast path: .github/<repo>.png
        if let data = await fetchRepoFileRaw(repoFullName: repoFullName, path: ".github/\(repoLower).png", token: token) {
            return data
        }

        // 2. First non-badge image in README
        if let readme = await fetchReadmeText(repoFullName: repoFullName, token: token),
           let imageRef = Self.extractPrimaryImageRef(fromReadme: readme) {
            if imageRef.hasPrefix("http://") || imageRef.hasPrefix("https://") {
                if let url = URL(string: imageRef),
                   let data = await fetchExternalURL(url, token: nil) {
                    return data
                }
            } else {
                let cleaned = Self.cleanRelativeRepoPath(imageRef)
                if !cleaned.isEmpty,
                   let data = await fetchRepoFileRaw(repoFullName: repoFullName, path: cleaned, token: token) {
                    return data
                }
            }
        }

        // 3. Fallback: any raster image file inside .github/
        if let githubImgPath = await findFirstImageInDotGitHub(repoFullName: repoFullName, token: token),
           let data = await fetchRepoFileRaw(repoFullName: repoFullName, path: githubImgPath, token: token) {
            return data
        }

        return nil
    }

    private func fetchRepoFileRaw(repoFullName: String, path: String, token: String) async -> Data? {
        let encodedPath = path
            .split(separator: "/")
            .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
            .joined(separator: "/")
        guard let url = URL(string: "https://api.github.com/repos/\(repoFullName)/contents/\(encodedPath)") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github.raw+json", forHTTPHeaderField: "Accept")
        req.setValue("Nook-macOS/1.0", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 8

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              !data.isEmpty,
              data.count <= 4 * 1024 * 1024 else {
            return nil
        }
        return data
    }

    private func fetchReadmeText(repoFullName: String, token: String) async -> String? {
        guard let url = URL(string: "https://api.github.com/repos/\(repoFullName)/readme") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github.raw+json", forHTTPHeaderField: "Accept")
        req.setValue("Nook-macOS/1.0", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 8

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }
        return String(data: data.prefix(16_384), encoding: .utf8)
    }

    private func findFirstImageInDotGitHub(repoFullName: String, token: String) async -> String? {
        guard let url = URL(string: "https://api.github.com/repos/\(repoFullName)/contents/.github") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Nook-macOS/1.0", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 8

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let entries = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return nil
        }

        let allowedExts = [".png", ".jpg", ".jpeg", ".webp", ".icns"]
        for entry in entries {
            guard (entry["type"] as? String) == "file",
                  let path = entry["path"] as? String else { continue }
            let lower = path.lowercased()
            if allowedExts.contains(where: { lower.hasSuffix($0) }) {
                return path
            }
        }
        return nil
    }

    private func fetchExternalURL(_ url: URL, token: String?) async -> Data? {
        var req = URLRequest(url: url)
        if let token {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        req.setValue("Nook-macOS/1.0", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 8

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              !data.isEmpty,
              data.count <= 4 * 1024 * 1024 else {
            return nil
        }
        return data
    }

    // MARK: - Pure Static Helpers (Unit-Testable Offline)

    /// Extracts the first non-badge image src/URL from README markdown or HTML.
    public static func extractPrimaryImageRef(fromReadme readme: String) -> String? {
        // Scan first 60 lines where logos/icons live.
        let header = readme
            .components(separatedBy: .newlines)
            .prefix(60)
            .joined(separator: "\n")

        // Collect (location, urlString) from both HTML <img src="..."> and Markdown ![...](...)
        var matches: [(Int, String)] = []

        if let htmlRegex = try? NSRegularExpression(
            pattern: #"<img\b[^>]*?\bsrc\s*=\s*["']([^"']+)["']"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(header.startIndex..., in: header)
            for match in htmlRegex.matches(in: header, range: range) {
                if let r = Range(match.range(at: 1), in: header) {
                    matches.append((match.range.location, String(header[r])))
                }
            }
        }

        if let mdRegex = try? NSRegularExpression(
            pattern: #"!\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)"#
        ) {
            let range = NSRange(header.startIndex..., in: header)
            for match in mdRegex.matches(in: header, range: range) {
                if let r = Range(match.range(at: 1), in: header) {
                    matches.append((match.range.location, String(header[r])))
                }
            }
        }

        matches.sort { $0.0 < $1.0 }

        for (_, rawRef) in matches {
            let trimmed = rawRef.trimmingCharacters(in: .whitespacesAndNewlines)
            if isLikelyBadgeOrNonIcon(trimmed) {
                continue
            }
            return trimmed
        }
        return nil
    }

    private static func isLikelyBadgeOrNonIcon(_ ref: String) -> Bool {
        let lower = ref.lowercased()
        if lower.isEmpty || lower.hasPrefix("data:") { return true }
        let blockedHosts = [
            "img.shields.io",
            "shields.io",
            "badgen.net",
            "badge.fury.io",
            "codecov.io",
            "coveralls.io",
            "buymeacoffee.com",
            "ko-fi.com",
            "visitor-badge",
            "star-history.com"
        ]
        if blockedHosts.contains(where: { lower.contains($0) }) {
            return true
        }
        if lower.contains("/badge.svg") || lower.contains("actions/workflows/") {
            return true
        }
        // NSImage cannot reliably render arbitrary external SVGs as raster icons here
        if lower.hasSuffix(".svg") || lower.contains(".svg?") {
            return true
        }
        return false
    }

    public static func cleanRelativeRepoPath(_ ref: String) -> String {
        var path = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        if let qIdx = path.firstIndex(of: "?") {
            path = String(path[..<qIdx])
        }
        if let hIdx = path.firstIndex(of: "#") {
            path = String(path[..<hIdx])
        }
        while path.hasPrefix("./") {
            path.removeFirst(2)
        }
        while path.hasPrefix("/") {
            path.removeFirst()
        }
        return path
    }

    /// Downscales image data to a crisp square PNG (max 64x64) to keep disk and RAM footprint tiny.
    public static func normalizeIconPNG(from data: Data, size: Int = 64) -> Data? {
        guard let source = NSImage(data: data) else { return nil }
        let srcSize = source.size
        guard srcSize.width > 0, srcSize.height > 0 else { return nil }

        let target = NSSize(width: size, height: size)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = target

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSColor.clear.set()
        NSRect(origin: .zero, size: target).fill()

        let scale = min(target.width / srcSize.width, target.height / srcSize.height)
        let drawW = srcSize.width * scale
        let drawH = srcSize.height * scale
        let drawRect = NSRect(
            x: (target.width - drawW) / 2.0,
            y: (target.height - drawH) / 2.0,
            width: drawW,
            height: drawH
        )
        source.draw(in: drawRect, from: NSRect(origin: .zero, size: srcSize), operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        return rep.representation(using: .png, properties: [:])
    }

    // MARK: - Disk Paths

    private func sanitizedKey(for repoFullName: String) -> String {
        repoFullName
            .lowercased()
            .replacingOccurrences(of: "/", with: "__")
            .replacingOccurrences(of: "[^a-z0-9._-]", with: "_", options: .regularExpression)
    }

    private func imageCacheURL(for repoFullName: String) -> URL {
        cacheDirectory.appendingPathComponent("\(sanitizedKey(for: repoFullName)).png")
    }

    private func missCacheURL(for repoFullName: String) -> URL {
        cacheDirectory.appendingPathComponent("\(sanitizedKey(for: repoFullName)).none")
    }

    private func ensureCacheDirectory() {
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    private func saveIconData(_ data: Data, for repoFullName: String) {
        ensureCacheDirectory()
        let imgURL = imageCacheURL(for: repoFullName)
        try? data.write(to: imgURL, options: .atomic)
        try? FileManager.default.removeItem(at: missCacheURL(for: repoFullName))
    }

    private func saveNegativeMarker(for repoFullName: String) {
        ensureCacheDirectory()
        try? Data().write(to: missCacheURL(for: repoFullName), options: .atomic)
    }
}
