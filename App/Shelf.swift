import SwiftUI
import UniformTypeIdentifiers

struct Shelf: View {
    @Binding var folder: UUID?
    @Binding var playing: Playback?
    @Binding var selection: Batch?
    let browse: () -> Void
    @EnvironmentObject var library: Library
    @State private var search = ""
    @State private var files = false
    @State private var showFolder = false
    @State private var editing: Folder?
    @State private var name = ""
    @State private var remove: Movie?
    @State private var playlists = false
    @State private var selecting = false
    @State private var chosen = Set<UUID>()
    @State private var confirmBulk = false
    @State private var playlistInput: [UUID] = []
    @State private var playlistName = ""
    @State private var showPlaylist = false
    @State private var alphabetical = false

    private var results: [Movie] {
        let items = library.data.movies.filter { movie in
            (folder == nil || movie.folder == folder) &&
            (search.isEmpty || movie.title.localizedCaseInsensitiveContains(search) || movie.channel.localizedCaseInsensitiveContains(search))
        }
        return alphabetical ? items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } : items
    }

    private var selected: [Movie] { results.filter { chosen.contains($0.id) } }

    var body: some View {
        NavigationStack {
            List {
                Picker("Downloads", selection: $playlists) {
                    Text("Videos").tag(false)
                    Text("Playlists").tag(true)
                }
                .pickerStyle(.segmented).disabled(selecting)
                .listRowSeparator(.hidden)
                if playlists {
                    PlaylistBrowser(playing: $playing, query: search)
                } else {
                    videos
                }
            }
            .listStyle(.plain)
            .navigationTitle(selecting ? "\(selected.count) selected" : "Downloads")
            .searchable(text: $search, prompt: playlists ? "Search playlists" : "Titles and channels")
            .onChange(of: playlists) { _, _ in search = "" }
            .onChange(of: search) { _, _ in chosen.formIntersection(results.map(\.id)) }
            .onChange(of: library.data.jobs.count) { before, after in
                if after > before { playlists = false; finishSelection() }
            }
            .safeAreaInset(edge: .bottom) { if selecting { bulkActions } }
            .toolbar { toolbar }
            .confirmationDialog("Delete \(selected.count) downloads?", isPresented: $confirmBulk, titleVisibility: .visible) {
                Button("Delete from iPhone", role: .destructive) {
                    library.delete(selected)
                    finishSelection()
                }
            } message: { Text("This also removes these videos from all playlists. This can’t be undone.") }
            .alert("New playlist", isPresented: $showPlaylist) {
                TextField("Playlist name", text: $playlistName)
                Button("Create") {
                    library.setPlaylist(Playlist(id: UUID(), name: playlistName, ids: playlistInput))
                    finishSelection()
                }.disabled(playlistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) {}
            }
            .fileImporter(isPresented: $files, allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
                          allowsMultipleSelection: true) { result in
                do { library.importFiles(try result.get(), folder: folder) }
                catch { library.message = error.localizedDescription }
            }
            .alert(editing == nil ? "New folder" : "Rename folder", isPresented: $showFolder) {
                TextField("Folder name", text: $name)
                Button("Save") {
                    library.addFolder(name, replacing: editing?.id, moving: Set(selected.map(\.id)))
                    finishSelection()
                }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Delete this download?", isPresented: Binding(get: { remove != nil },
                    set: { if !$0 { remove = nil } }), titleVisibility: .visible, presenting: remove) { movie in
                Button("Delete video", role: .destructive) { library.delete([movie]) }
            } message: { Text($0.title) }
        }
    }

    @ViewBuilder private var videos: some View {
        if !selecting {
            filters.listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
            if library.importing > 0 { ProgressView("Importing \(library.importing) from Files…") }
            ForEach(library.data.jobs) { job in JobRow(job: job) }
        }
        if results.isEmpty {
            if !search.isEmpty { ContentUnavailableView.search(text: search) }
            else if library.data.jobs.isEmpty && library.importing == 0 { empty.listRowSeparator(.hidden) }
        } else {
            ForEach(results) { movie in
                movieCell(movie)
                    .padding(.vertical, 4)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 10))
                    .listRowSeparator(.hidden)
            }
        }
    }

    @ViewBuilder private func movieCell(_ movie: Movie) -> some View {
        if selecting {
            Button {
                if !chosen.insert(movie.id).inserted { chosen.remove(movie.id) }
            } label: {
                HStack {
                    Image(systemName: chosen.contains(movie.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(Color.drop)
                    MovieRow(movie: movie)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(chosen.contains(movie.id) ? "Selected" : "Not selected")
        } else {
            HStack(alignment: .top, spacing: 10) {
                Button { playing = Playback(movies: [movie]) } label: { MovieRow(movie: movie) }.buttonStyle(.plain)
                Menu { actions(movie) } label: {
                    Image(systemName: "ellipsis").foregroundStyle(.secondary)
                        .frame(width: 32, height: 38).contentShape(Rectangle())
                }.accessibilityLabel("Options for \(movie.title)")
            }
            .contextMenu { actions(movie) }
            .swipeActions(allowsFullSwipe: false) {
                Button("Delete", systemImage: "trash", role: .destructive) { remove = movie }
            }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if selecting {
                let all = !results.isEmpty && selected.count == results.count
                Button(all ? "Deselect all" : "Select all") {
                    chosen = all ? [] : Set(results.map(\.id))
                }
                Button("Done") { finishSelection() }
            } else if !playlists {
                if !results.isEmpty { Button("Select") { selecting = true } }
                    Menu {
                        Picker("Sort", selection: $alphabetical) {
                            Text("Recently added").tag(false)
                            Text("Title A–Z").tag(true)
                        }
                    } label: { Image(systemName: "arrow.up.arrow.down") }.accessibilityLabel("Sort")
                    Menu {
                        Button("Browse YouTube", systemImage: "safari", action: browse)
                        Button("Paste links", systemImage: "link") { selection = Batch() }
                        Button("Import videos", systemImage: "square.and.arrow.down") { files = true }
                        Button("New folder", systemImage: "folder.badge.plus") { editFolder(nil) }
                    } label: { Image(systemName: "plus.circle.fill").font(.title2) }.accessibilityLabel("Add")
            }
        }
    }

    private var bulkActions: some View {
        let items = selected
        let ids = items.map(\.id)
        return HStack {
            Menu {
                Button("New folder", systemImage: "folder.badge.plus") { editFolder(nil) }
                Button("Remove from folder") { library.move(Set(ids), to: nil); finishSelection() }
                ForEach(library.data.folders) { destination in
                    Button(destination.name) { library.move(Set(ids), to: destination.id); finishSelection() }
                }
            } label: { Label("Move", systemImage: "folder") }
            Spacer()
            Menu { playlistOptions(ids) } label: { Label("Playlist", systemImage: "text.badge.plus") }
            Spacer()
            Button("Delete", systemImage: "trash", role: .destructive) { confirmBulk = true }
        }
        .disabled(items.isEmpty)
        .font(.subheadline.weight(.medium)).padding().background(.bar)
    }

    @ViewBuilder private func playlistOptions(_ ids: [UUID]) -> some View {
        Button("New playlist", systemImage: "plus") {
            playlistInput = ids
            playlistName = ""
            showPlaylist = true
        }
        ForEach(library.data.playlists) { item in
            Button(item.name) { library.append(ids, to: item.id); finishSelection() }
        }
    }

    private func finishSelection() {
        chosen.removeAll()
        selecting = false
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Image(systemName: folder == nil ? "arrow.down.to.line.circle.fill" : "folder.fill")
                .font(.system(size: 52)).foregroundStyle(Color.drop)
            Text(folder == nil ? "Watch anywhere" : "This folder is empty").font(.title2.bold())
            Text("Choose a video in Browse or bring your own from Files.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Browse YouTube", action: browse).buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule).controlSize(.large)
            Button("Import from Files") { files = true }
        }.padding(.top, 65).frame(maxWidth: .infinity).buttonStyle(.borderless)
    }

    private func editFolder(_ value: Folder?) {
        name = value?.name ?? ""
        editing = value
        showFolder = true
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(nil)
                ForEach(library.data.folders) { item in
                    chip(item).contextMenu {
                        Button("Rename", systemImage: "pencil") { editFolder(item) }
                        Button("Remove folder, keep videos", systemImage: "folder.badge.minus", role: .destructive) {
                            if folder == item.id { folder = nil }
                            library.deleteFolder(item.id)
                        }
                    }
                }
                Button { editFolder(nil) } label: {
                    Image(systemName: "folder.badge.plus").padding(10)
                }.accessibilityLabel("New folder")
            }.buttonStyle(.plain).padding(.horizontal, 16).padding(.vertical, 8)
        }
    }

    private func chip(_ item: Folder?) -> some View {
        let selected = item?.id == folder
        return Button { folder = item?.id } label: {
            HStack(spacing: 6) {
                if item != nil { Image(systemName: "folder.fill") }
                Text(item?.name ?? "All videos")
            }.font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 9)
                .foregroundStyle(selected ? Color(uiColor: .systemBackground) : Color.primary)
                .background(selected ? Color.primary : Color(uiColor: .secondarySystemFill), in: Capsule())
        }
    }

    @ViewBuilder private func actions(_ movie: Movie) -> some View {
        Menu("Move to", systemImage: "folder") {
            Button("Downloads") { library.edit(movie) { $0.folder = nil } }
            ForEach(library.data.folders) { item in
                Button(item.name) { library.edit(movie) { $0.folder = item.id } }
            }
        }
        Menu("Add to playlist", systemImage: "text.badge.plus") { playlistOptions([movie.id]) }
        ShareLink(item: movie.url) { Label("Share file", systemImage: "square.and.arrow.up") }
        Button("Delete", systemImage: "trash", role: .destructive) { remove = movie }
    }
}

struct MovieRow: View {
    let movie: Movie
    @State private var poster: UIImage?
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Color(uiColor: .secondarySystemFill)
                if let poster { Image(uiImage: poster).resizable().scaledToFill() }
                else { Image(systemName: "play.rectangle.fill").foregroundStyle(.secondary) }
            }
            .frame(width: 144, height: 86).clipped()
            .overlay(alignment: .bottomTrailing) {
                Text(clockTime(movie.duration)).font(.caption2.bold()).monospacedDigit()
                    .padding(4).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(.white).padding(6)
            }
            .overlay(alignment: .bottomLeading) {
                if movie.position > 0 {
                    Rectangle().fill(Color.drop).frame(width: 144 * min(1, movie.position / movie.duration), height: 3)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .task(id: movie.id) { poster = UIImage(contentsOfFile: movie.poster.path) }
            VStack(alignment: .leading, spacing: 5) {
                Text(movie.title).lineLimit(2).font(.subheadline.weight(.semibold))
                Text(movie.channel).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                Text("\(movie.height)p  •  \(fileSize(movie.bytes))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.contentShape(Rectangle())
    }
}

struct JobRow: View {
    let job: Download
    @EnvironmentObject var library: Library

    var body: some View {
        let active = job.id == library.active
        HStack {
            VStack(alignment: .leading, spacing: 7) {
                Text(job.title).font(.subheadline.bold()).lineLimit(2)
                if let error = job.error {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                    Button("Try again") { library.retry(job.id) }
                } else if let transfer = job.transfer, transfer.ready || job.stored {
                    Label(active ? "Preparing for playback…" : "Ready to finish", systemImage: "film")
                        .font(.caption)
                } else if library.wifi == nil {
                    Label("Waiting for Wi-Fi", systemImage: "wifi.slash").font(.caption).foregroundStyle(.secondary)
                } else if active {
                    ProgressView("Finding video…").font(.caption)
                } else if let transfer = job.transfer {
                    let amount = transfer.fraction(library.progress)
                    ProgressView(value: amount)
                    Label(amount == 0 ? "Starting download…" : "Downloading • \(Int(amount * 100))%",
                          systemImage: "wifi").font(.caption)
                } else { Text("Queued").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Button { library.cancel(job.id) } label: {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
            }.accessibilityLabel("Remove from queue")
        }.buttonStyle(.borderless)
    }
}
