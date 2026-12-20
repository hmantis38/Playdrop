import SwiftUI

struct PlaylistBrowser: View {
    @EnvironmentObject var library: Library
    @Binding var playing: Playback?
    let query: String
    @State private var editing: Playlist?
    @State private var removing: Playlist?
    @State private var name = ""

    var body: some View {
        let items = library.data.playlists.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        Button { edit(Playlist(id: UUID(), name: "")) } label: {
            Label("New playlist", systemImage: "plus.circle.fill").font(.headline)
        }
        .alert("Playlist name", isPresented: Binding(get: { editing != nil },
            set: { if !$0 { editing = nil } }), presenting: editing) { value in
            TextField("Name", text: $name)
            Button("Save") {
                var item = value
                item.name = name
                library.setPlaylist(item)
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete playlist and keep videos?", isPresented: Binding(get: { removing != nil },
            set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { item in
            Button("Delete playlist", role: .destructive) { library.deletePlaylist(item.id) }
        } message: { Text($0.name) }
        if items.isEmpty {
            if query.isEmpty {
                ContentUnavailableView("Your playlists", systemImage: "play.rectangle.on.rectangle",
                    description: Text("Create a playlist here or select videos under Videos and tap Playlist. A video can be in several playlists."))
            } else { ContentUnavailableView.search(text: query) }
        }
        ForEach(items) { playlist in
            NavigationLink {
                PlaylistDetail(id: playlist.id, playing: $playing)
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "list.and.film").font(.title2).foregroundStyle(Color.drop)
                        .frame(width: 62, height: 54).background(Color.drop.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(playlist.name).font(.headline)
                        Text("\(playlist.ids.count) videos").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 3)
            }
            .contextMenu {
                Button("Rename", systemImage: "pencil") { edit(playlist) }
                Button("Delete playlist", systemImage: "trash", role: .destructive) { removing = playlist }
            }
            .swipeActions(allowsFullSwipe: false) {
                Button("Delete", role: .destructive) { removing = playlist }
                Button("Rename") { edit(playlist) }.tint(.blue)
            }
        }
    }

    private func edit(_ value: Playlist) {
        name = value.name
        editing = value
    }
}

private struct PlaylistDetail: View {
    let id: UUID
    @Binding var playing: Playback?
    @EnvironmentObject var library: Library
    @State private var adding = false

    var body: some View {
        if let item = library.data.playlists.first(where: { $0.id == id }) {
            let videos = library.data.orderedMovies(item)
            List {
                if videos.isEmpty {
                    ContentUnavailableView("No videos yet", systemImage: "film",
                                           description: Text("Use + to add downloaded videos."))
                } else {
                    Button {
                        playing = Playback(movies: videos)
                    } label: {
                        Label("Play all • " + clockTime(videos.reduce(0) { $0 + $1.duration }), systemImage: "play.fill")
                            .font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity)
                            .padding(12).background(Color.drop, in: Capsule())
                    }.buttonStyle(.plain)
                    Section {
                        ForEach(videos) { movie in
                            Button {
                                guard let index = videos.firstIndex(where: { $0.id == movie.id }) else { return }
                                playing = Playback(movies: videos, index: index)
                            } label: { MovieRow(movie: movie) }.buttonStyle(.plain)
                        }
                        .onMove { source, destination in
                            var updated = item
                            updated.ids.move(fromOffsets: source, toOffset: destination)
                            library.setPlaylist(updated)
                        }
                        .onDelete { source in
                            var updated = item
                            updated.ids.remove(atOffsets: source)
                            library.setPlaylist(updated)
                        }
                    } footer: { Text("Removing a video here keeps it in Downloads.") }
                }
            }
            .listStyle(.plain)
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !videos.isEmpty { EditButton() }
                    Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add videos")
                }
            }
            .sheet(isPresented: $adding) { PlaylistPicker(playlist: item) }
        }
    }
}

private struct PlaylistPicker: View {
    let playlist: Playlist
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var picked = Set<UUID>()
    @State private var query = ""

    var body: some View {
        let existing = Set(playlist.ids)
        let options = library.data.movies.filter { !existing.contains($0.id) }
        let matches = options.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
        NavigationStack {
            List {
                if matches.isEmpty {
                    ContentUnavailableView("No matches", systemImage: "film",
                        description: Text("Only downloads outside this playlist are shown."))
                }
                ForEach(matches) { movie in
                    Button {
                        if !picked.insert(movie.id).inserted { picked.remove(movie.id) }
                    } label: {
                        HStack {
                            Image(systemName: picked.contains(movie.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(Color.drop)
                            Text(movie.title).lineLimit(2)
                            Spacer()
                            Text(clockTime(movie.duration)).foregroundStyle(.secondary).font(.caption)
                        }
                    }.buttonStyle(.plain)
                }
            }
            .navigationTitle("Add videos").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(picked.count)") {
                        library.append(options.filter { picked.contains($0.id) }.map(\.id), to: playlist.id)
                        dismiss()
                    }.disabled(picked.isEmpty)
                }
            }
        }
    }
}
