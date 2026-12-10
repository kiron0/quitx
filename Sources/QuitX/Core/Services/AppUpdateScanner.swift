import Foundation

struct InstalledApp: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let bundleIdentifier: String
    let shortVersion: String?
    let buildVersion: String?
    let feedURL: URL?
    let isAppStore: Bool

    var id: String { url.path }
    var displayVersion: String { shortVersion ?? buildVersion ?? "—" }
}

struct AppUpdate: Identifiable, Hashable, Sendable {
    enum Source: String, Sendable, CaseIterable {
        case homebrew = "Homebrew"
        case sparkle = "Direct Download"
        case appStore = "App Store"
    }

    let source: Source
    let name: String
    let installedVersion: String
    let latestVersion: String
    var appURL: URL?
    var downloadURL: URL?
    var releaseNotesURL: URL?
    var caskToken: String?
    var storeURL: URL?

    var id: String { source.rawValue + "|" + (caskToken ?? appURL?.path ?? name) }
}

struct AppcastItem: Equatable, Sendable {
    var version: String?
    var shortVersion: String?
    var minimumSystemVersion: String?
    var channel: String?
    var os: String?
    var downloadURL: URL?
    var releaseNotesURL: URL?
    var link: URL?

    var comparableVersion: String? { version ?? shortVersion }
    var displayVersion: String? { shortVersion ?? version }
}

enum AppUpdateScanner {
    static let appRoots: [URL] = [
        URL(fileURLWithPath: "/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
    ]

    static func installedApps(roots: [URL] = appRoots) -> [InstalledApp] {
        let fileManager = FileManager.default
        var apps: [InstalledApp] = []
        var seen = Set<String>()
        func inspect(_ url: URL) {
            guard url.pathExtension == "app", let bundle = Bundle(url: url),
                  let bundleId = bundle.bundleIdentifier, !bundleId.hasPrefix("com.apple."),
                  seen.insert(bundleId.lowercased()).inserted else { return }
            let info = bundle.infoDictionary ?? [:]
            let feed = (info["SUFeedURL"] as? String).flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            let receipt = url.appendingPathComponent("Contents/_MASReceipt/receipt")
            apps.append(InstalledApp(
                url: url.standardizedFileURL,
                name: (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? url.deletingPathExtension().lastPathComponent,
                bundleIdentifier: bundleId,
                shortVersion: info["CFBundleShortVersionString"] as? String,
                buildVersion: info["CFBundleVersion"] as? String,
                feedURL: feed.flatMap { ["https", "http"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil },
                isAppStore: fileManager.fileExists(atPath: receipt.path)
            ))
        }
        for root in roots {
            let children = (try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            for child in children {
                if child.pathExtension == "app" {
                    inspect(child)
                } else if (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    let nested = (try? fileManager.contentsOfDirectory(at: child, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                    nested.filter { $0.pathExtension == "app" }.forEach(inspect)
                }
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func versionTokens(_ version: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var currentIsDigit: Bool?
        for character in version {
            let isDigit = character.isNumber
            let isLetter = character.isLetter
            guard isDigit || isLetter else {
                if !current.isEmpty { tokens.append(current) }
                current = ""
                currentIsDigit = nil
                continue
            }
            if let currentIsDigit, currentIsDigit != isDigit, !current.isEmpty {
                tokens.append(current)
                current = ""
            }
            current.append(character)
            currentIsDigit = isDigit
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = versionTokens(lhs)
        let right = versionTokens(rhs)
        for index in 0..<max(left.count, right.count) {
            guard index < left.count else {
                return Int(right[index]) != nil ? .orderedAscending : .orderedDescending
            }
            guard index < right.count else {
                return Int(left[index]) != nil ? .orderedDescending : .orderedAscending
            }
            let a = left[index]
            let b = right[index]
            switch (Int(a), Int(b)) {
            case let (x?, y?):
                if x != y { return x < y ? .orderedAscending : .orderedDescending }
            case (.some, nil):
                return .orderedDescending
            case (nil, .some):
                return .orderedAscending
            case (nil, nil):
                let result = a.caseInsensitiveCompare(b)
                if result != .orderedSame { return result }
            }
        }
        return .orderedSame
    }

    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        compareVersions(candidate, installed) == .orderedDescending
    }

    static func parseAppcast(_ data: Data) -> [AppcastItem] {
        let delegate = AppcastParser()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    static func latest(
        _ items: [AppcastItem],
        systemVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> AppcastItem? {
        let system = "\(systemVersion.majorVersion).\(systemVersion.minorVersion).\(systemVersion.patchVersion)"
        return items
            .filter { item in
                guard item.channel == nil, item.comparableVersion != nil else { return false }
                if let os = item.os?.lowercased(), os != "macos" { return false }
                if let minimum = item.minimumSystemVersion, isNewer(minimum, than: system) { return false }
                return true
            }
            .max { compareVersions($0.comparableVersion ?? "", $1.comparableVersion ?? "") == .orderedAscending }
    }

    static func sparkleUpdate(for app: InstalledApp, item: AppcastItem) -> AppUpdate? {
        let installed: String?
        let candidate: String?
        if let version = item.version, let build = app.buildVersion {
            installed = build
            candidate = version
        } else {
            installed = app.shortVersion ?? app.buildVersion
            candidate = item.shortVersion ?? item.version
        }
        guard let installed, let candidate, isNewer(candidate, than: installed) else { return nil }
        let shown = item.displayVersion ?? candidate
        guard shown != app.displayVersion else { return nil }
        return AppUpdate(
            source: .sparkle,
            name: app.name,
            installedVersion: app.displayVersion,
            latestVersion: shown,
            appURL: app.url,
            downloadURL: webURL(item.downloadURL) ?? webURL(item.link),
            releaseNotesURL: webURL(item.releaseNotesURL)
        )
    }

    static let maximumResponseBytes = 5_000_000

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    static func webURL(_ url: URL?) -> URL? {
        guard let url, let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme), url.host?.isEmpty == false else { return nil }
        return url
    }

    static func fetch(_ url: URL, timeout: TimeInterval = 15) async -> Data? {
        guard webURL(url) != nil else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("QuitX", forHTTPHeaderField: "User-Agent")
        guard let (bytes, response) = try? await session.bytes(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              http.expectedContentLength <= Int64(maximumResponseBytes) else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > maximumResponseBytes { return nil }
            }
        } catch {
            return nil
        }
        return data
    }

    static func checkSparkle(_ apps: [InstalledApp], concurrency: Int = 6) async -> [AppUpdate] {
        let candidates = apps.filter { $0.feedURL != nil && !$0.isAppStore }
        var updates: [AppUpdate] = []
        var index = 0
        while index < candidates.count, !Task.isCancelled {
            let batch = candidates[index..<min(index + concurrency, candidates.count)]
            index += concurrency
            await withTaskGroup(of: AppUpdate?.self) { group in
                for app in batch {
                    group.addTask {
                        guard let feed = app.feedURL, let data = await fetch(feed),
                              let item = latest(parseAppcast(data)) else { return nil }
                        return sparkleUpdate(for: app, item: item)
                    }
                }
                for await update in group {
                    if let update { updates.append(update) }
                }
            }
        }
        return updates
    }

    struct StoreListing: Equatable, Sendable {
        let version: String
        let url: URL?
    }

    static func parseStoreLookup(_ data: Data) -> [String: StoreListing] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else { return [:] }
        var listings: [String: StoreListing] = [:]
        for result in results {
            guard let bundleId = result["bundleId"] as? String, let version = result["version"] as? String else { continue }
            let url = (result["trackId"] as? Int).flatMap { URL(string: "macappstore://apps.apple.com/app/id\($0)") }
            listings[bundleId.lowercased()] = StoreListing(version: version, url: url)
        }
        return listings
    }

    static func checkAppStore(_ apps: [InstalledApp]) async -> [AppUpdate] {
        let storeApps = apps.filter(\.isAppStore)
        guard !storeApps.isEmpty else { return [] }
        let country = (Locale.current.region?.identifier ?? "US").lowercased()
        var listings: [String: StoreListing] = [:]
        var index = 0
        while index < storeApps.count, !Task.isCancelled {
            let batch = storeApps[index..<min(index + 50, storeApps.count)]
            index += 50
            var components = URLComponents(string: "https://itunes.apple.com/lookup")
            components?.queryItems = [
                URLQueryItem(name: "bundleId", value: batch.map(\.bundleIdentifier).joined(separator: ",")),
                URLQueryItem(name: "country", value: country),
                URLQueryItem(name: "entity", value: "macSoftware")
            ]
            if let url = components?.url, let data = await fetch(url) {
                listings.merge(parseStoreLookup(data)) { first, _ in first }
            }
        }
        return storeApps.compactMap { app in
            guard let listing = listings[app.bundleIdentifier.lowercased()],
                  let installed = app.shortVersion,
                  isNewer(listing.version, than: installed) else { return nil }
            return AppUpdate(
                source: .appStore,
                name: app.name,
                installedVersion: installed,
                latestVersion: listing.version,
                appURL: app.url,
                storeURL: listing.url
            )
        }
    }

    static func brewExecutable(fileManager: FileManager = .default) -> String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { fileManager.isExecutableFile(atPath: $0) }
    }

    static var brewEnvironment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["HOMEBREW_NO_ANALYTICS"] = "1"
        environment["HOMEBREW_NO_ENV_HINTS"] = "1"
        environment["NONINTERACTIVE"] = "1"
        return environment
    }

    static func parseBrewOutdated(_ data: Data) -> [AppUpdate] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let casks = json["casks"] as? [[String: Any]] else { return [] }
        return casks.compactMap { cask in
            guard let token = cask["name"] as? String,
                  let current = cask["current_version"] as? String else { return nil }
            let installed = (cask["installed_versions"] as? [String])?.last ?? "—"
            return AppUpdate(
                source: .homebrew,
                name: token,
                installedVersion: installed,
                latestVersion: current,
                caskToken: token
            )
        }
    }

    static func checkHomebrew() async -> [AppUpdate]? {
        guard let brew = brewExecutable() else { return nil }
        guard let output = await ProcessRunner.run(
            executable: brew,
            arguments: ["outdated", "--cask", "--greedy", "--json=v2"],
            timeout: 120,
            environment: brewEnvironment,
            qos: .utility
        ), output.status == 0, !output.timedOut else { return [] }
        return parseBrewOutdated(Data(output.text.utf8))
    }

    static func isValidCaskToken(_ token: String) -> Bool {
        guard let first = token.unicodeScalars.first, CharacterSet.alphanumerics.contains(first) else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.@+/"))
        return token.count <= 200 && token.unicodeScalars.allSatisfy(allowed.contains)
    }

    static func upgradeCask(_ token: String) async -> String? {
        guard let brew = brewExecutable() else { return "Homebrew isn't installed." }
        guard isValidCaskToken(token) else { return "That Homebrew cask name isn't valid." }
        guard let output = await ProcessRunner.run(
            executable: brew,
            arguments: ["upgrade", "--cask", token],
            timeout: 1_800,
            mergeStandardError: true,
            environment: brewEnvironment
        ) else { return "Homebrew didn't start." }
        if output.timedOut { return "Homebrew took too long and was stopped." }
        guard output.status != 0 else { return nil }
        let lines = output.text.split(whereSeparator: \.isNewline).map(String.init)
        return lines.last { $0.lowercased().contains("error") } ?? lines.last ?? "Homebrew failed."
    }

    static func normalizedName(_ value: String) -> String {
        AppUninstaller.normalized(value)
    }

    static func merge(homebrew: [AppUpdate], sparkle: [AppUpdate], appStore: [AppUpdate]) -> [AppUpdate] {
        let brewNames = Set(homebrew.compactMap { $0.caskToken.map(normalizedName) })
        let direct = sparkle.filter { !brewNames.contains(normalizedName($0.name)) }
        return homebrew + direct + appStore
    }
}

private final class AppcastParser: NSObject, XMLParserDelegate {
    private(set) var items: [AppcastItem] = []
    private var current: AppcastItem?
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        switch elementName {
        case "item":
            current = AppcastItem()
        case "enclosure":
            guard var item = current else { return }
            if let url = attributes["url"].flatMap(URL.init(string:)) { item.downloadURL = url }
            if item.version == nil, let version = attributes["sparkle:version"] { item.version = version }
            if item.shortVersion == nil, let short = attributes["sparkle:shortVersionString"] { item.shortVersion = short }
            if let os = attributes["sparkle:os"] { item.os = os }
            current = item
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { text = "" }
        guard current != nil else { return }
        switch elementName {
        case "item":
            if let current { items.append(current) }
            current = nil
        case "sparkle:version":
            if !value.isEmpty { current?.version = value }
        case "sparkle:shortVersionString":
            if !value.isEmpty { current?.shortVersion = value }
        case "sparkle:minimumSystemVersion":
            if !value.isEmpty { current?.minimumSystemVersion = value }
        case "sparkle:channel":
            if !value.isEmpty { current?.channel = value }
        case "sparkle:releaseNotesLink", "sparkle:fullReleaseNotesLink":
            if current?.releaseNotesURL == nil { current?.releaseNotesURL = URL(string: value) }
        case "link":
            current?.link = URL(string: value)
        default:
            break
        }
    }
}
