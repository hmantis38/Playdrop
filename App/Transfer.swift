import Foundation

// Signed URLs live only in the system's transfer tasks, never in library.json.
struct ResolvedVideo: Decodable {
    let title: String
    let channel: String
    let tracks: [Track]

    struct Track: Decodable {
        let url: URL
        let headers: [String: String]
        let bytes: Int64
        let format: String

        func request() throws -> URLRequest {
            guard url.scheme == "https", let host = url.host?.lowercased(),
                  host.hasSuffix(".googlevideo.com") || host.hasSuffix(".youtube.com"),
                  url.user == nil, url.password == nil, bytes >= 0
            else { throw AppError("Unsupported video source.") }
            var request = URLRequest(url: url)
            request.allowsCellularAccess = false
            request.allowsExpensiveNetworkAccess = false
            request.httpShouldHandleCookies = false
            for (field, value) in headers where
                ["user-agent", "referer", "origin", "accept", "accept-language"].contains(field.lowercased()) &&
                !value.contains("\r") && !value.contains("\n") {
                request.setValue(value, forHTTPHeaderField: field)
            }
            request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            return request
        }
    }
}

// A fresh token prevents late callbacks from an old attempt overwriting a retry.
struct Transfer: Codable {
    let token: UUID
    let folderID: UUID
    let formats: [String]
    let channel: String
    let sizes: [Int64]

    init(_ video: ResolvedVideo, previous: Transfer? = nil) throws {
        guard (1...2).contains(video.tracks.count) else { throw AppError("Missing video tracks.") }
        token = UUID()
        channel = video.channel
        let lengths = video.tracks.map(\.bytes)
        let ids = video.tracks.map(\.format)
        sizes = lengths
        formats = ids
        if let previous, previous.sizes == lengths, previous.formats == ids,
           lengths.allSatisfy({ $0 > 0 }), ids.allSatisfy({ !$0.isEmpty }) {
            folderID = previous.folderID
        } else { folderID = token }
    }

    var directory: URL { Movie.root.appending(path: folderID.uuidString, directoryHint: .isDirectory) }
    func file(_ index: Int) -> URL { directory.appending(path: index == 0 ? "video.mp4" : "audio.m4a") }
    func key(_ index: Int) -> String { token.uuidString + "/" + String(index) }
    func index(for key: String) -> Int? { sizes.indices.first { self.key($0) == key } }
    func received(_ index: Int) -> Bool { FileManager.default.fileExists(atPath: file(index).path) }
    var ready: Bool { sizes.indices.allSatisfy(received) }

    func accepts(_ index: Int, status: Int, count: Int64) -> Bool {
        guard sizes.indices.contains(index), count > 0, status == 200 || status == 206 else { return false }
        return sizes[index] == count || (sizes[index] == 0 && status == 200)
    }

    func fraction(_ progress: [String: Double]) -> Double {
        let weights = sizes.allSatisfy { $0 > 0 } ? sizes.map(Double.init) : sizes.map { _ in 1.0 }
        return sizes.indices.reduce(0.0) { total, i in
            total + weights[i] * min(1, max(0, progress[key(i)] ?? 0))
        } / weights.reduce(0, +)
    }
}

extension Download {
    var stored: Bool {
        FileManager.default.fileExists(atPath: Movie.root.appending(path: id.uuidString + ".mp4").path)
    }
}

// Local assembly never needs a network. Bound the number of prepared videos
// so playlist links do not all expire while waiting for earlier transfers.
struct DownloadQueue {
    let finish: Download?
    let resolve: Download?

    init(_ entries: [Download], missing: Set<UUID>, running: Set<String>,
         completed: (Download) -> Bool) {
        let pending = entries.filter { $0.error == nil }
        finish = pending.first { $0.transfer != nil && completed($0) }
        let retry = pending.first { job in
            guard let transfer = job.transfer, missing.contains(transfer.token) else { return false }
            return !transfer.sizes.indices.contains { running.contains(transfer.key($0)) }
        }
        let next = pending.filter { $0.transfer != nil }.count < 4 ? pending.first { $0.transfer == nil } : nil
        resolve = retry ?? next
    }

    func candidate(onWifi: Bool) -> Download? { finish ?? (onWifi ? resolve : nil) }
}
