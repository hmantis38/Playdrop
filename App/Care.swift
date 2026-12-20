import AppIntents
import CryptoKit
import Foundation

struct Release: Codable, Identifiable {
    let version, buildVersion, date, localizedDescription, downloadURL, engine: String
    let commit, sha256: String
    let size: Int
    let wheels: [Wheel]?
    var id: String { version }

    struct Wheel: Codable {
        let name, version, sha256: String
        var filename: String { name.replacingOccurrences(of: "-", with: "_") + "-" + version + "-py3-none-any.whl" }
    }

    func needsIPA(revision: String, build: Int) -> Bool {
        (Int(buildVersion) ?? 0) > build && (commit != revision || wheels == nil)
    }
}

enum Care {
    static let project = "https://github.com/hmantis38/Playdrop"
    static let source = URL(string: project + "/releases/latest/download/source.json")!
    static let revision = Bundle.main.infoDictionary?["AppRevision"] as? String ?? "local"
    static let build = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    static let bundled = Bundle.main.infoDictionary?["EngineVersion"] as? String ?? "0"
    static let root = URL.applicationSupportDirectory.appending(path: "Engines")
    static let index = root.appending(path: "active.json")
    static let rejected = root.appending(path: "rejected")
    static var staged: Release? {
        guard let data = try? Data(contentsOf: index),
              let release = try? JSONDecoder().decode(Release.self, from: data),
              release.commit == revision, release.engine.compare(bundled, options: .numeric) == .orderedDescending
        else { return nil }
        return release
    }
    static var engine: String { staged?.engine ?? bundled }

    private struct Feed: Decodable {
        struct Product: Decodable {
            let bundleIdentifier: String
            let versions: [Release]
        }
        let apps: [Product]
    }

    static func decode(_ data: Data) throws -> [Release] {
        let feed = try JSONDecoder().decode(Feed.self, from: data)
        guard let versions = feed.apps.first(where: { $0.bundleIdentifier == "app.playdrop.offline" })?.versions,
              !versions.isEmpty, versions.allSatisfy({ item in
                  validVersion(item.version) && validVersion(item.engine) &&
                  item.downloadURL == project + "/releases/download/v" + item.version + "/Playdrop.ipa" &&
                  item.size > 0 && item.size < 150_000_000 && validHash(item.sha256) && Int(item.buildVersion) != nil
              }) else { throw URLError(.cannotParseResponse) }
        return versions
    }

    static func validVersion(_ s: String) -> Bool {
        s.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+\z"#, options: .regularExpression) != nil
    }
    static func validHash(_ s: String) -> Bool {
        s.range(of: #"^[0-9a-f]{64}\z"#, options: .regularExpression) != nil
    }
    static func verify(_ bytes: Data, _ hash: String) throws {
        guard SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == hash
        else { throw URLError(.cannotDecodeContentData) }
    }

    static func fetch(_ url: URL, maxBytes: Int = 2_000_000) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.allowsCellularAccess = maxBytes <= 2_000_000
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https",
              !data.isEmpty, data.count <= maxBytes else { throw URLError(.badServerResponse) }
        return data
    }

    static func latest() async throws -> [Release] {
        let data = try await fetch(source)
        let history = try decode(data)
        UserDefaults.standard.set(data, forKey: "releaseCache")
        UserDefaults.standard.set(Date.now, forKey: "lastCheck")
        return history
    }

    static func ipa(_ release: Release) async throws -> [IntentFile] {
        guard release.needsIPA(revision: revision, build: build) || requiresRepair(release) else { return [] }
        let bytes = try await fetch(URL(string: release.downloadURL)!, maxBytes: release.size)
        guard bytes.count == release.size else { throw URLError(.cannotDecodeContentData) }
        try verify(bytes, release.sha256)
        return [IntentFile(data: bytes, filename: "Playdrop.ipa")]
    }

    static func requiresRepair(_ release: Release) -> Bool {
        release.commit == revision && (Int(release.buildVersion) ?? 0) > build &&
            (try? String(contentsOf: rejected, encoding: .utf8)) == release.sha256
    }

    // Verify against both the tested release and the official package index.
    private struct Package: Decodable {
        struct File: Decodable {
            let filename, url: String
            let digests: [String: String]
            let yanked: Bool
        }
        let urls: [File]
    }

    private static func download(_ wheel: Release.Wheel) async throws -> Data {
        guard validVersion(wheel.version), validHash(wheel.sha256),
              let api = URL(string: "https://pypi.org/pypi/\(wheel.name)/\(wheel.version)/json")
        else { throw URLError(.cannotParseResponse) }
        let package = try JSONDecoder().decode(Package.self, from: await fetch(api))
        guard let file = package.urls.first(where: { $0.filename == wheel.filename && !$0.yanked }),
              file.digests["sha256"] == wheel.sha256, let url = URL(string: file.url),
              url.scheme == "https", url.host == "files.pythonhosted.org", url.lastPathComponent == wheel.filename
        else { throw URLError(.cannotParseResponse) }
        let bytes = try await fetch(url, maxBytes: 15_000_000)
        try verify(bytes, wheel.sha256)
        return bytes
    }

    static func stage(_ release: Release) async throws {
        guard release.commit == revision, (Int(release.buildVersion) ?? 0) > build,
              release.engine.compare(engine, options: .numeric) == .orderedDescending,
              !requiresRepair(release), let wheels = release.wheels else { return }
        guard wheels.map(\.name) == ["yt-dlp", "yt-dlp-ejs"], wheels[0].version == release.engine
        else { throw URLError(.cannotParseResponse) }
        let dir = root.appending(path: release.sha256)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for wheel in wheels {
            let bytes = try await download(wheel)
            try bytes.write(to: dir.appending(path: wheel.filename), options: .atomic)
        }
        try Task.checkCancellation()
        // Only switch after both verified wheels are present. Keep loaded zip files immutable.
        if release.engine.compare(engine, options: .numeric) == .orderedDescending {
            try JSONEncoder().encode(release).write(to: index, options: .atomic)
        }
    }
}

struct PreparePlaydropUpdate: AppIntent {
    static var title: LocalizedStringResource = "Prepare Playdrop Update"
    static var description = IntentDescription("Updates compatible yt-dlp packages and returns a verified Playdrop IPA only when an install is needed.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let latest = try await Care.latest()[0]
        try await Care.stage(latest)
        let files = try await Care.ipa(latest)
        let now = Date.now
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: "lastCare")
        await CareReminders.reset(last: now)
        return .result(value: files)
    }
}
