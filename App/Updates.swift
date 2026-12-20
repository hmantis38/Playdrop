import SwiftUI
import Combine

@MainActor
final class Updates: ObservableObject {
    private struct Upstream: Decodable { let tag_name: String }
    static let source = Care.source
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    static var engine: String { Care.engine }
    static let notes = Bundle.main.object(forInfoDictionaryKey: "ReleaseNotes") as? String ?? ""
    @Published private(set) var history: [Release] = []
    @Published private(set) var checking = false
    @Published private(set) var failure: String?
    @Published private(set) var engineTag: String?
    @Published private(set) var checked: Date?
    @Published var profile = SigningProfile()
    @Published var engineVersion = Care.engine
    var available: Release? {
        guard let latest = history.first,
              latest.needsIPA(revision: Care.revision, build: Care.build) || Care.requiresRepair(latest) else { return nil }
        return latest
    }

    static func link(_ action: String, _ target: String) -> URL {
        var url = URLComponents()
        url.scheme = "sidestore"
        url.host = action
        url.queryItems = [URLQueryItem(name: "url", value: target)]
        return url.url!
    }

    init() { reload() }

    func reload() {
        profile = SigningProfile()
        engineVersion = Care.engine
        let defaults = UserDefaults.standard
        if let cache = defaults.data(forKey: "releaseCache"), let versions = try? Care.decode(cache) {
            history = versions
            checked = defaults.object(forKey: "lastCheck") as? Date
            engineTag = defaults.string(forKey: "engineTag")
        }
    }

    func check(manual: Bool = false) async {
        guard !checking, manual || checked.map({ Date.now.timeIntervalSince($0) >= 86400 }) ?? true else { return }
        checking = true
        failure = nil
        defer { checking = false }
        do {
            history = try await Care.latest()
            checked = Date.now
            try await Care.stage(history[0])
            engineVersion = Care.engine
            let api = URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!
            let tag = try JSONDecoder().decode(Upstream.self, from: await Care.fetch(api)).tag_name
            engineTag = tag
            UserDefaults.standard.set(tag, forKey: "engineTag")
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
            NavigationLink { CareGuide() } label: {
                Label("Set up Playdrop Care", systemImage: "arrow.triangle.2.circlepath")
            }
            if updates.profile.urgent, let expiry = updates.profile.expires {
                Label("Refresh in SideStore by " + expiry.formatted(), systemImage: "clock.badge.exclamationmark")
                    .foregroundStyle(.orange)
            }
            LabeledContent("Playdrop", value: Updates.version)
            LabeledContent("yt-dlp", value: updates.engineVersion)
            if updates.engineVersion != Care.bundled {
                Text("Updated separately. If the downloader was already running, the new version loads on the next app launch.").font(.footnote)
            }
            if let release = updates.available {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Playdrop \(release.version) available").font(.headline)
                    Text(release.localizedDescription).font(.subheadline)
                    Button("Update in SideStore") { launch("install", release.downloadURL) }
                }
            } else if updates.checked != nil && updates.failure == nil {
                Text("No app install needed.").font(.footnote).foregroundStyle(.secondary)
            }
            if let tag = updates.engineTag, tag.compare(updates.history.first?.engine ?? Updates.engine, options: .numeric) == .orderedDescending {
                Text("yt-dlp \(tag) is available upstream. A new Playdrop build must pass checks before it appears in SideStore.").font(.footnote)
            }
            Toggle("Check on launch", isOn: $automatic)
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
                Text("Daily launch checks use GitHub. Compatible yt-dlp updates download from PyPI on Wi-Fi. Playdrop Care runs separately through Shortcuts.")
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
