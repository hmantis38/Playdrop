import SwiftUI
import Network
import BackgroundTasks

@MainActor
final class Library: NSObject, ObservableObject {
    static let shared = Library()
    @Published private(set) var data = LibraryData()
    @Published var message: String?
    @Published var active: UUID?
    @Published private(set) var wifi: UInt32?
    @Published private(set) var progress: [String: Double] = [:]
    var eventsCompletion: (() -> Void)?
    private var running: [String: URLSessionTask] = [:]
    private var unresolved = Set<UUID>()
    private let monitor = NWPathMonitor()
    private var pathKnown = false
    private var restored = false
    private var connected = false
    private var resolving = false
    private var paused = false
    private var processing: BGTask?
    private var scheduledNetwork: Bool?
    private var assertion = UIBackgroundTaskIdentifier.invalid
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: BackgroundDelegate.sessionID)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.allowsCellularAccess = false
        config.allowsExpensiveNetworkAccess = false
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpMaximumConnectionsPerHost = 3
        config.timeoutIntervalForResource = 7 * 86400
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()
    @Published var importing = 0
    private var worker: Task<Void, Never>?
    private let index = Movie.root.appendingPathComponent("library.json")
    private var writable = true

    private override init() {
        super.init()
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

    @discardableResult private func save() -> Bool {
        guard writable else { return false }
        do { try JSONEncoder().encode(data).write(to: index, options: .atomic) }
        catch { message = "Couldn’t save changes. " + error.localizedDescription; return false }
        return true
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
        guard writable, let i = data.jobs.firstIndex(where: { $0.id == id }) else { return }
        if active == id { worker?.cancel() }
        let job = data.jobs.remove(at: i)
        if let transfer = job.transfer { discard(transfer) }
        save()
        start()
    }

    func retry(_ id: UUID) {
        guard let i = data.jobs.firstIndex(where: { $0.id == id }) else { return }
        data.jobs[i].error = nil
        data.jobs[i].attempts = nil
        save()
        start()
    }

    func connect() {
        guard !connected, writable else { return }
        connected = true
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.status == .satisfied && path.usesInterfaceType(.wifi) && !path.isExpensive
                ? path.availableInterfaces.first(where: { $0.type == .wifi }).map { UInt32($0.index) } : nil
            DispatchQueue.main.async { self?.networkChanged(wifi) }
        }
        monitor.start(queue: DispatchQueue(label: "app.playdrop.wifi"))
        session.getAllTasks { tasks in
            DispatchQueue.main.async { self.restore(tasks) }
        }
    }

    private func networkChanged(_ interface: UInt32?) {
        if wifi != interface && resolving {
            worker?.cancel()
        }
        wifi = interface
        pathKnown = true
        start()
    }

    private func lookup(_ task: URLSessionTask) -> (Int, Transfer, Int)? {
        guard let key = task.taskDescription else { return nil }
        for (i, job) in data.jobs.enumerated() {
            if let transfer = job.transfer, let track = transfer.index(for: key) { return (i, transfer, track) }
        }
        return nil
    }

    private func restore(_ tasks: [URLSessionTask]) {
        for task in tasks {
            guard let (_, transfer, part) = lookup(task), !transfer.received(part),
                  task.state != .canceling && task.state != .completed else { task.cancel(); continue }
            let key = transfer.key(part)
            guard running[key] == nil else { task.cancel(); continue }
            running[key] = task
            if task.state == .suspended { task.resume() }
        }
        for i in data.jobs.indices {
            guard let transfer = data.jobs[i].transfer, !data.jobs[i].stored else { continue }
            for part in transfer.sizes.indices {
                let key = transfer.key(part)
                if transfer.received(part) { progress[key] = 1 }
                else if running[key] == nil {
                    // A force quit can remove URLSession tasks. Retain any completed track.
                    unresolved.insert(transfer.token)
                }
            }
        }
        restored = true
        start()
    }

    private func discard(_ transfer: Transfer, keepFiles: Bool = false) {
        unresolved.remove(transfer.token)
        for i in transfer.sizes.indices {
            let key = transfer.key(i)
            running.removeValue(forKey: key)?.cancel()
            progress[key] = nil
        }
        if !keepFiles { try? FileManager.default.removeItem(at: transfer.directory) }
    }

    private func submit(_ video: ResolvedVideo, to i: Int) throws {
        let requests = try video.tracks.map { try $0.request() }
        let transfer = try Transfer(video, previous: data.jobs[i].transfer)
        if let existing = data.jobs[i].transfer {
            discard(existing, keepFiles: existing.folderID == transfer.folderID)
        }
        var directory = transfer.directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        data.jobs[i].title = video.title
        data.jobs[i].transfer = transfer
        unresolved.remove(transfer.token)
        guard save() else { throw AppError("Couldn’t save the download queue.") }
        for (part, request) in requests.enumerated() {
            let key = transfer.key(part)
            if transfer.received(part) { progress[key] = 1; continue }
            let task = session.downloadTask(with: request)
            task.taskDescription = key
            running[key] = task
            task.resume()
        }
    }

    private func failed(_ i: Int, _ message: String, transient: Bool) {
        if let transfer = data.jobs[i].transfer {
            if transient {
                unresolved.insert(transfer.token)
            } else {
                data.jobs[i].transfer = nil
                discard(transfer)
            }
        }
        if transient && (wifi == nil || (data.jobs[i].attempts ?? 0) < 2) {
            if wifi != nil { data.jobs[i].attempts = (data.jobs[i].attempts ?? 0) + 1 }
        } else { data.jobs[i].error = message }
        save()
        start()
    }

    // One Python interpreter and one local export at a time. iOS owns the network tasks.
    func start() {
        guard writable, restored, worker == nil else { return }
        let queue = DownloadQueue(data.jobs, missing: unresolved, running: Set(running.keys)) {
            $0.stored || $0.transfer?.ready == true
        }
        let finished = queue.finish
        let candidate = queue.candidate(onWifi: wifi != nil)
        let pending = finished != nil || queue.resolve != nil
        scheduleProcessing(needed: pending, network: finished == nil)
        guard !paused, let job = candidate else {
            if pathKnown || !pending { endProcessing(success: true) }
            return
        }
        active = job.id
        resolving = finished == nil
        let interface = wifi
        assertion = UIApplication.shared.beginBackgroundTask(withName: "Prepare offline video") { [weak self] in
            self?.expire()
        }
        worker = Task {
            defer {
                endAssertion()
                active = nil
                resolving = false
                worker = nil
                start()
            }
            do {
                try Task.checkCancellation()
                if let transfer = job.transfer, finished != nil {
                    let result = try await Media.finish(job, transfer)
                    guard let i = data.jobs.firstIndex(where: { $0.id == job.id }) else {
                        delete([result])
                        return
                    }
                    var final = result
                    final.folder = data.jobs.remove(at: i).folder
                    data.movies.insert(final, at: 0)
                    if save() { discard(transfer) }
                } else if let interface {
                    let flag = CancellationFlag()
                    let video = try await withTaskCancellationHandler {
                        try Task.checkCancellation()
                        return try await Media.resolve(job, wifi: interface) { flag.cancelled }
                    } onCancel: { flag.cancel() }
                    try Task.checkCancellation()
                    guard wifi == interface, let i = data.jobs.firstIndex(where: { $0.id == job.id }) else { return }
                    try submit(video, to: i)
                }
            } catch {
                guard !Task.isCancelled, let i = data.jobs.firstIndex(where: { $0.id == job.id }) else { return }
                if finished != nil && UIApplication.shared.applicationState == .background {
                    paused = true
                } else {
                    failed(i, error.localizedDescription, transient: false)
                }
            }
        }
    }

    func foreground() {
        paused = false
        start()
    }

    private func endAssertion() {
        if assertion != .invalid {
            UIApplication.shared.endBackgroundTask(assertion)
            assertion = .invalid
        }
    }

    private func expire() {
        if processing == nil && UIApplication.shared.applicationState != .active {
            paused = true
            worker?.cancel()
        }
        endAssertion()
    }

    private func scheduleProcessing(needed: Bool, network: Bool) {
        let desired: Bool? = needed ? network : nil
        guard desired != scheduledNetwork else { return }
        let scheduler = BGTaskScheduler.shared
        let id = BackgroundDelegate.processingID
        if scheduledNetwork != nil { scheduler.cancel(taskRequestWithIdentifier: id) }
        scheduledNetwork = nil
        if needed {
            let request = BGProcessingTaskRequest(identifier: id)
            request.requiresNetworkConnectivity = network
            do { try scheduler.submit(request); scheduledNetwork = network }
            catch { /* Background refresh may be disabled. The foreground queue still runs. */ }
        }
    }

    func process(_ task: BGTask) {
        guard writable else { task.setTaskCompleted(success: false); return }
        scheduledNetwork = nil
        processing = task
        task.expirationHandler = { [weak self] in
            DispatchQueue.main.async {
                self?.endProcessing(success: false)
                self?.expire()
            }
        }
        paused = false
        start()
    }

    private func endProcessing(success: Bool) {
        processing?.setTaskCompleted(success: success)
        processing = nil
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

// The session delivers callbacks on OperationQueue.main. Its temporary URL must
// be moved before didFinishDownloadingTo returns, even on a background launch.
extension Library: @preconcurrency URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let (_, transfer, part) = lookup(task) else { return }
        let size = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : transfer.sizes[part]
        if size > 0 { progress[transfer.key(part)] = min(0.999, Double(totalBytesWritten) / Double(size)) }
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let (i, transfer, part) = lookup(task) else { return }
        let key = transfer.key(part)
        if let other = running[key], other.taskIdentifier != task.taskIdentifier { return }
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        do {
            let bytes = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard transfer.accepts(part, status: status, count: Int64(bytes)) else {
                progress[key] = nil
                let retry = [200, 206, 403, 410, 408, 500, 502, 503, 504].contains(status)
                failed(i, "Incomplete video response (HTTP \(status)). Try again.", transient: retry)
                return
            }
            if !transfer.received(part) { try FileManager.default.moveItem(at: location, to: transfer.file(part)) }
            progress[key] = 1
        } catch { failed(i, error.localizedDescription, transient: false) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let (i, transfer, part) = lookup(task) else { return }
        let key = transfer.key(part)
        if let other = running[key], other.taskIdentifier != task.taskIdentifier { return }
        running[key] = nil
        if let error, !transfer.received(part) {
            progress[key] = nil
            failed(i, error.localizedDescription, transient: true)
        } else { start() }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let callback = eventsCompletion
        eventsCompletion = nil
        start()
        callback?()
    }
}
