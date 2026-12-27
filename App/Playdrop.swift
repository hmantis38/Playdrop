import SwiftUI
import UniformTypeIdentifiers

extension Color {
    static let drop = Color(red: 0.98, green: 0.21, blue: 0.29)
}

@main
struct PlaydropApp: App {
    @UIApplicationDelegateAdaptor(BackgroundDelegate.self) private var background
    @StateObject private var library = Library.shared
    @StateObject private var updates = Updates()
    @AppStorage("automaticUpdates") private var automatic = true
    @AppStorage("careGuideSeen") private var guideSeen = false
    @State private var tab = 0
    @State private var playing: Playback?
    @State private var selection: Batch?
    @State private var folder: UUID?
    @Environment(\.scenePhase) var phase

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                Shelf(folder: $folder, playing: $playing, selection: $selection, browse: { tab = 1 })
                    .tabItem { Label("Downloads", systemImage: "arrow.down.circle.fill") }
                    .badge(library.data.jobs.count).tag(0)
                Browser(active: tab == 1) { selection = $0 }
                    .tabItem { Label("Browse", systemImage: "safari.fill") }.tag(1)
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }.badge(updates.available != nil || updates.profile.urgent ? 1 : 0).tag(2)
            }
            .onAppear { library.start() }
            .task(id: phase) {
                if phase == .active {
                    updates.reload()
                    if automatic { await updates.check() }
                }
            }
            .onChange(of: phase) { _, phase in
                if phase == .active { library.foreground() }
            }
            .sheet(isPresented: Binding(get: { !guideSeen }, set: { guideSeen = !$0 })) {
                NavigationStack {
                    CareGuide().toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { guideSeen = true } }
                    }
                }
            }
            .sheet(item: $selection) { batch in
                DownloadSheet(batch: batch, folder: folder) { ids, destination, quality, longQuality in
                    selection = nil
                    folder = destination
                    tab = 0
                    library.enqueue(ids, title: batch.title, folder: folder, quality: quality, longQuality: longQuality)
                }
            }
            .fullScreenCover(item: $playing) { queue in
                Player(queue: queue)
            }
            .alert("Playdrop", isPresented: Binding(get: { library.message != nil },
                                                   set: { if !$0 { library.message = nil } })) {
                Button("OK") { library.message = nil }
            } message: { Text(library.message ?? "") }
            .tint(Color.drop)
            .environmentObject(library)
            .environmentObject(updates)
        }
    }
}

struct Batch: Identifiable {
    let id = UUID()
    var video: String?
    var title = ""
    var playlistLinks = ""
    var thumbnail: URL? {
        guard let video else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(video)/mqdefault.jpg")
    }
}

struct QualityPicker: View {
    let title: String
    @Binding var choice: Int
    var useDefault = false
    var body: some View {
        Picker(title, selection: $choice) {
            if useDefault { Text("Use default").tag(-1) }
            ForEach(resolutions, id: \.self) { Text(resolution($0)).tag($0) }
        }
    }
}

struct SettingsView: View {
    @AppStorage("standard") private var standard = 720
    @AppStorage("long") private var long = -1
    @EnvironmentObject var library: Library
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    QualityPicker(title: "Default", choice: $standard)
                    QualityPicker(title: "Over 60 minutes", choice: $long, useDefault: true)
                } header: { Text("Download quality") } footer: {
                    Text("Playdrop picks the highest compatible resolution within your limit. You can override both settings before each download.")
                }
                Section {
                    Label("Wi-Fi only", systemImage: "wifi")
                    Label("Background downloads", systemImage: "arrow.down.circle")
                } header: { Text("Video transfers") } footer: {
                    Text("Downloads wait for Wi-Fi and skip cellular data and Personal Hotspots. Once a transfer starts you can lock your phone or switch apps. Leave Playdrop in the app switcher.")
                }
                UpdateSection()
                Section("On this iPhone") {
                    LabeledContent("Videos", value: String(library.data.movies.count))
                    LabeledContent("Video storage", value: fileSize(library.data.movies.reduce(0) { $0 + $1.bytes }))
                }
                Section("Bring your videos") {
                    Text("YouTube Premium downloads stay encrypted inside YouTube. To rebuild a collection, open a playlist in Browse, scroll to load its videos, then tap Review links. Or use + in Downloads to paste links or import MP4, MOV or M4V files from Files.")
                    Text("Use only videos you own or have permission to download. Downloads don’t use browser login cookies. Transfers continue on Wi-Fi while Playdrop is in the background.")
                }
                Section("About") {
                    Link("yt-dlp on GitHub", destination: URL(string: "https://github.com/yt-dlp/yt-dlp")!)
                    Link("Python for iOS", destination: URL(string: "https://github.com/beeware/Python-Apple-support")!)
                    Text("Independent app. Not affiliated with YouTube or Google.").font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle("Settings")
        }
    }
}

struct DownloadSheet: View {
    let batch: Batch
    @State var folder: UUID?
    let save: ([String], UUID?, Int, Int) -> Void
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var library: Library
    @AppStorage("standard") private var standard = 720
    @AppStorage("long") private var long = -1
    @State private var override = -1
    @State private var links = ""

    var body: some View {
        let ids = batch.video.map { [$0] } ?? YouTube.links(links)
        NavigationStack {
            Form {
                if batch.video != nil {
                    HStack(spacing: 12) {
                        AsyncImage(url: batch.thumbnail) { image in image.resizable().scaledToFill() }
                            placeholder: { Color.secondary.opacity(0.15) }
                            .frame(width: 110, height: 64).clipShape(RoundedRectangle(cornerRadius: 9))
                        Text(batch.title.isEmpty ? "YouTube video" : batch.title).font(.headline).lineLimit(3)
                    }
                } else {
                    Section(batch.playlistLinks.isEmpty ? "Paste one or more video links" : "Review loaded playlist links") {
                        TextEditor(text: $links).frame(minHeight: 100)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                        Text("\(ids.count) unique video links").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section {
                    QualityPicker(title: "Quality", choice: $override, useDefault: true)
                    Picker("Save to", selection: $folder) {
                        Text("Downloads").tag(nil as UUID?)
                        ForEach(library.data.folders) { Text($0.name).tag(Optional($0.id)) }
                    }
                } footer: {
                    if override < 0 {
                        Text("Default • \(resolution(standard))\nOver 60 minutes • \(resolution(long < 0 ? standard : long))")
                    } else {
                        Text("This choice also applies to videos over 60 minutes.")
                    }
                }
                Section {
                    Button {
                        save(ids, folder, override < 0 ? standard : override, override < 0 ? long : -1)
                    } label: {
                        Label(library.wifi == nil ? "Queue for Wi-Fi" : (ids.count > 1 ? "Download \(ids.count) videos" : "Download"),
                              systemImage: library.wifi == nil ? "wifi" : "arrow.down.to.line")
                            .font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 7)
                    }
                    .listRowBackground(ids.isEmpty ? Color.gray : Color.drop).disabled(ids.isEmpty)
                } footer: { Text("Wi-Fi only. Transfers can continue in the background. Only save videos you have permission to download.") }
            }
            .navigationTitle(batch.video == nil ? "Add links" : "Save offline")
            .onAppear { if links.isEmpty { links = batch.playlistLinks } }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents(batch.video == nil ? [.large] : [.medium, .large])
    }
}
