import SwiftUI
import Combine

struct Release: Codable, Identifiable {
    let version: String
    let buildVersion: String
    let date: String
    let localizedDescription: String
    let downloadURL: String
    let engine: String
    var id: String { version }
}

@MainActor
final class Updates: ObservableObject {
    private struct Feed: Decodable {
        struct Product: Decodable {
            let bundleIdentifier: String
            let versions: [Release]
        }
        let apps: [Product]
    }
    private struct Upstream: Decodable { let tag_name: String }
    private static let base = "https://github.com/hmantis38/Playdrop/releases"
    static let source = URL(string: base + "/latest/download/source.json")!
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    static let engine = Bundle.main.object(forInfoDictionaryKey: "EngineVersion") as? String ?? "Unknown"
    static let notes = Bundle.main.object(forInfoDictionaryKey: "ReleaseNotes") as? String ?? ""
    @Published private(set) var history: [Release] = []
    @Published private(set) var checking = false
    @Published private(set) var failure: String?
    @Published private(set) var engineTag: String?
    @Published private(set) var checked: Date?
    var available: Release? {
        guard let latest = history.first,
              latest.version.compare(Self.version, options: .numeric) == .orderedDescending else { return nil }
        return latest
    }

    static func link(_ action: String, _ target: String) -> URL {
        var url = URLComponents()
        url.scheme = "sidestore"
        url.host = action
        url.queryItems = [URLQueryItem(name: "url", value: target)]
        return url.url!
    }

    init() {
        let defaults = UserDefaults.standard
        if let cache = defaults.data(forKey: "releaseCache"), let versions = try? decode(cache) {
            history = versions
            checked = defaults.object(forKey: "lastCheck") as? Date
            engineTag = defaults.string(forKey: "engineTag")
        }
    }

    private func decode(_ data: Data) throws -> [Release] {
        let feed = try JSONDecoder().decode(Feed.self, from: data)
        guard let versions = feed.apps.first(where: { $0.bundleIdentifier == "app.playdrop.offline" })?.versions,
              !versions.isEmpty, versions.allSatisfy({ item in
                  item.version.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil &&
                  item.downloadURL == Self.base + "/download/v" + item.version + "/Playdrop.ipa"
              }) else { throw URLError(.cannotParseResponse) }
        return versions
    }

    private func fetch(_ url: URL) async throws -> Data {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    func check(manual: Bool = false) async {
        guard !checking, manual || checked.map({ Date.now.timeIntervalSince($0) >= 86400 }) ?? true else { return }
        checking = true
        failure = nil
        defer { checking = false }
        do {
            let data = try await fetch(Self.source)
            history = try decode(data)
            let defaults = UserDefaults.standard
            defaults.set(data, forKey: "releaseCache")
            checked = Date.now
            defaults.set(checked, forKey: "lastCheck")
            let api = URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!
            let tag = try JSONDecoder().decode(Upstream.self, from: await fetch(api)).tag_name
            engineTag = tag
            defaults.set(tag, forKey: "engineTag")
        } catch {
            failure = "Couldn’t complete the update check. " + error.localizedDescription
        }
    }
}

struct UpdateSection: View {
    @EnvironmentObject var updates: Updates
    @AppStorage("automaticUpdates") var automatic = true
    @Environment(\.openURL) private var openURL
    @State private var failedLink = false
    var body: some View {
        Section {
            LabeledContent("Playdrop", value: Updates.version)
            LabeledContent("yt-dlp", value: Updates.engine)
            if let release = updates.available {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Playdrop \(release.version) available").font(.headline)
                    Text(release.localizedDescription).font(.subheadline)
                    Button("Update in SideStore") { launch("install", release.downloadURL) }
                }
            } else if updates.checked != nil && updates.failure == nil {
                Text("You have the latest published build.").font(.footnote).foregroundStyle(.secondary)
            }
            if let tag = updates.engineTag, tag.compare(updates.history.first?.engine ?? Updates.engine, options: .numeric) == .orderedDescending {
                Text("yt-dlp \(tag) is available upstream. A new Playdrop build must pass checks before it appears in SideStore.").font(.footnote)
            }
            Toggle("Check automatically", isOn: $automatic)
                .onChange(of: automatic) { _, enabled in if enabled { Task { await updates.check() } } }
            Button { Task { await updates.check(manual: true) } } label: {
                HStack {
                    Text("Check for Updates")
                    Spacer()
                    if updates.checking { ProgressView() }
                }
            }.disabled(updates.checking)
            if let error = updates.failure { Text(error).font(.footnote).foregroundStyle(.secondary) }
            Button("Add source to SideStore") { launch("source", Updates.source.absoluteString) }
            Button("Copy source URL") { UIPasteboard.general.url = Updates.source }
            NavigationLink("Release notes & version history") {
                List {
                    if !updates.history.contains(where: { $0.version == Updates.version }) {
                        Section("Playdrop \(Updates.version) • Installed") { Text(Updates.notes) }
                    }
                    ForEach(updates.history) { item in
                        Section("Playdrop " + item.version + (item.version == Updates.version ? " • Installed" : "")) {
                            Text(item.localizedDescription)
                            Text("\(item.date.prefix(10)) • Build \(item.buildVersion) • yt-dlp \(item.engine)")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Section("Playdrop 1.0") { Text("Offline library, folders, quality settings and custom player.") }
                    Link("GitHub releases", destination: URL(string: "https://github.com/hmantis38/Playdrop/releases")!)
                }.navigationTitle("Version history")
            }
        } header: { Text("Updates") } footer: {
            VStack(alignment: .leading, spacing: 5) {
                if let date = updates.checked { Text("Last source check \(date.formatted())") }
                Text("Automatic checks contact GitHub once a day when you open Playdrop. SideStore installs Playdrop and yt-dlp together.")
            }
        }
        .alert("Couldn’t open SideStore", isPresented: $failedLink) {
            Button("OK") {}
        } message: { Text("Copy the source URL and add it from Sources in SideStore.") }
    }

    private func launch(_ action: String, _ target: String) {
        openURL(Updates.link(action, target)) { success in failedLink = !success }
    }
}
