import SwiftUI

@MainActor
final class Library: ObservableObject {
    @Published private(set) var data = LibraryData()
    @Published var message: String?
    @Published var active: UUID?
    @Published var fraction: Double = 0
    @Published var importing = 0
    private var worker: Task<Void, Never>?
    private let index = Movie.root.appendingPathComponent("library.json")
    private var writable = true

    init() {
        do {
            try FileManager.default.createDirectory(at: Movie.root, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: index.path) {
                data = try JSONDecoder().decode(LibraryData.self, from: Data(contentsOf: index))
            }
        } catch {
            writable = false
            message = "Couldn’t open your library. Changes are disabled to protect the original files. " + error.localizedDescription
        }
    }

    private func save() {
        guard writable else { return }
        do { try JSONEncoder().encode(data).write(to: index, options: .atomic) }
        catch { message = "Couldn’t save changes. " + error.localizedDescription }
    }

    func addFolder(_ name: String, replacing id: UUID? = nil, moving ids: Set<UUID> = []) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, writable else { return }
        guard !data.folders.contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            message = "A folder with that name already exists."
            return
        }
        if let i = data.folders.firstIndex(where: { $0.id == id }) { data.folders[i].name = name }
        else {
            let item = Folder(id: UUID(), name: name)
            data.folders.append(item)
            data.move(ids, to: item.id)
        }
        save()
    }

    func deleteFolder(_ id: UUID) {
        data.folders.removeAll { $0.id == id }
        for i in data.movies.indices where data.movies[i].folder == id { data.movies[i].folder = nil }
        for i in data.jobs.indices where data.jobs[i].folder == id { data.jobs[i].folder = nil }
        save()
    }

    func edit(_ movie: Movie, _ update: (inout Movie) -> Void) {
        guard let i = data.movies.firstIndex(where: { $0.id == movie.id }) else { return }
        update(&data.movies[i])
        save()
    }

    func delete(_ movies: [Movie]) {
        guard writable else { return }
        var removed = Set<UUID>()
        var errors = [String]()
        for movie in movies {
            do {
                if FileManager.default.fileExists(atPath: movie.url.path) { try FileManager.default.removeItem(at: movie.url) }
                try? FileManager.default.removeItem(at: movie.poster)
                removed.insert(movie.id)
            } catch { errors.append(movie.title + " • " + error.localizedDescription) }
        }
        data.forget(removed)
        save()
        if !errors.isEmpty { message = errors.joined(separator: "\n") }
    }

    func move(_ ids: Set<UUID>, to folder: UUID?) {
        data.move(ids, to: folder)
        save()
    }

    func setPlaylist(_ item: Playlist) {
        var playlist = item
        playlist.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !playlist.name.isEmpty, writable else { return }
        if data.playlists.contains(where: { $0.id != item.id && $0.name.localizedCaseInsensitiveCompare(playlist.name) == .orderedSame }) {
            message = "A playlist with that name already exists."
            return
        }
        if let i = data.playlists.firstIndex(where: { $0.id == item.id }) {
            data.playlists[i] = playlist
        } else { data.playlists.append(playlist) }
        save()
    }

    func deletePlaylist(_ id: UUID) {
        data.playlists.removeAll { $0.id == id }
        save()
    }

    func append(_ ids: [UUID], to playlist: UUID) {
        guard let i = data.playlists.firstIndex(where: { $0.id == playlist }) else { return }
        data.playlists[i].append(ids)
        save()
    }

    func enqueue(_ ids: [String], title: String, folder: UUID?, quality: Int, longQuality: Int) {
        guard writable else { return }
        var seen = Set(data.jobs.map(\.videoID) + data.movies.compactMap(\.videoID))
        var count = 0
        for videoID in ids where seen.insert(videoID).inserted {
            data.jobs.append(Download(id: UUID(), videoID: videoID, quality: quality, longQuality: longQuality,
                                      folder: folder, title: ids.count == 1 && !title.isEmpty ? title : videoID))
            count += 1
        }
        save()
        if count == 0 { message = "Already in your library or download queue." }
        start()
    }

    func cancel(_ id: UUID) {
        if active == id { worker?.cancel() }
        data.jobs.removeAll { $0.id == id }
        save()
    }

    func retry(_ id: UUID) {
        guard let i = data.jobs.firstIndex(where: { $0.id == id }) else { return }
        data.jobs[i].error = nil
        save()
        start()
    }

    func start() {
        guard writable, worker == nil, let job = data.jobs.first(where: { $0.error == nil }) else { return }
        active = job.id
        fraction = 0
        worker = Task {
            defer {
                worker = nil
                active = nil
                save()
                start()
            }
            do {
                let result = try await perform(job)
                guard let i = data.jobs.firstIndex(where: { $0.id == job.id }) else {
                    delete([result])
                    return
                }
                var final = result
                final.folder = data.jobs.remove(at: i).folder
                data.movies.insert(final, at: 0)
            } catch {
                if let i = data.jobs.firstIndex(where: { $0.id == job.id }) {
                    data.jobs[i].error = error.localizedDescription
                }
            }
        }
    }

    private func perform(_ job: Download) async throws -> Movie {
        let flag = CancellationFlag()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await Media.download(job) { [weak self] title, progress in
                if flag.cancelled { return false }
                Task { @MainActor in
                    guard let self, self.active == job.id,
                          let i = self.data.jobs.firstIndex(where: { $0.id == job.id }) else { return }
                    if self.data.jobs[i].title != title { self.data.jobs[i].title = title }
                    self.fraction = max(self.fraction, min(1, progress))
                }
                return true
            }
        } onCancel: { flag.cancel() }
    }

    func importFiles(_ urls: [URL], folder: UUID?) {
        guard writable else { return }
        importing += urls.count
        Task {
            var errors = [String]()
            for url in urls {
                do {
                    var movie = try await Media.importFile(url, folder: folder)
                    if !data.folders.contains(where: { $0.id == folder }) { movie.folder = nil }
                    data.movies.insert(movie, at: 0)
                    save()
                } catch { errors.append(url.lastPathComponent + " • " + error.localizedDescription) }
                importing -= 1
            }
            if !errors.isEmpty { message = errors.joined(separator: "\n") }
        }
    }
}

private final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    var cancelled: Bool { lock.withLock { stopped } }
    func cancel() { lock.withLock { stopped = true } }
}
